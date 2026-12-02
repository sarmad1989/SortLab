using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.TestHost;
using Microsoft.AspNetCore.Http.Connections;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.SignalR.Client;
using SortLab.Engine;
using SortLab.Server.Api;
using SortLab.Server.Auth;
using SortLab.Server.Hubs;
using SortLab.Server.Live;

namespace SortLab.Tests;

public sealed class SortLabFactory : WebApplicationFactory<Program>
{
    private readonly string _db = Path.Combine(Path.GetTempPath(), $"sortlab-test-{Guid.NewGuid():N}.db");

    protected override void ConfigureWebHost(Microsoft.AspNetCore.Hosting.IWebHostBuilder builder)
    {
        builder.UseEnvironment("Development");
        builder.UseSetting("ConnectionStrings:SortLab", $"Data Source={_db};Pooling=false");
        builder.UseSetting("Game:CountdownSeconds", "1");
        builder.UseSetting("Game:MinMoveIntervalMs", "0");
        builder.UseSetting("Game:MaxMovesPerSecond", "1000");
        builder.UseSetting("Game:SuspiciousAvgMsPerMove", "0");
        builder.UseSetting("Game:OneVsOneDifficulty", "2");
        builder.UseSetting("Tournaments:DailyDifficulty", "2");
        builder.UseSetting("Tournaments:WeeklyDifficulty", "2");
        foreach (var (k, v) in Settings) builder.UseSetting(k, v);
        if (TestServices is not null) builder.ConfigureTestServices(TestServices);
    }

    public Dictionary<string, string> Settings { get; } = new();
    public Action<Microsoft.Extensions.DependencyInjection.IServiceCollection>? TestServices { get; init; }

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        try { File.Delete(_db); } catch (IOException) { }
    }
}

/// <summary>A test player: REST client + SignalR connection recording every event.</summary>
public sealed class TestPlayer : IAsyncDisposable
{
    public required AuthResponse Auth { get; init; }
    public required HttpClient Http { get; init; }
    public required HubConnection Hub { get; init; }
    public ConcurrentQueue<(string Name, object? Arg)> Events { get; } = new();

    public static async Task<TestPlayer> CreateAsync(SortLabFactory factory, string name)
    {
        var http = factory.CreateClient();
        var res = await http.PostAsJsonAsync("/api/v1/auth/guest", new GuestRequest(name, null));
        res.EnsureSuccessStatusCode();
        var auth = (await res.Content.ReadFromJsonAsync<AuthResponse>())!;
        http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);

        var hub = new HubConnectionBuilder()
            .WithUrl(new Uri(factory.Server.BaseAddress, "/hubs/battle"), o =>
            {
                o.Transports = HttpTransportType.LongPolling;
                o.HttpMessageHandlerFactory = _ => factory.Server.CreateHandler();
                o.AccessTokenProvider = () => Task.FromResult<string?>(auth.AccessToken);
            })
            .Build();

        var p = new TestPlayer { Auth = auth, Http = http, Hub = hub };
        hub.On<MatchSnapshot>(nameof(IBattleClient.MatchFound), s => p.Events.Enqueue((nameof(IBattleClient.MatchFound), s)));
        hub.On<MatchSnapshot>(nameof(IBattleClient.MatchStarted), s => p.Events.Enqueue((nameof(IBattleClient.MatchStarted), s)));
        hub.On<MatchResult>(nameof(IBattleClient.MatchCompleted), r => p.Events.Enqueue((nameof(IBattleClient.MatchCompleted), r)));
        hub.On<RewardGranted>(nameof(IBattleClient.RewardGranted), r => p.Events.Enqueue((nameof(IBattleClient.RewardGranted), r)));
        hub.On<PlayerFinishedEvent>(nameof(IBattleClient.PlayerFinished), r => p.Events.Enqueue((nameof(IBattleClient.PlayerFinished), r)));
        hub.On<ProgressUpdate>(nameof(IBattleClient.PlayerProgressUpdated), r => p.Events.Enqueue((nameof(IBattleClient.PlayerProgressUpdated), r)));
        hub.On<SortLab.Server.Social.FriendRequestDto>(nameof(IBattleClient.FriendRequestReceived), r => p.Events.Enqueue((nameof(IBattleClient.FriendRequestReceived), r)));
        hub.On<SortLab.Server.Social.FriendInvite>(nameof(IBattleClient.FriendInvite), r => p.Events.Enqueue((nameof(IBattleClient.FriendInvite), r)));
        await hub.StartAsync();
        return p;
    }

    public async Task<T> WaitForAsync<T>(string name, TimeSpan? timeout = null)
    {
        var deadline = DateTime.UtcNow + (timeout ?? TimeSpan.FromSeconds(10));
        while (DateTime.UtcNow < deadline)
        {
            var hit = Events.FirstOrDefault(e => e.Name == name);
            if (hit.Name is not null) return (T)hit.Arg!;
            await Task.Delay(50);
        }
        throw new TimeoutException($"{Auth.DisplayName} did not receive {name}. Got: {string.Join(", ", Events.Select(e => e.Name))}");
    }

    public async ValueTask DisposeAsync()
    {
        await Hub.DisposeAsync();
        Http.Dispose();
    }
}

