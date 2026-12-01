using System.Security.Claims;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Hubs;
using SortLab.Server.Live;

namespace SortLab.Server.Social;

public sealed record FriendDto(Guid PlayerId, string DisplayName, int Rating, bool Online, bool InMatch);
public sealed record FriendRequestDto(long RequestId, Guid PlayerId, string DisplayName, DateTime CreatedAt);
public sealed record FriendsResponse(string MyFriendCode, IReadOnlyList<FriendDto> Friends, IReadOnlyList<FriendRequestDto> Incoming, IReadOnlyList<FriendRequestDto> Outgoing);
public sealed record AddFriendRequest(string FriendCode);
public sealed record AddFriendResponse(string Status, FriendDto? Friend);
public sealed record InviteRequest(Guid MatchId);
public sealed record FriendInvite(Guid FromPlayerId, string FromDisplayName, Guid MatchId, string RoomCode, string MatchType);

internal sealed record FriendRow(long RequestId, string Status, DateTime CreatedAt, bool SentByMe, Guid OtherId, string OtherName, int OtherRating);

public static class FriendEndpoints
{
    public const int MaxFriends = 200;
    public const int MaxPendingOutgoing = 50;

    public static void MapFriendsApi(this RouteGroupBuilder api)
    {
        var g = api.MapGroup("/friends").RequireAuthorization().RequireRateLimiting("api");

        g.MapGet("/", async (ClaimsPrincipal user, SortLabDbContext db, PresenceTracker presence, MatchService matches, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var code = await FriendCodes.EnsureAsync(db, me, ct);
            var sent = await db.Friends
                .Where(f => f.RequesterId == me)
                .Select(f => new FriendRow(f.Id, f.Status, f.CreatedAt, true, f.AddresseeId, f.Addressee!.DisplayName,
                    f.Addressee.Stats != null ? f.Addressee.Stats.Rating : 1000))
                .ToListAsync(ct);
            var received = await db.Friends
                .Where(f => f.AddresseeId == me)
                .Select(f => new FriendRow(f.Id, f.Status, f.CreatedAt, false, f.RequesterId, f.Requester!.DisplayName,
                    f.Requester.Stats != null ? f.Requester.Stats.Rating : 1000))
                .ToListAsync(ct);

            var friends = new List<FriendDto>();
            var incoming = new List<FriendRequestDto>();
            var outgoing = new List<FriendRequestDto>();
            foreach (var r in sent.Concat(received))
            {
                if (r.Status == FriendStatuses.Accepted)
                    friends.Add(new FriendDto(r.OtherId, r.OtherName, r.OtherRating, presence.IsOnline(r.OtherId), matches.ActiveMatchOf(r.OtherId) is not null));
                else if (r.SentByMe)
                    outgoing.Add(new FriendRequestDto(r.RequestId, r.OtherId, r.OtherName, r.CreatedAt));
                else
                    incoming.Add(new FriendRequestDto(r.RequestId, r.OtherId, r.OtherName, r.CreatedAt));
            }
            return Results.Ok(new FriendsResponse(code,
                friends.OrderByDescending(f => f.Online).ThenBy(f => f.DisplayName).ToList(), incoming, outgoing));
        });

        g.MapPost("/requests", async (AddFriendRequest req, ClaimsPrincipal user, SortLabDbContext db, PresenceTracker presence,
            IHubContext<BattleHub, IBattleClient> hub, TimeProvider clock, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var code = (req.FriendCode ?? "").Trim().ToUpperInvariant();
            if (code.Length is < 6 or > 12) return Results.BadRequest(new ErrorResponse("invalid_friend_code"));

            var other = await db.Players.Include(p => p.Stats).SingleOrDefaultAsync(p => p.FriendCode == code, ct);
            if (other is null) return Results.NotFound(new ErrorResponse("friend_code_not_found"));
            if (other.Id == me) return Results.BadRequest(new ErrorResponse("cannot_add_self"));

            var existing = await db.Friends.SingleOrDefaultAsync(f =>
                (f.RequesterId == me && f.AddresseeId == other.Id) || (f.RequesterId == other.Id && f.AddresseeId == me), ct);
            var now = clock.GetUtcNow().UtcDateTime;
            var dto = new FriendDto(other.Id, other.DisplayName, other.Stats?.Rating ?? 1000, presence.IsOnline(other.Id), false);

            if (existing is not null)
            {
                if (existing.Status == FriendStatuses.Accepted) return Results.Ok(new AddFriendResponse("already_friends", dto));
                if (existing.RequesterId == me) return Results.Ok(new AddFriendResponse("request_pending", null));
                // They already asked us: adding them back accepts.
                existing.Status = FriendStatuses.Accepted;
                existing.RespondedAt = now;
                await db.SaveChangesAsync(ct);
                return Results.Ok(new AddFriendResponse("accepted", dto));
            }

            if (await db.Friends.CountAsync(f => (f.RequesterId == me || f.AddresseeId == me) && f.Status == FriendStatuses.Accepted, ct) >= MaxFriends)
                return Results.Conflict(new ErrorResponse("friend_limit_reached"));
            if (await db.Friends.CountAsync(f => f.RequesterId == me && f.Status == FriendStatuses.Pending, ct) >= MaxPendingOutgoing)
                return Results.Conflict(new ErrorResponse("too_many_pending_requests"));

            var row = new PlayerFriend { RequesterId = me, AddresseeId = other.Id, Status = FriendStatuses.Pending, CreatedAt = now };
            db.Friends.Add(row);
            await db.SaveChangesAsync(ct);

            var myName = await db.Players.Where(p => p.Id == me).Select(p => p.DisplayName).SingleAsync(ct);
            await hub.Clients.User(other.Id.ToString()).FriendRequestReceived(new FriendRequestDto(row.Id, me, myName, now));
            return Results.Ok(new AddFriendResponse("request_sent", null));
        });

        g.MapPost("/requests/{id:long}/accept", async (long id, ClaimsPrincipal user, SortLabDbContext db, TimeProvider clock, CancellationToken ct) =>
        {
            var row = await db.Friends.SingleOrDefaultAsync(f => f.Id == id && f.AddresseeId == user.PlayerId() && f.Status == FriendStatuses.Pending, ct);
            if (row is null) return Results.NotFound(new ErrorResponse("request_not_found"));
            row.Status = FriendStatuses.Accepted;
            row.RespondedAt = clock.GetUtcNow().UtcDateTime;
            await db.SaveChangesAsync(ct);
            return Results.Ok(new { accepted = true });
        });

        g.MapPost("/requests/{id:long}/decline", async (long id, ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            // Addressee declines, or requester cancels their own request.
            var n = await db.Friends
                .Where(f => f.Id == id && f.Status == FriendStatuses.Pending && (f.AddresseeId == me || f.RequesterId == me))
                .ExecuteDeleteAsync(ct);
            return n == 0 ? Results.NotFound(new ErrorResponse("request_not_found")) : Results.Ok(new { declined = true });
        });

        g.MapDelete("/{playerId:guid}", async (Guid playerId, ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var n = await db.Friends
                .Where(f => (f.RequesterId == me && f.AddresseeId == playerId) || (f.RequesterId == playerId && f.AddresseeId == me))
                .ExecuteDeleteAsync(ct);
            return n == 0 ? Results.NotFound() : Results.Ok(new { removed = true });
        });

        // Invite a friend into your private room. Delivered as a SignalR push if they're online.
        g.MapPost("/{playerId:guid}/invite", async (Guid playerId, InviteRequest req, ClaimsPrincipal user, SortLabDbContext db,
            MatchService matches, PresenceTracker presence, IHubContext<BattleHub, IBattleClient> hub, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            if (!await AreFriendsAsync(db, me, playerId, ct)) return Results.NotFound(new ErrorResponse("not_friends"));

            var snap = matches.GetSnapshot(req.MatchId, me);
            if (snap.Error is not null || snap.Value is not { IsPrivate: true, RoomCode: not null } room || room.Status != MatchStatuses.Waiting)
                return Results.Conflict(new ErrorResponse("no_open_room"));
            if (!presence.IsOnline(playerId)) return Results.Conflict(new ErrorResponse("friend_offline"));

            var myName = await db.Players.Where(p => p.Id == me).Select(p => p.DisplayName).SingleAsync(ct);
            await hub.Clients.User(playerId.ToString()).FriendInvite(new FriendInvite(me, myName, room.MatchId, room.RoomCode, room.MatchType));
            return Results.Ok(new { invited = true });
        });

        api.MapGet("/leaderboards/friends", async (ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var ids = await FriendIdsAsync(db, me, ct);
            ids.Add(me);
            var rows = await db.Players
                .Where(p => ids.Contains(p.Id))
                .Select(p => new { p.Id, p.DisplayName, Rating = p.Stats != null ? p.Stats.Rating : 1000, Wins = p.Stats != null ? p.Stats.Wins : 0, Games = p.Stats != null ? p.Stats.TotalGames : 0 })
                .ToListAsync(ct);
            var ranked = rows.OrderByDescending(r => r.Rating).ThenByDescending(r => r.Wins)
                .Select((r, i) => new LeaderboardRow(i + 1, r.Id, r.DisplayName, r.Rating, r.Wins, r.Games)).ToList();
            return Results.Ok(new LeaderboardResponse(ranked, ranked.FirstOrDefault(r => r.PlayerId == me)));
        }).RequireAuthorization().RequireRateLimiting("api");
    }

