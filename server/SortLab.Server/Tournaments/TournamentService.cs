using System.Collections.Concurrent;
using System.Globalization;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using SortLab.Engine;
using SortLab.Server.Data;

namespace SortLab.Server.Tournaments;

public static class TournamentKinds
{
    public const string Daily = "daily";
    public const string Weekly = "weekly";
}

public sealed class TournamentOptions
{
    public int DailyDifficulty { get; set; } = 4;   // 6 colours
    public int WeeklyDifficulty { get; set; } = 5;  // 7 colours
    public int DailyAttempts { get; set; } = 3;
    public int WeeklyAttempts { get; set; } = 5;
    /// <summary>Extra attempts unlocked by watching a rewarded ad (once per tournament).</summary>
    public int BonusAttempts { get; set; } = 1;
    public int AttemptTimeLimitSeconds { get; set; } = 300;
    /// <summary>Coins for places 1..N. Everyone who solved at least once also gets ParticipationXp.</summary>
    public int[] DailyPrizes { get; set; } = [300, 200, 100, 50, 50, 50, 50, 50, 50, 50];
    public int[] WeeklyPrizes { get; set; } = [1500, 1000, 500, 250, 250, 250, 250, 250, 250, 250];
    public int ParticipationXp { get; set; } = 20;
    /// <summary>Mixed into puzzle seeds so upcoming boards cannot be computed in advance. Set a real secret in production.</summary>
    public string SeedSecret { get; set; } = "dev-seed-secret";
}

public sealed record TournamentWindow(string Id, string Kind, DateTime StartsAt, DateTime EndsAt);

public sealed record BestResult(Guid PlayerId, string DisplayName, long TimeMs, int Moves, int Rank);

/// <summary>Shared tournament logic: calendar, puzzle, ranking and payouts.</summary>
public sealed class TournamentService(SortLabDbContext db, IOptions<TournamentOptions> options, TimeProvider clock)
{
    private static readonly ConcurrentDictionary<string, PuzzleState> PuzzleCache = new();
    private readonly TournamentOptions _opt = options.Value;

    public TournamentOptions Options => _opt;

    public static TournamentWindow WindowFor(string kind, DateTime nowUtc)
    {
        if (kind == TournamentKinds.Daily)
        {
            var start = nowUtc.Date;
            return new($"daily-{start:yyyyMMdd}", kind, DateTime.SpecifyKind(start, DateTimeKind.Utc), DateTime.SpecifyKind(start.AddDays(1), DateTimeKind.Utc));
        }
        var year = ISOWeek.GetYear(nowUtc);
        var week = ISOWeek.GetWeekOfYear(nowUtc);
        var monday = DateTime.SpecifyKind(ISOWeek.ToDateTime(year, week, DayOfWeek.Monday), DateTimeKind.Utc);
        return new($"weekly-{year}-W{week:00}", TournamentKinds.Weekly, monday, monday.AddDays(7));
    }

    /// <summary>Stable seed from the tournament id: everyone, everywhere, gets the same board.</summary>
    public static long SeedFor(string secret, string tournamentId)
    {
        ulong hash = 14695981039346656037UL; // FNV-1a 64
        foreach (var b in Encoding.UTF8.GetBytes(secret + ":" + tournamentId))
        {
            hash ^= b;
            hash *= 1099511628211UL;
        }
        return (long)(hash & long.MaxValue);
    }

    public int AttemptsFor(string kind) => kind == TournamentKinds.Daily ? _opt.DailyAttempts : _opt.WeeklyAttempts;
    public int[] PrizesFor(string kind) => kind == TournamentKinds.Daily ? _opt.DailyPrizes : _opt.WeeklyPrizes;

    public async Task<Tournament> CurrentAsync(string kind, CancellationToken ct)
    {
        var w = WindowFor(kind, clock.GetUtcNow().UtcDateTime);
        var t = await db.Tournaments.FindAsync([w.Id], ct);
        if (t is not null) return t;

        t = new Tournament
        {
            Id = w.Id,
            Kind = kind,
            Seed = SeedFor(_opt.SeedSecret, w.Id),
            Difficulty = kind == TournamentKinds.Daily ? _opt.DailyDifficulty : _opt.WeeklyDifficulty,
            PuzzleVersion = PuzzleGenerator.GeneratorVersion,
            StartsAt = w.StartsAt,
            EndsAt = w.EndsAt,
        };
        db.Tournaments.Add(t);
        try
        {
            await db.SaveChangesAsync(ct);
            return t;
        }
        catch (DbUpdateException)
        {
            // Another request created it first.
            db.Entry(t).State = EntityState.Detached;
            return await db.Tournaments.SingleAsync(x => x.Id == w.Id, ct);
        }
    }

