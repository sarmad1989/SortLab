import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../game_engine/puzzle_generator.dart';
import '../../game_engine/puzzle_solver.dart';
import '../../game_engine/puzzle_state.dart';
import '../../widgets/board_view.dart';
import '../multiplayer/models.dart';

class SinglePlayerScreen extends ConsumerStatefulWidget {
  const SinglePlayerScreen({super.key, required this.level});
  final int level;

  @override
  ConsumerState<SinglePlayerScreen> createState() => _SinglePlayerScreenState();
}

class _SinglePlayerScreenState extends ConsumerState<SinglePlayerScreen> {
  late PuzzleState _board;
  final _history = <Move>[];
  final _watch = Stopwatch();
  Timer? _ticker;
  bool _solved = false;

  @override
  void initState() {
    super.initState();
    _restart();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted && !_solved) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _restart() {
    _board = Levels.build(widget.level);
    _history.clear();
    _solved = false;
    _watch
      ..reset()
      ..start();
  }

  bool _move(int from, int to) {
    if (_solved || _board.checkMove(from, to) != MoveCheck.ok) return false;
    setState(() {
      _board.applyMove(from, to);
      _history.add(Move(from, to));
    });
    if (_board.isSolved) _onSolved();
    return true;
  }

  void _undo() {
    if (_history.isEmpty || _solved) return;
    setState(() {
      final m = _history.removeLast();
      _board.forceMove(m.to, m.from);
    });
  }

  void _hint() {
    final solution = PuzzleSolver.solve(_board);
    if (solution == null || solution.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No solution from here. Try undo or restart.')));
      return;
    }
    final m = solution.first;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Try tube ${m.from + 1} → tube ${m.to + 1}')));
  }

  Future<void> _onSolved() async {
    _watch.stop();
    setState(() => _solved = true);
    final timeMs = _watch.elapsedMilliseconds;
    await ref.read(localStorageProvider).saveCompletion(widget.level, moves: _history.length, timeMs: timeMs);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Solved! 🎉'),
        content: Text('Level ${widget.level}\nTime ${formatMs(timeMs)} · ${_history.length} moves'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.share),
            label: const Text('Challenge a friend'),
            onPressed: () => SharePlus.instance.share(ShareParams(
              text: '🏆 You\'ve been challenged!\n'
                  'I solved Sort Lab level ${widget.level} in ${formatMs(timeMs)} with ${_history.length} moves. '
                  'Beat my time!',
            )),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(this.context);
            },
            child: const Text('Levels'),
          ),
          if (widget.level < Levels.count)
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.pushReplacement(
                  this.context,
                  MaterialPageRoute(builder: (_) => SinglePlayerScreen(level: widget.level + 1)),
                );
              },
              child: const Text('Next'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Level ${widget.level}'),
        actions: [
          IconButton(tooltip: 'Hint', icon: const Icon(Icons.lightbulb_outline), onPressed: _solved ? null : _hint),
          IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo), onPressed: _history.isEmpty || _solved ? null : _undo),
          IconButton(tooltip: 'Restart', icon: const Icon(Icons.refresh), onPressed: () => setState(_restart)),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('⏱ ${formatMs(_watch.elapsedMilliseconds)}', style: Theme.of(context).textTheme.titleMedium),
                  Text('Moves ${_history.length}', style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            ),
            Expanded(child: BoardView(board: _board, onMove: _move, enabled: !_solved)),
          ],
        ),
      ),
    );
  }
}
