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

    final tubes = find.byType(GestureDetector);
    // Pick from tube 0, put it back, pick again, move to the empty tube 2.
    await tester.tap(tubes.at(0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(tubes.at(0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(tubes.at(0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(tubes.at(2));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16)); // every frame of the flight
    }
    await tester.pump(const Duration(seconds: 1));
    expect(moves, 1);
    expect(board.tube(2), [1]);
    expect(tester.takeException(), isNull);
  });
}
