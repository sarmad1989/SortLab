namespace SortLab.Server.Data;

// All timestamps are UTC DateTime (maps to timestamptz on PostgreSQL; SQLite cannot
// compare or order DateTimeOffset in queries).

public sealed class Player
{
    public Guid Id { get; set; }
    public string DisplayName { get; set; } = "";
    public string? AvatarId { get; set; }
    public string AccountType { get; set; } = AccountTypes.Guest;
    public string? CountryCode { get; set; }
    /// <summary>Matchmaking region (see Regions). Derived from country unless the player picks one.</summary>
    public string? Region { get; set; }
    /// <summary>Short public code friends use to add each other. Never used for authentication.</summary>
    public string? FriendCode { get; set; }
    /// <summary>Google account "sub" claim once the guest is linked.</summary>
    public string? GoogleSubject { get; set; }
    public string? Email { get; set; }
    public int TotalMatches { get; set; }
    public int TotalWins { get; set; }
    public long TotalXp { get; set; }
    public long Coins { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime? LastSeenAt { get; set; }

    // Engagement (daily rewards, cosmetics, single-player progress).
    public int DailyStreak { get; set; }
    public DateTime? LastDailyClaimAt { get; set; }
    public string? EquippedBall { get; set; }
    public string? EquippedTube { get; set; }
    public string? EquippedBackground { get; set; }
    /// <summary>Highest single-player level the player reported solving (levels unlock in order).</summary>
    public int MaxLevelSolved { get; set; }

    public PlayerStats? Stats { get; set; }
}

/// <summary>A cosmetic the player owns (see Engagement.ShopCatalog).</summary>
public sealed class PlayerItem
{
    public long Id { get; set; }
    public Guid PlayerId { get; set; }
    public string ItemId { get; set; } = "";
    public DateTime AcquiredAt { get; set; }
}

/// <summary>One of the player's three missions for a UTC day.</summary>
public sealed class PlayerMission
{
    public long Id { get; set; }
    public Guid PlayerId { get; set; }
    public DateTime Day { get; set; }
    public string Code { get; set; } = "";
    public int Target { get; set; }
    public int Progress { get; set; }
    public int RewardCoins { get; set; }
    public int RewardXp { get; set; }
    public DateTime? ClaimedAt { get; set; }
}

public sealed class PlayerAchievement
{
    public long Id { get; set; }
    public Guid PlayerId { get; set; }
    public string Code { get; set; } = "";
    public DateTime UnlockedAt { get; set; }
}

public static class AccountTypes
{
    public const string Guest = "guest";
    public const string Google = "google";
    /// <summary>Account deleted by its owner: personal data scrubbed, row kept so opponents' match history stays valid.</summary>
    public const string Deleted = "deleted";
}

/// <summary>A player reporting another player (offensive name, cheating…). Reviewed manually.</summary>
public sealed class PlayerReport
{
    public long Id { get; set; }
    public Guid ReporterId { get; set; }
    public Guid ReportedId { get; set; }
    /// <summary>"name", "cheating" or "other".</summary>
    public string Reason { get; set; } = "";
    public string? Details { get; set; }
    /// <summary>The reported player's display name at the time of the report.</summary>
    public string ReportedName { get; set; } = "";
    public Guid? MatchId { get; set; }
    public string Status { get; set; } = "open";
    public DateTime CreatedAt { get; set; }
}

public sealed class PlayerRefreshToken
{
    public long Id { get; set; }
    public Guid PlayerId { get; set; }
    public string TokenHash { get; set; } = "";
    public DateTime ExpiresAt { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime? RevokedAt { get; set; }
    public long? ReplacedById { get; set; }
}

public sealed class Match
{
    public Guid Id { get; set; }
    public string? RoomCode { get; set; }
    public string MatchType { get; set; } = "";
    public string Status { get; set; } = "";
    public bool IsPrivate { get; set; }
    public string PuzzleId { get; set; } = "";
    public long PuzzleSeed { get; set; }
    public int PuzzleVersion { get; set; }
    public short MaxPlayers { get; set; }
    public int DurationSeconds { get; set; }
    public DateTime? StartedAt { get; set; }
    public DateTime? EndedAt { get; set; }
    public Guid? WinnerPlayerId { get; set; }
    public string? Region { get; set; }
    public DateTime CreatedAt { get; set; }

