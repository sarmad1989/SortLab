using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using SortLab.Engine;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Live;

namespace SortLab.Server.Tournaments;

public sealed record MyTournamentResult(long TimeMs, int Moves, int Rank);
public sealed record TournamentSummary(
    string Id, string Kind, DateTime StartsAt, DateTime EndsAt, DateTime ServerTime, int Difficulty,
    int Participants, int AttemptsUsed, int AttemptsAllowed, bool BonusAvailable, int[] Prizes,
    MyTournamentResult? MyBest);
public sealed record AttemptStarted(
    Guid AttemptId, string TournamentId, PuzzleDto Puzzle, DateTime StartedAt, DateTime Deadline, DateTime ServerTime,
    int AttemptsUsed, int AttemptsAllowed);
public sealed record SubmitAttemptRequest(int[][] Moves);
public sealed record AttemptResult(bool Solved, long? TimeMs, int Moves, MyTournamentResult? MyBest, bool NewBest);
public sealed record TournamentLeaderboard(string TournamentId, IReadOnlyList<BestResult> Top, BestResult? Me, int Participants);

/// <summary>
/// Daily and weekly tournaments: everyone gets the same seeded board. The server starts the clock
/// when the attempt is created and replays the submitted moves; the client never reports a time.
/// </summary>
public static class TournamentEndpoints
{
    public const string BonusAttemptType = "tournament_bonus_attempt";
    private const int MaxMoves = 2000;

    public static void MapTournamentsApi(this RouteGroupBuilder api)
    {
        var g = api.MapGroup("/tournaments").RequireAuthorization().RequireRateLimiting("api");

        g.MapGet("/", async (ClaimsPrincipal user, TournamentService svc, SortLabDbContext db, TimeProvider clock, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            await svc.FinalizeIfDueAsync(ct); // pays out ended tournaments even if the host was asleep at the deadline
            var list = new List<TournamentSummary>();
            foreach (var kind in new[] { TournamentKinds.Daily, TournamentKinds.Weekly })
            {
                var t = await svc.CurrentAsync(kind, ct);
                list.Add(await SummaryAsync(t, me, svc, db, clock, ct));
            }
            return Results.Ok(list);
        });

        g.MapPost("/{id}/attempts", async (string id, ClaimsPrincipal user, TournamentService svc, SortLabDbContext db, TimeProvider clock, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var now = clock.GetUtcNow().UtcDateTime;
            var t = await db.Tournaments.FindAsync([id], ct);
            if (t is null) return Results.NotFound(new ErrorResponse("tournament_not_found"));
            if (t.Status != TournamentStatuses.Active || now < t.StartsAt || now >= t.EndsAt)
                return Results.Conflict(new ErrorResponse("tournament_closed"));

            var limit = TimeSpan.FromSeconds(svc.Options.AttemptTimeLimitSeconds);
            var allowed = await AllowedAttemptsAsync(t, me, svc, db, ct);
            var mine = await db.TournamentAttempts.Where(a => a.TournamentId == id && a.PlayerId == me).ToListAsync(ct);

            // Resume an attempt that is still running (app restarted, network blip) instead of burning another.
            var open = mine.FirstOrDefault(a => a.SubmittedAt is null && now - a.StartedAt < limit);
            if (open is null)
            {
                if (mine.Count >= allowed) return Results.Conflict(new ErrorResponse("no_attempts_left"));
                open = new TournamentAttempt
                {
                    Id = Guid.NewGuid(),
                    TournamentId = id,
                    PlayerId = me,
                    Source = mine.Count >= svc.AttemptsFor(t.Kind) ? "ad_bonus" : "free",
                    StartedAt = now,
                };
                db.TournamentAttempts.Add(open);
                await db.SaveChangesAsync(ct);
                mine.Add(open);
            }

            var puzzle = TournamentService.Puzzle(t);
            return Results.Ok(new AttemptStarted(open.Id, id,
                new PuzzleDto($"tournament-{id}", 0 /* seed stays secret */, t.PuzzleVersion, puzzle.Capacity, puzzle.ColorCount, puzzle.ToArray()),
                open.StartedAt, open.StartedAt + limit, now, mine.Count, allowed));
        });

        g.MapPost("/attempts/{attemptId:guid}/submit", async (Guid attemptId, SubmitAttemptRequest req, ClaimsPrincipal user,
            Engagement.EngagementService engagement, TournamentService svc, SortLabDbContext db, TimeProvider clock, IOptions<GameOptions> game, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var now = clock.GetUtcNow().UtcDateTime;
            var attempt = await db.TournamentAttempts.Include(a => a.Tournament).SingleOrDefaultAsync(a => a.Id == attemptId && a.PlayerId == me, ct);
            if (attempt is null) return Results.NotFound(new ErrorResponse("attempt_not_found"));
            if (attempt.SubmittedAt is not null) return Results.Conflict(new ErrorResponse("already_submitted"));
            if (req.Moves is null || req.Moves.Length > MaxMoves || req.Moves.Any(m => m is null || m.Length != 2))
                return Results.BadRequest(new ErrorResponse("invalid_moves"));

            var elapsed = now - attempt.StartedAt;
            var withinTime = elapsed <= TimeSpan.FromSeconds(svc.Options.AttemptTimeLimitSeconds + 5); // small network grace

            // Replay on the server's copy of the board.
            var board = TournamentService.Puzzle(attempt.Tournament!).Clone();
            var legal = true;
            foreach (var m in req.Moves)
            {
                if (board.CheckMove(m[0], m[1]) != MoveCheck.Ok) { legal = false; break; }
                board.ApplyMove(m[0], m[1]);
            }

            attempt.SubmittedAt = now;
            attempt.Moves = req.Moves.Length;
            attempt.Solved = legal && withinTime && board.IsSolved;
            attempt.TimeMs = attempt.Solved ? (long)elapsed.TotalMilliseconds : null;
            // Honest clients validate moves locally, so an illegal sequence or a superhuman pace is suspicious.
            attempt.Flagged = !legal || (attempt.Solved && attempt.TimeMs < (long)attempt.Moves * game.Value.SuspiciousAvgMsPerMove);

            // Read the previous best BEFORE anything saves this attempt (mission bookkeeping may save).
            var previousBest = await BestAsync(attempt.TournamentId, me, svc, ct);
            await engagement.OnTournamentAttemptAsync(me, attempt.Tournament!.Kind, ct);
            await db.SaveChangesAsync(ct);
            var best = await BestAsync(attempt.TournamentId, me, svc, ct);
            var newBest = attempt.Solved && !attempt.Flagged && (previousBest is null || best!.TimeMs < previousBest.TimeMs ||
                                                                 (best.TimeMs == previousBest.TimeMs && best.Moves < previousBest.Moves));
            return Results.Ok(new AttemptResult(attempt.Solved, attempt.TimeMs, attempt.Moves, best, newBest));
        });

        // Unlocked after watching a rewarded ad. Once per tournament.
        g.MapPost("/{id}/bonus-attempt", async (string id, ClaimsPrincipal user, TournamentService svc, SortLabDbContext db, TimeProvider clock, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var t = await db.Tournaments.FindAsync([id], ct);
            if (t is null || t.Status != TournamentStatuses.Active) return Results.NotFound(new ErrorResponse("tournament_not_found"));
            db.RewardTransactions.Add(new RewardTransaction
            {
                PlayerId = me,
                TournamentId = id,
                TransactionType = BonusAttemptType,
                CreatedAt = clock.GetUtcNow().UtcDateTime,
            });
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException)
            {
                return Results.Conflict(new ErrorResponse("bonus_already_used"));
            }
            return Results.Ok(new { attemptsAllowed = await AllowedAttemptsAsync(t, me, svc, db, ct) });
        });

