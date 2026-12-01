import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/fx/game_fx.dart';
import '../game_engine/puzzle_state.dart';
import '../ui/effects.dart';
import '../ui/neon.dart';

/// Ball colours, shared with any screen that needs to show a ball.
List<Color> get ballColors => Neon.balls;

/// The animated puzzle board.
///
/// Tap a tube to lift its top ball, tap another to send it there: the ball flies in an arc and
/// drops in with a bounce. Wrong moves shake the tube. Completing a tube bursts sparkles; solving
/// the board rains confetti. Rules are decided by the caller through [onMove].
class BoardView extends StatefulWidget {
  const BoardView({super.key, required this.board, required this.onMove, this.enabled = true});

  final PuzzleState board;

  /// Returns true if the move was accepted (the caller updates [board]).
  final bool Function(int from, int to) onMove;
  final bool enabled;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _Flight {
  _Flight(this.from, this.to, this.fromSlot, this.toSlot, this.color);
  final int from, to, fromSlot, toSlot;
  final Color color;
}

class _Burst {
  _Burst(this.controller, this.tube, this.color);
  final AnimationController controller;
  final int tube;
  final Color color;
}

class _Geo {
  _Geo(this.tubeW, this.ball, this.ballGap, this.bottomPad, this.tubeH, this.lift, this.origins);
  final double tubeW, ball, ballGap, bottomPad, tubeH, lift;
  final List<Offset> origins; // top-left of each tube body

  Offset slot(int tube, int k) =>
      Offset(origins[tube].dx + tubeW / 2, origins[tube].dy + tubeH - bottomPad - ball / 2 - k * (ball + ballGap));
  Offset liftPos(int tube) => Offset(origins[tube].dx + tubeW / 2, origins[tube].dy - lift * 0.5);
  Offset rim(int tube) => Offset(origins[tube].dx + tubeW / 2, origins[tube].dy);

