using Microsoft.EntityFrameworkCore;
using SortLab.Server.Data;

namespace SortLab.Server.Live;

public sealed record PlayerOutcome(
    Guid PlayerId,
    string DisplayName,
    int Position,
    int Rank,
    string Status,
    int Progress,
    int Moves,
    long? TimeMs,
    DateTime? FinishedAt,
    bool Disconnected,
    bool Flagged,
    int RatingBefore);

public sealed record MatchOutcome(
    Guid MatchId,
    string? RoomCode,
    string? Region,
    string MatchType,
    bool IsPrivate,
    string PuzzleId,
    long Seed,
    int MaxPlayers,
    int DurationSeconds,
    DateTime CreatedAt,
    DateTime StartedAt,
    DateTime EndedAt,
    IReadOnlyList<PlayerOutcome> Players,
    IReadOnlyList<PendingMatchEvent> Events);

public sealed record FinalizeResult(MatchResult Result, IReadOnlyList<RewardGranted> Rewards);

/// <summary>Writes match starts and results. Finalisation is one transaction and idempotent.</summary>
public sealed class MatchPersistence(SortLabDbContext db, TimeProvider clock, Engagement.EngagementService engagement)
{
    private const int EloK = 32;

    public async Task RecordStartAsync(MatchOutcome m, CancellationToken ct)
    {
        if (await db.Matches.AnyAsync(x => x.Id == m.MatchId, ct)) return;
        db.Matches.Add(NewMatchRow(m, MatchStatuses.Playing));
        await db.SaveChangesAsync(ct);
    }

    public async Task<FinalizeResult?> FinalizeAsync(MatchOutcome m, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await using var tx = await db.Database.BeginTransactionAsync(ct);

        var match = await db.Matches.Include(x => x.Players).SingleOrDefaultAsync(x => x.Id == m.MatchId, ct);
        if (match is null)
        {
            match = NewMatchRow(m, MatchStatuses.Playing);
            db.Matches.Add(match);
        }
        else if (match.Status == MatchStatuses.Completed)
        {
            return null; // already finalised
        }

        var ranked = m.Players.OrderBy(p => p.Rank).ToList();
        var isDraw = ranked.Count >= 2 && ranked[0].Rank == ranked[1].Rank;
        var winner = isDraw || ranked.Count == 0 ? (Guid?)null : ranked[0].PlayerId;
        var ratingDeltas = m.IsPrivate ? m.Players.ToDictionary(p => p.PlayerId, _ => 0) : RatingDeltas(m.Players);

        match.Status = MatchStatuses.Completed;
        match.StartedAt = m.StartedAt;
        match.EndedAt = m.EndedAt;
        match.WinnerPlayerId = winner;

        var playerIds = m.Players.Select(p => p.PlayerId).ToList();
        var players = await db.Players.Include(p => p.Stats).Where(p => playerIds.Contains(p.Id)).ToDictionaryAsync(p => p.Id, ct);

        var results = new List<ResultEntry>();
        var rewards = new List<RewardGranted>();

        foreach (var o in ranked)
        {
            var row = match.Players.SingleOrDefault(x => x.PlayerId == o.PlayerId);
            if (row is null)
            {
                row = new MatchPlayer { MatchId = m.MatchId, PlayerId = o.PlayerId, Position = (short)o.Position, JoinedAt = m.StartedAt };
                match.Players.Add(row);
            }
            row.Status = o.Status;
            row.MovesCount = o.Moves;
            row.Progress = o.Progress;
            row.CompletionTimeMs = o.TimeMs;
            row.FinishReceivedAt = o.FinishedAt;
            row.FinalRank = (short)o.Rank;
            row.IsDisconnected = o.Disconnected;
            row.IsFlagged = o.Flagged;
            row.Score = Score(o, m.DurationSeconds);

            var (coins, xp) = Reward(m, o, isDraw);
            var delta = ratingDeltas[o.PlayerId];
            if (o.Flagged && delta > 0) delta = 0;

            if (players.TryGetValue(o.PlayerId, out var player))
            {
                var won = o.Rank == 1 && !isDraw && o.Status != PlayerStatuses.Forfeited;
                var drew = o.Rank == 1 && isDraw;
                player.TotalMatches++;
                if (won) player.TotalWins++;
                player.Coins += coins;
                player.TotalXp += xp;
                player.LastSeenAt = now;

                var s = player.Stats ??= new PlayerStats { PlayerId = player.Id };
                s.TotalGames++;
                if (won) { s.Wins++; s.CurrentStreak++; s.BestStreak = Math.Max(s.BestStreak, s.CurrentStreak); }
                else if (drew) s.Draws++;
                else { s.Losses++; s.CurrentStreak = 0; }
                if (o.TimeMs is { } t && !o.Flagged && (s.BestCompletionMs is null || t < s.BestCompletionMs)) s.BestCompletionMs = t;
                s.Rating = Math.Max(100, s.Rating + delta);
                s.UpdatedAt = now;
                if (o.Status != PlayerStatuses.Forfeited)
                    await engagement.OnBattleFinishedAsync(player, won, m.MatchType == MatchTypes.FourPlayers, ct);

                if (coins != 0 || xp != 0)
                {
                    db.RewardTransactions.Add(new RewardTransaction
                    {
                        PlayerId = o.PlayerId,
                        MatchId = m.MatchId,
                        TransactionType = RewardTypes.MatchReward,
                        CoinsDelta = coins,
                        XpDelta = xp,
                        CreatedAt = now,
                    });
                }
                rewards.Add(new RewardGranted(m.MatchId, o.PlayerId, coins, xp, player.Coins, player.TotalXp, s.Rating));
            }

            results.Add(new ResultEntry(o.PlayerId, o.DisplayName, o.Rank, o.Status, o.Progress, o.Moves, o.TimeMs, coins, xp, delta));
        }

        foreach (var e in m.Events)
        {
            db.MatchEvents.Add(new MatchEvent
            {
                MatchId = m.MatchId,
                PlayerId = e.PlayerId,
                EventType = e.EventType,
                EventData = e.Data,
                ServerReceivedAt = e.At,
            });
        }

        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        // Achievements (first win, streaks, leagues…) after the result is safely stored.
        foreach (var player in players.Values)
            await engagement.CheckAchievementsAsync(player, ct);

        return new FinalizeResult(new MatchResult(m.MatchId, winner, isDraw, results), rewards);
    }

