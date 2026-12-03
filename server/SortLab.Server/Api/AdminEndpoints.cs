using System.Globalization;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using SortLab.Server.Data;

namespace SortLab.Server.Api;

/// <summary>
/// Owner-only dashboard at /admin: player counts and the player list (IDs, names, friend codes,
/// activity) plus open reports. Protected by HTTP Basic auth (user "admin", password from the
/// Admin:Password setting, env var Admin__Password). Without a password of 12+ characters the page
/// does not exist (404). Read-only: it never changes data.
/// </summary>
public static class AdminEndpoints
{
    public const string User = "admin";
    public const int MinPasswordLength = 12;
    public const int PageSize = 200;

    public static void MapAdminPages(this WebApplication app)
    {
        app.MapGet("/admin", async (HttpContext http, IConfiguration cfg, SortLabDbContext db, TimeProvider clock, string? q, CancellationToken ct) =>
        {
            var password = cfg["Admin:Password"];
            if (string.IsNullOrEmpty(password) || password.Length < MinPasswordLength) return Results.NotFound();

            http.Response.Headers.CacheControl = "no-store";
            http.Response.Headers["X-Robots-Tag"] = "noindex, nofollow";
            http.Response.Headers["X-Frame-Options"] = "DENY";
            http.Response.Headers["Referrer-Policy"] = "no-referrer";

            if (!Authorized(http.Request, password))
            {
                http.Response.Headers.WWWAuthenticate = "Basic realm=\"Sort Lab admin\", charset=\"UTF-8\"";
                return Results.Unauthorized();
            }

            var html = await RenderAsync(db, clock.GetUtcNow().UtcDateTime, q?.Trim(), ct);
            return Results.Content(html, "text/html; charset=utf-8");
        }).RequireRateLimiting("auth");
    }

    /// <summary>Constant-time check of "Authorization: Basic base64(admin:password)".</summary>
    public static bool Authorized(HttpRequest request, string password)
    {
        var header = request.Headers.Authorization.ToString();
        if (!header.StartsWith("Basic ", StringComparison.OrdinalIgnoreCase)) return false;
        string decoded;
        try { decoded = Encoding.UTF8.GetString(Convert.FromBase64String(header["Basic ".Length..].Trim())); }
        catch (FormatException) { return false; }
        var expected = SHA256.HashData(Encoding.UTF8.GetBytes($"{User}:{password}"));
        var given = SHA256.HashData(Encoding.UTF8.GetBytes(decoded));
        return CryptographicOperations.FixedTimeEquals(expected, given);
    }

    private sealed record Row(Guid Id, string Name, string? FriendCode, string Type, string? Country, int Matches, int Wins,
        long Coins, int Level, DateTime CreatedAt, DateTime? LastSeenAt);