    public List<MatchPlayer> Players { get; set; } = [];
}

public sealed class MatchPlayer
{
    public long Id { get; set; }
    public Guid MatchId { get; set; }
    public Guid PlayerId { get; set; }
    public short Position { get; set; }
    public string Status { get; set; } = "joined";
    public int MovesCount { get; set; }
    public int Progress { get; set; }
    public long? CompletionTimeMs { get; set; }
    public DateTime? FinishReceivedAt { get; set; }
    public short? FinalRank { get; set; }
    public int Score { get; set; }
    public bool IsDisconnected { get; set; }
    public bool IsFlagged { get; set; }
    public DateTime JoinedAt { get; set; }

    public Match? Match { get; set; }
    public Player? Player { get; set; }
}

public sealed class MatchEvent
{
    public long Id { get; set; }
    public Guid MatchId { get; set; }
    public Guid PlayerId { get; set; }
    public string EventType { get; set; } = "";
    public string? EventData { get; set; } // JSON
    public DateTime ServerReceivedAt { get; set; }
}

public sealed class PlayerStats
{
    public Guid PlayerId { get; set; }
    public int TotalGames { get; set; }
    public int Wins { get; set; }
    public int Losses { get; set; }
    public int Draws { get; set; }
    public int Rating { get; set; } = 1000;
    public long? BestCompletionMs { get; set; }
    public int CurrentStreak { get; set; }
    public int BestStreak { get; set; }
    public int FourPlayerWins { get; set; }
    public int MissionsClaimed { get; set; }
    public int TournamentPodiums { get; set; }
    public DateTime UpdatedAt { get; set; }
}

public sealed class RewardTransaction
{
    public long Id { get; set; }
    public Guid PlayerId { get; set; }
    public Guid? MatchId { get; set; }
    public string? TournamentId { get; set; }
    public string TransactionType { get; set; } = "";
    public int CoinsDelta { get; set; }
    public int XpDelta { get; set; }
    public DateTime CreatedAt { get; set; }
}

public static class RewardTypes
{
    public const string MatchReward = "match_reward";
    public const string AdBonus = "ad_bonus";
    public const string DailyReward = "daily_reward";
    public const string MissionReward = "mission_reward";
    public const string AchievementReward = "achievement_reward";
    public const string ShopPurchase = "shop_purchase";
    public const string TournamentReward = "tournament_reward";
}

public sealed class PlayerFriend
{
    public long Id { get; set; }
    public Guid RequesterId { get; set; }
    public Guid AddresseeId { get; set; }
    public string Status { get; set; } = FriendStatuses.Pending;
    public DateTime CreatedAt { get; set; }
    public DateTime? RespondedAt { get; set; }

    public Player? Requester { get; set; }
    public Player? Addressee { get; set; }
}

public static class FriendStatuses
{
    public const string Pending = "pending";
    public const string Accepted = "accepted";
}

public sealed class Tournament
{
    /// <summary>e.g. "daily-20261201" or "weekly-2026-W49".</summary>
    public string Id { get; set; } = "";
    public string Kind { get; set; } = "";
    public long Seed { get; set; }
    public int Difficulty { get; set; }
    public int PuzzleVersion { get; set; }
    public DateTime StartsAt { get; set; }
    public DateTime EndsAt { get; set; }
    public string Status { get; set; } = TournamentStatuses.Active;
    public DateTime? FinalizedAt { get; set; }
}

public static class TournamentStatuses
{
    public const string Active = "active";
    public const string Finalized = "finalized";
}

public sealed class TournamentAttempt
{
    public Guid Id { get; set; }
    public string TournamentId { get; set; } = "";
    public Guid PlayerId { get; set; }
    /// <summary>"free" or "ad_bonus".</summary>
    public string Source { get; set; } = "free";
    public DateTime StartedAt { get; set; }
    public DateTime? SubmittedAt { get; set; }
    public bool Solved { get; set; }
    public bool Flagged { get; set; }
    public int Moves { get; set; }
    public long? TimeMs { get; set; }

    public Tournament? Tournament { get; set; }
    public Player? Player { get; set; }
}
