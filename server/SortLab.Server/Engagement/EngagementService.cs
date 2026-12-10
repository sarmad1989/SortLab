using Microsoft.EntityFrameworkCore;
using SortLab.Server.Data;
using SortLab.Server.Social;

namespace SortLab.Server.Engagement;

// ---------- Catalogs (static data shared with the app through the API) ----------

public sealed record ShopItem(string Id, string Kind, string Name, int Price, int MinLevel, bool IsDefault);

public static class ShopCatalog
{
    public const string Ball = "ball", Tube = "tube", Background = "background";

    public static readonly ShopItem[] Items =
    [
        new("ball_neon", Ball, "Neon gems", 0, 1, true),
        new("ball_candy", Ball, "Candy", 300, 1, false),
        new("ball_planet", Ball, "Planets", 600, 3, false),
        new("ball_emoji", Ball, "Emoji faces", 900, 5, false),
        new("tube_glass", Tube, "Glass", 0, 1, true),
        new("tube_neon", Tube, "Neon", 250, 1, false),
        new("tube_crystal", Tube, "Crystal", 500, 3, false),
        new("tube_gold", Tube, "Gold", 1200, 8, false),
        new("bg_aurora", Background, "Aurora", 0, 1, true),
        new("bg_space", Background, "Deep space", 300, 1, false),
        new("bg_sunset", Background, "Sunset", 400, 2, false),
        new("bg_ocean", Background, "Ocean", 400, 2, false),
    ];

    public static ShopItem? Find(string id) => Items.FirstOrDefault(i => i.Id == id);
    public static string Default(string kind) => Items.First(i => i.Kind == kind && i.IsDefault).Id;
}

public static class Progression
{
    /// <summary>Cumulative XP needed to reach a level: L1 = 0, L2 = 100, L3 = 300, L4 = 600 … (50·L·(L−1)).</summary>
    public static long XpForLevel(int level) => 50L * level * (level - 1);

    public static int LevelFor(long xp) => (int)Math.Floor((1 + Math.Sqrt(1 + 0.08 * Math.Max(0, xp))) / 2);

    public static readonly (string Name, int Min)[] Leagues =
        [("Bronze", 0), ("Silver", 1100), ("Gold", 1250), ("Platinum", 1400), ("Diamond", 1550)];

    public static (string Name, int Min, int? Next) LeagueFor(int rating)
    {
        var i = Array.FindLastIndex(Leagues, l => rating >= l.Min);
        return (Leagues[i].Name, Leagues[i].Min, i + 1 < Leagues.Length ? Leagues[i + 1].Min : null);
    }

    /// <summary>Coins for day 1..7 of the daily login streak (then it starts again at day 1).</summary>
    public static readonly int[] DailyRewards = [50, 75, 100, 150, 200, 250, 500];
}

public sealed record MissionDef(string Code, string Title, int[] Targets, int[] Coins, int[] Xp, bool NeedsOnline);

public static class Missions
{
    public const string SolveLevels = "solve_levels", FastLevel = "fast_level", PlayBattles = "play_battles",
        WinBattles = "win_battles", Tournament = "tournament";

    public static readonly MissionDef[] Pool =
    [
        new(SolveLevels, "Solve {n} levels", [3, 5], [40, 60], [20, 30], false),
        new(FastLevel, "Solve a level in under 60 seconds", [1], [50], [25], false),
        new(PlayBattles, "Play {n} battles", [2, 3], [50, 70], [25, 35], true),
        new(WinBattles, "Win {n} battles", [1, 2], [60, 100], [30, 50], true),
        new(Tournament, "Play today's Daily Challenge", [1], [50], [25], true),
    ];

    public static string Title(string code, int target)
    {
        var t = Pool.First(p => p.Code == code).Title.Replace("{n}", target.ToString());
        return target == 1 ? t.Replace("1 battles", "1 battle").Replace("1 levels", "1 level") : t;
    }
}

public sealed record AchievementStats(
    int Wins, int Games, int FourWins, long? BestMs, int BestWinStreak, int MaxLevel, int DailyStreak,
    int MissionsClaimed, int Friends, int ItemsBought, int Rating, int Podiums);

public sealed record AchievementDef(string Code, string Title, string Description, int Target, int Coins, int Xp, Func<AchievementStats, int> Progress);

