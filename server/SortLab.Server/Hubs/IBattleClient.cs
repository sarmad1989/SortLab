using SortLab.Server.Live;
using SortLab.Server.Social;

namespace SortLab.Server.Hubs;

/// <summary>Server-to-client events. Method names are the SignalR event names.</summary>
public interface IBattleClient
{
    Task MatchFound(MatchSnapshot match);
    Task MatchmakingTimeout(string matchType);

    Task PlayerJoined(Guid matchId, PlayerSummary player);
    Task PlayerLeft(Guid matchId, Guid playerId, string reason);
    Task RoomUpdated(MatchSnapshot match);

    Task MatchCountdown(Guid matchId, DateTime startsAt, DateTime serverTime);
    Task MatchStarted(MatchSnapshot match);

    Task PlayerProgressUpdated(ProgressUpdate update);
    Task PlayerFinished(PlayerFinishedEvent finished);
    Task LeaderboardUpdated(Guid matchId, IReadOnlyList<StandingEntry> standings);

    Task PlayerDisconnected(Guid matchId, Guid playerId, DateTime graceEndsAt);
    Task PlayerReconnected(Guid matchId, Guid playerId);

    Task MatchCompleted(MatchResult result);
    Task MatchCancelled(Guid matchId, string reason);
    Task RewardGranted(RewardGranted reward);

    Task EmoteReceived(Guid matchId, Guid playerId, string emote);
    /// <summary>This connection was replaced by a newer connection of the same player.</summary>
    Task SessionReplaced(Guid matchId);

    // Social
    Task FriendRequestReceived(FriendRequestDto request);
    Task FriendInvite(FriendInvite invite);
    /// <summary>A recent opponent opened a room for a rematch.</summary>
    Task RematchOffer(FriendInvite offer);
}
