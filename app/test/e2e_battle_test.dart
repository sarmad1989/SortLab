// End-to-end test of the real client stack against a running server.
// Skipped unless SORTLAB_E2E=1. Run with the server up:
//   SORTLAB_E2E=1 flutter test test/e2e_battle_test.dart --dart-define=SORTLAB_API=http://localhost:5087
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sort_lab/core/providers.dart';
import 'package:sort_lab/features/multiplayer/battle_controller.dart';
import 'package:sort_lab/features/multiplayer/models.dart';
import 'package:sort_lab/features/social/social_models.dart';
import 'package:sort_lab/game_engine/puzzle_solver.dart';
import 'package:sort_lab/game_engine/puzzle_state.dart';

Future<void> waitFor(ProviderContainer c, bool Function(BattleState) cond, {int seconds = 30}) async {
  final deadline = DateTime.now().add(Duration(seconds: seconds));
  while (!cond(c.read(battleProvider))) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Timed out; state=${c.read(battleProvider).phase} msg=${c.read(battleProvider).message}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<ProviderContainer> newPlayer() async {
  FlutterSecureStorage.setMockInitialValues({}); // fresh keystore => new guest
  SharedPreferences.setMockInitialValues({}); // cosmetics cache
  final c = ProviderContainer();
  c.listen(battleProvider, (_, _) {}); // keep the controller alive
  await c.read(authProvider).ensureSession();
  return c;
}

void main() {
  final enabled = Platform.environment['SORTLAB_E2E'] == '1';

  test('two app clients play a global 1v1 through the real server', () async {
    final alice = await newPlayer();
    final bob = await newPlayer();
    expect(alice.read(authProvider).current!.playerId, isNot(bob.read(authProvider).current!.playerId));

    await alice.read(battleProvider.notifier).quickMatch(MatchType.oneVsOne);
    await bob.read(battleProvider.notifier).quickMatch(MatchType.oneVsOne);
    expect(alice.read(battleProvider).message, isNull);

    await waitFor(alice, (s) => s.phase == BattlePhase.playing);
    await waitFor(bob, (s) => s.phase == BattlePhase.playing);
    expect(alice.read(battleProvider).board!.toLists(), bob.read(battleProvider).board!.toLists());

    // Bob tries an illegal move: the client refuses locally, nothing is sent.
    final bobBoard = bob.read(battleProvider).board!;
    final emptyTube = bobBoard.tubeCount - 1;
    expect(bob.read(battleProvider.notifier).move(emptyTube, 0), isFalse);

    // Alice solves at a human pace (server rate limit + plausibility checks).
    final solution = PuzzleSolver.solve(alice.read(battleProvider).board!)!;
    for (final m in solution) {
      expect(alice.read(battleProvider.notifier).move(m.from, m.to), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await waitFor(alice, (s) => s.finished);

    // Bob sees Alice's live mini board in fog mode: fill levels, hidden colours, no copyable moves.
    final aliceId = alice.read(authProvider).current!.playerId;
    final aliceForBob = bob.read(battleProvider).players.firstWhere((p) => p.playerId == aliceId);
    expect(aliceForBob.fog, isNotNull);
    expect(aliceForBob.fog!.length, bobBoard.tubeCount);

    // Bob sees Alice's live progress and finish.
    await waitFor(bob, (s) => s.players.any((p) => p.playerId != bob.read(authProvider).current!.playerId && p.status == 'finished'));

    // Simulate a reconnect for Bob: resync must return the authoritative board.
    await bob.read(battleProvider.notifier).resync();
    expect(bob.read(battleProvider).board!.toLists(), bobBoard.toLists());

    await bob.read(battleProvider.notifier).leave();
    await waitFor(alice, (s) => s.phase == BattlePhase.completed);

    final result = alice.read(battleProvider).result!;
    expect(result.winnerPlayerId, alice.read(authProvider).current!.playerId);
    expect(result.results.first.coins, 50);
    await waitFor(alice, (s) => s.reward != null);
    expect(alice.read(battleProvider).reward!.coins, 50);

    final profile = await alice.read(profileProvider.future);
    expect(profile.totalWins, 1);

    // Engagement: daily gift, level progress, missions.
    final s1 = await alice.read(summaryProvider.future);
    expect(s1.missions, hasLength(3));
    expect(s1.achievements, contains('first_win'));
    final daily = await alice.read(apiProvider).post('/me/daily/claim') as Map;
    expect(daily['coins'], 50);
    await alice.read(apiProvider).post('/me/levels/1/solved', {'moves': 12, 'timeMs': 20000});

    // Rematch: Alice asks from the results screen; Bob gets a live offer and joins the new room.
    final bobRematch = <String>[];
    bob.read(signalRProvider).events.listen((e) {
      if (e.name == 'RematchOffer') bobRematch.add((e.args[0] as Map)['roomCode'] as String);
    });
    await alice.read(battleProvider.notifier).rematch();
    expect(alice.read(battleProvider).phase, BattlePhase.lobby);
    final until = DateTime.now().add(const Duration(seconds: 10));
    while (bobRematch.isEmpty && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(bobRematch.single, alice.read(battleProvider).roomCode);
    await bob.read(battleProvider.notifier).joinRoom(bobRematch.single);
    await waitFor(alice, (s) => s.phase == BattlePhase.countdown || s.phase == BattlePhase.playing);
    await alice.read(battleProvider.notifier).leave();
    await bob.read(battleProvider.notifier).leave();

    // Ad bonus (the rewarded ad itself can't run headless; this checks the server claim path).
    final bonus = await alice.read(apiProvider).post('/rewards/ad-bonus', {'matchId': result.matchId}) as Map;
    expect(bonus['coins'], 50);

    alice.dispose();
    bob.dispose();
  }, skip: enabled ? false : 'set SORTLAB_E2E=1 with the server running', timeout: const Timeout(Duration(minutes: 2)));

  test('friends, live invite push and a tournament attempt through the real server', () async {
    final alice = await newPlayer();
    final bob = await newPlayer();
    final bobEvents = <String>[];
    final bobHub = bob.read(signalRProvider);
    bobHub.events.listen((e) => bobEvents.add(e.name));
    await alice.read(signalRProvider).ensureConnected();
    await bobHub.ensureConnected();

    // Friend request + accept.
    final bobFriends = FriendsData.fromJson(await bob.read(apiProvider).get('/friends'));
    await alice.read(apiProvider).post('/friends/requests', {'friendCode': bobFriends.myFriendCode});
    final incoming = FriendsData.fromJson(await bob.read(apiProvider).get('/friends')).incoming;
    expect(incoming, hasLength(1));
    await bob.read(apiProvider).post('/friends/requests/${incoming.first.requestId}/accept');
    final aliceFriends = FriendsData.fromJson(await alice.read(apiProvider).get('/friends'));
    expect(aliceFriends.friends.single.online, isTrue);

    // Private room + invite pushed to Bob over SignalR.
    await alice.read(battleProvider.notifier).createRoom(MatchType.oneVsOne);
    final matchId = alice.read(battleProvider).matchId!;
    await alice.read(apiProvider).post('/friends/${bob.read(authProvider).current!.playerId}/invite', {'matchId': matchId});
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!bobEvents.contains('FriendInvite') && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(bobEvents, contains('FriendRequestReceived'));
    expect(bobEvents, contains('FriendInvite'));
    await alice.read(battleProvider.notifier).leave();

    // Tournament: start, solve at human pace, submit move list; server replays and ranks.
    final list = (await alice.read(apiProvider).get('/tournaments') as List).map(TournamentSummary.fromJson).toList();
    final daily = list.firstWhere((t) => t.kind == 'daily');
    final start = await alice.read(apiProvider).post('/tournaments/${daily.id}/attempts') as Map;
    final p = PuzzleDto.fromJson(start['puzzle']);
    final moves = PuzzleSolver.solve(PuzzleState(p.tubes, capacity: p.capacity, colorCount: p.colors))!;
    await Future<void>.delayed(Duration(milliseconds: moves.length * 150));
    final res = await alice.read(apiProvider).post('/tournaments/attempts/${start['attemptId']}/submit', {
      'moves': [for (final m in moves) [m.from, m.to]],
    }) as Map;
    expect(res['solved'], isTrue);
    expect(res['newBest'], isTrue);
    expect(MyTournamentResult.fromJson(res['myBest'])!.rank, 1);

    alice.dispose();
    bob.dispose();
  }, skip: enabled ? false : 'set SORTLAB_E2E=1 with the server running', timeout: const Timeout(Duration(minutes: 2)));
}