public static class Achievements
{
    public static readonly AchievementDef[] All =
    [
        new("first_win", "First victory", "Win a battle", 1, 100, 50, s => s.Wins),
        new("wins_10", "Rising star", "Win 10 battles", 10, 200, 100, s => s.Wins),
        new("wins_50", "Champion", "Win 50 battles", 50, 500, 250, s => s.Wins),
        new("battles_10", "Battle-hardened", "Play 10 battles", 10, 150, 75, s => s.Games),
        new("four_win", "King of the lab", "Win a 4-player battle", 1, 200, 100, s => s.FourWins),
        new("speed_30", "Lightning", "Solve a battle in under 30 seconds", 1, 300, 150, s => s.BestMs is <= 30_000 ? 1 : 0),
        new("win_streak_5", "Unstoppable", "Win 5 battles in a row", 5, 300, 150, s => s.BestWinStreak),
        new("levels_10", "Getting started", "Solve 10 levels", 10, 100, 50, s => s.MaxLevel),
        new("levels_40", "Puzzle pro", "Solve 40 levels", 40, 250, 125, s => s.MaxLevel),
        new("levels_80", "Mastermind", "Solve 80 levels", 80, 400, 200, s => s.MaxLevel),
        new("levels_120", "Lab legend", "Solve all 120 levels", 120, 1000, 500, s => s.MaxLevel),
        new("streak_3", "Regular", "Claim the daily gift 3 days in a row", 3, 100, 50, s => s.DailyStreak),
        new("streak_7", "Dedicated", "Claim the daily gift 7 days in a row", 7, 300, 150, s => s.DailyStreak),
        new("missions_10", "Mission ace", "Complete 10 daily missions", 10, 200, 100, s => s.MissionsClaimed),
        new("friend_1", "Friendly", "Make a friend", 1, 100, 50, s => s.Friends),
        new("friends_5", "Social butterfly", "Have 5 friends", 5, 250, 125, s => s.Friends),
        new("shop_1", "Stylish", "Buy something in the shop", 1, 100, 50, s => s.ItemsBought),
        new("shop_6", "Collector", "Own 6 shop items", 6, 500, 250, s => s.ItemsBought),
        new("league_silver", "Silver league", "Reach a 1100 rating", 1100, 150, 75, s => s.Rating),
        new("league_gold", "Gold league", "Reach a 1250 rating", 1250, 300, 150, s => s.Rating),
        new("league_diamond", "Diamond league", "Reach a 1550 rating", 1550, 1000, 500, s => s.Rating),
        new("podium", "On the podium", "Finish top 3 in a tournament", 1, 400, 200, s => s.Podiums),
    ];
}

// ---------- API shapes ----------

public sealed record LeagueDto(string Name, int Min, int? Next);
public sealed record DailyDto(int Streak, bool CanClaim, int DayIndex, int[] Rewards);
public sealed record MissionDto(string Code, string Title, int Target, int Progress, int Coins, int Xp, bool Claimed);
public sealed record EquippedDto(string Ball, string Tube, string Background);
public sealed record SummaryDto(
    int Level, long Xp, long XpLevelStart, long XpNextLevel, int Rating, LeagueDto League, long Coins,
    DailyDto Daily, IReadOnlyList<MissionDto> Missions, IReadOnlyList<string> Achievements, EquippedDto Equipped);
public sealed record ClaimResult(int Coins, int Xp, long CoinBalance, IReadOnlyList<string> NewAchievements);
public sealed record ShopItemDto(string Id, string Kind, string Name, int Price, int MinLevel, bool Owned, bool Equipped);
public sealed record AchievementDto(string Code, string Title, string Description, int Target, int Progress, int Coins, bool Unlocked, DateTime? UnlockedAt);

public sealed class EngagementException(string code) : Exception(code)
{
    public string Code { get; } = code;
}

/// <summary>Server-authoritative daily rewards, missions, shop, levels, leagues and achievements.</summary>
public sealed class EngagementService(SortLabDbContext db, TimeProvider clock)
{
    private DateTime Now => clock.GetUtcNow().UtcDateTime;
    private DateTime Today => DateTime.SpecifyKind(Now.Date, DateTimeKind.Utc);

    private async Task<Player> PlayerAsync(Guid id, CancellationToken ct) =>
        await db.Players.Include(p => p.Stats).SingleOrDefaultAsync(p => p.Id == id && p.AccountType != AccountTypes.Deleted, ct)
        ?? throw new EngagementException("player_not_found");

    private static PlayerStats StatsOf(Player p) => p.Stats ??= new PlayerStats { PlayerId = p.Id };

