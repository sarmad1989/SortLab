using System.Security.Claims;
using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Engagement;
using SortLab.Server.Live;
using SortLab.Server.Rewards;
using SortLab.Server.Social;
using SortLab.Server.Tournaments;

namespace SortLab.Server.Api;

public sealed record AppConfigResponse(int MinAndroidBuild);
public sealed record RefreshRequest(string RefreshToken);
public sealed record GuestRequest(string? DisplayName, string? CountryCode);
public sealed record UpdateProfileRequest(string? DisplayName, string? AvatarId, string? Region);
public sealed record PlayerProfile(Guid PlayerId, string DisplayName, string? AvatarId, string AccountType, long Coins, long TotalXp, int TotalMatches, int TotalWins, int Rating, string? FriendCode, string? Region, string? Email);
public sealed record StatsResponse(int TotalGames, int Wins, int Losses, int Draws, int Rating, long? BestCompletionMs, int CurrentStreak, int BestStreak);
public sealed record CreateRoomRequest(string MatchType, int? DurationSeconds);
public sealed record JoinRoomRequest(string RoomCode);
/// <param name="Region">Optional override; otherwise the profile region (or one derived from the country) is used.</param>
public sealed record QuickMatchRequest(string MatchType, string? Region = null);
public sealed record QueueResponse(bool Queued, string MatchType, int PlayersWaiting);
public sealed record HistoryEntry(Guid MatchId, string MatchType, bool IsPrivate, DateTime? StartedAt, int? Rank, int Players, string Status, int Moves, long? TimeMs, bool Won);
public sealed record LeaderboardRow(int Rank, Guid PlayerId, string DisplayName, int Rating, int Wins, int Games);
public sealed record LeaderboardResponse(IReadOnlyList<LeaderboardRow> Top, LeaderboardRow? Me);
public sealed record ErrorResponse(string Error);

public static partial class Endpoints
{
    [GeneratedRegex(@"^[\p{L}\p{N}_ ]{3,20}$")]
    private static partial Regex DisplayNameRegex();

