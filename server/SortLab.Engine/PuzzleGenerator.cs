namespace SortLab.Engine;

/// <summary>
/// Deterministic SplitMix64 RNG. The Flutter engine uses the same algorithm so a seed
/// produces the same board on every platform.
/// </summary>
public sealed class SeededRandom(ulong seed)
{
    private ulong _state = seed;

    public ulong NextUInt64()
    {
        _state += 0x9E3779B97F4A7C15UL;
        var z = _state;
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL;
        return z ^ (z >> 31);
    }

    /// <summary>Uniform integer in [0, maxExclusive).</summary>
    public int NextInt(int maxExclusive) => (int)(NextUInt64() % (ulong)maxExclusive);
}

public sealed record PuzzleSpec(int Colors, int Capacity = 4, int EmptyTubes = 2)
{
    public static PuzzleSpec ForDifficulty(int difficulty) => difficulty switch
    {
        <= 1 => new PuzzleSpec(3),
        2 => new PuzzleSpec(4),
        3 => new PuzzleSpec(5),
        4 => new PuzzleSpec(6),
        5 => new PuzzleSpec(7),
        _ => new PuzzleSpec(8),
    };
}

public static class PuzzleGenerator
{
    public const int GeneratorVersion = 1;
    private const int MaxAttempts = 50;

    /// <summary>
    /// Generates a solvable, not-already-sorted board from a seed. The same seed and spec
    /// always produce the same board.
    /// </summary>
    public static PuzzleState Generate(long seed, PuzzleSpec spec)
    {
        for (var attempt = 0; attempt < MaxAttempts; attempt++)
        {
            var rng = new SeededRandom(unchecked((ulong)seed + (ulong)attempt * 0x632BE59BD9B4E019UL));
            var balls = new List<int>(spec.Colors * spec.Capacity);
            for (var c = 0; c < spec.Colors; c++)
                for (var i = 0; i < spec.Capacity; i++)
                    balls.Add(c);

            // Fisher-Yates shuffle.
            for (var i = balls.Count - 1; i > 0; i--)
            {
                var j = rng.NextInt(i + 1);
                (balls[i], balls[j]) = (balls[j], balls[i]);
            }

            var tubes = new List<List<int>>();
            for (var t = 0; t < spec.Colors; t++)
                tubes.Add(balls.GetRange(t * spec.Capacity, spec.Capacity));
            for (var t = 0; t < spec.EmptyTubes; t++)
                tubes.Add([]);

            // Reject boards with a tube that is already complete.
            if (tubes.Any(t => t.Count == spec.Capacity && t.All(c => c == t[0])))
                continue;

            var state = new PuzzleState(tubes, spec.Capacity, spec.Colors);
            if (PuzzleSolver.Solve(state) is not null)
                return state;
        }

        throw new InvalidOperationException($"Could not generate a solvable puzzle for seed {seed}.");
    }
}
