import 'puzzle_state.dart';

/// Depth-first solver with a visited set; same move ordering as the server so that
/// generation decisions match. Also powers the single-player hint button.
class PuzzleSolver {
  static List<Move>? solve(PuzzleState start, {int maxNodes = 200000}) {
    final state = start.clone();
    final visited = <String>{};
    final path = <Move>[];
    var nodes = 0;

    bool dfs() {
      if (state.isSolved) return true;
      if (++nodes > maxNodes) return false;
      if (!visited.add(state.canonicalKey())) return false;
      for (final m in _candidates(state)) {
        state.applyMove(m.from, m.to);
        path.add(m);
        if (dfs()) return true;
        path.removeLast();
        state.forceMove(m.to, m.from);
      }
      return false;
    }

    return dfs() ? path : null;
  }

  static List<Move> _candidates(PuzzleState s) {
    final moves = <Move>[];
    for (var from = 0; from < s.tubeCount; from++) {
      final src = s.tube(from);
      if (src.isEmpty) continue;
      final uniform = src.every((c) => c == src.first);
      if (uniform && src.length == s.capacity) continue;
      var triedEmpty = false;
      for (var to = 0; to < s.tubeCount; to++) {
        if (s.checkMove(from, to) != MoveCheck.ok) continue;
        if (s.tube(to).isEmpty) {
          if (uniform || triedEmpty) continue;
          triedEmpty = true;
        }
        moves.add(Move(from, to));
      }
    }
    // Stable sort: moves onto non-empty tubes first (matches C# OrderBy, which is stable).
    final nonEmpty = moves.where((m) => s.tube(m.to).isNotEmpty).toList();
    final empty = moves.where((m) => s.tube(m.to).isEmpty).toList();
    return [...nonEmpty, ...empty];
  }
}
