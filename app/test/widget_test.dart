import 'package:flutter_test/flutter_test.dart';
import 'package:sort_lab/game_engine/puzzle_generator.dart';
import 'package:sort_lab/game_engine/puzzle_solver.dart';
import 'package:sort_lab/game_engine/puzzle_state.dart';
import 'package:sort_lab/game_engine/seeded_random.dart';

void main() {
  test('SplitMix64 matches the server reference values', () {
    final rng = SeededRandom(0);
    // Same constants as SortLab.Tests.EngineTests (0xE220A8397B1DCDAF etc. as signed 64-bit).
    expect(rng.nextUInt64(), 0xE220A8397B1DCDAF);
    expect(rng.nextUInt64(), 0x6E789E6AA1B965F4);
    expect(rng.nextUInt64(), 0x06C45D188009454F);
  });

  test('generator is deterministic and matches the server board', () {
    final a = PuzzleGenerator.generate(42, PuzzleSpec.forDifficulty(4));
    final b = PuzzleGenerator.generate(42, PuzzleSpec.forDifficulty(4));
    expect(a.toLists(), b.toLists());
    expect(a.toLists(), serverSeed42Difficulty4);
  });

  test('generated levels are solvable', () {
    for (var level = 1; level <= 60; level += 7) {
      final board = Levels.build(level);
      expect(board.isSolved, isFalse);
      final moves = PuzzleSolver.solve(board)!;
      final replay = board.clone();
      for (final m in moves) {
        replay.applyMove(m.from, m.to);
      }
      expect(replay.isSolved, isTrue);
      expect(replay.progress, 100);
    }
  });

  test('move rules', () {
    final s = PuzzleState([
      [0, 1],
      [1, 0],
      [],
    ], capacity: 2, colorCount: 2);
    expect(s.checkMove(2, 0), MoveCheck.sourceEmpty);
    expect(s.checkMove(0, 1), MoveCheck.targetFull);
    s.applyMove(0, 2);
    expect(s.checkMove(1, 2), MoveCheck.colorMismatch);
    s.applyMove(1, 0);
    s.applyMove(2, 1);
    expect(s.isSolved, isTrue);
  });
}

/// Produced by the C# engine: PuzzleGenerator.Generate(42, PuzzleSpec.ForDifficulty(4)).
const serverSeed42Difficulty4 = <List<int>>[
  [5, 2, 4, 0],
  [1, 4, 4, 5],
  [2, 1, 1, 3],
  [5, 3, 3, 1],
  [4, 0, 0, 2],
  [2, 5, 0, 3],
  [],
  [],
];
