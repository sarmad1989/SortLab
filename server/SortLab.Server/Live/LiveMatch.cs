using SortLab.Engine;

namespace SortLab.Server.Live;

public sealed class LivePlayer
{
    public required Guid PlayerId { get; init; }
    public required string DisplayName { get; init; }
    public required int Rating { get; init; }
    public required int Position { get; init; }

    public string? ConnectionId { get; set; }
    public DateTime? DisconnectedAt { get; set; }
    public bool Connected => ConnectionId is not null;

    public string Status { get; set; } = PlayerStatuses.Joined;
    public PuzzleState? Board { get; set; }
    public int NextSequence { get; set; } = 1;
    public int Moves { get; set; }
    public int Progress { get; set; }
    public DateTime? FinishedAt { get; set; }
    public long? TimeMs { get; set; }
    public int? Place { get; set; }

    // Anti-cheat bookkeeping
    public Queue<DateTime> RecentMoves { get; } = new();
    public DateTime? LastMoveAt { get; set; }
    public int IllegalMoves { get; set; }
    public bool Flagged { get; set; }

    public bool IsActive => Status is PlayerStatuses.Joined or PlayerStatuses.Playing;
}

/// <summary>An event worth persisting to match_events (rejections, flags, disconnects).</summary>
public sealed record PendingMatchEvent(Guid PlayerId, string EventType, string? Data, DateTime At);

public sealed record RankedPlayer(LivePlayer Player, int Rank);

/// <summary>
/// Authoritative state of one match. Pure logic, no I/O: every method takes "now" and must be
/// called while holding <see cref="Gate"/>. <see cref="MatchService"/> does locking and messaging.
/// </summary>
public sealed class LiveMatch
{
    public object Gate { get; } = new();

    public required Guid Id { get; init; }
    public string? RoomCode { get; init; }
    /// <summary>Region the players were matched in, "mixed" if cross-region, null for private rooms.</summary>
    public string? Region { get; init; }
    public required string MatchType { get; init; }
    public required bool IsPrivate { get; init; }
    public required int DurationSeconds { get; init; }
    public required Guid HostPlayerId { get; init; }
    public required long Seed { get; init; }
    public required int Difficulty { get; init; }
    public required PuzzleState Puzzle { get; init; }
    public required DateTime CreatedAt { get; init; }

    public int MaxPlayers => MatchTypes.MaxPlayers(MatchType);
    public string PuzzleId => $"gen-v{PuzzleGenerator.GeneratorVersion}-d{Difficulty}-{Seed}";

    public string Status { get; private set; } = MatchStatuses.Waiting;
    public DateTime? JoinDeadline { get; set; }
    public DateTime? CountdownEndsAt { get; private set; }
    public DateTime? StartedAt { get; private set; }
    public DateTime? EndsAt { get; private set; }
    public DateTime LastActivityAt { get; set; }
    public string? CancelReason { get; private set; }

    public List<LivePlayer> Players { get; } = [];
    public List<PendingMatchEvent> Events { get; } = [];

    private int _finishCount;

    public bool IsOver => Status is MatchStatuses.Completed or MatchStatuses.Cancelled;

    public LivePlayer? Find(Guid playerId) => Players.FirstOrDefault(p => p.PlayerId == playerId);

    // ---------- Lobby ----------

    public string? TryAddPlayer(Guid playerId, string displayName, int rating, DateTime now)
    {
        if (Status != MatchStatuses.Waiting) return "match_already_started";
        if (Find(playerId) is not null) return null; // idempotent
        if (Players.Count >= MaxPlayers) return "room_full";
        var position = Enumerable.Range(1, MaxPlayers).First(p => Players.All(x => x.Position != p));
        Players.Add(new LivePlayer { PlayerId = playerId, DisplayName = displayName, Rating = rating, Position = position });
        LastActivityAt = now;
        return null;
    }

    /// <summary>Removes a player from a waiting room. Returns false if the match already started.</summary>
    public bool RemoveFromLobby(Guid playerId)
    {
        if (Status != MatchStatuses.Waiting) return false;
        return Players.RemoveAll(p => p.PlayerId == playerId) > 0;
    }

    /// <summary>Starts the countdown once the room is full and everyone is connected.</summary>
    public bool TryBeginCountdown(DateTime now, GameOptions opt)
    {
        if (Status != MatchStatuses.Waiting) return false;
        if (Players.Count < MaxPlayers || Players.Any(p => !p.Connected)) return false;
        BeginCountdown(now, opt);
        return true;
    }

