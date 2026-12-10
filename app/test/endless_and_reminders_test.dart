import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sort_lab/core/providers.dart';
import 'package:sort_lab/core/reminders/reminder_service.dart';
import 'package:sort_lab/core/storage/local_storage.dart';
import 'package:sort_lab/features/single_player/level_select_screen.dart';
import 'package:sort_lab/game_engine/level_stars.dart';
import 'package:sort_lab/game_engine/puzzle_generator.dart';
import 'package:sort_lab/game_engine/puzzle_solver.dart';

void main() {
  test('endless levels are solvable, deterministic and get harder', () {
    for (final level in [121, 122, 140, 141, 160, 161, 175, 250, 999]) {
      final a = Levels.build(level), b = Levels.build(level);
      expect(a.canonicalKey(), b.canonicalKey(), reason: 'level $level must be the same for everyone');
      expect(PuzzleSolver.solve(a), isNotNull, reason: 'level $level must be solvable');
    }
    // Campaign levels are unchanged (their par table depends on it).
    expect(Levels.specFor(120).colors, 8);
    expect(Levels.specFor(120).capacity, 4);
    // The hardest endless page uses taller tubes.
    expect([for (var l = 161; l <= 180; l++) Levels.specFor(l).capacity].contains(5), isTrue);
  });

  test('endless par is worked out off the main isolate and cached', () async {
    expect(LevelStars.knownPar(130), isNull);
    final par = await LevelStars.parAsync(130);
    expect(par, greaterThan(10));
    expect(LevelStars.knownPar(130), par);
  });

  testWidgets('endless section unlocks after level 120 and grows page by page', (tester) async {
    SharedPreferences.setMockInitialValues({'levels.unlocked': 120});
    final storage = await LocalStorage.open();
    await tester.pumpWidget(ProviderScope(
      overrides: [localStorageProvider.overrideWithValue(storage)],
      child: const MaterialApp(home: LevelSelectScreen()),
    ));
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Solve level 120 to unlock'), 400, scrollable: list);

    await storage.saveCompletion(120, moves: 30, timeMs: 60000, stars: 2);
    for (var l = 121; l <= 125; l++) {
      await storage.saveCompletion(l, moves: 40, timeMs: 60000, stars: 1);
    }
    await tester.pump();
    await tester.scrollUntilVisible(find.text('5 solved'), 400, scrollable: list);
    expect(storage.highestUnlockedLevel, 126);
  });

  test('reminders are planned for the next evenings, personalised', () async {
    SharedPreferences.setMockInitialValues({'levels.unlocked': 12});
    final storage = await LocalStorage.open();
    final now = DateTime(2026, 12, 10, 21, 30);
    final plan = ReminderService.plan(storage, now);

    expect(plan.map((r) => r.id), [101, 102, 103, 107]);
    expect(plan.first.at, DateTime(2026, 12, 11, 19)); // tomorrow evening, not tonight
    expect(plan.last.at, DateTime(2026, 12, 17, 19));
    expect(plan.every((r) => r.at.isAfter(now)), isTrue);
    expect(plan[2].title, contains('Level 12'));
    expect(plan[2].body, contains('${LevelStars.knownPar(12)} moves'));
  });
}
