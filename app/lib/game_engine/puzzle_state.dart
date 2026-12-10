enum MoveCheck { ok, invalidTube, sameTube, sourceEmpty, targetFull, colorMismatch }

class Move {
  const Move(this.from, this.to);
  final int from;
  final int to;

  @override
  String toString() => '$from→$to';
}

/// Ball-sort board, same rules as SortLab.Engine.PuzzleState on the server.
/// Tubes list colours bottom (index 0) to top.
class PuzzleState {
  PuzzleState(List<List<int>> tubes, {required this.capacity, required this.colorCount})
      : _tubes = [for (final t in tubes) List<int>.of(t)] {
    _validate();
  }

  PuzzleState._raw(this._tubes, this.capacity, this.colorCount);

  final List<List<int>> _tubes;
  final int capacity;
  final int colorCount;

  int get tubeCount => _tubes.length;
  List<int> tube(int i) => List.unmodifiable(_tubes[i]);
  List<List<int>> toLists() => [for (final t in _tubes) List<int>.of(t)];

  PuzzleState clone() => PuzzleState._raw(toLists(), capacity, colorCount);

  /// A copy with one more empty tube (single-player "extra tube" helper).
  PuzzleState withEmptyTube() => PuzzleState._raw([...toLists(), <int>[]], capacity, colorCount);

  void _validate() {
    final counts = List.filled(colorCount, 0);
    for (final t in _tubes) {
      if (t.length > capacity) throw ArgumentError('A tube exceeds capacity.');
      for (final c in t) {
        if (c < 0 || c >= colorCount) throw ArgumentError('Invalid colour $c.');
        counts[c]++;
      }
    }
    if (counts.any((n) => n != capacity)) {
      throw ArgumentError('Every colour must appear exactly capacity times.');
    }
  }

  MoveCheck checkMove(int from, int to) {
    if (from < 0 || from >= tubeCount || to < 0 || to >= tubeCount) return MoveCheck.invalidTube;
    if (from == to) return MoveCheck.sameTube;
    final src = _tubes[from];
    final dst = _tubes[to];
    if (src.isEmpty) return MoveCheck.sourceEmpty;
    if (dst.length >= capacity) return MoveCheck.targetFull;
    if (dst.isNotEmpty && dst.last != src.last) return MoveCheck.colorMismatch;
    return MoveCheck.ok;
  }

  void applyMove(int from, int to) {
    final check = checkMove(from, to);
    if (check != MoveCheck.ok) throw StateError('Illegal move: $check');
    _tubes[to].add(_tubes[from].removeLast());
  }

  /// Moves without rule checks. Used for undo in single player and by the solver.
  void forceMove(int from, int to) => _tubes[to].add(_tubes[from].removeLast());

  bool isTubeComplete(int i) {
    final t = _tubes[i];
    return t.length == capacity && t.every((c) => c == t.first);
  }

  bool get isSolved =>
      _tubes.every((t) => t.isEmpty || (t.length == capacity && t.every((c) => c == t.first)));

  /// 0..100, identical formula to the server.
  int get progress {
    if (isSolved) return 100;
    final best = List.filled(colorCount, 0);
    for (final t in _tubes) {
      if (t.isEmpty) continue;
      var run = 1;
      while (run < t.length && t[run] == t[0]) {
        run++;
      }
      if (run > best[t[0]]) best[t[0]] = run;
    }
    final total = colorCount * capacity;
    final counted = best.fold<int>(0, (s, r) => s + (r >= 2 ? r : 0));
    final p = counted * 100 ~/ total;
    return p > 99 ? 99 : p;
  }

  String canonicalKey() {
    final parts = [for (final t in _tubes) t.join(',')]..sort();
    return '${parts.join('|')}|';
  }
}
