using System.Net;
using System.Net.Http.Json;
using Microsoft.AspNetCore.SignalR.Client;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Time.Testing;
using SortLab.Engine;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Data;
using SortLab.Server.Hubs;
using SortLab.Server.Live;
using SortLab.Server.Rewards;
using SortLab.Server.Social;
using SortLab.Server.Tournaments;

namespace SortLab.Tests;

/// <summary>Accepts tokens of the form "valid:{subject}:{email}".</summary>
public sealed class FakeGoogleValidator : IGoogleTokenValidator
{
    public Task<GoogleIdentity?> ValidateAsync(string idToken)
    {
        var parts = idToken.Split(':');
        return Task.FromResult(parts is ["valid", var sub, var email] ? new GoogleIdentity(sub, email) : null);
    }
}

public class FriendsTests
{
    [Fact]
    public async Task Friend_request_accept_presence_invite_and_remove()
    {
        await using var factory = new SortLabFactory();
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob");

        var aliceFriends = (await alice.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!;
        var bobCode = (await bob.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!.MyFriendCode;
        Assert.Equal(8, aliceFriends.MyFriendCode.Length);

        Assert.Equal(HttpStatusCode.BadRequest, (await alice.Http.PostAsJsonAsync("/api/v1/friends/requests", new AddFriendRequest(aliceFriends.MyFriendCode))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await alice.Http.PostAsJsonAsync("/api/v1/friends/requests", new AddFriendRequest("ZZZZZZZZ"))).StatusCode);

        var sent = await (await alice.Http.PostAsJsonAsync("/api/v1/friends/requests", new AddFriendRequest(bobCode.ToLowerInvariant()))).Content.ReadFromJsonAsync<AddFriendResponse>();
        Assert.Equal("request_sent", sent!.Status);
        var pushed = await bob.WaitForAsync<FriendRequestDto>(nameof(IBattleClient.FriendRequestReceived));
        Assert.Equal(alice.Auth.PlayerId, pushed.PlayerId);

        var bobView = (await bob.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!;
        Assert.Single(bobView.Incoming);
        Assert.Empty(bobView.Friends);
        (await bob.Http.PostAsync($"/api/v1/friends/requests/{bobView.Incoming[0].RequestId}/accept", null)).EnsureSuccessStatusCode();

        aliceFriends = (await alice.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!;
        var bobAsFriend = Assert.Single(aliceFriends.Friends);
        Assert.Equal(bob.Auth.PlayerId, bobAsFriend.PlayerId);
        Assert.True(bobAsFriend.Online); // Bob has a hub connection

        // Invite Bob into a private room.
        var room = (await (await alice.Http.PostAsJsonAsync("/api/v1/matches", new CreateRoomRequest(MatchTypes.OneVsOne, null))).Content.ReadFromJsonAsync<MatchSnapshot>())!;
        (await alice.Http.PostAsJsonAsync($"/api/v1/friends/{bob.Auth.PlayerId}/invite", new InviteRequest(room.MatchId))).EnsureSuccessStatusCode();
        var invite = await bob.WaitForAsync<FriendInvite>(nameof(IBattleClient.FriendInvite));
        Assert.Equal(room.RoomCode, invite.RoomCode);

        var board = (await alice.Http.GetFromJsonAsync<LeaderboardResponse>("/api/v1/leaderboards/friends"))!;
        Assert.Equal(2, board.Top.Count);

        (await alice.Http.DeleteAsync($"/api/v1/friends/{bob.Auth.PlayerId}")).EnsureSuccessStatusCode();
        Assert.Empty((await bob.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!.Friends);
        Assert.Equal(HttpStatusCode.NotFound,
            (await alice.Http.PostAsJsonAsync($"/api/v1/friends/{bob.Auth.PlayerId}/invite", new InviteRequest(room.MatchId))).StatusCode);
    }

    [Fact]
    public async Task Mutual_requests_become_friends()
    {
        await using var factory = new SortLabFactory();
        await using var a = await TestPlayer.CreateAsync(factory, "Ann");
        await using var b = await TestPlayer.CreateAsync(factory, "Ben");
        var aCode = (await a.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!.MyFriendCode;
        var bCode = (await b.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!.MyFriendCode;

        await a.Http.PostAsJsonAsync("/api/v1/friends/requests", new AddFriendRequest(bCode));
        var r = await (await b.Http.PostAsJsonAsync("/api/v1/friends/requests", new AddFriendRequest(aCode))).Content.ReadFromJsonAsync<AddFriendResponse>();
        Assert.Equal("accepted", r!.Status);
    }
}

public class GoogleLinkTests
{
    private static SortLabFactory Factory() => new()
    {
        Settings = { ["Google:ClientIds:0"] = "test-client" },
        TestServices = s => s.Replace(ServiceDescriptor.Singleton<IGoogleTokenValidator, FakeGoogleValidator>()),
    };

    [Fact]
    public async Task Link_then_sign_in_on_a_new_device_restores_the_account()
    {
        await using var factory = Factory();
        await using var guest = await TestPlayer.CreateAsync(factory, "Linker");

        Assert.Equal(HttpStatusCode.Unauthorized,
            (await guest.Http.PostAsJsonAsync("/api/v1/auth/google/link", new GoogleTokenRequest("forged"))).StatusCode);

        var link = await guest.Http.PostAsJsonAsync("/api/v1/auth/google/link", new GoogleTokenRequest("valid:g-123:me@example.com"));
        link.EnsureSuccessStatusCode();
        var profile = (await guest.Http.GetFromJsonAsync<PlayerProfile>("/api/v1/players/me"))!;
        Assert.Equal(AccountTypes.Google, profile.AccountType);
        Assert.Equal("me@example.com", profile.Email);

        // New device: no refresh token, sign in with Google.
        var fresh = factory.CreateClient();
        var signin = await fresh.PostAsJsonAsync("/api/v1/auth/google/signin", new GoogleTokenRequest("valid:g-123:me@example.com"));
        signin.EnsureSuccessStatusCode();
        var restored = (await signin.Content.ReadFromJsonAsync<AuthResponse>())!;
        Assert.Equal(guest.Auth.PlayerId, restored.PlayerId);

        // Unknown Google account: client should link its current guest instead.
        Assert.Equal(HttpStatusCode.NotFound,
            (await fresh.PostAsJsonAsync("/api/v1/auth/google/signin", new GoogleTokenRequest("valid:g-999:x@example.com"))).StatusCode);

        // The same Google account cannot be linked to a second guest.
        await using var other = await TestPlayer.CreateAsync(factory, "Other");
        Assert.Equal(HttpStatusCode.Conflict,
            (await other.Http.PostAsJsonAsync("/api/v1/auth/google/link", new GoogleTokenRequest("valid:g-123:me@example.com"))).StatusCode);
    }

    [Fact]
    public async Task Google_endpoints_report_not_configured_without_client_ids()
    {
        await using var factory = new SortLabFactory();
        var http = factory.CreateClient();
        Assert.Equal(HttpStatusCode.ServiceUnavailable,
            (await http.PostAsJsonAsync("/api/v1/auth/google/signin", new GoogleTokenRequest("valid:a:b"))).StatusCode);
    }
}

public class TournamentTests
{
    private static int[][] Solve(PuzzleDto p)
    {
        var board = new PuzzleState(p.Tubes, p.Capacity, p.Colors);
        return PuzzleSolver.Solve(board)!.Select(m => new[] { m.From, m.To }).ToArray();
    }

    [Fact]
    public async Task Attempts_are_replayed_on_the_server_limited_and_ranked()
    {
        var clock = new FakeTimeProvider(DateTimeOffset.UtcNow); // JWTs are validated against the real clock
        await using var factory = new SortLabFactory
        {
            Settings = { ["Game:SuspiciousAvgMsPerMove"] = "120" }, // the shared factory disables it
            TestServices = s => s.Replace(ServiceDescriptor.Singleton<TimeProvider>(clock)),
        };
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob");

        var list = (await alice.Http.GetFromJsonAsync<List<TournamentSummary>>("/api/v1/tournaments"))!;
        var daily = list.Single(t => t.Kind == TournamentKinds.Daily);
        var start = clock.GetUtcNow().UtcDateTime;
        Assert.Equal($"daily-{start:yyyyMMdd}", daily.Id);
        Assert.Equal(3, daily.AttemptsAllowed);
        Assert.Contains(list, t => t.Id == TournamentService.WindowFor(TournamentKinds.Weekly, start).Id);

        // Alice: a fake "solve" with no moves is not accepted.
        var a1 = (await (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).Content.ReadFromJsonAsync<AttemptStarted>())!;
        Assert.Equal(0, a1.Puzzle.Seed); // seed is never revealed
        clock.Advance(TimeSpan.FromSeconds(30));
        var fake = (await (await alice.Http.PostAsJsonAsync($"/api/v1/tournaments/attempts/{a1.AttemptId}/submit", new SubmitAttemptRequest([]))).Content.ReadFromJsonAsync<AttemptResult>())!;
        Assert.False(fake.Solved);
        Assert.Equal(HttpStatusCode.Conflict,
            (await alice.Http.PostAsJsonAsync($"/api/v1/tournaments/attempts/{a1.AttemptId}/submit", new SubmitAttemptRequest([])))!.StatusCode);

        // Alice: real solve in 40 s (server clock).
        var a2 = (await (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).Content.ReadFromJsonAsync<AttemptStarted>())!;
        var moves = Solve(a2.Puzzle);
        clock.Advance(TimeSpan.FromSeconds(40));
        var good = (await (await alice.Http.PostAsJsonAsync($"/api/v1/tournaments/attempts/{a2.AttemptId}/submit", new SubmitAttemptRequest(moves))).Content.ReadFromJsonAsync<AttemptResult>())!;
        Assert.True(good.Solved);
        Assert.Equal(40_000, good.TimeMs);
        Assert.True(good.NewBest);
        Assert.Equal(1, good.MyBest!.Rank);

        // Bob: same board, faster (20 s) => takes first place.
        var b1 = (await (await bob.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).Content.ReadFromJsonAsync<AttemptStarted>())!;
        Assert.Equal(a2.Puzzle.Tubes, b1.Puzzle.Tubes);
        clock.Advance(TimeSpan.FromSeconds(20));
        var bobResult = (await (await bob.Http.PostAsJsonAsync($"/api/v1/tournaments/attempts/{b1.AttemptId}/submit", new SubmitAttemptRequest(moves))).Content.ReadFromJsonAsync<AttemptResult>())!;
        Assert.Equal(1, bobResult.MyBest!.Rank);

        // Bot-speed solve is flagged and doesn't rank.
        var a3 = (await (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).Content.ReadFromJsonAsync<AttemptStarted>())!;
        clock.Advance(TimeSpan.FromMilliseconds(500));
        var bot = (await (await alice.Http.PostAsJsonAsync($"/api/v1/tournaments/attempts/{a3.AttemptId}/submit", new SubmitAttemptRequest(moves))).Content.ReadFromJsonAsync<AttemptResult>())!;
        Assert.False(bot.NewBest);
        Assert.Equal(40_000, bot.MyBest!.TimeMs);

        // 3 attempts used: the 4th is refused until a rewarded ad unlocks the bonus.
        Assert.Equal(HttpStatusCode.Conflict, (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).StatusCode);
        (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/bonus-attempt", null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/bonus-attempt", null)).StatusCode);
        (await alice.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).EnsureSuccessStatusCode();

        var board = (await alice.Http.GetFromJsonAsync<TournamentLeaderboard>($"/api/v1/tournaments/{daily.Id}/leaderboard"))!;
        Assert.Equal(2, board.Participants);
        Assert.Equal(bob.Auth.PlayerId, board.Top[0].PlayerId);
        Assert.Equal(alice.Auth.PlayerId, board.Me!.PlayerId);

        // After the day ends (+ grace), prizes are paid exactly once.
        clock.Advance(TimeSpan.FromDays(1) + TimeSpan.FromMinutes(10));
        using (var scope = factory.Services.CreateScope())
        {
            var svc = scope.ServiceProvider.GetRequiredService<TournamentService>();
            Assert.True(await svc.FinalizeEndedAsync(CancellationToken.None) >= 1);
            Assert.Equal(0, await svc.FinalizeEndedAsync(CancellationToken.None));
        }
        var bobProfile = (await bob.Http.GetFromJsonAsync<PlayerProfile>("/api/v1/players/me"))!;
        var aliceProfile = (await alice.Http.GetFromJsonAsync<PlayerProfile>("/api/v1/players/me"))!;
        Assert.Equal(300, bobProfile.Coins);
        Assert.Equal(200, aliceProfile.Coins);
    }
}

public class PlayStoreComplianceTests
{
    [Fact]
    public async Task Delete_account_erases_personal_data_and_signs_out_everywhere()
    {
        await using var factory = new SortLabFactory();
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob");

        // Make Alice a friend of Bob and give her a report history.
        var bobCode = (await bob.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!.MyFriendCode;
        await alice.Http.PostAsJsonAsync("/api/v1/friends/requests", new AddFriendRequest(bobCode));
        (await alice.Http.PostAsJsonAsync($"/api/v1/players/{bob.Auth.PlayerId}/report", new ReportRequest("name", null, null))).EnsureSuccessStatusCode();

        (await alice.Http.DeleteAsync("/api/v1/players/me")).EnsureSuccessStatusCode();

        // Refresh token no longer works: the account can't be used again.
        var anon = factory.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized,
            (await anon.PostAsJsonAsync("/api/v1/auth/refresh", new RefreshRequest(alice.Auth.RefreshToken))).StatusCode);

        // Bob no longer sees her request.
        Assert.Empty((await bob.Http.GetFromJsonAsync<FriendsResponse>("/api/v1/friends"))!.Incoming);

        // The row is anonymised.
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<SortLabDbContext>();
        var row = db.Players.Single(p => p.Id == alice.Auth.PlayerId);
        Assert.Equal("Deleted player", row.DisplayName);
        Assert.Equal(AccountTypes.Deleted, row.AccountType);
        Assert.Null(row.FriendCode);
        Assert.Null(row.CountryCode);
        Assert.False(db.PlayerReports.Any(r => r.ReporterId == alice.Auth.PlayerId));
        Assert.False(db.RefreshTokens.Any(t => t.PlayerId == alice.Auth.PlayerId));
    }

    [Fact]
    public async Task Reports_are_stored_once_and_validated()
    {
        await using var factory = new SortLabFactory();
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob");

        Assert.Equal(HttpStatusCode.BadRequest,
            (await alice.Http.PostAsJsonAsync($"/api/v1/players/{alice.Auth.PlayerId}/report", new ReportRequest("name", null, null))).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await alice.Http.PostAsJsonAsync($"/api/v1/players/{bob.Auth.PlayerId}/report", new ReportRequest("spam!", null, null))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound,
            (await alice.Http.PostAsJsonAsync($"/api/v1/players/{Guid.NewGuid()}/report", new ReportRequest("name", null, null))).StatusCode);

        (await alice.Http.PostAsJsonAsync($"/api/v1/players/{bob.Auth.PlayerId}/report", new ReportRequest("cheating", "too fast", null))).EnsureSuccessStatusCode();
        (await alice.Http.PostAsJsonAsync($"/api/v1/players/{bob.Auth.PlayerId}/report", new ReportRequest("cheating", "again", null))).EnsureSuccessStatusCode();

        using var scope = factory.Services.CreateScope();
        var report = Assert.Single(scope.ServiceProvider.GetRequiredService<SortLabDbContext>().PlayerReports);
        Assert.Equal("Bob", report.ReportedName);
    }

    [Theory]
    [InlineData("Sarmad", true)]
    [InlineData("Grapefruit", true)]
    [InlineData("Ball Master 99", true)]
    [InlineData("F u c k", false)]
    [InlineData("sh1t_head", false)]
    [InlineData("Chutiya", false)]
    [InlineData("Admin", false)]
    [InlineData("Sort Lab Official", false)]
    public void Name_filter(string name, bool allowed) => Assert.Equal(allowed, NameFilter.IsAllowed(name));

    [Fact]
    public async Task Offensive_display_name_is_rejected()
    {
        await using var factory = new SortLabFactory();
        await using var p = await TestPlayer.CreateAsync(factory, "Player");
        var res = await p.Http.PatchAsJsonAsync("/api/v1/players/me", new UpdateProfileRequest("b1tch", null, null));
        Assert.Equal(HttpStatusCode.BadRequest, res.StatusCode);
    }

    [Fact]
    public async Task Privacy_and_deletion_pages_are_public()
    {
        await using var factory = new SortLabFactory();
        var http = factory.CreateClient();
        var privacy = await http.GetAsync("/privacy");
        privacy.EnsureSuccessStatusCode();
        Assert.Equal("text/html", privacy.Content.Headers.ContentType!.MediaType);
        Assert.Contains("Privacy Policy", await privacy.Content.ReadAsStringAsync());
        var delete = await http.GetStringAsync("/delete-account");
        Assert.Contains("Delete account", delete);
        Assert.Contains("Google AdMob", await privacy.Content.ReadAsStringAsync());
        var appAds = await http.GetStringAsync("/app-ads.txt");
        Assert.Equal("google.com, pub-1071035360642387, DIRECT, f08c47fec0942fa0\n", appAds);
    }
}

public class TournamentPayoutOnRequestTests
{
    [Fact]
    public async Task Opening_tournaments_after_the_deadline_pays_prizes_without_the_background_job()
    {
        // Simulates Cloud Run scaled to zero: the minute timer never fires; only requests wake the server.
        var clock = new FakeTimeProvider(DateTimeOffset.UtcNow);
        await using var factory = new SortLabFactory
        {
            TestServices = s =>
            {
                s.Replace(ServiceDescriptor.Singleton<TimeProvider>(clock));
                var job = s.First(d => d.ImplementationType == typeof(TournamentFinalizerService));
                s.Remove(job);
            },
        };
        await using var solo = await TestPlayer.CreateAsync(factory, "Solo");

        var daily = (await solo.Http.GetFromJsonAsync<List<TournamentSummary>>("/api/v1/tournaments"))!.Single(t => t.Kind == TournamentKinds.Daily);
        var attempt = (await (await solo.Http.PostAsync($"/api/v1/tournaments/{daily.Id}/attempts", null)).Content.ReadFromJsonAsync<AttemptStarted>())!;
        var board = new PuzzleState(attempt.Puzzle.Tubes, attempt.Puzzle.Capacity, attempt.Puzzle.Colors);
        var moves = PuzzleSolver.Solve(board)!.Select(m => new[] { m.From, m.To }).ToArray();
        clock.Advance(TimeSpan.FromSeconds(60));
        (await solo.Http.PostAsJsonAsync($"/api/v1/tournaments/attempts/{attempt.AttemptId}/submit", new SubmitAttemptRequest(moves))).EnsureSuccessStatusCode();

        clock.Advance(TimeSpan.FromDays(1) + TimeSpan.FromMinutes(10));
        await solo.Http.GetFromJsonAsync<List<TournamentSummary>>("/api/v1/tournaments"); // first visit after the deadline

        var profile = (await solo.Http.GetFromJsonAsync<PlayerProfile>("/api/v1/players/me"))!;
        Assert.Equal(300, profile.Coins); // daily 1st prize
    }
}

public class AdRewardAndRegionTests
{
    [Fact]
    public async Task Ad_bonus_doubles_match_coins_once()
    {
        await using var factory = new SortLabFactory();
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob");
        foreach (var p in new[] { alice, bob })
            (await p.Http.PostAsJsonAsync("/api/v1/matches/quick-match", new QuickMatchRequest(MatchTypes.OneVsOne))).EnsureSuccessStatusCode();
        var found = await alice.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchFound));
        foreach (var p in new[] { alice, bob })
            await p.Hub.InvokeAsync<HubResult<MatchSnapshot>>(nameof(BattleHub.JoinMatch), found.MatchId);
        var started = await alice.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchStarted));

        // Alice solves, Bob forfeits.
        var seq = 1;
        foreach (var mv in PuzzleSolver.Solve(new PuzzleState(started.Puzzle!.Tubes, started.Puzzle.Capacity, started.Puzzle.Colors))!)
            await alice.Hub.InvokeAsync<MoveAck>(nameof(BattleHub.SubmitMove), new SubmitMoveRequest(found.MatchId, seq++, mv.From, mv.To, null));
        await bob.Hub.InvokeAsync<HubResult<bool>>(nameof(BattleHub.LeaveMatch), found.MatchId);
        await alice.WaitForAsync<MatchResult>(nameof(IBattleClient.MatchCompleted));

        var bonus = (await (await alice.Http.PostAsJsonAsync("/api/v1/rewards/ad-bonus", new AdBonusRequest(found.MatchId))).Content.ReadFromJsonAsync<AdBonusResponse>())!;
        Assert.Equal(50, bonus.Coins);            // doubles the 50 won
        Assert.Equal(50 + 400 + 50, bonus.CoinBalance); // win + achievements (First victory, Lightning) + bonus
        Assert.Equal(HttpStatusCode.Conflict, (await alice.Http.PostAsJsonAsync("/api/v1/rewards/ad-bonus", new AdBonusRequest(found.MatchId))).StatusCode);

        // Forfeited player is not eligible.
        Assert.Equal(HttpStatusCode.Conflict, (await bob.Http.PostAsJsonAsync("/api/v1/rewards/ad-bonus", new AdBonusRequest(found.MatchId))).StatusCode);
        // Someone else's match: not found.
        await using var carol = await TestPlayer.CreateAsync(factory, "Carol");
        Assert.Equal(HttpStatusCode.NotFound, (await carol.Http.PostAsJsonAsync("/api/v1/rewards/ad-bonus", new AdBonusRequest(found.MatchId))).StatusCode);
    }

    [Fact]
    public void Regions_map_countries()
    {
        Assert.Equal(Regions.SouthAsia, Regions.FromCountry("pk"));
        Assert.Equal(Regions.Europe, Regions.FromCountry("GB"));
        Assert.Null(Regions.FromCountry("XX"));
        Assert.Null(Regions.FromCountry(null));
    }

    [Fact]
    public async Task Matchmaker_prefers_same_region_then_goes_worldwide()
    {
        var clock = new FakeTimeProvider(DateTimeOffset.UtcNow);
        var opt = Microsoft.Extensions.Options.Options.Create(new GameOptions());
        var created = new List<IReadOnlyList<PlayerInfo>>();
        var mm = new TestableMatchmaker(opt.Value, clock);

        var eu1 = new PlayerInfo(Guid.NewGuid(), "eu1", 1000, Regions.Europe);
        var asia = new PlayerInfo(Guid.NewGuid(), "as1", 1000, Regions.Asia);
        var eu2 = new PlayerInfo(Guid.NewGuid(), "eu2", 1000, Regions.Europe);

        mm.Enqueue(eu1); mm.Enqueue(asia);
        Assert.Empty(mm.Form());                 // different regions, nobody waited long
        clock.Advance(TimeSpan.FromSeconds(3));
        mm.Enqueue(eu2);
        var groups = mm.Form();                  // eu1 + eu2 match immediately
        var g = Assert.Single(groups);
        Assert.Equal(new[] { eu1.PlayerId, eu2.PlayerId }.Order(), g.Select(p => p.PlayerId).Order());

        var sa = new PlayerInfo(Guid.NewGuid(), "sa1", 1000, Regions.SouthAmerica);
        mm.Enqueue(sa);
        Assert.Empty(mm.Form());
        clock.Advance(TimeSpan.FromSeconds(opt.Value.SameRegionOnlySeconds));
        Assert.Single(mm.Form());                // cross-region after the wait
    }
}

/// <summary>Exercises the matchmaker's grouping rules without SignalR or match creation.</summary>
internal sealed class TestableMatchmaker(GameOptions opt, TimeProvider clock)
{
    private readonly List<QueueEntry> _queue = [];

    public void Enqueue(PlayerInfo p) => _queue.Add(new QueueEntry(p, MatchTypes.OneVsOne, clock.GetUtcNow().UtcDateTime));

    public List<List<PlayerInfo>> Form()
    {
        var mm = new Matchmaker(null!, null!, Microsoft.Extensions.Options.Options.Create(opt), clock);
        var groups = mm.FormGroups(_queue, clock.GetUtcNow().UtcDateTime)
            .Select(g => g.Group.Select(e => e.Player).ToList()).ToList();
        foreach (var g in groups) _queue.RemoveAll(e => g.Contains(e.Player));
        return groups;
    }
}
