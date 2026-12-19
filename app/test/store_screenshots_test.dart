// Renders Google Play screenshots of the real screens at 1080x1920 (no phone needed).
//   $env:STORE_SHOTS='1'; flutter test test/store_screenshots_test.dart --update-goldens
// Output: test/store_shots/*.png (git-ignored). Then frame them: python tools/make_screenshots.py
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sort_lab/core/auth/guest_auth_service.dart';
import 'package:sort_lab/core/fx/game_fx.dart';
import 'package:sort_lab/core/network/signalr_service.dart';
import 'package:sort_lab/core/providers.dart';
import 'package:sort_lab/core/storage/local_storage.dart';
import 'package:sort_lab/features/engagement/engagement_models.dart';
import 'package:sort_lab/features/engagement/shop_screen.dart';
import 'package:sort_lab/features/home/home_screen.dart';
import 'package:sort_lab/features/multiplayer/battle_controller.dart';
import 'package:sort_lab/features/multiplayer/battle_screen.dart';
import 'package:sort_lab/features/multiplayer/models.dart';
import 'package:sort_lab/features/single_player/level_select_screen.dart';
import 'package:sort_lab/features/single_player/single_player_screen.dart';
import 'package:sort_lab/features/social/social_models.dart';
import 'package:sort_lab/game_engine/puzzle_generator.dart';
import 'package:sort_lab/game_engine/puzzle_solver.dart';
import 'package:sort_lab/game_engine/puzzle_state.dart';
import 'package:sort_lab/ui/neon.dart';

class _FakeAuth extends GuestAuthService {
  @override
  AuthSession? get current => AuthSession(
      playerId: 'me', displayName: 'Sarmad', accessToken: 'x', refreshToken: 'x', expiresAt: DateTime.now().add(const Duration(hours: 1)));
}

class _FakeBattle extends BattleController {
  _FakeBattle(this._state);
  final BattleState _state;
  @override
  BattleState build() => _state;
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      if (File(f).existsSync()) loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }

  const segoe = [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf', r'C:\Windows\Fonts\seguisb.ttf'];
  await load('Roboto', segoe);
  // Text with no family (e.g. button labels) uses the test default font, which draws boxes.
  await load('FlutterTest', segoe);
  await load('Ahem', segoe);
  await load('MaterialIcons', [r'D:\dev\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf']);
  await load('Emoji', [r'C:\Windows\Fonts\seguiemj.ttf']);
}

/// The app theme with explicit fonts (tests don't pick up platform default fonts everywhere).
ThemeData _theme() {
  final t = Neon.theme();
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
    filledButtonTheme: FilledButtonThemeData(
      style: t.filledButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w800)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: t.outlinedButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700)),
      ),
    ),
    appBarTheme: t.appBarTheme.copyWith(
      titleTextStyle: t.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji']),
    ),
  );
}

PuzzleState _midGame(int seed, int difficulty, double fraction) {
  final b = PuzzleGenerator.generate(seed, PuzzleSpec.forDifficulty(difficulty));
  final s = PuzzleSolver.solve(b)!;
  for (final m in s.take((s.length * fraction).round())) {
    b.applyMove(m.from, m.to);
  }
  return b;
}

List<List<int>> _fog(PuzzleState b) => [
      for (var i = 0; i < b.tubeCount; i++)
        b.isTubeComplete(i) ? b.tube(i).toList() : List.filled(b.tube(i).length, -1),
    ];

Summary _summary() => Summary(
      level: 7,
      xp: 2450,
      xpLevelStart: 2100,
      xpNextLevel: 2800,
      rating: 1286,
      league: League('Gold', 1250, 1400),
      coins: 1250,
      daily: DailyStatus(streak: 3, canClaim: true, dayIndex: 3, rewards: const [50, 75, 100, 150, 200, 250, 500]),
      missions: [
        Mission(code: 'win_battles', title: 'Win 2 battles', target: 2, progress: 2, coins: 100, xp: 50, claimed: false),
        Mission(code: 'solve_levels', title: 'Solve 5 levels', target: 5, progress: 3, coins: 60, xp: 30, claimed: false),
        Mission(code: 'tournament', title: "Play today's Daily Challenge", target: 1, progress: 1, coins: 50, xp: 25, claimed: true),
      ],
      achievements: const ['first_win'],
      ball: 'ball_neon',
      tube: 'tube_glass',
      background: 'bg_aurora',
    );

