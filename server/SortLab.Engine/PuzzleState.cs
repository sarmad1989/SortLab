using System.Text;

namespace SortLab.Engine;

/// <summary>
/// A ball-sort board. Each tube lists ball colours from bottom (index 0) to top.
/// Colours are 0..ColorCount-1. Every colour appears exactly <see cref="Capacity"/> times.
/// </summary>
public sealed class PuzzleState
{
    private readonly List<int>[] _tubes;

    public int Capacity { get; }
    public int ColorCount { get; }
    public int TubeCount => _tubes.Length;

    public PuzzleState(IEnumerable<IEnumerable<int>> tubes, int capacity, int colorCount)
    {
        if (capacity < 2) throw new ArgumentOutOfRangeException(nameof(capacity));
        _tubes = tubes.Select(t => t.ToList()).ToArray();
        Capacity = capacity;
        ColorCount = colorCount;
        Validate();
    }

    private PuzzleState(List<int>[] tubes, int capacity, int colorCount, bool _)
    {
        _tubes = tubes;
        Capacity = capacity;
        ColorCount = colorCount;
    }

    public IReadOnlyList<int> Tube(int index) => _tubes[index];

    public int[][] ToArray() => _tubes.Select(t => t.ToArray()).ToArray();

    public PuzzleState Clone() =>
        new(_tubes.Select(t => new List<int>(t)).ToArray(), Capacity, ColorCount, true);

    private void Validate()
    {
        var counts = new int[ColorCount];
        foreach (var tube in _tubes)
        {
            if (tube.Count > Capacity)
                throw new ArgumentException("A tube exceeds capacity.");
            foreach (var c in tube)
            {
                if (c < 0 || c >= ColorCount) throw new ArgumentException($"Invalid colour {c}.");
                counts[c]++;
            }
        }
        if (counts.Any(n => n != Capacity))
            throw new ArgumentException("Every colour must appear exactly Capacity times.");
    }

    /// <summary>Checks whether moving the top ball of <paramref name="from"/> onto <paramref name="to"/> is legal.</summary>
    public MoveCheck CheckMove(int from, int to)
    {
        if (from < 0 || from >= TubeCount || to < 0 || to >= TubeCount) return MoveCheck.InvalidTube;
        if (from == to) return MoveCheck.SameTube;
        var src = _tubes[from];
        var dst = _tubes[to];
        if (src.Count == 0) return MoveCheck.SourceEmpty;
        if (dst.Count >= Capacity) return MoveCheck.TargetFull;
        if (dst.Count > 0 && dst[^1] != src[^1]) return MoveCheck.ColorMismatch;
        return MoveCheck.Ok;
    }

    /// <summary>Applies a move in place. Throws if the move is illegal.</summary>
    public void ApplyMove(int from, int to)
    {
        var check = CheckMove(from, to);
        if (check != MoveCheck.Ok) throw new InvalidOperationException($"Illegal move: {check}");
        var src = _tubes[from];
        var ball = src[^1];
        src.RemoveAt(src.Count - 1);
        _tubes[to].Add(ball);
    }

    /// <summary>Moves the top ball without checking rules. Solver-only, used to undo a move.</summary>
    internal void ForceMove(int from, int to)
    {
        var src = _tubes[from];
        var ball = src[^1];
        src.RemoveAt(src.Count - 1);
        _tubes[to].Add(ball);
    }

    /// <summary>Hidden ball marker in <see cref="ToFoggedArray"/>.</summary>
    public const int HiddenBall = -1;

    /// <summary>
    /// The board as opponents may see it: tube fill levels, with colours shown only for completed
    /// tubes. Lets players watch each other's progress without being able to copy moves.
    /// </summary>
    public int[][] ToFoggedArray() => _tubes
        .Select(t => t.Count == Capacity && t.All(c => c == t[0]) ? t.ToArray() : Enumerable.Repeat(HiddenBall, t.Count).ToArray())
        .ToArray();

    public bool IsSolved =>
        _tubes.All(t => t.Count == 0 || (t.Count == Capacity && t.All(c => c == t[0])));

    /// <summary>
    /// Progress 0..100. For each colour, the longest single-colour run that starts at the
    /// bottom of some tube counts towards progress. A solved board is exactly 100.
    /// </summary>
    public int Progress
    {
        get
        {
            if (IsSolved) return 100;
            var best = new int[ColorCount];
            foreach (var t in _tubes)
            {
                if (t.Count == 0) continue;
                var run = 1;
                while (run < t.Count && t[run] == t[0]) run++;
                if (run > best[t[0]]) best[t[0]] = run;
            }
            var total = ColorCount * Capacity;
            // A run of 1 at the bottom is mostly luck; only count runs of 2+.
            var counted = best.Sum(r => r >= 2 ? r : 0);
            return Math.Min(99, counted * 100 / total);
        }
    }

    /// <summary>Order-independent key used by the solver to detect repeated positions.</summary>
    public string CanonicalKey()
    {
        var parts = _tubes.Select(t => string.Join(',', t)).OrderBy(s => s, StringComparer.Ordinal);
        var sb = new StringBuilder();
        foreach (var p in parts) sb.Append(p).Append('|');
        return sb.ToString();
    }
}

public enum MoveCheck
{
    Ok,
    InvalidTube,
    SameTube,
    SourceEmpty,
    TargetFull,
    ColorMismatch,
}
