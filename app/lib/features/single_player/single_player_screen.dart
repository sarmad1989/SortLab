import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../game_engine/puzzle_generator.dart';
import '../../game_engine/puzzle_solver.dart';
import '../../game_engine/puzzle_state.dart';
import '../../ui/neon.dart';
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
  int _restarts = 0;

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
    _restarts++;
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
    final msg = solution == null || solution.isEmpty
        ? 'No solution from here. Try undo or restart.'
        : 'Try tube ${solution.first.from + 1} → tube ${solution.first.to + 1}';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _onSolved() async {
    _watch.stop();
    setState(() => _solved = true);
    final timeMs = _watch.elapsedMilliseconds;
    final moves = _history.length;
    final prev = ref.read(localStorageProvider).record(widget.level);
    final newBest = prev == null || timeMs < prev.bestTimeMs;
    await ref.read(localStorageProvider).saveCompletion(widget.level, moves: moves, timeMs: timeMs);
    // Counts towards daily missions and level achievements (fire and forget; works offline too).
    ref
        .read(apiProvider)
        .post('/me/levels/${widget.level}/solved', {'moves': moves, 'timeMs': timeMs})
        .then((_) => ref.invalidate(summaryProvider), onError: (_) {});
    // Let the ball land and the confetti fall before the card appears.
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    if (!mounted) return;

    final next = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 450),
      transitionBuilder: (c, a, _, child) => ScaleTransition(
        scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
        child: FadeTransition(opacity: a, child: child),
      ),
      pageBuilder: (c, _, _) => _WinCard(
        level: widget.level,
        timeMs: timeMs,
        moves: moves,
        newBest: newBest,
        hasNext: widget.level < Levels.count,
        onShare: () => SharePlus.instance.share(
          ShareParams(
            text:
                '🏆 You\'ve been challenged!\nI solved Sort Lab level ${widget.level} in ${formatMs(timeMs)} '
                'with $moves moves. Beat my time!',
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (next == true) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => SinglePlayerScreen(level: widget.level + 1)));
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Level ${widget.level}')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  StatPill(icon: Icons.timer_rounded, value: formatMs(_watch.elapsedMilliseconds)),
                  StatPill(icon: Icons.swap_vert_rounded, value: '${_history.length}', color: Neon.lime),
                ],
              ),
            ),
            Expanded(
              child: BoardView(board: _board, onMove: _move, enabled: !_solved, introKey: '${widget.level}-$_restarts'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _RoundAction(icon: Icons.lightbulb_rounded, label: 'Hint', color: Neon.amber, onTap: _solved ? null : _hint),
                  _RoundAction(
                    icon: Icons.undo_rounded,
                    label: 'Undo',
                    color: Neon.cyan,
                    onTap: _history.isEmpty || _solved ? null : _undo,
                  ),
                  _RoundAction(icon: Icons.refresh_rounded, label: 'Restart', color: Neon.pink, onTap: () => setState(_restart)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.4 : 1,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassCard(
            radius: 999,
            padding: const EdgeInsets.all(14),
            glow: onTap == null ? null : color,
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: Neon.textDim, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

class _WinCard extends StatelessWidget {
  const _WinCard({
    required this.level,
    required this.timeMs,
    required this.moves,
    required this.newBest,
    required this.hasNext,
    required this.onShare,
  });
  final int level, timeMs, moves;
  final bool newBest, hasNext;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            GlassCard(
              glow: Neon.violet,
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🏆', style: TextStyle(fontSize: 64)),
                  GradientText('Level $level solved!', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
                  if (newBest)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(gradient: Neon.goldGradient, borderRadius: BorderRadius.circular(99)),
                        child: const Text(
                          'NEW BEST',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1.2, color: Colors.black),
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StatPill(icon: Icons.timer_rounded, value: formatMs(timeMs)),
                      const SizedBox(width: 10),
                      StatPill(icon: Icons.swap_vert_rounded, value: '$moves moves', color: Neon.lime),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (hasNext) ...[
                    GlowButton(label: 'Next level', icon: Icons.arrow_forward_rounded, onPressed: () => Navigator.pop(context, true)),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onShare,
                          icon: const Icon(Icons.share_rounded),
                          label: const Text('Challenge'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.pop(context, false),
                          icon: const Icon(Icons.grid_view_rounded),
                          label: const Text('Levels'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Close (X): back to the level list, same as "Levels".
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
                onPressed: () => Navigator.pop(context, false),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