  static _Geo compute(Size size, int n, int capacity) {
    final perRow = n <= 6 ? n : (n / 2).ceil();
    final rows = (n / perRow).ceil();
    const gapRatio = 0.38;
    var tubeW = math.min(78.0, (size.width - 24) / (perRow + (perRow - 1) * gapRatio));

    double heightFor(double w) {
      final ball = w * 0.74, gap = w * 0.06;
      final tubeH = capacity * ball + (capacity - 1) * gap + w * 0.13 + w * 0.32;
      final lift = ball * 1.35;
      return rows * (lift + tubeH) + (rows - 1) * w * 0.3;
    }

    final h = heightFor(tubeW);
    if (h > size.height) tubeW *= size.height / h;

    final ball = tubeW * 0.74, ballGap = tubeW * 0.06, bottomPad = tubeW * 0.13;
    final tubeH = capacity * ball + (capacity - 1) * ballGap + bottomPad + tubeW * 0.32;
    final lift = ball * 1.35;
    final gap = tubeW * gapRatio;
    final totalH = rows * (lift + tubeH) + (rows - 1) * tubeW * 0.3;
    final top = (size.height - totalH) / 2;

    final origins = <Offset>[];
    for (var i = 0; i < n; i++) {
      final r = i ~/ perRow, c = i % perRow;
      final inRow = r == rows - 1 ? n - perRow * r : perRow;
      final rowW = inRow * tubeW + (inRow - 1) * gap;
      origins.add(Offset((size.width - rowW) / 2 + c * (tubeW + gap), top + r * (lift + tubeH + tubeW * 0.3) + lift));
    }
    return _Geo(tubeW, ball, ballGap, bottomPad, tubeH, lift, origins);
  }
}

class _BoardViewState extends State<BoardView> with TickerProviderStateMixin {
  int? _selected;
  _Flight? _fly;
  late final AnimationController _flight = AnimationController(vsync: this, duration: const Duration(milliseconds: 360))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _land();
    });
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  int? _shakeTube;
  final List<_Burst> _bursts = [];
  late final AnimationController _confetti = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _celebrated = false;

  @override
  void didUpdateWidget(covariant BoardView old) {
    super.didUpdateWidget(old);
    final b = widget.board;
    if (!b.isSolved) _celebrated = false; // new level / restart / undo
    final sel = _selected;
    if (!widget.enabled || (sel != null && (sel >= b.tubeCount || b.tube(sel).isEmpty))) _selected = null;
  }

  @override
  void dispose() {
    _flight.dispose();
    _shake.dispose();
    _confetti.dispose();
    for (final b in _bursts) {
      b.controller.dispose();
    }
    super.dispose();
  }

  bool _canPick(int i) => widget.board.tube(i).isNotEmpty && !widget.board.isTubeComplete(i);

  void _tap(int i) {
    if (!widget.enabled) return;
    final board = widget.board;
    final sel = _selected;

    if (sel == null) {
      if (_canPick(i)) {
        setState(() => _selected = i);
        GameFx.instance.play(Sfx.pick);
      } else if (board.tube(i).isNotEmpty) {
        _shakeIt(i); // complete tube: nothing to pick
      }
      return;
    }
    if (sel == i) {
      setState(() => _selected = null); // put it back
      return;
    }

    final fromSlot = board.tube(sel).length - 1;
    final toSlot = board.tube(i).length;
    final color = Neon.balls[board.tube(sel).last % Neon.balls.length];
    if (board.checkMove(sel, i) == MoveCheck.ok && widget.onMove(sel, i)) {
      if (_fly != null) _land(); // finish the previous flight instantly
      setState(() {
        _fly = _Flight(sel, i, fromSlot, toSlot, color);
        _selected = null;
      });
      _flight.forward(from: 0);
    } else if (_canPick(i)) {
      setState(() => _selected = i); // switch selection instead of failing silently
      GameFx.instance.play(Sfx.pick);
    } else {
      _shakeIt(i);
    }
  }

  void _shakeIt(int i) {
    setState(() => _shakeTube = i);
    _shake.forward(from: 0);
    GameFx.instance.play(Sfx.invalid);
  }

  void _land() {
    final fly = _fly;
    if (fly == null || !mounted) return;
    setState(() => _fly = null);
    GameFx.instance.play(Sfx.drop);
    // The caller's board may update on the next frame (online play), so check after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final b = widget.board;
      if (b.isSolved && !_celebrated) {
        _celebrated = true;
        _addBurst(fly.to, fly.color);
        _confetti.forward(from: 0);
        GameFx.instance.play(Sfx.win);
      } else if (fly.to < b.tubeCount && b.isTubeComplete(fly.to)) {
        _addBurst(fly.to, fly.color);
        GameFx.instance.play(Sfx.complete);
      }
    });
  }

  void _addBurst(int tube, Color color) {
    final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
    final burst = _Burst(c, tube, color);
    setState(() => _bursts.add(burst));
    c.forward().whenComplete(() {
      if (!mounted) return;
      setState(() => _bursts.remove(burst));
      c.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight.isFinite ? constraints.maxHeight : 520);
      final g = _Geo.compute(size, board.tubeCount, board.capacity);

      return AnimatedBuilder(
        animation: _shake,
        builder: (context, _) {
          double shakeDx(int tube) {
            if (tube != _shakeTube || !_shake.isAnimating) return 0;
            final t = _shake.value;
            return math.sin(t * math.pi * 6) * (1 - t) * g.tubeW * 0.14;
          }

          final children = <Widget>[];

          // Tubes (also the tap targets, including the space above them).
          for (var i = 0; i < board.tubeCount; i++) {
            final o = g.origins[i];
            final complete = board.isTubeComplete(i);
            final tint = complete ? Neon.balls[board.tube(i).first % Neon.balls.length] : null;
            children.add(Positioned(
              left: o.dx - g.tubeW * 0.15,
              top: o.dy - g.lift,
              width: g.tubeW * 1.3,
              height: g.lift + g.tubeH + g.tubeW * 0.15,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _tap(i),
                child: Transform.translate(
                  offset: Offset(shakeDx(i), 0),
                  child: Padding(
                    padding: EdgeInsets.only(top: g.lift, left: g.tubeW * 0.15, right: g.tubeW * 0.15, bottom: g.tubeW * 0.15),
                    child: CustomPaint(
                      painter: _TubePainter(selected: _selected == i, completeColor: tint, invalid: _shakeTube == i && _shake.isAnimating),
                    ),
                  ),
                ),
              ),
            ));
          }

          // Balls resting in tubes (the top ball of the selected tube floats above it).
          for (var i = 0; i < board.tubeCount; i++) {
            final balls = board.tube(i);
            for (var k = 0; k < balls.length; k++) {
              final fly = _fly;
              if (fly != null && ((i == fly.from && k == fly.fromSlot) || (i == fly.to && k == fly.toSlot))) continue;
              final lifted = _selected == i && k == balls.length - 1;
              final p = lifted ? g.liftPos(i) : g.slot(i, k);
              children.add(AnimatedPositioned(
                key: ValueKey('b$i-$k'),
                duration: Duration(milliseconds: lifted ? 220 : 160),
                curve: lifted ? Curves.easeOutBack : Curves.easeIn,
                left: p.dx - g.ball / 2,
                top: p.dy - g.ball / 2,
                width: g.ball,
                height: g.ball,
                child: IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(shakeDx(i), 0),
                    child: NeonBall(color: Neon.balls[balls[k] % Neon.balls.length], size: g.ball, glow: lifted ? 1.6 : 1),
                  ),
                ),
              ));
            }
          }

          // The ball in flight: arc from above the source tube to above the target, then drop with a bounce.
          final fly = _fly;
          if (fly != null) {
            children.add(AnimatedBuilder(
              animation: _flight,
              builder: (context, _) {
                final t = _flight.value;
                final a = g.liftPos(fly.from), b = g.liftPos(fly.to), end = g.slot(fly.to, fly.toSlot);
                Offset p;
                const split = 0.58;
                if (t < split) {
                  final u = Curves.easeInOut.transform(t / split);
                  final control = Offset((a.dx + b.dx) / 2, math.min(a.dy, b.dy) - g.ball * 1.4);
                  p = Offset(
                    (1 - u) * (1 - u) * a.dx + 2 * (1 - u) * u * control.dx + u * u * b.dx,
                    (1 - u) * (1 - u) * a.dy + 2 * (1 - u) * u * control.dy + u * u * b.dy,
                  );
                } else {
                  final u = Curves.bounceOut.transform((t - split) / (1 - split));
                  p = Offset.lerp(b, end, u)!;
                }
                return Positioned(
                  left: p.dx - g.ball / 2,
                  top: p.dy - g.ball / 2,
                  width: g.ball,
                  height: g.ball,
                  child: IgnorePointer(child: NeonBall(color: fly.color, size: g.ball, glow: 1.6)),
                );
              },
            ));
          }

          for (final burst in _bursts) {
            children.add(Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: SparkleBurstPainter(progress: burst.controller, origin: g.rim(burst.tube), color: burst.color, scale: g.tubeW),
                ),
              ),
            ));
          }
          children.add(Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: ConfettiPainter(_confetti)))));

          return SizedBox(width: size.width, height: size.height, child: Stack(clipBehavior: Clip.none, children: children));
        },
      );
    });
  }
}

