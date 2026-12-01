using Microsoft.AspNetCore.SignalR;
using Microsoft.Extensions.Options;
using SortLab.Server.Hubs;

namespace SortLab.Server.Live;

public sealed record QueueEntry(PlayerInfo Player, string MatchType, DateTime EnqueuedAt);

/// <summary>
/// In-memory global matchmaking (single instance). Separate queues per mode. The acceptable
/// rating gap grows with waiting time until any opponent is acceptable. Players are matched
/// within their region first, then worldwide (see GameOptions.SameRegionOnlySeconds).
/// </summary>
public sealed class Matchmaker(
    MatchService matches,
    IHubContext<BattleHub, IBattleClient> hub,
    IOptions<GameOptions> options,
    TimeProvider clock)
{
    private readonly GameOptions _opt = options.Value;
    private readonly object _gate = new();
    private readonly Dictionary<Guid, QueueEntry> _queue = new();

    private DateTime Now => clock.GetUtcNow().UtcDateTime;

    public string? Enqueue(PlayerInfo player, string matchType)
    {
        if (!MatchTypes.IsValid(matchType)) return "invalid_match_type";
        if (matches.ActiveMatchOf(player.PlayerId) is not null) return "already_in_match";
        lock (_gate)
        {
            // Re-queueing (e.g. switching mode) replaces the old entry but keeps waiting time for the same mode.
            if (_queue.TryGetValue(player.PlayerId, out var existing) && existing.MatchType == matchType) return null;
            _queue[player.PlayerId] = new QueueEntry(player, matchType, Now);
        }
        return null;
    }

    public bool Cancel(Guid playerId)
    {
        lock (_gate) return _queue.Remove(playerId);
    }

    public bool IsQueued(Guid playerId)
    {
        lock (_gate) return _queue.ContainsKey(playerId);
    }

    public int QueueLength(string matchType)
    {
        lock (_gate) return _queue.Values.Count(e => e.MatchType == matchType);
    }

    public int RatingWindow(DateTime enqueuedAt, DateTime now)
    {
        var waited = (now - enqueuedAt).TotalSeconds;
        if (waited >= _opt.UnlimitedRatingAfterSeconds) return int.MaxValue;
        return _opt.InitialRatingWindow + (int)(waited * _opt.RatingWindowGrowthPerSecond);
    }

    /// <summary>Forms as many matches as possible. Called about once a second.</summary>
    public async Task TickAsync()
    {
        var now = Now;
        var groups = new List<(string Type, List<QueueEntry> Players)>();
        var timedOut = new List<QueueEntry>();

        lock (_gate)
        {
            foreach (var e in _queue.Values.Where(e => (now - e.EnqueuedAt).TotalSeconds >= _opt.MatchmakingTimeoutSeconds).ToList())
            {
                _queue.Remove(e.Player.PlayerId);
                timedOut.Add(e);
            }

            groups = FormGroups(_queue.Values.ToList(), now);
            foreach (var (_, group) in groups)
                foreach (var g in group)
                    _queue.Remove(g.Player.PlayerId);
        }

        foreach (var e in timedOut)
            await hub.Clients.User(e.Player.PlayerId.ToString()).MatchmakingTimeout(e.MatchType);

        foreach (var (type, group) in groups)
        {
            var created = await matches.CreateMatchmadeAsync(type, group.Select(g => g.Player).ToList());
            if (created is null)
            {
                // Someone joined another match meanwhile: put the rest back with their original wait time.
                lock (_gate)
                    foreach (var g in group.Where(g => matches.ActiveMatchOf(g.Player.PlayerId) is null))
                        _queue.TryAdd(g.Player.PlayerId, g);
            }
        }
    }

    /// <summary>Pure grouping step: which waiting players form matches right now.</summary>
    public List<(string Type, List<QueueEntry> Group)> FormGroups(IReadOnlyCollection<QueueEntry> entries, DateTime now)
    {
        var groups = new List<(string, List<QueueEntry>)>();
        foreach (var type in new[] { MatchTypes.OneVsOne, MatchTypes.FourPlayers })
        {
            var needed = MatchTypes.MaxPlayers(type);
            var waiting = entries.Where(e => e.MatchType == type).OrderBy(e => e.EnqueuedAt).ToList();
            while (waiting.Count >= needed)
            {
                // The longest-waiting player anchors the group; everyone in it must accept everyone else.
                var anchor = waiting[0];
                var group = new List<QueueEntry> { anchor };
                foreach (var candidate in waiting.Skip(1).OrderBy(c => Math.Abs(c.Player.Rating - anchor.Player.Rating)))
                {
                    if (group.All(g => Compatible(g, candidate, now))) group.Add(candidate);
                    if (group.Count == needed) break;
                }

                if (group.Count < needed)
                {
                    waiting.RemoveAt(0); // nobody suitable for the anchor yet; try the next player
                    continue;
                }

                foreach (var g in group) waiting.Remove(g);
                groups.Add((type, group));
            }
        }
        return groups;
    }

    private bool Compatible(QueueEntry a, QueueEntry b, DateTime now)
    {
        var gap = Math.Abs(a.Player.Rating - b.Player.Rating);
        if (gap > RatingWindow(a.EnqueuedAt, now) || gap > RatingWindow(b.EnqueuedAt, now)) return false;

        // Nearest-region first: until both have waited SameRegionOnlySeconds, regions must match.
        // Players with an unknown region match anyone.
        if (a.Player.Region is null || b.Player.Region is null || a.Player.Region == b.Player.Region) return true;
        return (now - a.EnqueuedAt).TotalSeconds >= _opt.SameRegionOnlySeconds &&
               (now - b.EnqueuedAt).TotalSeconds >= _opt.SameRegionOnlySeconds;
    }
}

/// <summary>Drives match timers (every 200 ms) and matchmaking (every second).</summary>
public sealed class GameLoopService(MatchService matches, Matchmaker matchmaker, ILogger<GameLoopService> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(200));
        var ticks = 0;
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                await matches.TickAllAsync();
                if (++ticks % 5 == 0) await matchmaker.TickAsync();
            }
            catch (Exception ex)
            {
                log.LogError(ex, "Game loop tick failed");
            }
        }
    }
}