    public static PuzzleState Puzzle(Tournament t) =>
        PuzzleCache.GetOrAdd(t.Id, _ => PuzzleGenerator.Generate(t.Seed, PuzzleSpec.ForDifficulty(t.Difficulty)));

    /// <summary>Each player's best valid solve, ranked by time then moves.</summary>
    public async Task<List<BestResult>> RankingAsync(string tournamentId, CancellationToken ct)
    {
        var solves = await db.TournamentAttempts
            .Where(a => a.TournamentId == tournamentId && a.Solved && !a.Flagged && a.TimeMs != null)
            .Select(a => new { a.PlayerId, a.Player!.DisplayName, TimeMs = a.TimeMs!.Value, a.Moves })
            .ToListAsync(ct);

        return solves
            .GroupBy(s => s.PlayerId)
            .Select(g => g.OrderBy(s => s.TimeMs).ThenBy(s => s.Moves).First())
            .OrderBy(s => s.TimeMs).ThenBy(s => s.Moves)
            .Select((s, i) => new BestResult(s.PlayerId, s.DisplayName, s.TimeMs, s.Moves, i + 1))
            .ToList();
    }

    private static long _lastFinalizeCheckTicks;

    /// <summary>
    /// Runs <see cref="FinalizeEndedAsync"/> at most once a minute. Called from tournament requests and on
    /// startup so payouts still happen on hosts that pause the background job when idle
    /// (Cloud Run with request-based billing scales to zero between players).
    /// </summary>
    public async Task FinalizeIfDueAsync(CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcTicks;
        var last = Interlocked.Read(ref _lastFinalizeCheckTicks);
        if (now - last < TimeSpan.TicksPerMinute) return;
        if (Interlocked.CompareExchange(ref _lastFinalizeCheckTicks, now, last) != last) return; // another request got it
        await FinalizeEndedAsync(ct);
    }

    /// <summary>Pays prizes for every ended tournament. Idempotent; returns how many were finalised.</summary>
    public async Task<int> FinalizeEndedAsync(CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        // Attempts started just before the end may still be submitted for AttemptTimeLimitSeconds.
        var cutoff = now.AddSeconds(-_opt.AttemptTimeLimitSeconds - 60);
        var ended = await db.Tournaments
            .Where(t => t.Status == TournamentStatuses.Active && t.EndsAt <= cutoff)
            .Select(t => t.Id)
            .ToListAsync(ct);

        foreach (var id in ended)
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            var t = await db.Tournaments.SingleAsync(x => x.Id == id, ct);
            if (t.Status != TournamentStatuses.Active) continue;

            var ranking = await RankingAsync(id, ct);
            var prizes = PrizesFor(t.Kind);
            var players = await db.Players
                .Include(p => p.Stats)
                .Where(p => ranking.Select(r => r.PlayerId).Contains(p.Id))
                .ToDictionaryAsync(p => p.Id, ct);

            foreach (var r in ranking)
            {
                var coins = r.Rank <= prizes.Length ? prizes[r.Rank - 1] : 0;
                var xp = _opt.ParticipationXp;
                var player = players[r.PlayerId];
                player.Coins += coins;
                player.TotalXp += xp;
                if (r.Rank <= 3) (player.Stats ??= new PlayerStats { PlayerId = player.Id }).TournamentPodiums++;
                db.RewardTransactions.Add(new RewardTransaction
                {
                    PlayerId = r.PlayerId,
                    TournamentId = id,
                    TransactionType = RewardTypes.TournamentReward,
                    CoinsDelta = coins,
                    XpDelta = xp,
                    CreatedAt = now,
                });
            }

            t.Status = TournamentStatuses.Finalized;
            t.FinalizedAt = now;
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
        }
        return ended.Count;
    }
}

public sealed class TournamentFinalizerService(IServiceScopeFactory scopes, ILogger<TournamentFinalizerService> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        // Every 30 min, not every minute: each query wakes the Neon database (billed per active hour, idle
        // after 5 min). Prizes are paid up to 30 min after a tournament ends; startup also finalises.
        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(30));
        do
        {
            try
            {
                using var scope = scopes.CreateScope();
                var n = await scope.ServiceProvider.GetRequiredService<TournamentService>().FinalizeEndedAsync(stoppingToken);
                if (n > 0) log.LogInformation("Finalised {Count} tournaments", n);
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                log.LogError(ex, "Tournament finalisation failed");
            }
        } while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
