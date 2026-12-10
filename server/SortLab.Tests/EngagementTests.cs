using System.Net;
using System.Net.Http.Json;
using Microsoft.AspNetCore.SignalR.Client;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Time.Testing;
using SortLab.Engine;
using SortLab.Server.Data;
using SortLab.Server.Engagement;
using SortLab.Server.Hubs;
using SortLab.Server.Live;
using SortLab.Server.Social;

namespace SortLab.Tests;

public class EngagementTests
{
    private static SortLabFactory Factory(FakeTimeProvider? clock = null) => new()
    {
        TestServices = s => { if (clock is not null) s.Replace(ServiceDescriptor.Singleton<TimeProvider>(clock)); },
    };

    private static async Task GiveCoins(SortLabFactory f, Guid player, long coins)
    {
        using var scope = f.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<SortLabDbContext>();
        var p = await db.Players.FindAsync(player);
        p!.Coins = coins;
        await db.SaveChangesAsync();
    }

    [Fact]
    public void Levels_and_leagues()
    {
        Assert.Equal(1, Progression.LevelFor(0));
        Assert.Equal(1, Progression.LevelFor(99));
        Assert.Equal(2, Progression.LevelFor(100));
        Assert.Equal(3, Progression.LevelFor(300));
        Assert.Equal(10, Progression.LevelFor(Progression.XpForLevel(10)));
        Assert.Equal("Bronze", Progression.LeagueFor(1000).Name);
        Assert.Equal("Silver", Progression.LeagueFor(1100).Name);
        Assert.Equal("Diamond", Progression.LeagueFor(2000).Name);
        Assert.Null(Progression.LeagueFor(2000).Next);
    }

