using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Hubs;
using SortLab.Server.Live;
using SortLab.Server.Social;
using SortLab.Server.Tournaments;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<JwtOptions>(builder.Configuration.GetSection("Jwt"));
builder.Services.Configure<GameOptions>(builder.Configuration.GetSection("Game"));
builder.Services.AddSingleton(TimeProvider.System);

builder.Services.Configure<TournamentOptions>(builder.Configuration.GetSection("Tournaments"));
builder.Services.Configure<GoogleOptions>(builder.Configuration.GetSection("Google"));

// Database:Provider = Sqlite (default, dev/tests) or Postgres (production, uses EF migrations).
var dbProvider = builder.Configuration["Database:Provider"] ?? "Sqlite";
var connectionString = builder.Configuration.GetConnectionString("SortLab");
builder.Services.AddDbContext<SortLabDbContext>(o =>
{
    if (dbProvider.Equals("Postgres", StringComparison.OrdinalIgnoreCase))
        o.UseNpgsql(connectionString ?? throw new InvalidOperationException("ConnectionStrings:SortLab is required for Postgres."));
    else
        o.UseSqlite(connectionString ?? "Data Source=sortlab.db");
});

builder.Services.AddScoped<TokenService>();
builder.Services.AddScoped<MatchPersistence>();
builder.Services.AddSingleton<MatchService>();
builder.Services.AddSingleton<Matchmaker>();
builder.Services.AddHostedService<GameLoopService>();
builder.Services.AddSingleton<PresenceTracker>();
builder.Services.AddScoped<TournamentService>();
builder.Services.AddScoped<SortLab.Server.Engagement.EngagementService>();
builder.Services.AddHostedService<TournamentFinalizerService>();
builder.Services.AddSingleton<IGoogleTokenValidator, GoogleTokenValidator>();

// Behind a reverse proxy / load balancer (Azure, nginx): trust X-Forwarded-For/Proto for client IPs and https.
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownIPNetworks.Clear();
    o.KnownProxies.Clear();
});

var jwt = builder.Configuration.GetSection("Jwt").Get<JwtOptions>() ?? new JwtOptions();
if (jwt.SigningKey.Length < 32)
    throw new InvalidOperationException("Jwt:SigningKey must be set to at least 32 characters (use user-secrets or an environment variable).");

builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(o =>
    {
        o.MapInboundClaims = false; // keep "sub" as-is
        o.TokenValidationParameters = new TokenValidationParameters
        {
            ValidIssuer = jwt.Issuer,
            ValidAudience = jwt.Audience,
            IssuerSigningKey = jwt.Key(),
            ValidateIssuerSigningKey = true,
            ClockSkew = TimeSpan.FromSeconds(30),
            NameClaimType = JwtRegisteredClaimNames.Sub,
        };
        // WebSockets cannot send headers from browsers/some clients: accept the token in the query for the hub only.
        o.Events = new JwtBearerEvents
        {
            OnMessageReceived = ctx =>
            {
                var token = ctx.Request.Query["access_token"];
                if (!string.IsNullOrEmpty(token) && ctx.HttpContext.Request.Path.StartsWithSegments("/hubs"))
                    ctx.Token = token;
                return Task.CompletedTask;
            },
        };
    });
builder.Services.AddAuthorization();

builder.Services.AddSignalR(o =>
{
    o.MaximumReceiveMessageSize = 8 * 1024;
    o.EnableDetailedErrors = builder.Environment.IsDevelopment();
    o.KeepAliveInterval = TimeSpan.FromSeconds(10);
    o.ClientTimeoutInterval = TimeSpan.FromSeconds(25);
});
builder.Services.AddSingleton<IUserIdProvider, SubUserIdProvider>();

builder.Services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    o.AddPolicy("auth", ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 20, Window = TimeSpan.FromMinutes(1) }));
    o.AddPolicy("api", ctx => RateLimitPartition.GetTokenBucketLimiter(
        ctx.User.FindFirst(JwtRegisteredClaimNames.Sub)?.Value ?? ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new TokenBucketRateLimiterOptions { TokenLimit = 30, TokensPerPeriod = 10, ReplenishmentPeriod = TimeSpan.FromSeconds(1) }));
});

var app = builder.Build();

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<SortLabDbContext>();
    if (db.Database.IsNpgsql()) await db.Database.MigrateAsync();   // versioned schema in production
    else await db.Database.EnsureCreatedAsync();                     // throwaway SQLite file in dev/tests
    var cancelled = await scope.ServiceProvider.GetRequiredService<MatchPersistence>().CancelOrphanedMatchesAsync(CancellationToken.None);
    if (cancelled > 0) app.Logger.LogWarning("Cancelled {Count} matches left over from the previous run", cancelled);
    // Catch up on tournaments that ended while the server was scaled to zero.
    var paid = await scope.ServiceProvider.GetRequiredService<TournamentService>().FinalizeEndedAsync(CancellationToken.None);
    if (paid > 0) app.Logger.LogInformation("Finalised {Count} tournaments that ended while the server was idle", paid);
}

app.UseForwardedHeaders();
app.UseAuthentication();
app.UseAuthorization();
app.UseRateLimiter();

app.MapSortLabApi();
app.MapHub<BattleHub>("/hubs/battle");

app.Run();

public partial class Program;
