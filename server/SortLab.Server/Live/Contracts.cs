namespace SortLab.Server.Live;

// Wire contracts shared by REST and SignalR. Serialized as camelCase JSON.

public static class MatchTypes
{
    public const string OneVsOne = "one_vs_one";
    public const string FourPlayers = "four_players";

    public static bool IsValid(string? t) => t is OneVsOne or FourPlayers;
    public static int MaxPlayers(string t) => t == OneVsOne ? 2 : 4;
}

public static class MatchStatuses
{
    public const string Waiting = "waiting";
    public const string Countdown = "countdown";
    public const string Playing = "playing";
    public const string Completed = "completed";
    public const string Cancelled = "cancelled";
}

public static class PlayerStatuses
{
    public const string Joined = "joined";
    public const string Playing = "playing";
    public const string Finished = "finished";
    public const string Forfeited = "forfeited"; // left, or did not reconnect in time
}

public sealed record PuzzleDto(string PuzzleId, long Seed, int Version, int Capacity, int Colors, int[][] Tubes);

public sealed record PlayerSummary(
    Guid PlayerId,
    string DisplayName,
    int Position,
    bool Connected,
    string Status,
    int Progress,
    int Moves,
    int? Place,
    long? TimeMs,
    int[][]? Fog = null);

/// <summary>Your own board, included in snapshots sent to a single player (reconnect).</summary>
public sealed record YourBoard(int[][] Tubes, int NextSequence, int Moves, int Progress, bool Finished);

public sealed record MatchSnapshot(
    Guid MatchId,
    string? RoomCode,
    string MatchType,
    bool IsPrivate,
    string Status,
    int MaxPlayers,
    int DurationSeconds,
    Guid HostPlayerId,
    DateTime? CountdownEndsAt,
    DateTime? StartedAt,
    DateTime? EndsAt,
    DateTime ServerTime,
    IReadOnlyList<PlayerSummary> Players,
    PuzzleDto? Puzzle,
    YourBoard? You);

public sealed record SubmitMoveRequest(Guid MatchId, int Sequence, int FromTube, int ToTube, long? ClientTimestamp);

public sealed record MoveAck(
    bool Accepted,
    int Sequence,
    string? Reason,
    int NextSequence,
    int Progress,
    int Moves,
    bool Finished);

/// <param name="Fog">The player's board with unfinished balls hidden (-1); see PuzzleState.ToFoggedArray.</param>
public sealed record ProgressUpdate(Guid MatchId, Guid PlayerId, int Progress, int Moves, int[][]? Fog = null);

public sealed record PlayerFinishedEvent(Guid MatchId, Guid PlayerId, int Place, long TimeMs, int Moves);

public sealed record StandingEntry(Guid PlayerId, string DisplayName, int Rank, int Progress, int Moves, bool Finished, long? TimeMs);

public sealed record ResultEntry(
    Guid PlayerId,
    string DisplayName,
    int Rank,
    string Status,
    int Progress,
    int Moves,
    long? TimeMs,
    int Coins,
    int Xp,
    int RatingDelta);

public sealed record MatchResult(Guid MatchId, Guid? WinnerPlayerId, bool IsDraw, IReadOnlyList<ResultEntry> Results);

public sealed record RewardGranted(Guid MatchId, Guid PlayerId, int Coins, int Xp, long CoinBalance, long TotalXp, int Rating);

public static class RejectReasons
{
    public const string NotInMatch = "not_in_match";
    public const string NotPlaying = "match_not_active";
    public const string TimeUp = "time_up";
    public const string AlreadyFinished = "already_finished";
    public const string OutOfOrder = "out_of_order";
    public const string RateLimited = "rate_limited";
    public const string IllegalMove = "illegal_move";
}
