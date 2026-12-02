using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Live;

namespace SortLab.Server.Api;

public sealed record ReportRequest(string Reason, string? Details, Guid? MatchId);

/// <summary>
/// Google Play requirements: in-app account deletion, a public deletion page, a public privacy
/// policy, and a way to report other players (display names are user-generated content).
/// </summary>
public static class AccountEndpoints
{
    public static readonly string[] ReportReasons = ["name", "cheating", "other"];
    public const int MaxReportsPerDay = 20;

    public static void MapAccountApi(this WebApplication app, RouteGroupBuilder api)
    {
        // ---------- Delete my account ----------
        // Personal data is erased; the player row is kept (anonymised as "Deleted player") so
        // opponents' match history stays consistent.
        api.MapDelete("/players/me", async (ClaimsPrincipal user, SortLabDbContext db, MatchService matches, Matchmaker mm, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            mm.Cancel(me);
            if (matches.ActiveMatchOf(me) is { } active) await matches.LeaveAsync(active, me);

            await using var tx = await db.Database.BeginTransactionAsync(ct);
            var p = await db.Players.SingleOrDefaultAsync(x => x.Id == me, ct);
            if (p is null || p.AccountType == AccountTypes.Deleted) return Results.Ok(new { deleted = true });

            await db.RefreshTokens.Where(t => t.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.Friends.Where(f => f.RequesterId == me || f.AddresseeId == me).ExecuteDeleteAsync(ct);
            await db.TournamentAttempts.Where(a => a.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.RewardTransactions.Where(r => r.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.PlayerReports.Where(r => r.ReporterId == me || r.ReportedId == me).ExecuteDeleteAsync(ct);
            await db.MatchEvents.Where(e => e.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.PlayerStats.Where(s => s.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.PlayerItems.Where(i => i.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.PlayerMissions.Where(m => m.PlayerId == me).ExecuteDeleteAsync(ct);
            await db.PlayerAchievements.Where(a => a.PlayerId == me).ExecuteDeleteAsync(ct);

            p.DisplayName = "Deleted player";
            p.AvatarId = null;
            p.CountryCode = null;
            p.Region = null;
            p.FriendCode = null;
            p.GoogleSubject = null;
            p.Email = null;
            p.AccountType = AccountTypes.Deleted;
            p.Coins = 0;
            p.TotalXp = 0;
            p.TotalMatches = 0;
            p.TotalWins = 0;
            p.LastSeenAt = null;
            p.DailyStreak = 0;
            p.LastDailyClaimAt = null;
            p.EquippedBall = p.EquippedTube = p.EquippedBackground = null;
            p.MaxLevelSolved = 0;
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
            return Results.Ok(new { deleted = true });
        }).RequireAuthorization().RequireRateLimiting("api");

        // ---------- Report a player ----------
        api.MapPost("/players/{id:guid}/report", async (Guid id, ReportRequest req, ClaimsPrincipal user, SortLabDbContext db, TimeProvider clock, CancellationToken ct) =>
        {
            var me = user.PlayerId();
            if (id == me) return Results.BadRequest(new ErrorResponse("cannot_report_self"));
            if (!ReportReasons.Contains(req.Reason)) return Results.BadRequest(new ErrorResponse("invalid_reason"));
            if (req.Details is { Length: > 500 }) return Results.BadRequest(new ErrorResponse("details_too_long"));

            var reported = await db.Players.Where(p => p.Id == id && p.AccountType != AccountTypes.Deleted)
                .Select(p => p.DisplayName).SingleOrDefaultAsync(ct);
            if (reported is null) return Results.NotFound(new ErrorResponse("player_not_found"));

            var now = clock.GetUtcNow().UtcDateTime;
            if (await db.PlayerReports.CountAsync(r => r.ReporterId == me && r.CreatedAt >= now.AddDays(-1), ct) >= MaxReportsPerDay)
                return Results.Json(new ErrorResponse("too_many_reports"), statusCode: 429);

            db.PlayerReports.Add(new PlayerReport
            {
                ReporterId = me,
                ReportedId = id,
                Reason = req.Reason,
                Details = req.Details?.Trim(),
                ReportedName = reported,
                MatchId = req.MatchId,
                CreatedAt = now,
            });
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException)
            {
                // Already reported for this reason: that's fine, nothing more to do.
            }
            return Results.Ok(new { reported = true });
        }).RequireAuthorization().RequireRateLimiting("api");

        // ---------- Public pages (linked from Google Play) ----------
        app.MapGet("/privacy", (IConfiguration cfg) => Results.Content(PrivacyHtml(Contact(cfg)), "text/html; charset=utf-8"));
        // Authorises Google AdMob to sell ads in Sort Lab (IAB app-ads.txt). Set this site as the developer website in Play.
        app.MapGet("/app-ads.txt", () => Results.Text("google.com, pub-1071035360642387, DIRECT, f08c47fec0942fa0\n", "text/plain"));
        app.MapGet("/delete-account", (IConfiguration cfg) => Results.Content(DeleteHtml(Contact(cfg)), "text/html; charset=utf-8"));
    }

    private static string Contact(IConfiguration cfg) => cfg["Legal:ContactEmail"] ?? "sarmad.rehman89@gmail.com";

    private const string Style = """
        <style>
        body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;max-width:760px;margin:0 auto;padding:24px 16px;line-height:1.6;color:#1c1b1f;background:#fff}
        h1{color:#5e35b1;margin-bottom:4px}h2{margin-top:28px;color:#311b92}small{color:#666}
        table{border-collapse:collapse;width:100%}td,th{border:1px solid #ddd;padding:8px;text-align:left;vertical-align:top}th{background:#f3eefc}
        @media(prefers-color-scheme:dark){body{background:#121212;color:#e6e1e5}th{background:#2a2238}td,th{border-color:#444}h1{color:#b39ddb}h2{color:#d1c4e9}}
        </style>
        """;

    private static string PrivacyHtml(string email) => $$"""
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Sort Lab – Privacy Policy</title>{{Style}}</head><body>
        <h1>Sort Lab – Privacy Policy</h1><small>Effective 4 December 2026</small>
        <p>Sort Lab is a ball-sorting puzzle game with online multiplayer. This policy explains what data the app and its server
        collect, why, and your choices. Contact: <a href="mailto:{{email}}">{{email}}</a>.</p>

        <h2>Data we collect</h2>
        <table><tr><th>Data</th><th>Why</th></tr>
        <tr><td>A random guest account ID and sign-in tokens (no email or password needed)</td><td>To keep your progress and sign you in</td></tr>
        <tr><td>Display name and friend code</td><td>Shown to other players in matches, leaderboards and friend lists</td></tr>
        <tr><td>Country (from your phone's language/region setting) and matchmaking region</td><td>To match you with nearby players</td></tr>
        <tr><td>Gameplay data: moves, times, match results, rating, coins, XP, tournament attempts</td><td>To run matches fairly, rank players, prevent cheating and pay rewards</td></tr>
        <tr><td>Friends, friend requests and reports you send</td><td>Friends features and keeping the game safe</td></tr>
        <tr><td>If you choose to link Google: your Google account ID and email address</td><td>To restore your progress on a new phone</td></tr>
        <tr><td>Technical logs (IP address, time, errors) kept by our hosting provider</td><td>Security and fixing problems</td></tr>
        <tr><td>Advertising ID, IP address, device information and ad interactions, collected by Google AdMob</td><td>Showing ads, measuring them, preventing ad fraud; personalised ads only where you allow them</td></tr>
        </table>
        <p>Single-player levels are stored only on your phone. Sort Lab does not access your location, contacts, camera, microphone or files.</p>

        <h2>Ads</h2>
        <p>Sort Lab is free and shows ads from <b>Google AdMob</b>: banners in menus, an occasional full-screen ad between matches,
        and optional rewarded ads you choose to watch. Ads never appear during a match. AdMob may use your device's advertising ID
        and similar data as described in <a href="https://policies.google.com/technologies/ads">Google's advertising policy</a>
        and <a href="https://policies.google.com/privacy">privacy policy</a>. In the EEA and UK you are asked for consent first and can
        change it any time in <b>Profile → Privacy options (ads)</b>. You can reset or delete your advertising ID, or opt out of
        personalised ads, in your phone's Android settings (Privacy → Ads).</p>

        <h2>Sharing</h2>
        <p>We do not sell your data. It is processed by our service providers: Google Cloud (server hosting, India region),
        Neon (database, Singapore) and Google AdMob (ads). Other players see your display name, rating and game results. Data is encrypted in transit (HTTPS).</p>

        <h2>Retention and deletion</h2>
        <p>We keep your data until you delete your account. You can delete it at any time in the app: <b>Profile → Delete account</b>,
        or by following <a href="/delete-account">these instructions</a>. Deletion erases your name, friend code, friends, Google link,
        tournament entries, rewards and statistics; past match results remain only as "Deleted player". Hosting logs expire automatically (usually within 30 days).</p>

        <h2>Children</h2>
        <p>Sort Lab is intended for players aged 13 and over and is not directed at children under 13. If you believe a child under 13
        has created an account, contact us and we will delete it.</p>

        <h2>Changes</h2>
        <p>If this policy changes we will update this page and the effective date above.</p>
        </body></html>
        """;

    private static string DeleteHtml(string email) => $$"""
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Sort Lab – Delete your account</title>{{Style}}</head><body>
        <h1>Delete your Sort Lab account</h1>
        <h2>In the app (instant)</h2>
        <ol><li>Open Sort Lab and tap your name at the top right (<b>Profile</b>).</li>
        <li>Scroll down and tap <b>Delete account</b>, then confirm.</li></ol>
        <h2>Without the app</h2>
        <p>Email <a href="mailto:{{email}}?subject=Sort%20Lab%20account%20deletion">{{email}}</a> with the subject
        "Sort Lab account deletion" and your <b>friend code</b> (Friends screen) or display name. We delete the account within 30 days.</p>
        <h2>What is deleted</h2>
        <p>Your display name, friend code, friends and friend requests, Google account link and email, tournament entries,
        coins, XP, rewards, rating and statistics, and reports you made. Past match results remain only as an anonymous
        "Deleted player" so other players' history stays correct. Hosting logs expire automatically (usually within 30 days).
        Single-player progress lives only on your phone and is removed when you uninstall the app.</p>
        <p><a href="/privacy">Privacy policy</a></p>
        </body></html>
        """;
}
