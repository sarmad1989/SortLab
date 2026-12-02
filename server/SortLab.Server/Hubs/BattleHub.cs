using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;
using SortLab.Server.Auth;
using SortLab.Server.Live;
using SortLab.Server.Social;

namespace SortLab.Server.Hubs;

public sealed record HubResult<T>(bool Ok, string? Error, T? Data);

/// <summary>
/// Real-time match channel at /hubs/battle. Every method derives the player from the JWT;
/// clients never send their own player id.
/// </summary>
[Authorize]
public sealed class BattleHub(MatchService matches, PresenceTracker presence) : Hub<IBattleClient>
{
    public override async Task OnConnectedAsync()
    {
        presence.Connected(PlayerId);
        await base.OnConnectedAsync();
    }

    private static readonly HashSet<string> AllowedEmotes =
        ["👍", "😂", "😮", "😡", "🔥", "👏", "GG", "Nice!", "So close!", "Good luck!", "Wow!", "Again?", "Well played!"];

    private Guid PlayerId => Context.User!.PlayerId();

    /// <summary>Join (or rejoin after reconnect) a match you belong to. Returns the authoritative snapshot.</summary>
    public async Task<HubResult<MatchSnapshot>> JoinMatch(Guid matchId)
    {
        var r = await matches.ConnectAsync(matchId, PlayerId, Context.ConnectionId);
        return new(r.Error is null, r.Error, r.Value);
    }

    public async Task<HubResult<bool>> LeaveMatch(Guid matchId)
    {
        var r = await matches.LeaveAsync(matchId, PlayerId);
        return new(r.Error is null, r.Error, r.Value);
    }

    /// <summary>Private-room host starts before the room is full (needs 2+ connected players).</summary>
    public async Task<HubResult<bool>> StartMatch(Guid matchId)
    {
        var r = await matches.HostStartAsync(matchId, PlayerId);
        return new(r.Error is null, r.Error, r.Value);
    }

    public Task<MoveAck> SubmitMove(SubmitMoveRequest request) => matches.SubmitMoveAsync(PlayerId, request);

    /// <summary>
    /// Kept for protocol completeness: completion is detected by the server when the move that
    /// solves the board is applied, so this only reports the server's view.
    /// </summary>
    public HubResult<MatchSnapshot> SubmitSolution(Guid matchId) => RequestMatchState(matchId);

    public HubResult<MatchSnapshot> RequestMatchState(Guid matchId)
    {
        var r = matches.GetSnapshot(matchId, PlayerId);
        return new(r.Error is null, r.Error, r.Value);
    }

    public Task SendEmote(Guid matchId, string emote) =>
        AllowedEmotes.Contains(emote) ? matches.SendEmoteAsync(matchId, PlayerId, emote) : Task.CompletedTask;

    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        presence.Disconnected(PlayerId);
        await matches.DisconnectedAsync(Context.ConnectionId);
        await base.OnDisconnectedAsync(exception);
    }
}

/// <summary>Routes Clients.User(id) by the JWT "sub" claim (the player id).</summary>
public sealed class SubUserIdProvider : IUserIdProvider
{
    public string? GetUserId(HubConnectionContext connection) =>
        connection.User?.FindFirst(Microsoft.IdentityModel.JsonWebTokens.JwtRegisteredClaimNames.Sub)?.Value;
}
