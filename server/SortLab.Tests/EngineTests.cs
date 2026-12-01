using SortLab.Engine;

namespace SortLab.Tests;

public class EngineTests
{
    [Fact]
    public void Same_seed_produces_identical_board()
    {
        var a = PuzzleGenerator.Generate(42, PuzzleSpec.ForDifficulty(4));
        var b = PuzzleGenerator.Generate(42, PuzzleSpec.ForDifficulty(4));
        Assert.Equal(a.ToArray(), b.ToArray());
    }

    [Fact]
    public void Different_seeds_produce_different_boards()
    {
        var a = PuzzleGenerator.Generate(1, PuzzleSpec.ForDifficulty(4));
        var b = PuzzleGenerator.Generate(2, PuzzleSpec.ForDifficulty(4));
        Assert.NotEqual(a.CanonicalKey(), b.CanonicalKey());
    }

    [Theory]
    [InlineData(1)]
    [InlineData(3)]
    [InlineData(4)]
    [InlineData(5)]
    public void Generated_boards_are_solvable_and_unsolved(int difficulty)
    {
        for (long seed = 0; seed < 20; seed++)
        {
            var board = PuzzleGenerator.Generate(seed, PuzzleSpec.ForDifficulty(difficulty));
            Assert.False(board.IsSolved);
            var solution = PuzzleSolver.Solve(board);
            Assert.NotNull(solution);

            var replay = board.Clone();
            foreach (var m in solution!) replay.ApplyMove(m.From, m.To);
            Assert.True(replay.IsSolved);
            Assert.Equal(100, replay.Progress);
        }
    }

    [Fact]
    public void SplitMix64_matches_reference_values()
    {
        // Reference values for seed 0; the Dart engine test asserts the same numbers.
        var rng = new SeededRandom(0);
        Assert.Equal(0xE220A8397B1DCDAFUL, rng.NextUInt64());
        Assert.Equal(0x6E789E6AA1B965F4UL, rng.NextUInt64());
        Assert.Equal(0x06C45D188009454FUL, rng.NextUInt64());
    }

    [Fact]
    public void Move_rules()
    {
        // capacity 2, colours 0 and 1
        var s = new PuzzleState([[0, 1], [1, 0], []], capacity: 2, colorCount: 2);
        Assert.Equal(MoveCheck.SourceEmpty, s.CheckMove(2, 0));
        Assert.Equal(MoveCheck.TargetFull, s.CheckMove(0, 1));
        Assert.Equal(MoveCheck.SameTube, s.CheckMove(0, 0));
        Assert.Equal(MoveCheck.InvalidTube, s.CheckMove(0, 9));
        Assert.Equal(MoveCheck.Ok, s.CheckMove(0, 2));
        s.ApplyMove(0, 2);                       // [0] [1,0] [1]
        Assert.Equal(MoveCheck.ColorMismatch, s.CheckMove(1, 2)); // 0 onto 1
        s.ApplyMove(1, 0);                       // [0,0] [1] [1]
        s.ApplyMove(2, 1);                       // [0,0] [1,1] []
        Assert.True(s.IsSolved);
    }

    [Fact]
    public void Fogged_board_hides_colours_except_completed_tubes()
    {
        var s = new PuzzleState([[0, 0], [1, 2], [2], [1]], capacity: 2, colorCount: 3);
        var fog = s.ToFoggedArray();
        Assert.Equal(new[] { 0, 0 }, fog[0]);                                           // complete: colours visible
        Assert.Equal(new[] { PuzzleState.HiddenBall, PuzzleState.HiddenBall }, fog[1]); // unfinished: hidden
        Assert.Equal(new[] { PuzzleState.HiddenBall }, fog[2]);                         // fill level kept
    }

    [Fact]
    public void Invalid_boards_are_rejected()
    {
        Assert.Throws<ArgumentException>(() => new PuzzleState([[0, 0, 0], []], capacity: 2, colorCount: 1));
        Assert.Throws<ArgumentException>(() => new PuzzleState([[0], [1]], capacity: 2, colorCount: 2));
    }
}
