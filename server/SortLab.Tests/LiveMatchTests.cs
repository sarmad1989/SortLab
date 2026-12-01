using SortLab.Engine;
using SortLab.Server.Live;

namespace SortLab.Tests;

public class LiveMatchTests
{
    private static readonly DateTime T0 = new(2026, 12, 1, 12, 0, 0, DateTimeKind.Utc);
    private static readonly GameOptions Opt = new();
    private static readonly Guid A = Guid.NewGuid(), B = Guid.NewGuid(), C = Guid.NewGuid(), D = Guid.NewGuid();

    private static LiveMatch NewMatch(string type = MatchTypes.OneVsOne, long seed = 7)
    {
        var m = new LiveMatch
        {
            Id = Guid.NewGuid(),
            MatchType = type,
            IsPrivate = false,
            DurationSeconds = 90,
            HostPlayerId = A,
            Seed = seed,
            Difficulty = 3,
            Puzzle = PuzzleGenerator.Generate(seed, PuzzleSpec.ForDifficulty(3)),
            CreatedAt = T0,
            LastActivityAt = T0,
        };
        foreach (var id in type == MatchTypes.OneVsOne ? new[] { A, B } : new[] { A, B, C, D })
        {
            Assert.Null(m.TryAddPlayer(id, id.ToString()[..4], 1000, T0));
            m.Find(id)!.ConnectionId = "c-" + id;
        }
        return m;
    }

    private static LiveMatch Playing(string type = MatchTypes.OneVsOne)
    {
        var m = NewMatch(type);
        Assert.True(m.TryBeginCountdown(T0, Opt));
        Assert.False(m.TryStartPlaying(T0.AddSeconds(1)));
        Assert.True(m.TryStartPlaying(T0.AddSeconds(Opt.CountdownSeconds)));
        return m;
    }

    private static DateTime Start(LiveMatch m) => m.StartedAt!.Value;

    /// <summary>Plays the solver's solution for a player at a human pace.</summary>
    private static (MoveAck Last, PlayerFinishedEvent? Finished) Solve(LiveMatch m, Guid player, DateTime from, int msPerMove = 400)
    {
        var moves = PuzzleSolver.Solve(m.Puzzle)!;
        MoveAck ack = null!;
        PlayerFinishedEvent? fin = null;
        var seq = m.Find(player)!.NextSequence;
        var t = from;
        foreach (var mv in moves)
        {
            t = t.AddMilliseconds(msPerMove);
            ack = m.SubmitMove(player, new SubmitMoveRequest(m.Id, seq++, mv.From, mv.To, null), t, Opt, out var f);
            Assert.True(ack.Accepted, ack.Reason);
            fin ??= f;
        }
        return (ack, fin);
    }

    [Fact]
    public void Countdown_waits_for_full_room_and_all_connections()
    {
        var m = NewMatch();
        m.Find(B)!.ConnectionId = null;
        Assert.False(m.TryBeginCountdown(T0, Opt));
        m.Find(B)!.ConnectionId = "x";
        Assert.True(m.TryBeginCountdown(T0, Opt));
        Assert.Equal(MatchStatuses.Countdown, m.Status);
    }

    [Fact]
    public void Puzzle_is_hidden_until_start_and_identical_for_everyone()
    {
        var m = NewMatch(MatchTypes.FourPlayers);
        m.TryBeginCountdown(T0, Opt);
        Assert.Null(m.Snapshot(T0).Puzzle);
        m.TryStartPlaying(T0.AddSeconds(10));
        var snap = m.Snapshot(T0.AddSeconds(10));
        Assert.NotNull(snap.Puzzle);
        var boards = new[] { A, B, C, D }.Select(id => m.Snapshot(T0, id).You!.Tubes).ToList();
        Assert.All(boards, b => Assert.Equal(snap.Puzzle!.Tubes, b));
    }