    private static async Task<string> RenderAsync(SortLabDbContext db, DateTime now, string? q, CancellationToken ct)
    {
        var players = db.Players.AsNoTracking().Where(p => p.AccountType != AccountTypes.Deleted);
        var day = now.AddDays(-1);
        var week = now.AddDays(-7);
        var month = now.AddDays(-30);

        var total = await players.CountAsync(ct);
        var active1 = await players.CountAsync(p => p.LastSeenAt > day, ct);
        var active7 = await players.CountAsync(p => p.LastSeenAt > week, ct);
        var active30 = await players.CountAsync(p => p.LastSeenAt > month, ct);
        var new1 = await players.CountAsync(p => p.CreatedAt > day, ct);
        var new7 = await players.CountAsync(p => p.CreatedAt > week, ct);
        var googleLinked = await players.CountAsync(p => p.AccountType == AccountTypes.Google, ct);
        var deleted = await db.Players.CountAsync(p => p.AccountType == AccountTypes.Deleted, ct);
        var matchesTotal = await db.Matches.CountAsync(ct);
        var matches1 = await db.Matches.CountAsync(m => m.CreatedAt > day, ct);
        var countries = (await players.Where(p => p.CountryCode != null)
                .GroupBy(p => p.CountryCode!).Select(g => new { Code = g.Key, Count = g.Count() }).ToListAsync(ct))
            .OrderByDescending(c => c.Count).Take(12).ToList();

        var list = players;
        if (!string.IsNullOrEmpty(q))
        {
            var lower = q.ToLowerInvariant();
            var upper = q.ToUpperInvariant();
            list = Guid.TryParse(q, out var id)
                ? list.Where(p => p.Id == id)
                : list.Where(p => p.DisplayName.ToLower().Contains(lower) || p.FriendCode == upper);
        }
        var rows = await list.OrderByDescending(p => p.LastSeenAt ?? p.CreatedAt).Take(PageSize)
            .Select(p => new Row(p.Id, p.DisplayName, p.FriendCode, p.AccountType, p.CountryCode, p.TotalMatches, p.TotalWins,
                p.Coins, p.MaxLevelSolved, p.CreatedAt, p.LastSeenAt))
            .ToListAsync(ct);

        var reports = await db.PlayerReports.AsNoTracking().Where(r => r.Status == "open")
            .OrderByDescending(r => r.CreatedAt).Take(50).ToListAsync(ct);

        var sb = new StringBuilder();
        sb.Append("""
            <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <meta name="robots" content="noindex,nofollow"><title>Sort Lab admin</title><style>
            :root{--bg:#f6f5fa;--card:#fff;--ink:#1c1b1f;--muted:#6b6878;--line:#e4e1ec;--accent:#5e35b1}
            @media (prefers-color-scheme:dark){:root{--bg:#121118;--card:#1c1b24;--ink:#ecebf2;--muted:#a19eb0;--line:#2e2c3a;--accent:#b39ddb}}
            *{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--ink);font-size:14px}
            main{max-width:1200px;margin:0 auto;padding:20px 16px 48px}h1{font-size:22px;margin:0 0 4px}h2{font-size:16px;margin:28px 0 10px}
            .muted{color:var(--muted)}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:10px;margin-top:16px}
            .stat{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:12px}.stat b{display:block;font-size:24px;font-variant-numeric:tabular-nums}
            .stat span{color:var(--muted);font-size:12px}.wrap{overflow-x:auto;background:var(--card);border:1px solid var(--line);border-radius:10px}
            table{border-collapse:collapse;width:100%;white-space:nowrap}th,td{padding:8px 10px;border-bottom:1px solid var(--line);text-align:left}
            th{font-size:12px;color:var(--muted);font-weight:600;position:sticky;top:0;background:var(--card)}td.n{text-align:right;font-variant-numeric:tabular-nums}
            code{font-size:12px}form{display:flex;gap:8px;margin:0 0 10px}input{flex:1;max-width:360px;padding:8px 10px;border-radius:8px;border:1px solid var(--line);background:var(--card);color:var(--ink)}
            button,a.btn{padding:8px 14px;border-radius:8px;border:0;background:var(--accent);color:#fff;text-decoration:none;font:inherit;cursor:pointer}
            .chips{display:flex;flex-wrap:wrap;gap:6px}.chip{background:var(--card);border:1px solid var(--line);border-radius:999px;padding:4px 10px}
            </style></head><body><main>
            """);
        sb.Append($"<h1>Sort Lab admin</h1><div class=\"muted\">Read-only. Generated {E(now.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture))} UTC</div>");

        sb.Append("<div class=\"grid\">");
        Stat(sb, total, "players");
        Stat(sb, active1, "active last 24 h");
        Stat(sb, active7, "active last 7 days");
        Stat(sb, active30, "active last 30 days");
        Stat(sb, new1, "new last 24 h");
        Stat(sb, new7, "new last 7 days");
        Stat(sb, matchesTotal, "matches played");
        Stat(sb, matches1, "matches last 24 h");
        Stat(sb, googleLinked, "Google-linked");
        Stat(sb, deleted, "deleted accounts");
        Stat(sb, reports.Count, "open reports");
        sb.Append("</div>");

        if (countries.Count > 0)
        {
            sb.Append("<h2>Countries</h2><div class=\"chips\">");
            foreach (var c in countries) sb.Append($"<span class=\"chip\">{E(c.Code)} · {c.Count}</span>");
            sb.Append("</div>");
        }

        sb.Append("<h2>Players</h2><form method=\"get\" action=\"/admin\">");
        sb.Append($"<input name=\"q\" value=\"{E(q ?? "")}\" placeholder=\"Name, friend code or player ID\" autocomplete=\"off\">");
        sb.Append("<button type=\"submit\">Search</button>");
        if (!string.IsNullOrEmpty(q)) sb.Append("<a class=\"btn\" href=\"/admin\">Clear</a>");
        sb.Append("</form>");
        sb.Append($"<div class=\"muted\" style=\"margin-bottom:8px\">{(string.IsNullOrEmpty(q) ? $"Most recently active first, up to {PageSize}." : $"{rows.Count} match(es).")}</div>");
        sb.Append("<div class=\"wrap\"><table><thead><tr><th>Name</th><th>Friend code</th><th>Player ID</th><th>Type</th><th>Country</th>"
            + "<th>Matches</th><th>Wins</th><th>Coins</th><th>Level</th><th>Joined</th><th>Last seen</th></tr></thead><tbody>");
        foreach (var r in rows)
        {
            sb.Append($"<tr><td>{E(r.Name)}</td><td><code>{E(r.FriendCode ?? "")}</code></td><td><code>{r.Id}</code></td><td>{E(r.Type)}</td>"
                + $"<td>{E(r.Country ?? "")}</td><td class=\"n\">{r.Matches}</td><td class=\"n\">{r.Wins}</td><td class=\"n\">{r.Coins}</td>"
                + $"<td class=\"n\">{r.Level}</td><td>{Date(r.CreatedAt)}</td><td>{Ago(r.LastSeenAt, now)}</td></tr>");
        }
        if (rows.Count == 0) sb.Append("<tr><td colspan=\"11\" class=\"muted\">No players.</td></tr>");
        sb.Append("</tbody></table></div>");

        sb.Append("<h2>Open reports</h2>");
        if (reports.Count == 0) sb.Append("<div class=\"muted\">None.</div>");
        else
        {
            sb.Append("<div class=\"wrap\"><table><thead><tr><th>When</th><th>Reported name</th><th>Reported ID</th><th>Reason</th><th>Details</th><th>Reporter ID</th></tr></thead><tbody>");
            foreach (var r in reports)
                sb.Append($"<tr><td>{Ago(r.CreatedAt, now)}</td><td>{E(r.ReportedName)}</td><td><code>{r.ReportedId}</code></td><td>{E(r.Reason)}</td>"
                    + $"<td style=\"white-space:normal;min-width:200px\">{E(r.Details ?? "")}</td><td><code>{r.ReporterId}</code></td></tr>");
            sb.Append("</tbody></table></div>");
        }

        sb.Append("</main></body></html>");
        return sb.ToString();
    }

    private static void Stat(StringBuilder sb, long value, string label) =>
        sb.Append($"<div class=\"stat\"><b>{value.ToString("N0", CultureInfo.InvariantCulture)}</b><span>{E(label)}</span></div>");

    private static string E(string s) => WebUtility.HtmlEncode(s);

    private static string Date(DateTime d) => d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    private static string Ago(DateTime? d, DateTime now)
    {
        if (d is null) return "<span class=\"muted\">never</span>";
        var span = now - d.Value;
        var text = span.TotalMinutes < 1 ? "just now"
            : span.TotalHours < 1 ? $"{(int)span.TotalMinutes} min ago"
            : span.TotalDays < 1 ? $"{(int)span.TotalHours} h ago"
            : span.TotalDays < 30 ? $"{(int)span.TotalDays} d ago"
            : Date(d.Value);
        return $"<span title=\"{E(d.Value.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture))} UTC\">{text}</span>";
    }
}
