using System.Security.Claims;
using Microsoft.IdentityModel.JsonWebTokens;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.Tokens;
using SortLab.Server.Data;

namespace SortLab.Server.Auth;

public sealed class JwtOptions
{
    public string Issuer { get; set; } = "sortlab";
    public string Audience { get; set; } = "sortlab-app";
    /// <summary>HMAC key, at least 32 bytes. Must come from configuration/secrets in production.</summary>
    public string SigningKey { get; set; } = "";
    public int AccessTokenMinutes { get; set; } = 15;
    public int RefreshTokenDays { get; set; } = 90;

    public SymmetricSecurityKey Key() => new(Encoding.UTF8.GetBytes(SigningKey));
}

public sealed record AuthResponse(Guid PlayerId, string DisplayName, string AccessToken, string RefreshToken, int ExpiresIn);

public sealed class TokenService(SortLabDbContext db, IOptions<JwtOptions> options, TimeProvider clock)
{
    private readonly JwtOptions _opt = options.Value;

    public async Task<AuthResponse> IssueAsync(Player player, CancellationToken ct)
    {
        var (raw, entity) = NewRefreshToken(player.Id);
        db.RefreshTokens.Add(entity);
        await db.SaveChangesAsync(ct);
        return new AuthResponse(player.Id, player.DisplayName, CreateAccessToken(player), raw, _opt.AccessTokenMinutes * 60);
    }

    /// <summary>
    /// Rotates a refresh token. Reusing an already-rotated token revokes every token for
    /// that player (the token was probably stolen).
    /// </summary>
    public async Task<AuthResponse?> RefreshAsync(string rawToken, CancellationToken ct)
    {
        var hash = Hash(rawToken);
        var now = clock.GetUtcNow().UtcDateTime;
        var existing = await db.RefreshTokens.SingleOrDefaultAsync(t => t.TokenHash == hash, ct);
        if (existing is null) return null;

        if (existing.RevokedAt is not null)
        {
            await db.RefreshTokens
                .Where(t => t.PlayerId == existing.PlayerId && t.RevokedAt == null)
                .ExecuteUpdateAsync(s => s.SetProperty(t => t.RevokedAt, now), ct);
            return null;
        }
        if (existing.ExpiresAt <= now) return null;

        var player = await db.Players.FindAsync([existing.PlayerId], ct);
        if (player is null) return null;

        var (raw, next) = NewRefreshToken(player.Id);
        db.RefreshTokens.Add(next);
        existing.RevokedAt = now;
        player.LastSeenAt = now;
        await db.SaveChangesAsync(ct);
        existing.ReplacedById = next.Id;
        await db.SaveChangesAsync(ct);

        return new AuthResponse(player.Id, player.DisplayName, CreateAccessToken(player), raw, _opt.AccessTokenMinutes * 60);
    }

    private string CreateAccessToken(Player player)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        var descriptor = new SecurityTokenDescriptor
        {
            Issuer = _opt.Issuer,
            Audience = _opt.Audience,
            Claims = new Dictionary<string, object>
            {
                [JwtRegisteredClaimNames.Sub] = player.Id.ToString(),
                ["account_type"] = player.AccountType,
                [JwtRegisteredClaimNames.Jti] = Guid.NewGuid().ToString("N"),
            },
            IssuedAt = now,
            NotBefore = now,
            Expires = now.AddMinutes(_opt.AccessTokenMinutes),
            SigningCredentials = new SigningCredentials(_opt.Key(), SecurityAlgorithms.HmacSha256),
        };
        return new JsonWebTokenHandler().CreateToken(descriptor);
    }

    private (string Raw, PlayerRefreshToken Entity) NewRefreshToken(Guid playerId)
    {
        var raw = Base64UrlEncoder.Encode(RandomNumberGenerator.GetBytes(32));
        var now = clock.GetUtcNow().UtcDateTime;
        return (raw, new PlayerRefreshToken
        {
            PlayerId = playerId,
            TokenHash = Hash(raw),
            CreatedAt = now,
            ExpiresAt = now.AddDays(_opt.RefreshTokenDays),
        });
    }

    private static string Hash(string raw) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(raw)));
}

public static class ClaimsExtensions
{
    public static Guid PlayerId(this ClaimsPrincipal user) =>
        Guid.Parse(user.FindFirstValue(JwtRegisteredClaimNames.Sub)
                   ?? throw new InvalidOperationException("Missing sub claim."));
}
