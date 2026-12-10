import 'puzzle_solver.dart';
import 'puzzle_state.dart';
import 'seeded_random.dart';

class PuzzleSpec {
  const PuzzleSpec(this.colors, {this.capacity = 4, this.emptyTubes = 2});
  final int colors;
  final int capacity;
  final int emptyTubes;

  static PuzzleSpec forDifficulty(int difficulty) => switch (difficulty) {
        <= 1 => const PuzzleSpec(3),
        2 => const PuzzleSpec(4),
        3 => const PuzzleSpec(5),
        4 => const PuzzleSpec(6),
        5 => const PuzzleSpec(7),
        _ => const PuzzleSpec(8),
      };
}

/// Same algorithm as SortLab.Engine.PuzzleGenerator: same seed + spec => same board.
class PuzzleGenerator {
  static const int generatorVersion = 1;
  static const int _maxAttempts = 50;
  static const int _attemptStride = 0x632BE59BD9B4E019;

  static PuzzleState generate(int seed, PuzzleSpec spec) {
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      final rng = SeededRandom(seed + attempt * _attemptStride);
      final balls = <int>[
        for (var c = 0; c < spec.colors; c++)
          for (var i = 0; i < spec.capacity; i++) c,
      ];
      for (var i = balls.length - 1; i > 0; i--) {
        final j = rng.nextInt(i + 1);
        final tmp = balls[i];
        balls[i] = balls[j];
        balls[j] = tmp;
      }

      final tubes = <List<int>>[
        for (var t = 0; t < spec.colors; t++) balls.sublist(t * spec.capacity, (t + 1) * spec.capacity),
        for (var t = 0; t < spec.emptyTubes; t++) <int>[],
      ];
      if (tubes.any((t) => t.length == spec.capacity && t.every((c) => c == t.first))) continue;

      final state = PuzzleState(tubes, capacity: spec.capacity, colorCount: spec.colors);
      if (PuzzleSolver.solve(state) != null) return state;
    }
    throw StateError('Could not generate a solvable puzzle for seed $seed.');
  }
}

/// Offline campaign: level N always produces the same board for every player,
/// so "beat my time on level 42" is a fair challenge.
/// Levels 1..[count] are the campaign; every level after that is an endless level, generated
/// the same way (same board for everyone) with a mix of 8-colour and taller 5-ball boards.
class Levels {
  static const int count = 120;

  /// Endless levels are shown in pages of this size.
  static const int endlessPage = 20;

  static bool isEndless(int level) => level > count;

  static int difficultyFor(int level) {
    final d = 1 + (level - 1) ~/ 20;
    return d > 6 ? 6 : d;
  }

  static int seedFor(int level) => level * 7919 + 104729;

  static PuzzleSpec specFor(int level) {
    if (!isEndless(level)) return PuzzleSpec.forDifficulty(difficultyFor(level));
    // Gets harder every 20 endless levels, then stays at the hardest mix.
    final page = (level - count - 1) ~/ endlessPage;
    final pool = switch (page) {
      0 => const [PuzzleSpec(8), PuzzleSpec(6, capacity: 5)],
      1 => const [PuzzleSpec(8), PuzzleSpec(6, capacity: 5), PuzzleSpec(7, capacity: 5)],
      _ => const [PuzzleSpec(8), PuzzleSpec(7, capacity: 5), PuzzleSpec(8, capacity: 5)],
    };
    return pool[level % pool.length];
  }

  static PuzzleState build(int level) => PuzzleGenerator.generate(seedFor(level), specFor(level));
}