    [Fact]
    public async Task Daily_gift_streak_grows_daily_and_resets_after_a_missed_day()
    {
        var clock = new FakeTimeProvider(DateTimeOffset.UtcNow);
        await using var f = Factory(clock);
        await using var p = await TestPlayer.CreateAsync(f, "Daily");

        var s = (await p.Http.GetFromJsonAsync<SummaryDto>("/api/v1/me/summary"))!;
        Assert.True(s.Daily.CanClaim);
        Assert.Equal(0, s.Daily.DayIndex);

        var c1 = (await (await p.Http.PostAsync("/api/v1/me/daily/claim", null)).Content.ReadFromJsonAsync<ClaimResult>())!;
        Assert.Equal(50, c1.Coins);
        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync("/api/v1/me/daily/claim", null)).StatusCode);

        clock.Advance(TimeSpan.FromDays(1));
        var c2 = (await (await p.Http.PostAsync("/api/v1/me/daily/claim", null)).Content.ReadFromJsonAsync<ClaimResult>())!;
        Assert.Equal(75, c2.Coins);
        clock.Advance(TimeSpan.FromDays(1));
        var c3 = (await (await p.Http.PostAsync("/api/v1/me/daily/claim", null)).Content.ReadFromJsonAsync<ClaimResult>())!;
        Assert.Equal(100, c3.Coins);
        Assert.Contains("streak_3", c3.NewAchievements);

        clock.Advance(TimeSpan.FromDays(3)); // missed days: back to day 1
        var c4 = (await (await p.Http.PostAsync("/api/v1/me/daily/claim", null)).Content.ReadFromJsonAsync<ClaimResult>())!;
        Assert.Equal(50, c4.Coins);
    }

    [Fact]
    public async Task Missions_progress_and_pay_once()
    {
        await using var f = Factory();
        await using var p = await TestPlayer.CreateAsync(f, "Miss");
        var s = (await p.Http.GetFromJsonAsync<SummaryDto>("/api/v1/me/summary"))!;
        Assert.Equal(3, s.Missions.Count);
        Assert.Equal(3, s.Missions.Select(m => m.Code).Distinct().Count());
        Assert.Contains(s.Missions, m => m.Code is Missions.SolveLevels or Missions.FastLevel); // always one offline mission

        var offline = s.Missions.First(m => m.Code is Missions.SolveLevels or Missions.FastLevel);
        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync($"/api/v1/me/missions/{offline.Code}/claim", null)).StatusCode);

        for (var level = 1; level <= 5; level++)
            (await p.Http.PostAsJsonAsync($"/api/v1/me/levels/{level}/solved", new LevelSolvedRequest(20, 45_000))).EnsureSuccessStatusCode();

        var claim = (await (await p.Http.PostAsync($"/api/v1/me/missions/{offline.Code}/claim", null)).Content.ReadFromJsonAsync<ClaimResult>())!;
        Assert.Equal(offline.Coins, claim.Coins);
        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync($"/api/v1/me/missions/{offline.Code}/claim", null)).StatusCode);

        // Level achievements follow reported progress (levels unlock in order; skipping doesn't count).
        (await p.Http.PostAsJsonAsync("/api/v1/me/levels/50/solved", new LevelSolvedRequest(20, 45_000))).EnsureSuccessStatusCode();
        using var scope = f.Services.CreateScope();
        Assert.Equal(5, scope.ServiceProvider.GetRequiredService<SortLabDbContext>().Players.Single(x => x.Id == p.Auth.PlayerId).MaxLevelSolved);

        // Endless levels (121+) are accepted and count for missions; nonsense levels are not.
        (await p.Http.PostAsJsonAsync("/api/v1/me/levels/121/solved", new LevelSolvedRequest(40, 90_000))).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsJsonAsync("/api/v1/me/levels/0/solved", new LevelSolvedRequest(1, 1))).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict,
            (await p.Http.PostAsJsonAsync($"/api/v1/me/levels/{EngagementService.MaxLevel + 1}/solved", new LevelSolvedRequest(1, 1))).StatusCode);
    }

    [Fact]
    public async Task Shop_buy_equip_and_guards()
    {
        await using var f = Factory();
        await using var p = await TestPlayer.CreateAsync(f, "Buyer");

        var shop = (await p.Http.GetFromJsonAsync<List<ShopItemDto>>("/api/v1/shop"))!;
        Assert.True(shop.Single(i => i.Id == "ball_neon").Owned);
        Assert.True(shop.Single(i => i.Id == "ball_neon").Equipped);

        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync("/api/v1/shop/ball_candy/buy", null)).StatusCode); // no coins
        await GiveCoins(f, p.Auth.PlayerId, 1000);
        var buy = (await (await p.Http.PostAsync("/api/v1/shop/ball_candy/buy", null)).Content.ReadFromJsonAsync<ClaimResult>())!;
        Assert.Equal(700 + 100, buy.CoinBalance); // 1000 - 300 + 100 for the "Stylish" achievement
        Assert.Contains("shop_1", buy.NewAchievements);
        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync("/api/v1/shop/ball_candy/buy", null)).StatusCode); // owned

        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync("/api/v1/shop/tube_gold/buy", null)).StatusCode); // level 8 needed
        Assert.Equal(HttpStatusCode.Conflict, (await p.Http.PostAsync("/api/v1/shop/tube_neon/equip", null)).StatusCode); // not owned
        (await p.Http.PostAsync("/api/v1/shop/ball_neon/equip", null)).EnsureSuccessStatusCode();

        var s = (await p.Http.GetFromJsonAsync<SummaryDto>("/api/v1/me/summary"))!;
        Assert.Equal("ball_neon", s.Equipped.Ball);
        Assert.Contains("shop_1", s.Achievements);
    }

    [Fact]
    public async Task Battle_win_unlocks_achievement_mission_progress_and_rematch_offer()
    {
        await using var f = Factory();
        await using var alice = await TestPlayer.CreateAsync(f, "Alice");
        await using var bob = await TestPlayer.CreateAsync(f, "Bob");
        bob.Hub.On<FriendInvite>(nameof(IBattleClient.RematchOffer), r => bob.Events.Enqueue((nameof(IBattleClient.RematchOffer), r)));

        foreach (var p in new[] { alice, bob })
            (await p.Http.PostAsJsonAsync("/api/v1/matches/quick-match", new SortLab.Server.Api.QuickMatchRequest(MatchTypes.OneVsOne))).EnsureSuccessStatusCode();
        var found = await alice.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchFound));
        foreach (var p in new[] { alice, bob })
            await p.Hub.InvokeAsync<HubResult<MatchSnapshot>>(nameof(BattleHub.JoinMatch), found.MatchId);
        var started = await alice.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchStarted));
        var seq = 1;
        foreach (var mv in PuzzleSolver.Solve(new PuzzleState(started.Puzzle!.Tubes, started.Puzzle.Capacity, started.Puzzle.Colors))!)
            await alice.Hub.InvokeAsync<MoveAck>(nameof(BattleHub.SubmitMove), new SubmitMoveRequest(found.MatchId, seq++, mv.From, mv.To, null));
        await bob.Hub.InvokeAsync<HubResult<bool>>(nameof(BattleHub.LeaveMatch), found.MatchId);
        await alice.WaitForAsync<MatchResult>(nameof(IBattleClient.MatchCompleted));

        var s = (await alice.Http.GetFromJsonAsync<SummaryDto>("/api/v1/me/summary"))!;
        Assert.Contains("first_win", s.Achievements);
        Assert.Contains("speed_30", s.Achievements); // test puzzles are solved instantly
        foreach (var m in s.Missions.Where(m => m.Code is Missions.PlayBattles or Missions.WinBattles))
            Assert.Equal(1, m.Progress);

        var achievements = (await alice.Http.GetFromJsonAsync<List<AchievementDto>>("/api/v1/achievements"))!;
        Assert.Equal(Achievements.All.Length, achievements.Count);
        Assert.True(achievements.Single(a => a.Code == "first_win").Unlocked);

        // Rematch: Alice opens a room; Bob is offered it live.
        var room = (await (await alice.Http.PostAsync($"/api/v1/matches/{found.MatchId}/rematch", null)).Content.ReadFromJsonAsync<MatchSnapshot>())!;
        var offer = await bob.WaitForAsync<FriendInvite>(nameof(IBattleClient.RematchOffer));
        Assert.Equal(room.RoomCode, offer.RoomCode);
        Assert.Equal("Alice", offer.FromDisplayName);

        // Bob taps Rematch too (instead of accepting): he joins Alice's room, not a second one.
        var bobRoom = (await (await bob.Http.PostAsync($"/api/v1/matches/{found.MatchId}/rematch", null)).Content.ReadFromJsonAsync<MatchSnapshot>())!;
        Assert.Equal(room.MatchId, bobRoom.MatchId);
        Assert.Equal(2, bobRoom.Players.Count);

        // Asking again is harmless: still the same room.
        var again = (await (await alice.Http.PostAsync($"/api/v1/matches/{found.MatchId}/rematch", null)).Content.ReadFromJsonAsync<MatchSnapshot>())!;
        Assert.Equal(room.MatchId, again.MatchId);
    }
}
