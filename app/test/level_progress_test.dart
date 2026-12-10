import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sort_lab/core/providers.dart';
import 'package:sort_lab/core/storage/local_storage.dart';
import 'package:sort_lab/features/single_player/level_select_screen.dart';
import 'package:sort_lab/game_engine/level_pars.dart';
import 'package:sort_lab/game_engine/level_stars.dart';
import 'package:sort_lab/game_engine/puzzle_generator.dart';

void main() {
  testWidgets('level list updates while levels are played via "Next level"', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorage.open();
    await tester.pumpWidget(ProviderScope(
      overrides: [localStorageProvider.overrideWithValue(storage)],
      child: const MaterialApp(home: LevelSelectScreen()),
    ));
    expect(find.text('0 of ${Levels.count} solved'), findsOneWidget);

    // Levels 1, 2 and 3 solved one after another (the list never got a "returned" callback).
    await storage.saveCompletion(1, moves: 12, timeMs: 9000, stars: 3);
    await storage.saveCompletion(2, moves: 20, timeMs: 9000, stars: 2);
    await storage.saveCompletion(3, moves: 30, timeMs: 9000, stars: 1);
    await tester.pump();

    expect(find.text('3 of ${Levels.count} solved'), findsOneWidget);
    expect(find.text('6 / ${Levels.count * 3}'), findsOneWidget);
    expect(storage.highestUnlockedLevel, 4);
  });

  test('best stars are kept; a worse replay does not lower them', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorage.open();
    await storage.saveCompletion(5, moves: 10, timeMs: 5000, stars: 3);
    await storage.saveCompletion(5, moves: 30, timeMs: 9000, stars: 1);
    expect(storage.record(5)!.stars, 3);
    expect(storage.record(5)!.bestMoves, 10);
  });

  test('star rules and par table', () {
    expect(levelPars.length, Levels.count);
    expect(LevelStars.rate(moves: 12, par: 12), 3);
    expect(LevelStars.rate(moves: 12, par: 12, usedExtraTube: true), 2);
    expect(LevelStars.rate(moves: 18, par: 12), 2);
    expect(LevelStars.rate(moves: 19, par: 12), 1);
    // The table matches the generator (spot check): par is reachable for level 1.
    expect(LevelStars.computePar(Levels.build(1), seed: 1, runs: 30), levelPars[0]);
  });
}
