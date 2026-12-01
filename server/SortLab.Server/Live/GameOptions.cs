namespace SortLab.Server.Live;

public sealed class GameOptions
{
    public int CountdownSeconds { get; set; } = 5;
    public int OneVsOneDurationSeconds { get; set; } = 90;
    public int FourPlayerDurationSeconds { get; set; } = 120;
    public int MinPrivateDurationSeconds { get; set; } = 60;
    public int MaxPrivateDurationSeconds { get; set; } = 300;

    /// <summary>Difficulty passed to PuzzleSpec.ForDifficulty (3 = 5 colours, 4 = 6 colours).</summary>
    public int OneVsOneDifficulty { get; set; } = 3;
    public int FourPlayerDifficulty { get; set; } = 4;

    public int ReconnectGraceSeconds { get; set; } = 30;
    /// <summary>Matchmade players must connect to the hub within this time or are dropped.</summary>
    public int JoinTimeoutSeconds { get; set; } = 15;
    public int RoomIdleMinutes { get; set; } = 10;

    // Anti-cheat
    public int MinMoveIntervalMs { get; set; } = 30;
    public int MaxMovesPerSecond { get; set; } = 15;
    /// <summary>A solve averaging faster than this per move is flagged and earns no rewards.</summary>
    public int SuspiciousAvgMsPerMove { get; set; } = 120;
    public int MaxIllegalMovesBeforeFlag { get; set; } = 5;

    // Matchmaking
    public int MatchmakingTimeoutSeconds { get; set; } = 60;
    public int InitialRatingWindow { get; set; } = 100;
    public int RatingWindowGrowthPerSecond { get; set; } = 40;
    /// <summary>After this many seconds in queue any rating is acceptable.</summary>
    public int UnlimitedRatingAfterSeconds { get; set; } = 20;
    /// <summary>For this long, players are only matched with others in the same region.</summary>
    public int SameRegionOnlySeconds { get; set; } = 10;
}