    /// <summary>On startup, matches left mid-flight by a crash or restart are cancelled.</summary>
    public Task<int> CancelOrphanedMatchesAsync(CancellationToken ct) =>
        db.Matches
            .Where(x => x.Status == MatchStatuses.Waiting || x.Status == MatchStatuses.Countdown || x.Status == MatchStatuses.Playing)
            .ExecuteUpdateAsync(s => s
                .SetProperty(x => x.Status, MatchStatuses.Cancelled)
                .SetProperty(x => x.EndedAt, clock.GetUtcNow().UtcDateTime), ct);

    private static Match NewMatchRow(MatchOutcome m, string status) => new()
    {
        Id = m.MatchId,
        RoomCode = m.RoomCode,
        Region = m.Region,
        MatchType = m.MatchType,
        Status = status,
        IsPrivate = m.IsPrivate,
        PuzzleId = m.PuzzleId,
        PuzzleSeed = m.Seed,
        PuzzleVersion = Engine.PuzzleGenerator.GeneratorVersion,
        MaxPlayers = (short)m.MaxPlayers,
        DurationSeconds = m.DurationSeconds,
        StartedAt = m.StartedAt,
        CreatedAt = m.CreatedAt,
        Players = m.Players.Select(p => new MatchPlayer
        {
            MatchId = m.MatchId,
            PlayerId = p.PlayerId,
            Position = (short)p.Position,
            Status = PlayerStatuses.Playing,
            JoinedAt = m.CreatedAt,
        }).ToList(),
    };

    private static int Score(PlayerOutcome o, int durationSeconds) =>
        o.Status == PlayerStatuses.Finished && o.TimeMs is { } t
            ? 1000 + (int)Math.Max(0, (durationSeconds * 1000L - t) / 100)
            : o.Progress * 5;

    /// <summary>Coins and XP. Private rooms pay half (they are easy to farm with friends).</summary>
    public static (int Coins, int Xp) Reward(MatchOutcome m, PlayerOutcome o, bool isDraw)
    {
        if (o.Flagged || o.Status == PlayerStatuses.Forfeited || m.Players.Count < 2) return (0, 0);

        (int, int) baseReward;
        if (m.MatchType == MatchTypes.OneVsOne)
            baseReward = isDraw ? (25, 20) : o.Rank == 1 ? (50, 30) : (15, 10);
        else
            baseReward = o.Rank switch { 1 => (80, 50), 2 => (40, 30), 3 => (20, 20), _ => (10, 10) };

        return m.IsPrivate ? (baseReward.Item1 / 2, baseReward.Item2 / 2) : baseReward;
    }

    /// <summary>Pairwise Elo: each player is compared with every other player by rank.</summary>
    public static Dictionary<Guid, int> RatingDeltas(IReadOnlyList<PlayerOutcome> players)
    {
        var deltas = players.ToDictionary(p => p.PlayerId, _ => 0);
        if (players.Count < 2) return deltas;
        var k = (double)EloK / (players.Count - 1);
        foreach (var a in players)
        {
            double sum = 0;
            foreach (var b in players)
            {
                if (a.PlayerId == b.PlayerId) continue;
                var expected = 1.0 / (1.0 + Math.Pow(10, (b.RatingBefore - a.RatingBefore) / 400.0));
                var actual = a.Rank < b.Rank ? 1.0 : a.Rank == b.Rank ? 0.5 : 0.0;
                sum += actual - expected;
            }
            deltas[a.PlayerId] = (int)Math.Round(k * sum);
        }
        return deltas;
    }
}
