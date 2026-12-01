using System.Security.Claims;
using Google.Apis.Auth;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using SortLab.Server.Api;
using SortLab.Server.Data;

namespace SortLab.Server.Auth;

public sealed class GoogleOptions
{
    /// <summary>
    /// OAuth client IDs accepted as the token audience. With google_sign_in on Android/iOS,
    /// the ID token's audience is the *Web* client ID passed as serverClientId.
    /// </summary>
    public string[] ClientIds { get; set; } = [];
    public bool Enabled => ClientIds.Length > 0;
}

public sealed record GoogleIdentity(string Subject, string? Email);

public interface IGoogleTokenValidator
{
    /// <summary>Returns the verified identity, or null if the token is invalid.</summary>
    Task<GoogleIdentity?> ValidateAsync(string idToken);
}

public sealed class GoogleTokenValidator(IOptions<GoogleOptions> options, ILogger<GoogleTokenValidator> log) : IGoogleTokenValidator
{
    public async Task<GoogleIdentity?> ValidateAsync(string idToken)
    {
        try
        {
            // Verifies signature (Google's rotating certs), issuer, expiry and audience.
            var payload = await GoogleJsonWebSignature.ValidateAsync(idToken,
                new GoogleJsonWebSignature.ValidationSettings { Audience = options.Value.ClientIds });
            return new GoogleIdentity(payload.Subject, payload.EmailVerified ? payload.Email : null);
        }
        catch (InvalidJwtException ex)
        {
            log.LogInformation("Rejected Google ID token: {Reason}", ex.Message);
            return null;
        }
    }
}

public sealed record GoogleTokenRequest(string IdToken);
public sealed record LinkResponse(Guid PlayerId, string AccountType, string? Email);

public static class GoogleAuthEndpoints
{
    public static void MapGoogleAuth(this RouteGroupBuilder auth)
    {
        // Restore a linked account on a new device / after reinstall.
        auth.MapPost("/google/signin", async (GoogleTokenRequest req, IOptions<GoogleOptions> opt, IGoogleTokenValidator google,
            SortLabDbContext db, TokenService tokens, TimeProvider clock, CancellationToken ct) =>
        {
            if (!opt.Value.Enabled) return Results.Json(new ErrorResponse("google_not_configured"), statusCode: 503);
            if (string.IsNullOrWhiteSpace(req.IdToken) || req.IdToken.Length > 4096) return Results.BadRequest(new ErrorResponse("invalid_token"));

            var id = await google.ValidateAsync(req.IdToken);
            if (id is null) return Results.Json(new ErrorResponse("invalid_token"), statusCode: 401);

            var player = await db.Players.SingleOrDefaultAsync(p => p.GoogleSubject == id.Subject, ct);
            if (player is null) return Results.NotFound(new ErrorResponse("no_linked_account"));

            player.LastSeenAt = clock.GetUtcNow().UtcDateTime;
            return Results.Ok(await tokens.IssueAsync(player, ct));
        });

        // Attach a Google account to the current guest so progress survives reinstalls.
        auth.MapPost("/google/link", async (GoogleTokenRequest req, ClaimsPrincipal user, IOptions<GoogleOptions> opt,
            IGoogleTokenValidator google, SortLabDbContext db, CancellationToken ct) =>
        {
            if (!opt.Value.Enabled) return Results.Json(new ErrorResponse("google_not_configured"), statusCode: 503);
            if (string.IsNullOrWhiteSpace(req.IdToken) || req.IdToken.Length > 4096) return Results.BadRequest(new ErrorResponse("invalid_token"));

            var id = await google.ValidateAsync(req.IdToken);
            if (id is null) return Results.Json(new ErrorResponse("invalid_token"), statusCode: 401);

            var me = user.PlayerId();
            var owner = await db.Players.Where(p => p.GoogleSubject == id.Subject).Select(p => (Guid?)p.Id).SingleOrDefaultAsync(ct);
            if (owner is not null && owner != me) return Results.Conflict(new ErrorResponse("google_account_in_use"));

            var player = await db.Players.SingleAsync(p => p.Id == me, ct);
            if (player.GoogleSubject is not null && player.GoogleSubject != id.Subject)
                return Results.Conflict(new ErrorResponse("already_linked"));

            player.GoogleSubject = id.Subject;
            player.Email = id.Email;
            player.AccountType = AccountTypes.Google;
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException)
            {
                return Results.Conflict(new ErrorResponse("google_account_in_use")); // lost a race on the unique index
            }
            return Results.Ok(new LinkResponse(player.Id, player.AccountType, player.Email));
        }).RequireAuthorization();
    }
}