    public static Task<bool> AreFriendsAsync(SortLabDbContext db, Guid a, Guid b, CancellationToken ct) =>
        db.Friends.AnyAsync(f => f.Status == FriendStatuses.Accepted &&
                                 ((f.RequesterId == a && f.AddresseeId == b) || (f.RequesterId == b && f.AddresseeId == a)), ct);

    public static async Task<List<Guid>> FriendIdsAsync(SortLabDbContext db, Guid me, CancellationToken ct) =>
        await db.Friends
            .Where(f => f.Status == FriendStatuses.Accepted && (f.RequesterId == me || f.AddresseeId == me))
            .Select(f => f.RequesterId == me ? f.AddresseeId : f.RequesterId)
            .ToListAsync(ct);
}

public static class FriendCodes
{
    private const string Alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    public static string New() => string.Create(8, 0, (span, _) =>
    {
        for (var i = 0; i < span.Length; i++)
            span[i] = Alphabet[System.Security.Cryptography.RandomNumberGenerator.GetInt32(Alphabet.Length)];
    });

    /// <summary>Returns the player's friend code, creating one for players made before friend codes existed.</summary>
    public static async Task<string> EnsureAsync(SortLabDbContext db, Guid playerId, CancellationToken ct)
    {
        var player = await db.Players.SingleAsync(p => p.Id == playerId, ct);
        if (player.FriendCode is not null) return player.FriendCode;
        for (var i = 0; ; i++)
        {
            player.FriendCode = New();
            try
            {
                await db.SaveChangesAsync(ct);
                return player.FriendCode;
            }
            catch (DbUpdateException) when (i < 5)
            {
                // Collision on the unique index: try another code.
            }
        }
    }
}
