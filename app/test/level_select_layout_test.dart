// Narrow phone + large system font: the level list must not overflow or clip the Continue button.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sort_lab/core/fx/game_fx.dart';
import 'package:sort_lab/core/providers.dart';
import 'package:sort_lab/core/storage/local_storage.dart';
import 'package:sort_lab/features/single_player/level_select_screen.dart';
import 'package:sort_lab/ui/neon.dart';

void main() {
  setUpAll(() {
    GameFx.instance.sound.value = false;
    GameFx.instance.haptics.value = false;
  });

  for (final scale in [1.0, 1.3, 1.6]) {
    testWidgets('level list fits at 320dp, text x$scale', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'levels.unlocked': 5});
      final storage = await LocalStorage.open();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [localStorageProvider.overrideWithValue(storage)],
          child: MaterialApp(
            theme: Neon.theme(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const LevelSelectScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Continue'), findsOneWidget);
      final btn = tester.getRect(find.byType(GlowButton));
      final label = tester.getRect(find.text('Continue'));
      expect(label.left, greaterThan(btn.left + 8)); // clear of the rounded end
      expect(label.right, lessThan(btn.right - 8));
    });
  }
}
