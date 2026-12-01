namespace SortLab.Engine;

public readonly record struct Move(int From, int To);

/// <summary>
/// Depth-first solver with a visited set. Used to guarantee generated boards are
/// solvable, not to find optimal solutions.
/// </summary>
public static class PuzzleSolver
{
    public static IReadOnlyList<Move>? Solve(PuzzleState start, int maxNodes = 200_000)
    {
        var visited = new HashSet<string>();
        var path = new List<Move>();
        var nodes = 0;
        return Dfs(start.Clone(), visited, path, ref nodes, maxNodes) ? path : null;
    }

    private static bool Dfs(PuzzleState state, HashSet<string> visited, List<Move> path, ref int nodes, int maxNodes)
    {
        if (state.IsSolved) return true;
        if (++nodes > maxNodes) return false;
        if (!visited.Add(state.CanonicalKey())) return false;

        foreach (var move in CandidateMoves(state))
        {
            state.ApplyMove(move.From, move.To);
            path.Add(move);
            if (Dfs(state, visited, path, ref nodes, maxNodes)) return true;
            path.RemoveAt(path.Count - 1);
            state.ForceMove(move.To, move.From); // undo: the ball is now on top of To.
        }
        return false;
    }

    private static List<Move> CandidateMoves(PuzzleState s)
    {
        var moves = new List<Move>();
        for (var from = 0; from < s.TubeCount; from++)
        {
            var src = s.Tube(from);
            if (src.Count == 0) continue;
            var srcUniform = src.All(c => c == src[0]);
            if (srcUniform && src.Count == s.Capacity) continue; // already complete
            var triedEmpty = false;
            for (var to = 0; to < s.TubeCount; to++)
            {
                if (s.CheckMove(from, to) != MoveCheck.Ok) continue;
                var dst = s.Tube(to);
                if (dst.Count == 0)
                {
                    if (srcUniform || triedEmpty) continue; // pointless or symmetric
                    triedEmpty = true;
                }
                moves.Add(new Move(from, to));
            }
        }
        // Prefer moves onto non-empty tubes (they build runs).
        return moves.OrderBy(m => s.Tube(m.To).Count == 0 ? 1 : 0).ToList();
    }
}