    [Fact]
    public void Moves_are_rejected_before_start_and_after_time_up()
    {
        var m = NewMatch();
        var ack = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 1, 0, 1, null), T0, Opt, out _);
        Assert.Equal(RejectReasons.NotPlaying, ack.Reason);

        m.TryBeginCountdown(T0, Opt);
        m.TryStartPlaying(T0.AddSeconds(10));
        ack = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 1, 0, 1, null), m.EndsAt!.Value, Opt, out _);
        Assert.Equal(RejectReasons.TimeUp, ack.Reason);
    }

    [Fact]
    public void Outsider_cannot_move()
    {
        var m = Playing();
        var ack = m.SubmitMove(Guid.NewGuid(), new SubmitMoveRequest(m.Id, 1, 0, 1, null), Start(m).AddSeconds(1), Opt, out _);
        Assert.Equal(RejectReasons.NotInMatch, ack.Reason);
    }

    [Fact]
    public void Sequence_numbers_reject_gaps_and_ack_duplicates_without_reapplying()
    {
        var m = Playing();
        var first = PuzzleSolver.Solve(m.Puzzle)![0];
        var t = Start(m).AddSeconds(1);

        var gap = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 2, first.From, first.To, null), t, Opt, out _);
        Assert.Equal(RejectReasons.OutOfOrder, gap.Reason);

        var ok = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 1, first.From, first.To, null), t, Opt, out _);
        Assert.True(ok.Accepted);
        Assert.Equal(1, ok.Moves);

        var dup = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 1, first.From, first.To, null), t.AddSeconds(1), Opt, out _);
        Assert.True(dup.Accepted);
        Assert.Equal(1, dup.Moves); // not applied twice
        Assert.Equal(2, dup.NextSequence);
    }

    [Fact]
    public void Illegal_moves_are_rejected_and_repeated_ones_flag_the_player()
    {
        var m = Playing();
        var emptyTube = m.Puzzle.TubeCount - 1; // generator puts empty tubes last
        var t = Start(m);
        for (var i = 0; i < Opt.MaxIllegalMovesBeforeFlag; i++)
        {
            t = t.AddSeconds(1);
            var ack = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 1, emptyTube, 0, null), t, Opt, out _);
            Assert.Equal(RejectReasons.IllegalMove, ack.Reason);
        }
        Assert.True(m.Find(A)!.Flagged);
        Assert.Equal(0, m.Find(A)!.Moves);
    }

    [Fact]
    public void Superhuman_move_rate_is_rate_limited()
    {
        var m = Playing();
        var moves = PuzzleSolver.Solve(m.Puzzle)!;
        var t = Start(m).AddSeconds(1);
        var ok = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 1, moves[0].From, moves[0].To, null), t, Opt, out _);
        Assert.True(ok.Accepted);
        var fast = m.SubmitMove(A, new SubmitMoveRequest(m.Id, 2, moves[1].From, moves[1].To, null), t.AddMilliseconds(5), Opt, out _);
        Assert.Equal(RejectReasons.RateLimited, fast.Reason);
    }

    [Fact]
    public void Solving_finishes_the_player_using_server_time()
    {
        var m = Playing();
        var (last, fin) = Solve(m, A, Start(m));
        Assert.True(last.Finished);
        Assert.NotNull(fin);
        Assert.Equal(1, fin!.Place);
        var p = m.Find(A)!;
        Assert.Equal((long)(p.FinishedAt!.Value - Start(m)).TotalMilliseconds, p.TimeMs);
        Assert.False(p.Flagged);

        var after = m.SubmitMove(A, new SubmitMoveRequest(m.Id, p.NextSequence, 0, 1, null), p.FinishedAt.Value.AddSeconds(1), Opt, out _);
        Assert.Equal(RejectReasons.AlreadyFinished, after.Reason);
    }

    [Fact]
    public void Implausibly_fast_solve_is_flagged()
    {
        var m = Playing();
        var fastOpt = new GameOptions { MinMoveIntervalMs = 0, MaxMovesPerSecond = 1000 };
        var moves = PuzzleSolver.Solve(m.Puzzle)!;
        var t = Start(m);
        var seq = 1;
        foreach (var mv in moves)
        {
            t = t.AddMilliseconds(10);
            Assert.True(m.SubmitMove(A, new SubmitMoveRequest(m.Id, seq++, mv.From, mv.To, null), t, fastOpt, out _).Accepted);
        }
        Assert.True(m.Find(A)!.Flagged);
    }

    [Fact]
    public void Match_completes_when_everyone_finished_or_time_is_up()
    {
        var m = Playing();
        Solve(m, A, Start(m));
        Assert.False(m.ShouldComplete(Start(m).AddSeconds(30)));
        Assert.True(m.ShouldComplete(m.EndsAt!.Value));

        var m2 = Playing();
        Solve(m2, A, Start(m2));
        Solve(m2, B, Start(m2));
        Assert.True(m2.ShouldComplete(Start(m2).AddSeconds(60)));
    }

    [Fact]
    public void Ranking_fastest_first_then_progress_then_forfeits()
    {
        var m = Playing(MatchTypes.FourPlayers);
        var s = Start(m);
        Solve(m, C, s, msPerMove: 300);           // finishes first
        Solve(m, A, s, msPerMove: 500);           // finishes second
        m.Find(B)!.Progress = 40;                  // unfinished
        m.Forfeit(m.Find(D)!, "left", s.AddSeconds(5));
        m.Find(D)!.Progress = 90;                  // forfeit still ranks last

        var ranks = m.Rank().ToDictionary(r => r.Player.PlayerId, r => r.Rank);
        Assert.Equal(1, ranks[C]);
        Assert.Equal(2, ranks[A]);
        Assert.Equal(3, ranks[B]);
        Assert.Equal(4, ranks[D]);
    }

    [Fact]
    public void Exact_tie_among_unfinished_players_shares_rank()
    {
        var m = Playing();
        m.Find(A)!.Progress = 50; m.Find(A)!.Moves = 10;
        m.Find(B)!.Progress = 50; m.Find(B)!.Moves = 10;
        Assert.All(m.Rank(), r => Assert.Equal(1, r.Rank));

        m.Find(B)!.Moves = 12; // fewer moves wins the tiebreak
        var ranks = m.Rank().ToDictionary(r => r.Player.PlayerId, r => r.Rank);
        Assert.Equal(1, ranks[A]);
        Assert.Equal(2, ranks[B]);
    }

    [Fact]
    public void Lobby_rejects_extra_players_and_late_joiners()
    {
        var m = NewMatch();
        Assert.Equal("room_full", m.TryAddPlayer(Guid.NewGuid(), "x", 1000, T0));
        Assert.Null(m.TryAddPlayer(A, "dup", 1000, T0)); // idempotent re-add
        Assert.Equal(2, m.Players.Count);
        m.TryBeginCountdown(T0, Opt);
        Assert.Equal("match_already_started", m.TryAddPlayer(Guid.NewGuid(), "x", 1000, T0));
    }

    [Fact]
    public void Elo_deltas_are_zero_sum_for_equal_ratings()
    {
        var players = new[] { A, B, C, D }.Select((id, i) =>
            new PlayerOutcome(id, "p", i + 1, i + 1, PlayerStatuses.Finished, 100, 20, 1000, T0, false, false, 1000)).ToList();
        var d = MatchPersistence.RatingDeltas(players);
        Assert.True(d[A] > 0 && d[D] < 0);
        Assert.Equal(0, d.Values.Sum());
    }
}
