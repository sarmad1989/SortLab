// Plays a pick, a move and a put-back through every animation frame: no exceptions, ball lands.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sort_lab/core/fx/game_fx.dart';
import 'package:sort_lab/game_engine/puzzle_state.dart';
import 'package:sort_lab/widgets/board_view.dart';

void main() {
  setUpAll(() {
    GameFx.instance.sound.value = false;
    GameFx.instance.haptics.value = false;
  });

  testWidgets('pick, fly and land a ball', (tester) async {
    final board = PuzzleState([
      [0, 1],
      [1, 0],
      [],
    ], capacity: 2, colorCount: 2);
    var moves = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => BoardView(
            board: board,
            onMove: (from, to) {
              setState(() => board.applyMove(from, to));
              moves++;
              return true;
            },
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2)); // intro done

    Finder tube(int i) => find.byKey(ValueKey('tube-$i'));
    // Pick from tube 0, put it back, pick again, move to the empty tube 2.
    await tester.tap(tube(0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(tube(0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(tube(0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(tube(2));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16)); // every frame of the flight
    }
    await tester.pump(const Duration(seconds: 1));
    expect(moves, 1);
    expect(board.tube(2), [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fast play: catch a ball mid-air and overlap flights', (tester) async {
    final board = PuzzleState([
      [0, 1],
      [1, 0],
      [],
      [],
    ], capacity: 2, colorCount: 2);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => BoardView(
            board: board,
            onMove: (from, to) {
              setState(() => board.applyMove(from, to));
              return true;
            },
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    Finder tube(int i) => find.byKey(ValueKey('tube-$i'));
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await tester.tap(tube(0)); // pick
    await frames(4); // tap the target before the lift finished
    await tester.tap(tube(2)); // ball flies 0 → 2
    await frames(8);
    await tester.tap(tube(2)); // catch it while it is still flying in
    await frames(3);
    await tester.tap(tube(3)); // and send it on to 3
    await frames(3);
    await tester.tap(tube(1)); // second ball while the first is still in the air
    await frames(2);
    await tester.tap(tube(0)); // 1 → 0 completes tube 0
    await frames(60);
    await tester.pump(const Duration(seconds: 2));

    expect(board.tube(3), [1]);
    expect(board.tube(0), [0, 0]);
    expect(board.tube(2), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('taps in the same frame, between tubes, or with a sliding finger all count', (tester) async {
    // Like a battle: every move hands the board a new PuzzleState on the next frame.
    var board = PuzzleState([
      [0, 1],
      [1, 0],
      [],
      [],
    ], capacity: 2, colorCount: 2);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => BoardView(
            board: board,
            onMove: (from, to) {
              setState(() => board = board.clone()..applyMove(from, to));
              return true;
            },
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    Finder tube(int i) => find.byKey(ValueKey('tube-$i'));

    // Pick tube 0 by touching the gap just right of it.
    final r0 = tester.getRect(tube(0));
    await tester.tapAt(Offset(r0.right + 1, r0.center.dy));
    // Drop into tube 2 with a finger that slides 30 px (a normal tap would be cancelled).
    final g = await tester.startGesture(tester.getCenter(tube(2)));
    await g.moveBy(const Offset(30, 0));
    await g.up();
    // Next pick + drop before any frame: checked against the new board, not the old one.
    await tester.tap(tube(1));
    await tester.tap(tube(3));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(seconds: 1));

    expect(board.tube(2), [1]);
    expect(board.tube(3), [0]);
    expect(board.tube(0), [0]);
    expect(board.tube(1), [1]);
    expect(tester.takeException(), isNull);
  });
}