/// Frosted glass test tube with an open rim and a shine stripe. Glows when selected or complete.
class _TubePainter extends CustomPainter {
  _TubePainter({required this.selected, required this.completeColor, required this.invalid});
  final bool selected;
  final Color? completeColor;
  final bool invalid;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = w / 2;
    final body = Path()
      ..moveTo(0, w * 0.08)
      ..lineTo(0, h - r)
      ..arcToPoint(Offset(w, h - r), radius: Radius.circular(r), clockwise: false)
      ..lineTo(w, w * 0.08);

    final edge = invalid
        ? const Color(0xFFFF4D6D)
        : completeColor != null
            ? Neon.lime
            : selected
                ? Neon.cyan
                : Colors.white.withValues(alpha: 0.38);

    if (selected || completeColor != null || invalid) {
      canvas.drawPath(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.14
          ..color = edge.withValues(alpha: 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.12),
      );
    }

    // Glass fill (closed shape for the fill only).
    final fill = Path.from(body)..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0.13),
            Colors.white.withValues(alpha: 0.04),
            Colors.white.withValues(alpha: 0.10),
          ],
        ).createShader(Offset.zero & size),
    );
    if (completeColor != null) {
      canvas.drawPath(fill, Paint()..color = completeColor!.withValues(alpha: 0.14));
    }

    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, w * 0.045)
        ..strokeCap = StrokeCap.round
        ..color = edge,
    );

    // Rim.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-w * 0.1, -w * 0.02, w * 1.2, w * 0.1), Radius.circular(w * 0.05)),
      Paint()..color = edge,
    );

    // Shine stripe.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.16, w * 0.22, w * 0.09, h * 0.62), Radius.circular(w * 0.05)),
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant _TubePainter old) =>
      old.selected != selected || old.completeColor != completeColor || old.invalid != invalid;
}
