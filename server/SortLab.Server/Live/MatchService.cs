using System.Collections.Concurrent;
using System.Security.Cryptography;
using Microsoft.AspNetCore.SignalR;
using Microsoft.Extensions.Options;
using SortLab.Engine;
using SortLab.Server.Hubs;

namespace SortLab.Server.Live;

public sealed record PlayerInfo(Guid PlayerId, string DisplayName, int Rating, string? Region = null);

public sealed record ServiceResult<T>(T? Value, string? Error)
{
    public static ServiceResult<T> Ok(T value) => new(value, null);
    public static ServiceResult<T> Fail(string error) => new(default, error);
}

/// <summary>
/// Owns every live match in memory (single-instance MVP). All mutations of a match happen under
/// its Gate; SignalR messages are sent after the lock is released.
/// </summary>
public sealed class MatchService(
    IHubContext<BattleHub, IBattleClient> hub,
    IServiceScopeFactory scopes,
    IOptions<GameOptions> options,
    TimeProvider clock,
    ILogger<MatchService> log)
{
    private readonly GameOptions _opt = options.Value;
    private readonly ConcurrentDictionary<Guid, LiveMatch> _matches = new();
    private readonly ConcurrentDictionary<string, Guid> _roomCodes = new(StringComparer.OrdinalIgnoreCase);
    private readonly ConcurrentDictionary<Guid, Guid> _activeByPlayer = new();
    private readonly ConcurrentDictionary<string, (Guid MatchId, Guid PlayerId)> _connections = new();
    private readonly ConcurrentDictionary<Guid, DateTime> _removeAfter = new();
    /// <summary>Finished match id → the rematch room opened for it (so both players end up in the same room).</summary>
    private readonly ConcurrentDictionary<Guid, Guid> _rematchRooms = new();
    private readonly object _createGate = new();

    public static string Group(Guid matchId) => $"match:{matchId}";

    private DateTime Now => clock.GetUtcNow().UtcDateTime;

    public Guid? ActiveMatchOf(Guid playerId) => _activeByPlayer.TryGetValue(playerId, out var m) ? m : null;

    public int LiveMatchCount => _matches.Count;

    // ---------- Creating and joining ----------

    public ServiceResult<MatchSnapshot> CreatePrivateRoom(PlayerInfo host, string matchType, int? durationSeconds)
    {
        if (!MatchTypes.IsValid(matchType)) return ServiceResult<MatchSnapshot>.Fail("invalid_match_type");
        var duration = durationSeconds ?? DefaultDuration(matchType);
        if (duration < _opt.MinPrivateDurationSeconds || duration > _opt.MaxPrivateDurationSeconds)
            return ServiceResult<MatchSnapshot>.Fail("invalid_duration");

        lock (_createGate)
        {
            if (ActiveMatchOf(host.PlayerId) is not null) return ServiceResult<MatchSnapshot>.Fail("already_in_match");
            var match = NewMatch(matchType, isPrivate: true, duration, host.PlayerId, NewRoomCode());
            lock (match.Gate)
            {
                match.TryAddPlayer(host.PlayerId, host.DisplayName, host.Rating, Now);
                Register(match);
                _activeByPlayer[host.PlayerId] = match.Id;
                return ServiceResult<MatchSnapshot>.Ok(match.Snapshot(Now));
            }
        }
    }

    /// <summary>
    /// Rematch after <paramref name="previousMatchId"/>: if another player of that match already opened a
    /// rematch room that is still waiting, join it; otherwise open a new private room.
    /// <c>Created</c> is true only when a new room was opened (the caller then offers it to the others).
    /// </summary>
    public async Task<(ServiceResult<MatchSnapshot> Room, bool Created)> RematchAsync(Guid previousMatchId, PlayerInfo player, string matchType)
    {
        string? joinCode = null;
        lock (_createGate)
        {
            if (_rematchRooms.TryGetValue(previousMatchId, out var roomId) && _matches.TryGetValue(roomId, out var room))
            {
                lock (room.Gate)
                {
                    if (room.Status == MatchStatuses.Waiting && !room.IsOver && room.RoomCode is not null)
                    {
                        if (room.Find(player.PlayerId) is not null) return (ServiceResult<MatchSnapshot>.Ok(room.Snapshot(Now)), false);
                        joinCode = room.RoomCode;
                    }
                }
            }

            if (joinCode is null)
            {
                var created = CreatePrivateRoom(player, matchType, null);
                if (created.Value is not null) _rematchRooms[previousMatchId] = created.Value.MatchId;
                return (created, created.Value is not null);
            }
        }

        var joined = await JoinByCodeAsync(player, joinCode);
        if (joined.Value is not null || joined.Error == "already_in_match") return (joined, false);

        // The room filled up or closed in the meantime: open a fresh one.
        lock (_createGate)
        {
            var created = CreatePrivateRoom(player, matchType, null);
            if (created.Value is not null) _rematchRooms[previousMatchId] = created.Value.MatchId;
            return (created, created.Value is not null);
        }
    }

    public async Task<ServiceResult<MatchSnapshot>> JoinByCodeAsync(PlayerInfo player, string roomCode)
    {
        if (!_roomCodes.TryGetValue(roomCode.Trim(), out var matchId) || !_matches.TryGetValue(matchId, out var match))
            return ServiceResult<MatchSnapshot>.Fail("room_not_found");

        MatchSnapshot snapshot;
        PlayerSummary summary;
        lock (_createGate)
        {
            var active = ActiveMatchOf(player.PlayerId);
            if (active is not null && active != match.Id) return ServiceResult<MatchSnapshot>.Fail("already_in_match");
            lock (match.Gate)
            {
                var error = match.TryAddPlayer(player.PlayerId, player.DisplayName, player.Rating, Now);
                if (error is not null) return ServiceResult<MatchSnapshot>.Fail(error);
                _activeByPlayer[player.PlayerId] = match.Id;
                snapshot = match.Snapshot(Now);
                summary = LiveMatch.Summary(match.Find(player.PlayerId)!);
            }
        }
        await hub.Clients.Group(Group(match.Id)).PlayerJoined(match.Id, summary);
        await hub.Clients.Group(Group(match.Id)).RoomUpdated(snapshot);
        return ServiceResult<MatchSnapshot>.Ok(snapshot);
    }

    /// <summary>Called by the matchmaker. Players have already been removed from the queue.</summary>
    public async Task<LiveMatch?> CreateMatchmadeAsync(string matchType, IReadOnlyList<PlayerInfo> players)
    {
        LiveMatch match;
        lock (_createGate)
        {
            if (players.Any(p => ActiveMatchOf(p.PlayerId) is not null)) return null;
            var regions = players.Select(p => p.Region).Distinct().ToList();
            match = NewMatch(matchType, isPrivate: false, DefaultDuration(matchType), players[0].PlayerId, roomCode: null,
                region: regions.Count == 1 ? regions[0] : "mixed");
            lock (match.Gate)
            {
                foreach (var p in players) match.TryAddPlayer(p.PlayerId, p.DisplayName, p.Rating, Now);
                match.JoinDeadline = Now.AddSeconds(_opt.JoinTimeoutSeconds);
                Register(match);
                foreach (var p in players) _activeByPlayer[p.PlayerId] = match.Id;
            }
        }

        MatchSnapshot snapshot;
        lock (match.Gate) snapshot = match.Snapshot(Now);
        foreach (var p in players)
            await hub.Clients.User(p.PlayerId.ToString()).MatchFound(snapshot);
        return match;
    }

    private LiveMatch NewMatch(string matchType, bool isPrivate, int duration, Guid hostId, string? roomCode, string? region = null)
    {
        var seed = BitConverter.ToInt64(RandomNumberGenerator.GetBytes(8)) & long.MaxValue;
        var difficulty = matchType == MatchTypes.OneVsOne ? _opt.OneVsOneDifficulty : _opt.FourPlayerDifficulty;
        return new LiveMatch
        {
            Id = Guid.NewGuid(),
            RoomCode = roomCode,
            Region = region,
            MatchType = matchType,
            IsPrivate = isPrivate,
            DurationSeconds = duration,
            HostPlayerId = hostId,
            Seed = seed,
            Difficulty = difficulty,
            Puzzle = PuzzleGenerator.Generate(seed, PuzzleSpec.ForDifficulty(difficulty)),
            CreatedAt = Now,
            LastActivityAt = Now,
        };
    }

    private void Register(LiveMatch match)
    {
        _matches[match.Id] = match;
        if (match.RoomCode is not null) _roomCodes[match.RoomCode] = match.Id;
    }

    private int DefaultDuration(string matchType) =>
        matchType == MatchTypes.OneVsOne ? _opt.OneVsOneDurationSeconds : _opt.FourPlayerDurationSeconds;

    // No 0/O/1/I to avoid misreading when codes are shared verbally.
    private const string CodeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    private string NewRoomCode()
    {
        while (true)
        {
            var code = string.Create(6, 0, (span, _) =>
            {
                for (var i = 0; i < span.Length; i++)
                    span[i] = CodeAlphabet[RandomNumberGenerator.GetInt32(CodeAlphabet.Length)];
            });
            if (!_roomCodes.ContainsKey(code)) return code;
        }
    }

    // ---------- Hub connection lifecycle ----------

    /// <summary>JoinMatch / reconnect. Binds this connection to the player's seat.</summary>
    public async Task<ServiceResult<MatchSnapshot>> ConnectAsync(Guid matchId, Guid playerId, string connectionId)
    {
        if (!_matches.TryGetValue(matchId, out var match)) return ServiceResult<MatchSnapshot>.Fail("match_not_found");

        string? replaced;
        bool reconnected;
        MatchSnapshot snapshot;
        PlayerSummary summary;
        lock (match.Gate)
        {
            var p = match.Find(playerId);
            if (p is null) return ServiceResult<MatchSnapshot>.Fail(RejectReasons.NotInMatch);
            if (match.IsOver) return ServiceResult<MatchSnapshot>.Ok(match.Snapshot(Now, playerId));
            if (p.Status == PlayerStatuses.Forfeited) return ServiceResult<MatchSnapshot>.Fail("forfeited");

            replaced = p.ConnectionId != connectionId ? p.ConnectionId : null;
            reconnected = p.DisconnectedAt is not null;
            p.ConnectionId = connectionId;
            p.DisconnectedAt = null;
            _connections[connectionId] = (matchId, playerId);
            if (replaced is not null) _connections.TryRemove(replaced, out _);
            match.LastActivityAt = Now;
            snapshot = match.Snapshot(Now, playerId);
            summary = LiveMatch.Summary(p);
        }

        await hub.Groups.AddToGroupAsync(connectionId, Group(matchId));
        if (replaced is not null)
        {
            await hub.Groups.RemoveFromGroupAsync(replaced, Group(matchId));
            await hub.Clients.Client(replaced).SessionReplaced(matchId);
        }
        if (reconnected) await hub.Clients.Group(Group(matchId)).PlayerReconnected(matchId, playerId);
        else if (replaced is null) await hub.Clients.Group(Group(matchId)).PlayerJoined(matchId, summary);

        await TickMatchAsync(match); // may start the countdown now that everyone is here
        return ServiceResult<MatchSnapshot>.Ok(snapshot);
    }

    public async Task DisconnectedAsync(string connectionId)
    {
        if (!_connections.TryRemove(connectionId, out var binding)) return;
        if (!_matches.TryGetValue(binding.MatchId, out var match)) return;

        DateTime? graceEnds = null;
        lock (match.Gate)
        {
            var p = match.Find(binding.PlayerId);
            if (p is null || p.ConnectionId != connectionId || match.IsOver) return;
            p.ConnectionId = null;
            p.DisconnectedAt = Now;
            graceEnds = Now.AddSeconds(_opt.ReconnectGraceSeconds);
            match.Events.Add(new(p.PlayerId, "disconnected", null, Now));
        }
        await hub.Clients.Group(Group(match.Id)).PlayerDisconnected(match.Id, binding.PlayerId, graceEnds.Value);
    }

    public async Task<ServiceResult<bool>> LeaveAsync(Guid matchId, Guid playerId)
    {
        if (!_matches.TryGetValue(matchId, out var match)) return ServiceResult<bool>.Fail("match_not_found");
        MatchSnapshot? lobbySnapshot = null;
        string? connectionId;
        lock (match.Gate)
        {
            var p = match.Find(playerId);
            if (p is null) return ServiceResult<bool>.Fail(RejectReasons.NotInMatch);
            connectionId = p.ConnectionId;
            if (match.RemoveFromLobby(playerId))
            {
                _activeByPlayer.TryRemove(playerId, out _);
                lobbySnapshot = match.Snapshot(Now); // the tick below cancels empty/hostless rooms
            }
            else
            {
                match.Forfeit(p, "left", Now);
            }
        }

        if (connectionId is not null)
        {
            _connections.TryRemove(connectionId, out _);
            await hub.Groups.RemoveFromGroupAsync(connectionId, Group(matchId));
        }
        await hub.Clients.Group(Group(matchId)).PlayerLeft(matchId, playerId, "left");
        if (lobbySnapshot is not null) await hub.Clients.Group(Group(matchId)).RoomUpdated(lobbySnapshot);
        await TickMatchAsync(match);
        return ServiceResult<bool>.Ok(true);
    }

    /// <summary>Host starts a private room early (at least two connected players).</summary>
    public async Task<ServiceResult<bool>> HostStartAsync(Guid matchId, Guid playerId)
    {
        if (!_matches.TryGetValue(matchId, out var match)) return ServiceResult<bool>.Fail("match_not_found");
        List<LivePlayer> dropped;
        DateTime startsAt;
        lock (match.Gate)
        {
            if (!match.IsPrivate || match.HostPlayerId != playerId) return ServiceResult<bool>.Fail("not_host");
            if (!match.TryForceStart(Now, _opt, out dropped)) return ServiceResult<bool>.Fail("not_enough_players");
            startsAt = match.CountdownEndsAt!.Value;
        }
        foreach (var d in dropped) _activeByPlayer.TryRemove(d.PlayerId, out _);
        await hub.Clients.Group(Group(matchId)).MatchCountdown(matchId, startsAt, Now);
        return ServiceResult<bool>.Ok(true);
    }

    // ---------- Gameplay ----------

    public async Task<MoveAck> SubmitMoveAsync(Guid playerId, SubmitMoveRequest req)
    {
        if (!_matches.TryGetValue(req.MatchId, out var match))
            return new MoveAck(false, req.Sequence, "match_not_found", 1, 0, 0, false);

        MoveAck ack;
        PlayerFinishedEvent? finished;
        List<StandingEntry>? standings = null;
        int[][]? fog = null;
        lock (match.Gate)
        {
            ack = match.SubmitMove(playerId, req, Now, _opt, out finished);
            if (ack.Accepted && finished is not null) standings = match.Standings();
            if (ack.Accepted) fog = match.Find(playerId)?.Board?.ToFoggedArray();
        }

        if (ack.Accepted && ack.Sequence == ack.NextSequence - 1)
        {
            var group = hub.Clients.Group(Group(match.Id));
            await group.PlayerProgressUpdated(new ProgressUpdate(match.Id, playerId, ack.Progress, ack.Moves, fog));
            if (finished is not null)
            {
                await group.PlayerFinished(finished);
                await group.LeaderboardUpdated(match.Id, standings!);
                await TickMatchAsync(match); // the last solver ends the match immediately
            }
        }
        return ack;
    }

    public ServiceResult<MatchSnapshot> GetSnapshot(Guid matchId, Guid playerId)
    {
        if (!_matches.TryGetValue(matchId, out var match)) return ServiceResult<MatchSnapshot>.Fail("match_not_found");
        lock (match.Gate)
        {
            if (match.Find(playerId) is null) return ServiceResult<MatchSnapshot>.Fail(RejectReasons.NotInMatch);
            return ServiceResult<MatchSnapshot>.Ok(match.Snapshot(Now, playerId));
        }
    }

    public bool IsMember(Guid matchId, Guid playerId)
    {
        if (!_matches.TryGetValue(matchId, out var match)) return false;
        lock (match.Gate) return match.Find(playerId) is { Connected: true };
    }

    // ---------- Timers ----------

    public async Task TickAllAsync()
    {
        foreach (var match in _matches.Values)
        {
            try { await TickMatchAsync(match); }
            catch (Exception ex) { log.LogError(ex, "Tick failed for match {MatchId}", match.Id); }
        }

        var now = Now;
        foreach (var (id, when) in _removeAfter)
        {
            if (now < when) continue;
            _removeAfter.TryRemove(id, out _);
            if (_matches.TryRemove(id, out var m) && m.RoomCode is not null) _roomCodes.TryRemove(m.RoomCode, out _);
            foreach (var link in _rematchRooms.Where(r => r.Value == id).ToList()) _rematchRooms.TryRemove(link);
        }
    }

    /// <summary>Advances one match's state machine. Safe to call at any time.</summary>
    public async Task TickMatchAsync(LiveMatch match)
    {
        var now = Now;
        var actions = new List<Func<Task>>();
        MatchOutcome? startOutcome = null;
        MatchOutcome? finalOutcome = null;
        string? cancelled = null;

        lock (match.Gate)
        {
            if (match.IsOver) return;
            var group = hub.Clients.Group(Group(match.Id));

            if (match.Status == MatchStatuses.Waiting)
            {
                // Players who dropped out of a waiting room and did not come back.
                foreach (var gone in match.Players
                             .Where(p => p.DisconnectedAt is { } d && (now - d).TotalSeconds >= _opt.ReconnectGraceSeconds)
                             .ToList())
                {
                    match.RemoveFromLobby(gone.PlayerId);
                    _activeByPlayer.TryRemove(gone.PlayerId, out _);
                    var id = gone.PlayerId;
                    actions.Add(() => group.PlayerLeft(match.Id, id, "disconnected"));
                }

                if (match.Players.Count == 0) match.Cancel("room_empty");
                else if (match.IsPrivate && match.Find(match.HostPlayerId) is null) match.Cancel("host_left");
                else if (!match.IsOver && (now - match.LastActivityAt).TotalMinutes >= _opt.RoomIdleMinutes) match.Cancel("room_idle");
                else if (!match.IsOver && match.TryBeginCountdown(now, _opt))
                {
                    var startsAt = match.CountdownEndsAt!.Value;
                    actions.Add(() => group.MatchCountdown(match.Id, startsAt, now));
                }
                else if (!match.IsOver && match.JoinDeadline is { } deadline && now >= deadline)
                {
                    if (match.TryForceStart(now, _opt, out var dropped))
                    {
                        foreach (var d in dropped) _activeByPlayer.TryRemove(d.PlayerId, out _);
                        var startsAt = match.CountdownEndsAt!.Value;
                        actions.Add(() => group.MatchCountdown(match.Id, startsAt, now));
                    }
                    else match.Cancel("players_did_not_join");
                }
            }

            if (match.Status == MatchStatuses.Countdown && match.TryStartPlaying(now))
            {
                var snap = match.Snapshot(now);
                startOutcome = Outcome(match, now);
                actions.Add(() => group.MatchStarted(snap));
            }

            if (match.Status == MatchStatuses.Playing)
            {
                foreach (var p in match.Players.Where(p => p.IsActive && p.DisconnectedAt is { } d &&
                                                          (now - d).TotalSeconds >= _opt.ReconnectGraceSeconds))
                {
                    match.Forfeit(p, "reconnect_timeout", now);
                    var id = p.PlayerId;
                    actions.Add(() => group.PlayerLeft(match.Id, id, "reconnect_timeout"));
                }

                if (match.ShouldComplete(now))
                {
                    match.MarkCompleted();
                    finalOutcome = Outcome(match, now);
                }
            }

            if (match.Status == MatchStatuses.Cancelled) cancelled = match.CancelReason;
        }

        foreach (var a in actions) await a();

        if (startOutcome is not null) await PersistStartAsync(startOutcome);
        if (finalOutcome is not null) await FinalizeAsync(match, finalOutcome);
        if (cancelled is not null)
        {
            Release(match);
            await hub.Clients.Group(Group(match.Id)).MatchCancelled(match.Id, cancelled);
        }
    }

    private static MatchOutcome Outcome(LiveMatch m, DateTime now)
    {
        var ranks = m.Rank().ToDictionary(r => r.Player.PlayerId, r => r.Rank);
        return new MatchOutcome(
            m.Id, m.RoomCode, m.Region, m.MatchType, m.IsPrivate, m.PuzzleId, m.Seed, m.MaxPlayers, m.DurationSeconds,
            m.CreatedAt, m.StartedAt ?? now, now,
            m.Players.Select(p => new PlayerOutcome(
                p.PlayerId, p.DisplayName, p.Position, ranks[p.PlayerId], p.Status, p.Progress, p.Moves, p.TimeMs,
                p.FinishedAt, !p.Connected, p.Flagged, p.Rating)).ToList(),
            m.Events.ToList());
    }

    private async Task PersistStartAsync(MatchOutcome outcome)
    {
        try
        {
            using var scope = scopes.CreateScope();
            await scope.ServiceProvider.GetRequiredService<MatchPersistence>().RecordStartAsync(outcome, CancellationToken.None);
        }
        catch (Exception ex)
        {
            // The match can still be played; finalisation inserts the row if it is missing.
            log.LogError(ex, "Failed to record start of match {MatchId}", outcome.MatchId);
        }
    }

    private async Task FinalizeAsync(LiveMatch match, MatchOutcome outcome)
    {
        Release(match);
        FinalizeResult? result = null;
        try
        {
            using var scope = scopes.CreateScope();
            result = await scope.ServiceProvider.GetRequiredService<MatchPersistence>().FinalizeAsync(outcome, CancellationToken.None);
        }
        catch (Exception ex)
        {
            log.LogError(ex, "Failed to finalise match {MatchId}", outcome.MatchId);
        }

        if (result is null)
        {
            // Still tell players how it ended, without rewards.
            var fallback = new MatchResult(outcome.MatchId, null, false, outcome.Players.OrderBy(p => p.Rank)
                .Select(p => new ResultEntry(p.PlayerId, p.DisplayName, p.Rank, p.Status, p.Progress, p.Moves, p.TimeMs, 0, 0, 0))
                .ToList());
            await hub.Clients.Group(Group(match.Id)).MatchCompleted(fallback);
            return;
        }

        await hub.Clients.Group(Group(match.Id)).MatchCompleted(result.Result);
        foreach (var reward in result.Rewards)
            await hub.Clients.User(reward.PlayerId.ToString()).RewardGranted(reward);
    }

    /// <summary>Frees players to join other matches and schedules removal of the match from memory.</summary>
    private void Release(LiveMatch match)
    {
        List<Guid> ids;
        lock (match.Gate) ids = match.Players.Select(p => p.PlayerId).ToList();
        foreach (var id in ids)
            _activeByPlayer.TryRemove(new KeyValuePair<Guid, Guid>(id, match.Id));
        if (match.RoomCode is not null) _roomCodes.TryRemove(match.RoomCode, out _);
        // Keep the final snapshot around briefly for clients that reconnect at the end.
        _removeAfter[match.Id] = Now.AddMinutes(2);
    }

    public async Task SendEmoteAsync(Guid matchId, Guid playerId, string emote)
    {
        if (!IsMember(matchId, playerId)) return;
        await hub.Clients.Group(Group(matchId)).EmoteReceived(matchId, playerId, emote);
    }
}