    /// <summary>
    /// Starts with whoever is connected (host request, or matchmade join timeout).
    /// Unconnected players are removed. Needs at least two players.
    /// </summary>
    public bool TryForceStart(DateTime now, GameOptions opt, out List<LivePlayer> dropped)
    {
        dropped = [];
        if (Status != MatchStatuses.Waiting) return false;
        if (Players.Count(p => p.Connected) < 2) return false;
        dropped = Players.Where(p => !p.Connected).ToList();
        Players.RemoveAll(p => !p.Connected);
        BeginCountdown(now, opt);
        return true;
    }

    private void BeginCountdown(DateTime now, GameOptions opt)
    {
        Status = MatchStatuses.Countdown;
        CountdownEndsAt = now.AddSeconds(opt.CountdownSeconds);
        LastActivityAt = now;
    }

    public bool TryStartPlaying(DateTime now)
    {
        if (Status != MatchStatuses.Countdown || now < CountdownEndsAt) return false;
        Status = MatchStatuses.Playing;
        StartedAt = now;
        EndsAt = now.AddSeconds(DurationSeconds);
        foreach (var p in Players)
        {
            if (p.Status == PlayerStatuses.Joined) p.Status = PlayerStatuses.Playing; // keep forfeits
            p.Board = Puzzle.Clone();
            p.Progress = p.Board.Progress;
        }
        return true;
    }

    public void Cancel(string reason)
    {
        if (IsOver) return;
        Status = MatchStatuses.Cancelled;
        CancelReason = reason;
    }

    // ---------- Gameplay ----------

    public MoveAck SubmitMove(Guid playerId, SubmitMoveRequest req, DateTime now, GameOptions opt, out PlayerFinishedEvent? finished)
    {
        finished = null;
        var p = Find(playerId);
        if (p is null) return Reject(req, RejectReasons.NotInMatch, null);
        if (Status != MatchStatuses.Playing) return Reject(req, RejectReasons.NotPlaying, p);
        if (now >= EndsAt) return Reject(req, RejectReasons.TimeUp, p);
        if (p.Status == PlayerStatuses.Finished) return Reject(req, RejectReasons.AlreadyFinished, p);
        if (p.Status != PlayerStatuses.Playing) return Reject(req, RejectReasons.NotPlaying, p);

        // Retransmission of a move we already applied: acknowledge again, change nothing.
        if (req.Sequence < p.NextSequence)
            return new MoveAck(true, req.Sequence, null, p.NextSequence, p.Progress, p.Moves, false);
        if (req.Sequence > p.NextSequence)
            return Reject(req, RejectReasons.OutOfOrder, p);

        // Rate limiting: humans cannot tap faster than this.
        while (p.RecentMoves.Count > 0 && (now - p.RecentMoves.Peek()).TotalMilliseconds > 1000)
            p.RecentMoves.Dequeue();
        if (p.RecentMoves.Count >= opt.MaxMovesPerSecond ||
            (p.LastMoveAt is { } last && (now - last).TotalMilliseconds < opt.MinMoveIntervalMs))
        {
            Events.Add(new(playerId, "rate_limited", $"{{\"seq\":{req.Sequence}}}", now));
            return Reject(req, RejectReasons.RateLimited, p);
        }

        var check = p.Board!.CheckMove(req.FromTube, req.ToTube);
        if (check != MoveCheck.Ok)
        {
            p.IllegalMoves++;
            Events.Add(new(playerId, "illegal_move",
                $"{{\"seq\":{req.Sequence},\"from\":{req.FromTube},\"to\":{req.ToTube},\"check\":\"{check}\"}}", now));
            if (p.IllegalMoves >= opt.MaxIllegalMovesBeforeFlag && !p.Flagged)
                Flag(p, "too_many_illegal_moves", now);
            return Reject(req, RejectReasons.IllegalMove, p);
        }

        p.Board.ApplyMove(req.FromTube, req.ToTube);
        p.Moves++;
        p.NextSequence++;
        p.Progress = p.Board.Progress;
        p.LastMoveAt = now;
        p.RecentMoves.Enqueue(now);
        LastActivityAt = now;

        if (p.Board.IsSolved)
        {
            p.Status = PlayerStatuses.Finished;
            p.FinishedAt = now;
            p.TimeMs = (long)(now - StartedAt!.Value).TotalMilliseconds;
            p.Place = ++_finishCount;
            if (p.TimeMs < (long)p.Moves * opt.SuspiciousAvgMsPerMove)
                Flag(p, "implausible_solve_speed", now);
            Events.Add(new(playerId, "finished", $"{{\"timeMs\":{p.TimeMs},\"moves\":{p.Moves}}}", now));
            finished = new PlayerFinishedEvent(Id, playerId, p.Place.Value, p.TimeMs.Value, p.Moves);
        }

        return new MoveAck(true, req.Sequence, null, p.NextSequence, p.Progress, p.Moves, p.Status == PlayerStatuses.Finished);
    }

