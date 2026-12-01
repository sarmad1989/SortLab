using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Live;

namespace SortLab.Server.Rewards;

public sealed record AdBonusRequest(Guid MatchId);
public sealed record AdBonusResponse(int Coins, long CoinBalance, int RemainingToday);

/// <summary>
/// Rewarded-ad payouts. The client calls this after AdMob reports the reward was earned.
/// Limits (once per match, daily cap, recent completed match only) bound abuse; for stronger
/// guarantees enable AdMob server-side verification (SSV) and grant from that callback instead.
/// </summary>
public static class AdRewardEndpoints
{
    public const int DailyCap = 5;
    public const int MinBonus = 10;
    public static readonly TimeSpan ClaimWindow = TimeSpan.FromMinutes(30);

    public static void MapAdRewardsApi(this RouteGroupBuilder api)
    {
        api.MapPost("/rewards/ad-bonus", async (AdBonusRequest req, ClaimsPrincipal user, SortLabDbContext db, TimeProvider clock, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var now = clock.GetUtcNow().UtcDateTime;

            var row = await db.MatchPlayers
                .Where(mp => mp.MatchId == req.MatchId && mp.PlayerId == me && mp.Match!.Status == MatchStatuses.Completed)
                .Select(mp => new { mp.Match!.EndedAt, mp.Status, mp.IsFlagged })
                .SingleOrDefaultAsync(ct);
            if (row is null) return Results.NotFound(new ErrorResponse("match_not_found"));
            if (row.EndedAt is null || now - row.EndedAt > ClaimWindow) return Results.Conflict(new ErrorResponse("claim_expired"));
            if (row.IsFlagged || row.Status == PlayerStatuses.Forfeited) return Results.Conflict(new ErrorResponse("not_eligible"));

            var dayStart = now.Date;
            var today = await db.RewardTransactions.CountAsync(r => r.PlayerId == me && r.TransactionType == RewardTypes.AdBonus && r.CreatedAt >= dayStart, ct);
            if (today >= DailyCap) return Results.Conflict(new ErrorResponse("daily_cap_reached"));

            // Doubles the coins earned in that match.
            var earned = await db.RewardTransactions
                .Where(r => r.PlayerId == me && r.MatchId == req.MatchId && r.TransactionType == RewardTypes.MatchReward)
                .Select(r => r.CoinsDelta).SingleOrDefaultAsync(ct);
            var coins = Math.Max(MinBonus, earned);

            await using var tx = await db.Database.BeginTransactionAsync(ct);
            var player = await db.Players.SingleAsync(p => p.Id == me, ct);
            player.Coins += coins;
            db.RewardTransactions.Add(new RewardTransaction
            {
                PlayerId = me,
                MatchId = req.MatchId,
                TransactionType = RewardTypes.AdBonus,
                CoinsDelta = coins,
                CreatedAt = now,
            });
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException)
            {
                return Results.Conflict(new ErrorResponse("already_claimed")); // unique (player, match, type)
            }
            await tx.CommitAsync(ct);
            return Results.Ok(new AdBonusResponse(coins, player.Coins, DailyCap - today - 1));
        }).RequireAuthorization().RequireRateLimiting("api");
    }
}