    private void Grant(Player p, string type, int coins, int xp, Guid? matchId = null)
    {
        p.Coins += coins;
        p.TotalXp += xp;
        db.RewardTransactions.Add(new RewardTransaction
        {
            PlayerId = p.Id,
            MatchId = matchId,
            TransactionType = type,
            CoinsDelta = coins,
            XpDelta = xp,
            CreatedAt = Now,
        });
    }

    // ---------- Summary ----------

    public async Task<SummaryDto> SummaryAsync(Guid playerId, CancellationToken ct)
    {
        var p = await PlayerAsync(playerId, ct);
        var missions = await EnsureMissionsAsync(p.Id, ct);
        await CheckAchievementsAsync(p, ct); // catch up: friends, leagues, tournament podiums…
        var unlocked = await db.PlayerAchievements.Where(a => a.PlayerId == p.Id).Select(a => a.Code).ToListAsync(ct);
        var level = Progression.LevelFor(p.TotalXp);
        var rating = p.Stats?.Rating ?? 1000;
        var lg = Progression.LeagueFor(rating);
        return new SummaryDto(
            level, p.TotalXp, Progression.XpForLevel(level), Progression.XpForLevel(level + 1), rating,
            new LeagueDto(lg.Name, lg.Min, lg.Next), p.Coins, Daily(p),
            missions.Select(ToDto).ToList(), unlocked,
            new EquippedDto(p.EquippedBall ?? ShopCatalog.Default(ShopCatalog.Ball),
                p.EquippedTube ?? ShopCatalog.Default(ShopCatalog.Tube),
                p.EquippedBackground ?? ShopCatalog.Default(ShopCatalog.Background)));
    }

    // ---------- Daily login reward ----------

    private DailyDto Daily(Player p)
    {
        var last = p.LastDailyClaimAt?.Date;
        var canClaim = last != Today;
        // The streak continues if the last claim was yesterday (or today); otherwise the next claim is day 1.
        var alive = last == Today || last == Today.AddDays(-1);
        var streak = alive ? p.DailyStreak : 0;
        var dayIndex = canClaim ? streak % 7 : (streak - 1) % 7; // 0..6: which reward is next (or was just taken)
        return new DailyDto(streak, canClaim, dayIndex, Progression.DailyRewards);
    }

    public async Task<ClaimResult> ClaimDailyAsync(Guid playerId, CancellationToken ct)
    {
        var p = await PlayerAsync(playerId, ct);
        var d = Daily(p);
        if (!d.CanClaim) throw new EngagementException("already_claimed");
        var coins = Progression.DailyRewards[d.DayIndex];
        p.DailyStreak = d.Streak + 1;
        p.LastDailyClaimAt = Now;
        Grant(p, RewardTypes.DailyReward, coins, 10);
        await db.SaveChangesAsync(ct);
        var unlocked = await CheckAchievementsAsync(p, ct);
        return new ClaimResult(coins, 10, p.Coins, unlocked);
    }

    // ---------- Missions ----------

    private static MissionDto ToDto(PlayerMission m) =>
        new(m.Code, Missions.Title(m.Code, m.Target), m.Target, Math.Min(m.Progress, m.Target), m.RewardCoins, m.RewardXp, m.ClaimedAt != null);