public class BattleIntegrationTests
{
    [Fact]
    public async Task Guest_auth_refresh_rotates_and_detects_reuse()
    {
        await using var factory = new SortLabFactory();
        var http = factory.CreateClient();
        var auth = (await (await http.PostAsJsonAsync("/api/v1/auth/guest", new GuestRequest(null, null))).Content.ReadFromJsonAsync<AuthResponse>())!;
        Assert.StartsWith("Player_", auth.DisplayName);

        var r1 = await http.PostAsJsonAsync("/api/v1/auth/refresh", new RefreshRequest(auth.RefreshToken));
        Assert.Equal(HttpStatusCode.OK, r1.StatusCode);
        var rotated = (await r1.Content.ReadFromJsonAsync<AuthResponse>())!;
        Assert.NotEqual(auth.RefreshToken, rotated.RefreshToken);
        Assert.Equal(auth.PlayerId, rotated.PlayerId);

        // Reusing the old token fails and revokes the new one too.
        Assert.Equal(HttpStatusCode.Unauthorized, (await http.PostAsJsonAsync("/api/v1/auth/refresh", new RefreshRequest(auth.RefreshToken))).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await http.PostAsJsonAsync("/api/v1/auth/refresh", new RefreshRequest(rotated.RefreshToken))).StatusCode);
    }

    [Fact]
    public async Task Endpoints_require_authentication()
    {
        await using var factory = new SortLabFactory();
        var http = factory.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await http.GetAsync("/api/v1/players/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await http.PostAsJsonAsync("/api/v1/matches/quick-match", new QuickMatchRequest(MatchTypes.OneVsOne))).StatusCode);
    }

    [Fact]
    public async Task Global_1v1_match_end_to_end()
    {
        await using var factory = new SortLabFactory();
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob");

        foreach (var p in new[] { alice, bob })
            (await p.Http.PostAsJsonAsync("/api/v1/matches/quick-match", new QuickMatchRequest(MatchTypes.OneVsOne))).EnsureSuccessStatusCode();

        var found = await alice.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchFound));
        await bob.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchFound));
        Assert.Null(found.Puzzle); // not revealed before the start

        foreach (var p in new[] { alice, bob })
        {
            var joined = await p.Hub.InvokeAsync<HubResult<MatchSnapshot>>(nameof(BattleHub.JoinMatch), found.MatchId);
            Assert.True(joined.Ok, joined.Error);
        }

        var started = await alice.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchStarted));
        var bobStarted = await bob.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchStarted));
        Assert.Equal(started.Puzzle!.Tubes, bobStarted.Puzzle!.Tubes);

        var board = new PuzzleState(started.Puzzle.Tubes, started.Puzzle.Capacity, started.Puzzle.Colors);
        var solution = PuzzleSolver.Solve(board)!;

        // Bob tries to cheat with an illegal move: rejected, nothing changes.
        var emptyTube = board.TubeCount - 1;
        var cheat = await bob.Hub.InvokeAsync<MoveAck>(nameof(BattleHub.SubmitMove),
            new SubmitMoveRequest(found.MatchId, 1, emptyTube, 0, null));
        Assert.False(cheat.Accepted);
        Assert.Equal(RejectReasons.IllegalMove, cheat.Reason);

        // Bob makes one legit move, Alice solves the whole board.
        Assert.True((await bob.Hub.InvokeAsync<MoveAck>(nameof(BattleHub.SubmitMove),
            new SubmitMoveRequest(found.MatchId, 1, solution[0].From, solution[0].To, null))).Accepted);

        var seq = 1;
        MoveAck last = null!;
        foreach (var mv in solution)
            last = await alice.Hub.InvokeAsync<MoveAck>(nameof(BattleHub.SubmitMove),
                new SubmitMoveRequest(found.MatchId, seq++, mv.From, mv.To, null));
        Assert.True(last.Finished);

        // Bob sees Alice's fogged board: fill levels only, colours only on completed tubes, never her unfinished colours.
        var aliceUpdates = bob.Events.Where(e => e.Name == nameof(IBattleClient.PlayerProgressUpdated))
            .Select(e => (ProgressUpdate)e.Arg!).Where(u => u.PlayerId == alice.Auth.PlayerId).ToList();
        Assert.NotEmpty(aliceUpdates);
        Assert.All(aliceUpdates, u => Assert.NotNull(u.Fog));
        Assert.Contains(aliceUpdates, u => u.Fog!.SelectMany(t => t).Contains(PuzzleState.HiddenBall));

        var finished = await bob.WaitForAsync<PlayerFinishedEvent>(nameof(IBattleClient.PlayerFinished));
        Assert.Equal(alice.Auth.PlayerId, finished.PlayerId);

        // Bob gives up: the match completes immediately since nobody is still solving.
        await bob.Hub.InvokeAsync<HubResult<bool>>(nameof(BattleHub.LeaveMatch), found.MatchId);

        var result = await alice.WaitForAsync<MatchResult>(nameof(IBattleClient.MatchCompleted));
        Assert.Equal(alice.Auth.PlayerId, result.WinnerPlayerId);
        Assert.False(result.IsDraw);
        var aliceRow = result.Results.Single(r => r.PlayerId == alice.Auth.PlayerId);
        var bobRow = result.Results.Single(r => r.PlayerId == bob.Auth.PlayerId);
        Assert.Equal(1, aliceRow.Rank);
        Assert.Equal(50, aliceRow.Coins);
        Assert.True(aliceRow.RatingDelta > 0);
        Assert.Equal(PlayerStatuses.Forfeited, bobRow.Status);
        Assert.Equal(0, bobRow.Coins);

        var reward = await alice.WaitForAsync<RewardGranted>(nameof(IBattleClient.RewardGranted));
        Assert.Equal(50, reward.Coins);

        var me = await alice.Http.GetFromJsonAsync<PlayerProfile>("/api/v1/players/me");
        Assert.Equal(50 + 100 + 300, me!.Coins); // match win + achievements "First victory" and "Lightning" (instant test solve)
        Assert.Equal(1, me.TotalWins);

        var history = await alice.Http.GetFromJsonAsync<List<HistoryEntry>>("/api/v1/matches/history");
        Assert.Single(history!);
        Assert.True(history![0].Won);

        var board2 = await alice.Http.GetFromJsonAsync<LeaderboardResponse>("/api/v1/leaderboards/global");
        Assert.Equal(alice.Auth.PlayerId, board2!.Top[0].PlayerId);
    }

    [Fact]
    public async Task Private_room_with_code_and_host_start()
    {
        await using var factory = new SortLabFactory();
        await using var host = await TestPlayer.CreateAsync(factory, "Host");
        await using var friend = await TestPlayer.CreateAsync(factory, "Friend");
        await using var stranger = await TestPlayer.CreateAsync(factory, "Stranger");

        var created = await host.Http.PostAsJsonAsync("/api/v1/matches", new CreateRoomRequest(MatchTypes.FourPlayers, 120));
        created.EnsureSuccessStatusCode();
        var room = (await created.Content.ReadFromJsonAsync<MatchSnapshot>())!;
        Assert.Equal(6, room.RoomCode!.Length);

        // Host cannot be in two rooms at once.
        Assert.Equal(HttpStatusCode.Conflict,
            (await host.Http.PostAsJsonAsync("/api/v1/matches", new CreateRoomRequest(MatchTypes.OneVsOne, null))).StatusCode);

        var join = await friend.Http.PostAsJsonAsync("/api/v1/matches/join", new JoinRoomRequest(room.RoomCode.ToLowerInvariant()));
        join.EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.NotFound,
            (await stranger.Http.PostAsJsonAsync("/api/v1/matches/join", new JoinRoomRequest("ZZZZZZ"))).StatusCode);

        // A non-member cannot attach to the room's live channel.
        var sneak = await stranger.Hub.InvokeAsync<HubResult<MatchSnapshot>>(nameof(BattleHub.JoinMatch), room.MatchId);
        Assert.False(sneak.Ok);

        foreach (var p in new[] { host, friend })
            Assert.True((await p.Hub.InvokeAsync<HubResult<MatchSnapshot>>(nameof(BattleHub.JoinMatch), room.MatchId)).Ok);

        // Only the host can start a room that is not full.
        Assert.False((await friend.Hub.InvokeAsync<HubResult<bool>>(nameof(BattleHub.StartMatch), room.MatchId)).Ok);
        Assert.True((await host.Hub.InvokeAsync<HubResult<bool>>(nameof(BattleHub.StartMatch), room.MatchId)).Ok);

        var started = await friend.WaitForAsync<MatchSnapshot>(nameof(IBattleClient.MatchStarted));
        Assert.Equal(2, started.Players.Count);
        Assert.Equal(MatchStatuses.Playing, started.Status);

        // Reconnect path: state request returns this player's own authoritative board.
        var state = await friend.Hub.InvokeAsync<HubResult<MatchSnapshot>>(nameof(BattleHub.RequestMatchState), room.MatchId);
        Assert.True(state.Ok);
        Assert.Equal(1, state.Data!.You!.NextSequence);
    }
}