    private void Flag(LivePlayer p, string reason, DateTime now)
    {
        p.Flagged = true;
        Events.Add(new(p.PlayerId, "flagged", $"{{\"reason\":\"{reason}\"}}", now));
    }

    private static MoveAck Reject(SubmitMoveRequest req, string reason, LivePlayer? p) =>
        new(false, req.Sequence, reason, p?.NextSequence ?? 1, p?.Progress ?? 0, p?.Moves ?? 0, p?.Status == PlayerStatuses.Finished);

    public void Forfeit(LivePlayer p, string reason, DateTime now)
    {
        if (!p.IsActive) return;
        p.Status = PlayerStatuses.Forfeited;
        Events.Add(new(p.PlayerId, "forfeited", $"{{\"reason\":\"{reason}\"}}", now));
    }

    /// <summary>The match ends when time is up or nobody is still solving.</summary>
    public bool ShouldComplete(DateTime now) =>
        Status == MatchStatuses.Playing &&
        (now >= EndsAt || Players.All(p => p.Status != PlayerStatuses.Playing));

    public void MarkCompleted()
    {
        if (Status == MatchStatuses.Playing) Status = MatchStatuses.Completed;
    }

    // ---------- Ranking ----------

    /// <summary>
    /// Finishers by server finish time (then fewer moves); then unfinished players by progress
    /// (then fewer moves), sharing a rank on an exact tie; forfeits rank last.
    /// </summary>
    public List<RankedPlayer> Rank()
    {
        var result = new List<RankedPlayer>();
        var rank = 0;
        foreach (var p in Players.Where(p => p.Status == PlayerStatuses.Finished)
                     .OrderBy(p => p.FinishedAt).ThenBy(p => p.Moves))
            result.Add(new RankedPlayer(p, ++rank));

        void AddTiered(IEnumerable<LivePlayer> group)
        {
            (int Progress, int Moves)? prev = null;
            var prevRank = 0;
            foreach (var p in group.OrderByDescending(p => p.Progress).ThenBy(p => p.Moves))
            {
                rank++;
                var key = (p.Progress, p.Moves);
                var r = prev == key ? prevRank : rank;
                result.Add(new RankedPlayer(p, r));
                prev = key;
                prevRank = r;
            }
        }

        AddTiered(Players.Where(p => p.Status is PlayerStatuses.Playing or PlayerStatuses.Joined));
        AddTiered(Players.Where(p => p.Status == PlayerStatuses.Forfeited));
        return result;
    }

    public List<StandingEntry> Standings() =>
        Rank().Select(r => new StandingEntry(r.Player.PlayerId, r.Player.DisplayName, r.Rank, r.Player.Progress,
            r.Player.Moves, r.Player.Status == PlayerStatuses.Finished, r.Player.TimeMs)).ToList();

    // ---------- Snapshots ----------

    public PuzzleDto PuzzleDto() =>
        new(PuzzleId, Seed, PuzzleGenerator.GeneratorVersion, Puzzle.Capacity, Puzzle.ColorCount, Puzzle.ToArray());

    public MatchSnapshot Snapshot(DateTime now, Guid? forPlayer = null)
    {
        var revealPuzzle = Status is MatchStatuses.Playing or MatchStatuses.Completed;
        YourBoard? you = null;
        if (forPlayer is { } id && Find(id) is { Board: not null } me)
            you = new YourBoard(me.Board.ToArray(), me.NextSequence, me.Moves, me.Progress, me.Status == PlayerStatuses.Finished);

        return new MatchSnapshot(
            Id, RoomCode, MatchType, IsPrivate, Status, MaxPlayers, DurationSeconds, HostPlayerId,
            CountdownEndsAt, StartedAt, EndsAt, now,
            Players.OrderBy(p => p.Position).Select(Summary).ToList(),
            revealPuzzle ? PuzzleDto() : null,
            you);
    }

    public static PlayerSummary Summary(LivePlayer p) =>
        new(p.PlayerId, p.DisplayName, p.Position, p.Connected, p.Status, p.Progress, p.Moves, p.Place, p.TimeMs, p.Board?.ToFoggedArray());
}