    /// <summary>Today's three missions, created on first request (deterministic per player and day).</summary>
    public async Task<List<PlayerMission>> EnsureMissionsAsync(Guid playerId, CancellationToken ct)
    {
        var today = Today;
        var existing = await db.PlayerMissions.Where(m => m.PlayerId == playerId && m.Day == today).OrderBy(m => m.Id).ToListAsync(ct);
        if (existing.Count > 0) return existing;

        var rng = new Random(HashCode.Combine(playerId, today.DayNumber()));
        // Always include at least one mission that can be done offline.
        var offline = Missions.Pool.Where(m => !m.NeedsOnline).OrderBy(_ => rng.Next()).First();
        var picks = new List<MissionDef> { offline };
        picks.AddRange(Missions.Pool.Where(m => m != offline).OrderBy(_ => rng.Next()).Take(2));
        foreach (var def in picks)
        {
            var i = rng.Next(def.Targets.Length);
            existing.Add(new PlayerMission
            {
                PlayerId = playerId,
                Day = today,
                Code = def.Code,
                Target = def.Targets[i],
                RewardCoins = def.Coins[i],
                RewardXp = def.Xp[i],
            });
        }
        db.PlayerMissions.AddRange(existing);
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException)
        {
            // Created concurrently by another request: use those.
            foreach (var m in existing) db.Entry(m).State = EntityState.Detached;
            existing = await db.PlayerMissions.Where(m => m.PlayerId == playerId && m.Day == today).OrderBy(m => m.Id).ToListAsync(ct);
        }
        return existing;
    }

    /// <summary>Advances today's mission with this code (if the player has it). Does not save.</summary>
    public async Task ProgressAsync(Guid playerId, string code, int amount, CancellationToken ct)
    {
        var missions = await EnsureMissionsAsync(playerId, ct);
        foreach (var m in missions.Where(m => m.Code == code && m.ClaimedAt == null))
            m.Progress = Math.Min(m.Target, m.Progress + amount);
    }

    public async Task<ClaimResult> ClaimMissionAsync(Guid playerId, string code, CancellationToken ct)
    {
        var p = await PlayerAsync(playerId, ct);
        var m = (await EnsureMissionsAsync(playerId, ct)).SingleOrDefault(x => x.Code == code)
                ?? throw new EngagementException("mission_not_found");
        if (m.ClaimedAt != null) throw new EngagementException("already_claimed");
        if (m.Progress < m.Target) throw new EngagementException("not_complete");
        m.ClaimedAt = Now;
        StatsOf(p).MissionsClaimed++;
        Grant(p, RewardTypes.MissionReward, m.RewardCoins, m.RewardXp);
        await db.SaveChangesAsync(ct);
        var unlocked = await CheckAchievementsAsync(p, ct);
        return new ClaimResult(m.RewardCoins, m.RewardXp, p.Coins, unlocked);
    }

    // ---------- Game events ----------

    /// <summary>
    /// Single-player levels are played offline, so the app reports solves. Low stakes (missions and level
    /// achievements); levels unlock in order, so progress only counts the next level up.
    /// </summary>
    public const int MaxLevel = 100_000;

    public async Task<IReadOnlyList<string>> LevelSolvedAsync(Guid playerId, int level, long timeMs, CancellationToken ct)
    {
        // 1..120 is the campaign; 121+ are the endless levels (they count for missions too).
        if (level is < 1 or > MaxLevel) throw new EngagementException("invalid_level");
        var p = await PlayerAsync(playerId, ct);
        if (level == p.MaxLevelSolved + 1) p.MaxLevelSolved = level;
        await ProgressAsync(playerId, Missions.SolveLevels, 1, ct);
        if (timeMs is > 0 and < 60_000) await ProgressAsync(playerId, Missions.FastLevel, 1, ct);
        await db.SaveChangesAsync(ct);
        return await CheckAchievementsAsync(p, ct);
    }

    /// <summary>Called inside match finalisation (same DbContext/transaction). Saves nothing itself.</summary>
    public async Task OnBattleFinishedAsync(Player p, bool won, bool fourPlayer, CancellationToken ct)
    {
        await ProgressAsync(p.Id, Missions.PlayBattles, 1, ct);
        if (won)
        {
            await ProgressAsync(p.Id, Missions.WinBattles, 1, ct);
            if (fourPlayer) StatsOf(p).FourPlayerWins++;
        }
    }

    public Task OnTournamentAttemptAsync(Guid playerId, string kind, CancellationToken ct) =>
        kind == "daily" ? ProgressAsync(playerId, Missions.Tournament, 1, ct) : Task.CompletedTask;

    // ---------- Shop ----------

    public async Task<IReadOnlyList<ShopItemDto>> ShopAsync(Guid playerId, CancellationToken ct)
    {
        var p = await PlayerAsync(playerId, ct);
        var owned = await OwnedAsync(p.Id, ct);
        var equipped = new[] { p.EquippedBall ?? ShopCatalog.Default(ShopCatalog.Ball), p.EquippedTube ?? ShopCatalog.Default(ShopCatalog.Tube),
            p.EquippedBackground ?? ShopCatalog.Default(ShopCatalog.Background) };
        return ShopCatalog.Items.Select(i => new ShopItemDto(i.Id, i.Kind, i.Name, i.Price, i.MinLevel, i.IsDefault || owned.Contains(i.Id), equipped.Contains(i.Id))).ToList();
    }

    private async Task<HashSet<string>> OwnedAsync(Guid playerId, CancellationToken ct) =>
        (await db.PlayerItems.Where(i => i.PlayerId == playerId).Select(i => i.ItemId).ToListAsync(ct)).ToHashSet();

    public async Task<ClaimResult> BuyAsync(Guid playerId, string itemId, CancellationToken ct)
    {
        var item = ShopCatalog.Find(itemId) ?? throw new EngagementException("item_not_found");
        var p = await PlayerAsync(playerId, ct);
        if (item.IsDefault || (await OwnedAsync(p.Id, ct)).Contains(item.Id)) throw new EngagementException("already_owned");
        if (Progression.LevelFor(p.TotalXp) < item.MinLevel) throw new EngagementException("level_too_low");
        if (p.Coins < item.Price) throw new EngagementException("not_enough_coins");

        db.PlayerItems.Add(new PlayerItem { PlayerId = p.Id, ItemId = item.Id, AcquiredAt = Now });
        p.Coins -= item.Price;
        db.RewardTransactions.Add(new RewardTransaction
        {
            PlayerId = p.Id, TransactionType = RewardTypes.ShopPurchase, CoinsDelta = -item.Price, CreatedAt = Now,
        });
        Equip(p, item);
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException)
        {
            throw new EngagementException("already_owned"); // double tap: the unique index stopped a second charge
        }
        var unlocked = await CheckAchievementsAsync(p, ct);
        return new ClaimResult(-item.Price, 0, p.Coins, unlocked);
    }

    public async Task EquipAsync(Guid playerId, string itemId, CancellationToken ct)
    {
        var item = ShopCatalog.Find(itemId) ?? throw new EngagementException("item_not_found");
        var p = await PlayerAsync(playerId, ct);
        if (!item.IsDefault && !(await OwnedAsync(p.Id, ct)).Contains(item.Id)) throw new EngagementException("not_owned");
        Equip(p, item);
        await db.SaveChangesAsync(ct);
    }

    private static void Equip(Player p, ShopItem item)
    {
        switch (item.Kind)
        {
            case ShopCatalog.Ball: p.EquippedBall = item.Id; break;
            case ShopCatalog.Tube: p.EquippedTube = item.Id; break;
            default: p.EquippedBackground = item.Id; break;
        }
    }

    // ---------- Achievements ----------

    private async Task<AchievementStats> StatsAsync(Player p, CancellationToken ct)
    {
        var s = StatsOf(p);
        var friends = (await FriendEndpoints.FriendIdsAsync(db, p.Id, ct)).Count;
        var bought = await db.PlayerItems.CountAsync(i => i.PlayerId == p.Id, ct);
        return new AchievementStats(s.Wins, s.TotalGames, s.FourPlayerWins, s.BestCompletionMs, s.BestStreak, p.MaxLevelSolved,
            p.DailyStreak, s.MissionsClaimed, friends, bought, s.Rating, s.TournamentPodiums);
    }

    public async Task<IReadOnlyList<AchievementDto>> AchievementsAsync(Guid playerId, CancellationToken ct)
    {
        var p = await PlayerAsync(playerId, ct);
        await CheckAchievementsAsync(p, ct); // catch up on anything earned elsewhere
        var stats = await StatsAsync(p, ct);
        var unlocked = await db.PlayerAchievements.Where(a => a.PlayerId == p.Id).ToDictionaryAsync(a => a.Code, a => a.UnlockedAt, ct);
        return Achievements.All.Select(a => new AchievementDto(a.Code, a.Title, a.Description, a.Target,
            Math.Min(a.Target, a.Progress(stats)), a.Coins, unlocked.ContainsKey(a.Code), unlocked.GetValueOrDefault(a.Code) is { } d && d != default ? d : null)).ToList();
    }

    /// <summary>Unlocks every achievement the player now qualifies for, paying its reward. Saves. Returns new codes.</summary>
    public async Task<IReadOnlyList<string>> CheckAchievementsAsync(Player p, CancellationToken ct)
    {
        var stats = await StatsAsync(p, ct);
        var have = (await db.PlayerAchievements.Where(a => a.PlayerId == p.Id).Select(a => a.Code).ToListAsync(ct)).ToHashSet();
        var fresh = Achievements.All.Where(a => !have.Contains(a.Code) && a.Progress(stats) >= a.Target).ToList();
        if (fresh.Count == 0) return [];
        foreach (var a in fresh)
        {
            db.PlayerAchievements.Add(new PlayerAchievement { PlayerId = p.Id, Code = a.Code, UnlockedAt = Now });
            Grant(p, RewardTypes.AchievementReward, a.Coins, a.Xp);
        }
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException)
        {
            return []; // another request unlocked them first
        }
        return fresh.Select(a => a.Code).ToList();
    }
}

internal static class DateExtensions
{
    public static int DayNumber(this DateTime d) => (int)(d.Ticks / TimeSpan.TicksPerDay);
}