        g.MapGet("/{id}/leaderboard", async (string id, ClaimsPrincipal user, TournamentService svc, SortLabDbContext db, CancellationToken ct) =>
        {
            if (!await db.Tournaments.AnyAsync(t => t.Id == id, ct)) return Results.NotFound();
            var ranking = await svc.RankingAsync(id, ct);
            var me = user.PlayerId();
            return Results.Ok(new TournamentLeaderboard(id, ranking.Take(100).ToList(), ranking.FirstOrDefault(r => r.PlayerId == me), ranking.Count));
        });
    }

    private static async Task<TournamentSummary> SummaryAsync(Tournament t, Guid me, TournamentService svc, SortLabDbContext db, TimeProvider clock, CancellationToken ct)
    {
        var used = await db.TournamentAttempts.CountAsync(a => a.TournamentId == t.Id && a.PlayerId == me, ct);
        var bonusUsed = await db.RewardTransactions.AnyAsync(r => r.PlayerId == me && r.TournamentId == t.Id && r.TransactionType == BonusAttemptType, ct);
        var participants = await db.TournamentAttempts.Where(a => a.TournamentId == t.Id).Select(a => a.PlayerId).Distinct().CountAsync(ct);
        return new TournamentSummary(t.Id, t.Kind, t.StartsAt, t.EndsAt, clock.GetUtcNow().UtcDateTime, t.Difficulty, participants, used,
            svc.AttemptsFor(t.Kind) + (bonusUsed ? svc.Options.BonusAttempts : 0), !bonusUsed, svc.PrizesFor(t.Kind),
            await BestAsync(t.Id, me, svc, ct));
    }

    private static async Task<int> AllowedAttemptsAsync(Tournament t, Guid me, TournamentService svc, SortLabDbContext db, CancellationToken ct)
    {
        var bonus = await db.RewardTransactions.AnyAsync(r => r.PlayerId == me && r.TournamentId == t.Id && r.TransactionType == BonusAttemptType, ct);
        return svc.AttemptsFor(t.Kind) + (bonus ? svc.Options.BonusAttempts : 0);
    }

    private static async Task<MyTournamentResult?> BestAsync(string tournamentId, Guid me, TournamentService svc, CancellationToken ct)
    {
        var ranking = await svc.RankingAsync(tournamentId, ct);
        var mine = ranking.FirstOrDefault(r => r.PlayerId == me);
        return mine is null ? null : new MyTournamentResult(mine.TimeMs, mine.Moves, mine.Rank);
    }
}