void main() {
  final enabled = Platform.environment['STORE_SHOTS'] == '1';
  final small = Platform.environment['SHOT_SMALL'] == '1';

  setUpAll(() async {
    if (enabled) await _loadFonts();
    GameFx.instance.sound.value = false; // no audio plugin in tests
    GameFx.instance.haptics.value = false;
  });

  Future<void> shoot(WidgetTester tester, String name, Widget screen, List<Override> overrides,
      {Future<void> Function()? after}) async {
    // SHOT_SMALL=1: a small 320 x 640 dp phone with large text, for checking layouts.
    tester.view.physicalSize = small ? const Size(720, 1440) : const Size(1080, 1920);
    tester.view.devicePixelRatio = small ? 2.25 : 2.625;
    if (small) tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final ctx = tester.binding.rootElement;
      if (ctx != null) await precacheImage(const AssetImage('assets/images/logo.png'), ctx);
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [authProvider.overrideWithValue(_FakeAuth()), ...overrides],
      child: MaterialApp(
        theme: _theme(),
        debugShowCheckedModeBanner: false,
        builder: (context, child) => DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Roboto', fontFamilyFallback: ['Emoji']),
          child: child!,
        ),
        home: screen,
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300))); // decode images
    await tester.pump(const Duration(milliseconds: 1600)); // intros finished
    if (after != null) await after();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(small ? 'store_shots/small/$name.png' : 'store_shots/$name.png'));
  }

  testWidgets('home', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorage.open();
    await shoot(tester, '01-home', const HomeScreen(), [
      localStorageProvider.overrideWithValue(storage),
      profileProvider.overrideWith((ref) async => PlayerProfile(
          playerId: 'me', displayName: 'Sarmad', coins: 1250, totalXp: 900, totalMatches: 31, totalWins: 22, rating: 1186, accountType: 'guest')),
      friendsProvider.overrideWith((ref) async => FriendsData(myFriendCode: 'K7PX2QMA', friends: [], incoming: [], outgoing: [])),
      summaryProvider.overrideWith((ref) async => _summary()),
    ]);
  }, skip: !enabled);

  testWidgets('shop', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorage.open();
    ShopItem item(String id, String kind, String name, int price, {bool owned = false, bool equipped = false, int level = 1}) =>
        ShopItem(id: id, kind: kind, name: name, price: price, minLevel: level, owned: owned, equipped: equipped);
    await shoot(tester, '06-shop', const ShopScreen(), [
      localStorageProvider.overrideWithValue(storage),
      summaryProvider.overrideWith((ref) async => _summary()),
      shopProvider.overrideWith((ref) async => [
            item('ball_neon', 'ball', 'Neon gems', 0, owned: true),
            item('ball_candy', 'ball', 'Candy', 300, owned: true, equipped: true),
            item('ball_planet', 'ball', 'Planets', 600, level: 3),
            item('ball_emoji', 'ball', 'Emoji faces', 900, level: 5),
          ]),
    ]);
  }, skip: !enabled);

  testWidgets('level', (tester) async {
    SharedPreferences.setMockInitialValues({'levels.unlocked': 38});
    final storage = await LocalStorage.open();
    await shoot(tester, '02-level', const SinglePlayerScreen(level: 37), [localStorageProvider.overrideWithValue(storage)],
        after: () async {
      // Lift a ball so the hover glow shows.
      await tester.tap(find.byKey(const ValueKey('tube-1')), warnIfMissed: false);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 20)); // let the lift animation run frame by frame
      }
    });
  }, skip: !enabled);

  testWidgets('levels', (tester) async {
    SharedPreferences.setMockInitialValues({
      'levels.unlocked': 24,
      for (var l = 1; l < 24; l++) ...{'levels.$l.moves': 20, 'levels.$l.time': 60000, 'levels.$l.stars': l % 5 == 2 ? 2 : 3},
    });
    final storage = await LocalStorage.open();
    await shoot(tester, '05-levels', const LevelSelectScreen(), [localStorageProvider.overrideWithValue(storage)]);
  }, skip: !enabled);

  testWidgets('win', (tester) async {
    SharedPreferences.setMockInitialValues({'levels.unlocked': 3});
    final storage = await LocalStorage.open();
    await shoot(tester, '07-win', const SinglePlayerScreen(level: 3), [localStorageProvider.overrideWithValue(storage)],
        after: () async {
      // Play the level through to the win card.
      for (final m in PuzzleSolver.solve(Levels.build(3))!) {
        await tester.tap(find.byKey(ValueKey('tube-${m.from}')), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(ValueKey('tube-${m.to}')), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 600));
        // Real time passes between moves so the win card shows a believable solve time.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1700)));
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1500)));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    });
  }, skip: !enabled);

  testWidgets('battle', (tester) async {
    final mine = _midGame(7, 3, 0.75);
    final zara = _midGame(7, 3, 0.45);
    final now = DateTime.now().toUtc();
    final state = BattleState(
      phase: BattlePhase.playing,
      matchType: MatchType.oneVsOne,
      matchId: 'm1',
      maxPlayers: 2,
      board: mine,
      moves: 21,
      progress: mine.progress,
      endsAt: now.add(const Duration(seconds: 52)),
      hubStatus: HubStatus.connected,
      players: [
        PlayerSummary(playerId: 'me', displayName: 'Sarmad', position: 1, connected: true, status: 'playing', progress: mine.progress, moves: 21),
        PlayerSummary(
            playerId: 'zara', displayName: 'Zara', position: 2, connected: true, status: 'playing', progress: zara.progress, moves: 14, fog: _fog(zara)),
      ],
    );
    await shoot(tester, '03-battle', const BattleScreen(), [battleProvider.overrideWith(() => _FakeBattle(state))]);
  }, skip: !enabled);
}
