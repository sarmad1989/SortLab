import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game_engine/puzzle_state.dart';

const ballColors = <Color>[
  Color(0xFFE53935), // red
  Color(0xFF1E88E5), // blue
  Color(0xFF43A047), // green
  Color(0xFFFDD835), // yellow
  Color(0xFF8E24AA), // purple
  Color(0xFFFB8C00), // orange
  Color(0xFF00ACC1), // cyan
  Color(0xFFEC407A), // pink
];

/// Tap a tube to pick up its top ball, tap another to drop it.
/// Stateless about rules: calls [onMove] and lets the caller decide.
class BoardView extends StatefulWidget {
  const BoardView({super.key, required this.board, required this.onMove, this.enabled = true});

  final PuzzleState board;
  /// Returns true if the move was accepted.
  final bool Function(int from, int to) onMove;
  final bool enabled;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  int? _selected;
  int? _shake;

  @override
  void didUpdateWidget(covariant BoardView old) {
    super.didUpdateWidget(old);
    final sel = _selected;
    if (!widget.enabled || (sel != null && (sel >= widget.board.tubeCount || widget.board.tube(sel).isEmpty))) {
      _selected = null;
    }
  }

  void _tap(int i) {
    if (!widget.enabled) return;
    final sel = _selected;
    setState(() {
      if (sel == null) {
        if (widget.board.tube(i).isNotEmpty && !widget.board.isTubeComplete(i)) _selected = i;
      } else if (sel == i) {
        _selected = null;
      } else if (widget.onMove(sel, i)) {
        _selected = null;
      } else if (widget.board.tube(i).isNotEmpty && !widget.board.isTubeComplete(i)) {
        _selected = i; // switch selection instead of failing silently
      } else {
        _shake = i;
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) setState(() => _shake = null);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    return LayoutBuilder(builder: (context, c) {
      final perRow = board.tubeCount <= 6 ? board.tubeCount : (board.tubeCount / 2).ceil();
      final rows = (board.tubeCount / perRow).ceil();
      final tubeWidth = math.min(64.0, (c.maxWidth - 16) / perRow - 12);
      final ball = tubeWidth - 10;
      final tubeHeight = ball * board.capacity + 28;
      final maxHeight = c.maxHeight.isFinite ? c.maxHeight : double.infinity;
      final scale = math.min(1.0, maxHeight / (rows * (tubeHeight + 24)));

      return Center(
        child: Transform.scale(
          scale: scale,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 24,
            children: [
              for (var i = 0; i < board.tubeCount; i++)
                _Tube(
                  key: ValueKey(i),
                  balls: board.tube(i),
                  capacity: board.capacity,
                  width: tubeWidth,
                  height: tubeHeight,
                  ball: ball,
                  selected: _selected == i,
                  complete: board.isTubeComplete(i),
                  shake: _shake == i,
                  onTap: () => _tap(i),
                ),
            ],
          ),
        ),
      );
    });
  }
}

class _Tube extends StatelessWidget {
  const _Tube({
    super.key,
    required this.balls,
    required this.capacity,
    required this.width,
    required this.height,
    required this.ball,
    required this.selected,
    required this.complete,
    required this.shake,
    required this.onTap,
  });

  final List<int> balls;
  final int capacity;
  final double width;
  final double height;
  final double ball;
  final bool selected;
  final bool complete;
  final bool shake;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final borderColor = complete
        ? Colors.green
        : selected
            ? scheme.primary
            : scheme.outline;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 80),
        offset: shake ? const Offset(0.08, 0) : Offset.zero,
        child: SizedBox(
          width: width,
          height: height + ball * 0.6,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  border: Border.all(color: borderColor, width: selected || complete ? 3 : 2),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(width / 2), top: const Radius.circular(6)),
                ),
              ),
              Positioned(
                bottom: 6,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = balls.length - 1; i >= 0; i--)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        margin: EdgeInsets.only(top: 2, bottom: selected && i == balls.length - 1 ? ball * 0.6 + 2 : 0),
                        width: ball,
                        height: ball - 2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(-0.35, -0.35),
                            colors: [Color.lerp(ballColors[balls[i] % ballColors.length], Colors.white, 0.35)!, ballColors[balls[i] % ballColors.length]],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