    public static void MapSortLabApi(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1");

        // ---------- Auth ----------
        var auth = api.MapGroup("/auth").RequireRateLimiting("auth");

        auth.MapPost("/guest", async (GuestRequest? req, SortLabDbContext db, TokenService tokens, TimeProvider clock, CancellationToken ct) =>
        {
            var now = clock.GetUtcNow().UtcDateTime;
            var name = req?.DisplayName?.Trim();
            if (name is null || !DisplayNameRegex().IsMatch(name) || !NameFilter.IsAllowed(name))
                name = $"Player_{Random.Shared.Next(1000, 9999)}";
            var player = new Player
            {
                Id = Guid.NewGuid(),
                DisplayName = name,
                CountryCode = req?.CountryCode is { Length: 2 } cc ? cc.ToUpperInvariant() : null,
                FriendCode = FriendCodes.New(),
                Region = Regions.FromCountry(req?.CountryCode),
                CreatedAt = now,
                LastSeenAt = now,
                Stats = new PlayerStats { UpdatedAt = now },
            };
            db.Players.Add(player);
            await db.SaveChangesAsync(ct);
            return Results.Ok(await tokens.IssueAsync(player, ct));
        });

        auth.MapPost("/refresh", async (RefreshRequest req, TokenService tokens, CancellationToken ct) =>
        {
            if (string.IsNullOrWhiteSpace(req.RefreshToken) || req.RefreshToken.Length > 200)
                return Results.Unauthorized();
            var result = await tokens.RefreshAsync(req.RefreshToken, ct);
            return result is null ? Results.Unauthorized() : Results.Ok(result);
        });

        // ---------- Players ----------
        var players = api.MapGroup("/players").RequireAuthorization().RequireRateLimiting("api");

        players.MapGet("/me", async (ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            await FriendCodes.EnsureAsync(db, user.PlayerId(), ct);
            var p = await db.Players.Include(x => x.Stats).SingleOrDefaultAsync(x => x.Id == user.PlayerId(), ct);
            return p is null ? Results.NotFound() : Results.Ok(Profile(p));
        });

        players.MapPatch("/me", async (UpdateProfileRequest req, ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            var p = await db.Players.Include(x => x.Stats).SingleOrDefaultAsync(x => x.Id == user.PlayerId(), ct);
            if (p is null) return Results.NotFound();
            if (req.DisplayName is not null)
            {
                var name = req.DisplayName.Trim();
                if (!DisplayNameRegex().IsMatch(name)) return Results.BadRequest(new ErrorResponse("invalid_display_name"));
                if (!NameFilter.IsAllowed(name)) return Results.BadRequest(new ErrorResponse("display_name_not_allowed"));
                p.DisplayName = name;
            }
            if (req.Region is not null)
            {
                // "auto" clears the override so the region follows the country again.
                if (req.Region == "auto") p.Region = Regions.FromCountry(p.CountryCode);
                else if (Regions.IsValid(req.Region)) p.Region = req.Region;
                else return Results.BadRequest(new ErrorResponse("invalid_region"));
            }
            if (req.AvatarId is not null)
            {
                if (req.AvatarId.Length > 50) return Results.BadRequest(new ErrorResponse("invalid_avatar"));
                p.AvatarId = req.AvatarId;
            }
            await db.SaveChangesAsync(ct);
            return Results.Ok(Profile(p));
        });

        players.MapGet("/me/stats", async (ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            var s = await db.PlayerStats.SingleOrDefaultAsync(x => x.PlayerId == user.PlayerId(), ct);
            return s is null
                ? Results.NotFound()
                : Results.Ok(new StatsResponse(s.TotalGames, s.Wins, s.Losses, s.Draws, s.Rating, s.BestCompletionMs, s.CurrentStreak, s.BestStreak));
        });

        // ---------- Matches ----------
        var m = api.MapGroup("/matches").RequireAuthorization().RequireRateLimiting("api");

        m.MapPost("/", async (CreateRoomRequest req, ClaimsPrincipal user, SortLabDbContext db, MatchService matches, Matchmaker mm, CancellationToken ct) =>
        {
            var info = await LoadPlayerInfo(db, user.PlayerId(), ct);
            if (info is null) return Results.Unauthorized();
            mm.Cancel(info.PlayerId);
            var r = matches.CreatePrivateRoom(info, req.MatchType, req.DurationSeconds);
            return r.Error is null ? Results.Ok(r.Value) : Conflict(r.Error);
        });

        m.MapPost("/join", async (JoinRoomRequest req, ClaimsPrincipal user, SortLabDbContext db, MatchService matches, Matchmaker mm, CancellationToken ct) =>
        {
            if (string.IsNullOrWhiteSpace(req.RoomCode) || req.RoomCode.Length > 10) return Results.BadRequest(new ErrorResponse("invalid_room_code"));
            var info = await LoadPlayerInfo(db, user.PlayerId(), ct);
            if (info is null) return Results.Unauthorized();
            mm.Cancel(info.PlayerId);
            var r = await matches.JoinByCodeAsync(info, req.RoomCode);
            return r.Error is null ? Results.Ok(r.Value) : r.Error == "room_not_found" ? Results.NotFound(new ErrorResponse(r.Error)) : Conflict(r.Error);
        });

        m.MapPost("/quick-match", async (QuickMatchRequest req, ClaimsPrincipal user, SortLabDbContext db, Matchmaker mm, CancellationToken ct) =>
        {
            var info = await LoadPlayerInfo(db, user.PlayerId(), ct);
            if (info is null) return Results.Unauthorized();
            if (req.Region is not null && !Regions.IsValid(req.Region)) return Results.BadRequest(new ErrorResponse("invalid_region"));
            if (req.Region is not null) info = info with { Region = req.Region };
            var error = mm.Enqueue(info, req.MatchType);
            return error is null
                ? Results.Ok(new QueueResponse(true, req.MatchType, mm.QueueLength(req.MatchType)))
                : error == "invalid_match_type" ? Results.BadRequest(new ErrorResponse(error)) : Conflict(error);
        });

        m.MapDelete("/queue", (ClaimsPrincipal user, Matchmaker mm) =>
            Results.Ok(new { cancelled = mm.Cancel(user.PlayerId()) }));

        m.MapGet("/active", (ClaimsPrincipal user, MatchService matches) =>
        {
            var id = matches.ActiveMatchOf(user.PlayerId());
            if (id is null) return Results.NoContent();
            var r = matches.GetSnapshot(id.Value, user.PlayerId());
            return r.Error is null ? Results.Ok(r.Value) : Results.NoContent();
        });

        m.MapGet("/history", async (ClaimsPrincipal user, SortLabDbContext db, int? take, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            var rows = await db.MatchPlayers
                .Where(x => x.PlayerId == me && x.Match!.Status == MatchStatuses.Completed)
                .OrderByDescending(x => x.Match!.StartedAt)
                .Take(Math.Clamp(take ?? 20, 1, 100))
                .Select(x => new HistoryEntry(x.MatchId, x.Match!.MatchType, x.Match.IsPrivate, x.Match.StartedAt, x.FinalRank,
                    x.Match.Players.Count, x.Status, x.MovesCount, x.CompletionTimeMs, x.Match.WinnerPlayerId == me))
                .ToListAsync(ct);
            return Results.Ok(rows);
        });

        m.MapGet("/{id:guid}", async (Guid id, ClaimsPrincipal user, SortLabDbContext db, MatchService matches, CancellationToken ct) =>
        {
            var live = matches.GetSnapshot(id, user.PlayerId());
            if (live.Error is null) return Results.Ok(live.Value);

            var match = await db.Matches.Include(x => x.Players).ThenInclude(p => p.Player).SingleOrDefaultAsync(x => x.Id == id, ct);
            if (match is null || match.Players.All(p => p.PlayerId != user.PlayerId())) return Results.NotFound();
            return Results.Ok(new MatchResult(match.Id, match.WinnerPlayerId,
                match.Status == MatchStatuses.Completed && match.WinnerPlayerId is null,
                match.Players.OrderBy(p => p.FinalRank ?? short.MaxValue).Select(p => new ResultEntry(
                    p.PlayerId, p.Player!.DisplayName, p.FinalRank ?? 0, p.Status, p.Progress, p.MovesCount, p.CompletionTimeMs, 0, 0, 0)).ToList()));
        });

        // ---------- Leaderboards ----------
        api.MapGet("/leaderboards/global", async (ClaimsPrincipal user, SortLabDbContext db, CancellationToken ct) =>
        {
            var top = await db.PlayerStats
                .Where(s => s.TotalGames > 0)
                .OrderByDescending(s => s.Rating).ThenByDescending(s => s.Wins)
                .Take(100)
                .Join(db.Players, s => s.PlayerId, p => p.Id, (s, p) => new { s.PlayerId, p.DisplayName, s.Rating, s.Wins, s.TotalGames })
                .ToListAsync(ct);
            var rows = top.Select((r, i) => new LeaderboardRow(i + 1, r.PlayerId, r.DisplayName, r.Rating, r.Wins, r.TotalGames)).ToList();

            LeaderboardRow? me = rows.FirstOrDefault(r => r.PlayerId == user.PlayerId());
            if (me is null)
            {
                var mine = await db.PlayerStats.Where(s => s.PlayerId == user.PlayerId())
                    .Join(db.Players, s => s.PlayerId, p => p.Id, (s, p) => new { s.Rating, s.Wins, s.TotalGames, p.DisplayName })
                    .SingleOrDefaultAsync(ct);
                if (mine is not null && mine.TotalGames > 0)
                {
                    var above = await db.PlayerStats.CountAsync(s => s.TotalGames > 0 && s.Rating > mine.Rating, ct);
                    me = new LeaderboardRow(above + 1, user.PlayerId(), mine.DisplayName, mine.Rating, mine.Wins, mine.TotalGames);
                }
            }
            return Results.Ok(new LeaderboardResponse(rows, me));
        }).RequireAuthorization().RequireRateLimiting("api");

        auth.MapGoogleAuth();
        api.MapFriendsApi();
        api.MapTournamentsApi();
        api.MapAdRewardsApi();
        app.MapAccountApi(api);
        api.MapEngagementApi();
        app.MapAdminPages();

        app.MapGet("/health", (MatchService matches) => Results.Ok(new { status = "ok", liveMatches = matches.LiveMatchCount }));

        // Read by the app at launch (no sign-in). Builds below minAndroidBuild must update before playing.
        // Raise it with the env var App__MinAndroidBuild (the Play version code, e.g. 4 for 1.1.2+4).
        app.MapGet("/api/v1/app/config", (IConfiguration cfg, HttpContext http) =>
        {
            http.Response.Headers.CacheControl = "no-cache";
            return Results.Ok(new AppConfigResponse(cfg.GetValue("App:MinAndroidBuild", 0)));
        });
    }

    private static IResult Conflict(string error) => Results.Conflict(new ErrorResponse(error));

    private static async Task<PlayerInfo?> LoadPlayerInfo(SortLabDbContext db, Guid playerId, CancellationToken ct) =>
        await db.Players.Where(p => p.Id == playerId && p.AccountType != AccountTypes.Deleted)
            .Select(p => new { p.Id, p.DisplayName, Rating = p.Stats != null ? p.Stats.Rating : 1000, p.Region, p.CountryCode })
            .SingleOrDefaultAsync(ct) is { } p
            ? new PlayerInfo(p.Id, p.DisplayName, p.Rating, p.Region ?? Regions.FromCountry(p.CountryCode))
            : null;

    private static PlayerProfile Profile(Player p) =>
        new(p.Id, p.DisplayName, p.AvatarId, p.AccountType, p.Coins, p.TotalXp, p.TotalMatches, p.TotalWins, p.Stats?.Rating ?? 1000,
            p.FriendCode, p.Region ?? Regions.FromCountry(p.CountryCode), p.Email);
}
