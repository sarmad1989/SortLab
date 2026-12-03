using System.Security.Claims;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Hubs;
using SortLab.Server.Live;
using SortLab.Server.Social;

namespace SortLab.Server.Engagement;

public sealed record LevelSolvedRequest(int Moves, long TimeMs);

public static class EngagementEndpoints
{
    public static void MapEngagementApi(this RouteGroupBuilder api)
    {
        var g = api.MapGroup("").RequireAuthorization().RequireRateLimiting("api");

        g.MapGet("/me/summary", (ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(() => e.SummaryAsync(u.PlayerId(), ct)));

        g.MapPost("/me/daily/claim", (ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(() => e.ClaimDailyAsync(u.PlayerId(), ct)));

        g.MapPost("/me/missions/{code}/claim", (string code, ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(() => e.ClaimMissionAsync(u.PlayerId(), code, ct)));

        g.MapPost("/me/levels/{level:int}/solved", (int level, LevelSolvedRequest req, ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(async () => new { newAchievements = await e.LevelSolvedAsync(u.PlayerId(), level, req.TimeMs, ct) }));

        g.MapGet("/achievements", (ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(() => e.AchievementsAsync(u.PlayerId(), ct)));

        g.MapGet("/shop", (ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(() => e.ShopAsync(u.PlayerId(), ct)));

        g.MapPost("/shop/{itemId}/buy", (string itemId, ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(() => e.BuyAsync(u.PlayerId(), itemId, ct)));

        g.MapPost("/shop/{itemId}/equip", (string itemId, ClaimsPrincipal u, EngagementService e, CancellationToken ct) =>
            Run(async () => { await e.EquipAsync(u.PlayerId(), itemId, ct); return new { equipped = itemId }; }));

        // Rematch: opens a private room with the same game type and offers it to the other players
        // (or joins the rematch room another player of that match already opened).
        g.MapPost("/matches/{id:guid}/rematch", async (Guid id, ClaimsPrincipal u, SortLabDbContext db, MatchService matches,
            Matchmaker mm, IHubContext<BattleHub, IBattleClient> hub, CancellationToken ct) =>
        {
            var me = u.PlayerId();
            var match = await db.Matches.Include(m => m.Players).ThenInclude(p => p.Player)
                .SingleOrDefaultAsync(m => m.Id == id && m.Status == MatchStatuses.Completed, ct);
            if (match is null || match.Players.All(p => p.PlayerId != me)) return Results.NotFound(new ErrorResponse("match_not_found"));

            var mine = match.Players.Single(p => p.PlayerId == me).Player!;
            mm.Cancel(me);
            var rating = await db.PlayerStats.Where(s => s.PlayerId == me).Select(s => (int?)s.Rating).SingleOrDefaultAsync(ct) ?? 1000;
            // If the opponent already asked for a rematch, this joins their room instead of opening a second one.
            var (room, created) = await matches.RematchAsync(id, new PlayerInfo(me, mine.DisplayName, rating), match.MatchType);
            if (room.Error is not null) return Results.Conflict(new ErrorResponse(room.Error));
            if (!created) return Results.Ok(room.Value);

            var offer = new FriendInvite(me, mine.DisplayName, room.Value!.MatchId, room.Value.RoomCode!, match.MatchType);
            foreach (var other in match.Players.Where(p => p.PlayerId != me && p.Player!.AccountType != AccountTypes.Deleted))
                await hub.Clients.User(other.PlayerId.ToString()).RematchOffer(offer);
            return Results.Ok(room.Value);
        });
    }

    private static async Task<IResult> Run<T>(Func<Task<T>> body)
    {
        try
        {
            return Results.Ok(await body());
        }
        catch (EngagementException e)
        {
            return e.Code is "player_not_found" or "mission_not_found" or "item_not_found"
                ? Results.NotFound(new ErrorResponse(e.Code))
                : Results.Conflict(new ErrorResponse(e.Code));
        }
    }
}
