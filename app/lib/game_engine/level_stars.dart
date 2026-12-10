import 'dart:isolate';
import 'dart:math' as math;

import 'level_pars.dart';
import 'puzzle_generator.dart';
import 'puzzle_solver.dart';
import 'puzzle_state.dart';

/// Star ratings for single-player levels.
///
/// Par is the shortest solution found by a handful of quick randomised depth-first searches
/// (a few milliseconds per level). It is not always the true optimum, so 3 stars is reachable
/// for a careful player.
///   3 stars: moves <= par, without the extra-tube helper
///   2 stars: moves <= par * 1.5 (or 3-star play that used the extra tube)
///   1 star:  solved
class LevelStars {
  static final Map<int, int> _parCache = {};

  /// From the precomputed table (instant); computed only for levels beyond it.
  static int parFor(int level) =>
      level >= 1 && level <= levelPars.length ? levelPars[level - 1] : _parCache[level] ??= computePar(Levels.build(level), seed: level);

  /// Par if it is known without computing (campaign levels, or an endless level already worked out).
  static int? knownPar(int level) => level >= 1 && level <= levelPars.length ? levelPars[level - 1] : _parCache[level];

  /// Par for any level; endless levels are worked out on a background isolate (up to ~1 s on a phone)
  /// so the game never stutters.
  static Future<int> parAsync(int level) async {
    final known = knownPar(level);
    if (known != null) return known;
    final par = await Isolate.run(() => computePar(Levels.build(level), seed: level, runs: 8));
    return _parCache[level] = par;
  }

  static int computePar(PuzzleState start, {int seed = 1, int runs = 12}) {
    var best = PuzzleSolver.solve(start)?.length ?? 0;
    final rnd = math.Random(seed);
    for (var r = 0; r < runs; r++) {
      final len = _randomDfs(start, rnd, best == 0 ? 400 : best - 1);
      if (len != null && (best == 0 || len < best)) best = len;
    }
    return math.max(1, best);
  }

  /// Depth-first search with shuffled move order, giving up past [limit] moves. Returns the length.
  static int? _randomDfs(PuzzleState start, math.Random rnd, int limit, {int maxNodes = 20000}) {
    final s = start.clone();
    final visited = <String>{};
    var depth = 0, nodes = 0;

    bool dfs() {
      if (s.isSolved) return true;
      if (depth >= limit || ++nodes > maxNodes) return false;
      if (!visited.add(s.canonicalKey())) return false;
      final moves = _candidates(s)..shuffle(rnd);
      // Prefer moves that complete or extend a run of the same colour (keeps solutions short).
      moves.sort((a, b) => _score(s, b).compareTo(_score(s, a)));
      for (final m in moves) {
        s.applyMove(m.from, m.to);
        depth++;
        if (dfs()) return true;
        depth--;
        s.forceMove(m.to, m.from);
      }
      return false;
    }

    return dfs() ? depth : null;
  }

  static int _score(PuzzleState s, Move m) {
    final dst = s.tube(m.to);
    if (dst.isEmpty) return 0;
    final uniform = dst.every((c) => c == dst.first);
    return uniform ? 2 + dst.length : 1;
  }

  static List<Move> _candidates(PuzzleState s) {
    final out = <Move>[];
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
        out.add(Move(from, to));
      }
    }
    return out;
  }

  static int rate({required int moves, required int par, bool usedExtraTube = false}) {
    if (moves <= par && !usedExtraTube) return 3;
    if (moves <= (par * 1.5).ceil()) return 2;
    return 1;
  }
}
