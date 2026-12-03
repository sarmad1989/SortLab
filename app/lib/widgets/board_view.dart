import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/fx/game_fx.dart';
import '../game_engine/puzzle_state.dart';
import '../ui/cosmetics.dart';
import '../ui/effects.dart';
import '../ui/neon.dart';

/// Ball colours, shared with any screen that needs to show a ball.
List<Color> get ballColors => Neon.balls;

/// The animated puzzle board.
///
/// - Intro: tubes rise in, balls rain down into them with a bounce (replays when [introKey] changes).
/// - Pick: the top ball springs up and hovers with a pulsing glow ring.
/// - Move: the ball flies in an arc with a comet trail, stretches as it falls, squashes on landing
///   and sends a ripple through the tube.
/// - Wrong move: the tube shakes red.
/// - Tube complete: the tube jumps, sparkles burst and "Sorted!" floats up.
/// - Solved: a wave of jumping tubes and confetti.
/// Rules are decided by the caller through [onMove].
class BoardView extends StatefulWidget {
  const BoardView({super.key, required this.board, required this.onMove, this.enabled = true, this.introKey});

  final PuzzleState board;

  /// Returns true if the move was accepted (the caller updates [board]).
  final bool Function(int from, int to) onMove;
  final bool enabled;

  /// Change this (new level, restart, new match) to replay the intro animation.
  final Object? introKey;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _Flight {
  _Flight(this.from, this.to, this.fromSlot, this.toSlot, this.color);
  final int from, to, fromSlot, toSlot;
  final Color color;
}

class _Fx {
  _Fx(this.controller, this.tube, this.color);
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
      return rows * (ball * 1.35 + tubeH) + (rows - 1) * w * 0.3;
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

double _interval(double t, double start, double length) => ((t - start) / length).clamp(0.0, 1.0);

class _BoardViewState extends State<BoardView> with TickerProviderStateMixin {
  int? _selected;
  _Flight? _fly;
  int? _shakeTube;
  bool _celebrated = false;
  (int tube, int slot)? _landing;
  final List<_Fx> _bursts = [];
  final List<_Fx> _jumps = [];

  late final AnimationController _flight = AnimationController(vsync: this, duration: const Duration(milliseconds: 400))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _land();
    });
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 340));
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
  // Runs only while a ball is picked up (restarted from 0 so the bob starts smoothly); idle boards don't redraw.
  late final AnimationController _hover = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController _squash = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController _confetti = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    _intro.forward();
  }

  @override
  void didUpdateWidget(covariant BoardView old) {
    super.didUpdateWidget(old);
    final b = widget.board;
    if (widget.introKey != old.introKey) {
      _celebrated = false;
      _setSelected(null);
      _intro.forward(from: 0);
    }
    if (!b.isSolved) _celebrated = false; // undo / restart
    final sel = _selected;
    if (!widget.enabled || (sel != null && (sel >= b.tubeCount || b.tube(sel).isEmpty))) _setSelected(null);
  }

  @override
  void dispose() {
    for (final c in [_flight, _shake, _intro, _hover, _squash, _wave, _confetti]) {
      c.dispose();
    }
    for (final f in [..._bursts, ..._jumps]) {
      f.controller.dispose();
    }
    super.dispose();
  }

  /// Changes the picked tube and starts/stops the hover animation with it.
  void _setSelected(int? i) {
    if (_selected == i) return;
    _selected = i;
    if (i == null) {
      _hover.stop();
      _hover.value = 0;
    } else {
      _hover
        ..value = 0
        ..repeat();
    }
  }

  bool _canPick(int i) => widget.board.tube(i).isNotEmpty && !widget.board.isTubeComplete(i);

  void _tap(int i) {
    if (!widget.enabled || _intro.isAnimating) return;
    final board = widget.board;
    final sel = _selected;

    if (sel == null) {
      if (_canPick(i)) {
        setState(() => _setSelected(i));
        GameFx.instance.play(Sfx.pick);
      } else if (board.tube(i).isNotEmpty) {
        _shakeIt(i); // complete tube: nothing to pick
      }
      return;
    }
    if (sel == i) {
      setState(() => _setSelected(null)); // put it back
      return;
    }

    final fromSlot = board.tube(sel).length - 1;
    final toSlot = board.tube(i).length;
    final color = Neon.balls[board.tube(sel).last % Neon.balls.length];
    if (board.checkMove(sel, i) == MoveCheck.ok && widget.onMove(sel, i)) {
      if (_fly != null) _land(); // finish the previous flight instantly
      setState(() {
        _fly = _Flight(sel, i, fromSlot, toSlot, color);
        _setSelected(null);
      });
      _flight.forward(from: 0);
    } else if (_canPick(i)) {
      setState(() => _setSelected(i)); // switch selection instead of failing silently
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
    setState(() {
      _fly = null;
      _landing = (fly.to, fly.toSlot);
    });
    _squash.forward(from: 0);
    GameFx.instance.play(Sfx.drop);
    // The caller's board may update on the next frame (online play), so check after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final b = widget.board;
      if (b.isSolved && !_celebrated) {
        _celebrated = true;
        _spawn(_bursts, fly.to, fly.color, 750);
        _wave.forward(from: 0);
        _confetti.forward(from: 0);
        GameFx.instance.play(Sfx.win);
      } else if (fly.to < b.tubeCount && b.isTubeComplete(fly.to)) {
        _spawn(_bursts, fly.to, fly.color, 750);
        _spawn(_jumps, fly.to, fly.color, 1000);
        GameFx.instance.play(Sfx.complete);
      }
    });
  }

  void _spawn(List<_Fx> list, int tube, Color color, int ms) {
    final c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: ms),
    );
    final fx = _Fx(c, tube, color);
    setState(() => list.add(fx));
    c.forward().whenComplete(() {
      if (!mounted) return;
      setState(() => list.remove(fx));
      c.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight.isFinite ? constraints.maxHeight : 520);
        final g = _Geo.compute(size, board.tubeCount, board.capacity);

        return AnimatedBuilder(
          animation: Listenable.merge([_shake, _intro, _hover, _squash, _wave, ..._jumps.map((j) => j.controller)]),
          builder: (context, _) {
            final n = board.tubeCount;
            final intro = _intro.value;

            double shakeDx(int tube) {
              if (tube != _shakeTube || !_shake.isAnimating) return 0;
              final t = _shake.value;
              return math.sin(t * math.pi * 6) * (1 - t) * g.tubeW * 0.15;
            }

            // Vertical offset of a whole tube: intro rise, completion jump, solve wave.
            double tubeDy(int i) {
              var dy = 0.0;
              final ti = _interval(intro, i * 0.04, 0.4);
              dy += (1 - Curves.easeOutBack.transform(ti)) * g.ball * 1.6;
              for (final j in _jumps) {
                if (j.tube == i) dy -= g.ball * 0.55 * math.sin(math.pi * Curves.easeOut.transform(j.controller.value));
              }
              if (_wave.isAnimating) {
                final w = _interval(_wave.value, i / math.max(1, n) * 0.5, 0.35);
                dy -= g.ball * 0.7 * math.sin(math.pi * w);
              }
              return dy;
            }

            double tubeOpacity(int i) => _interval(intro, i * 0.04, 0.25);

            final children = <Widget>[];

            // Ripple of the latest landing (behind the balls).
            final landing = _landing;
            if (landing != null && _squash.isAnimating && landing.$1 < n) {
              final p = g.slot(landing.$1, landing.$2) + Offset(0, g.ball * 0.45 + tubeDy(landing.$1));
              final t = _squash.value;
              children.add(
                Positioned(
                  left: p.dx - g.tubeW * 0.6,
                  top: p.dy - g.tubeW * 0.25,
                  width: g.tubeW * 1.2,
                  height: g.tubeW * 0.5,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (1 - t) * 0.8,
                      child: Transform.scale(
                        scaleX: 0.4 + t * 0.8,
                        scaleY: 0.4 + t * 0.6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.all(Radius.elliptical(g.tubeW * 0.6, g.tubeW * 0.25)),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            // A glowing glass lab shelf under each row of tubes.
            final rowsY = <double>{for (final o in g.origins) o.dy};
            for (final y in rowsY) {
              final inRow = [
                for (var i = 0; i < n; i++)
                  if (g.origins[i].dy == y) g.origins[i].dx,
              ];
              final left = inRow.reduce(math.min) - g.tubeW * 0.45;
              final right = inRow.reduce(math.max) + g.tubeW * 1.45;
              children.add(
                Positioned(
                  left: left,
                  top: y + g.tubeH + g.tubeW * 0.02,
                  width: right - left,
                  height: g.tubeW * 0.9,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: _interval(intro, 0, 0.3),
                      child: CustomPaint(painter: _ShelfPainter()),
                    ),
                  ),
                ),
              );
            }

            // Tubes (also the tap targets, including the space above them).
            for (var i = 0; i < n; i++) {
              final o = g.origins[i];
              final complete = board.isTubeComplete(i);
              final tint = complete ? Neon.balls[board.tube(i).first % Neon.balls.length] : null;
              children.add(
                Positioned(
                  left: o.dx - g.tubeW * 0.15,
                  top: o.dy - g.lift,
                  width: g.tubeW * 1.3,
                  height: g.lift + g.tubeH + g.tubeW * 0.15,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _tap(i),
                    child: Opacity(
                      opacity: tubeOpacity(i),
                      child: Transform.translate(
                        offset: Offset(shakeDx(i), tubeDy(i)),
                        child: Padding(
                          padding: EdgeInsets.only(top: g.lift, left: g.tubeW * 0.15, right: g.tubeW * 0.15, bottom: g.tubeW * 0.15),
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _TubePainter(
                                selected: _selected == i,
                                completeColor: tint,
                                invalid: _shakeTube == i && _shake.isAnimating,
                                skin: Cosmetics.tube.value,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            // Pulsing glow ring under the hovering (selected) ball.
            final sel = _selected;
            if (sel != null && sel < n && board.tube(sel).isNotEmpty) {
              final p = g.liftPos(sel);
              final pulse = 0.5 + 0.5 * math.sin(_hover.value * 2 * math.pi);
              final c = Neon.balls[board.tube(sel).last % Neon.balls.length];
              final r = g.ball * (0.75 + 0.15 * pulse);
              children.add(
                Positioned(
                  left: p.dx - r,
                  top: p.dy - r + tubeDy(sel),
                  width: r * 2,
                  height: r * 2,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: c.withValues(alpha: 0.35 + 0.4 * pulse), width: 2),
                        boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35 * pulse), blurRadius: 18)],
                      ),
                    ),
                  ),
                ),
              );
            }

            // Balls resting in tubes (the top ball of the selected tube hovers above it).
            for (var i = 0; i < n; i++) {
              final balls = board.tube(i);
              for (var k = 0; k < balls.length; k++) {
                final fly = _fly;
                if (fly != null && ((i == fly.from && k == fly.fromSlot) || (i == fly.to && k == fly.toSlot))) continue;
                final lifted = _selected == i && k == balls.length - 1;
                final p = lifted ? g.liftPos(i) : g.slot(i, k);

                // Intro: each ball rains down into its tube, staggered by tube and height.
                final tb = _interval(intro, 0.12 + i * 0.045 + k * 0.06, 0.42);
                final introDy = -(1 - Curves.bounceOut.transform(tb)) * (p.dy + g.ball);
                final hoverDy = lifted ? math.sin(_hover.value * 2 * math.pi) * g.ball * 0.08 : 0.0;

                // Squash & stretch on the ball that just landed.
                var sx = 1.0, sy = 1.0;
                if (landing != null && landing.$1 == i && landing.$2 == k && _squash.isAnimating) {
                  final s = math.sin(math.pi * _squash.value) * (1 - _squash.value);
                  sx = 1 + 0.28 * s;
                  sy = 1 - 0.24 * s;
                }

                children.add(
                  AnimatedPositioned(
                    key: ValueKey('b$i-$k'),
                    duration: Duration(milliseconds: lifted ? 220 : 200),
                    curve: lifted ? Curves.easeOutBack : Curves.easeOutCubic,
                    left: p.dx - g.ball / 2,
                    top: p.dy - g.ball / 2,
                    width: g.ball,
                    height: g.ball,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: tb > 0 ? 1 : 0,
                        child: Transform.translate(
                          offset: Offset(shakeDx(i), tubeDy(i) + introDy + hoverDy),
                          child: Transform(
                            alignment: Alignment.bottomCenter,
                            transform: Matrix4.diagonal3Values(sx, sy, 1),
                            child: NeonBall(color: Neon.balls[balls[k] % Neon.balls.length], size: g.ball, glow: lifted ? 1.8 : 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }
            }

            // The ball in flight: arc with a comet trail, then a stretched drop with a bounce.
            final fly = _fly;
            if (fly != null) {
              children.add(
                AnimatedBuilder(
                  animation: _flight,
                  builder: (context, _) {
                    final a = g.liftPos(fly.from), b = g.liftPos(fly.to), end = g.slot(fly.to, fly.toSlot);
                    // One continuous path: an arc over to the target tube, then straight down into the slot.
                    // Moving at a steady speed along the whole path (no stop above the tube, no bounce jitter);
                    // the landing squash is played by the resting ball.
                    final control = Offset((a.dx + b.dx) / 2, math.min(a.dy, b.dy) - g.ball * 1.4);
                    Offset bez(double u) => Offset(
                      (1 - u) * (1 - u) * a.dx + 2 * (1 - u) * u * control.dx + u * u * b.dx,
                      (1 - u) * (1 - u) * a.dy + 2 * (1 - u) * u * control.dy + u * u * b.dy,
                    );
                    const samples = 16;
                    final lens = <double>[0];
                    for (var k = 1; k <= samples; k++) {
                      lens.add(lens.last + (bez(k / samples) - bez((k - 1) / samples)).distance);
                    }
                    final arcLen = lens.last;
                    final dropLen = math.max(0.0, end.dy - b.dy);
                    final total = math.max(1.0, arcLen + dropLen);

                    // Position along the path for overall time t, and how far into the drop it is (0..1).
                    (Offset, double) at(double t) {
                      final d = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0)) * total;
                      if (d >= arcLen) {
                        final q = dropLen == 0 ? 1.0 : ((d - arcLen) / dropLen).clamp(0.0, 1.0);
                        return (Offset(b.dx, b.dy + (end.dy - b.dy) * q), q);
                      }
                      var k = 1;
                      while (k < samples && lens[k] < d) {
                        k++;
                      }
                      final seg = lens[k] - lens[k - 1];
                      final u = (k - 1 + (seg == 0 ? 0 : (d - lens[k - 1]) / seg)) / samples;
                      return (bez(u), 0.0);
                    }

                    final t = _flight.value;
                    final (p, drop) = at(t);
                    // Gentle stretch while dropping into the tube, eased in and out (no snapping).
                    final stretch = 1 + 0.12 * math.sin(math.pi * drop);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var j = 4; j >= 1; j--)
                          if (t - j * 0.03 > 0)
                            Builder(
                              builder: (context) {
                                final (tp, _) = at(t - j * 0.03);
                                final size = g.ball * (1 - j * 0.1);
                                return Positioned(
                                  left: tp.dx - size / 2,
                                  top: tp.dy - size / 2,
                                  width: size,
                                  height: size,
                                  child: IgnorePointer(
                                    child: Opacity(
                                      // The trail fades out smoothly as the ball drops into the tube.
                                      opacity: 0.3 * (1 - j / 5) * (1 - drop),
                                      child: NeonBall(color: fly.color, size: size, glow: 0.6),
                                    ),
                                  ),
                                );
                              },
                            ),
                        Positioned(
                          left: p.dx - g.ball / 2,
                          top: p.dy - g.ball / 2,
                          width: g.ball,
                          height: g.ball,
                          child: IgnorePointer(
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.diagonal3Values(2 - stretch, stretch, 1),
                              child: NeonBall(color: fly.color, size: g.ball, glow: 1.8),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              );
            }

            // Sparkle bursts and floating "Sorted!".
            for (final burst in _bursts) {
              children.add(
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: SparkleBurstPainter(
                        progress: burst.controller,
                        origin: g.rim(burst.tube),
                        color: burst.color,
                        scale: g.tubeW,
                      ),
                    ),
                  ),
                ),
              );
            }
            for (final j in _jumps) {
              final t = j.controller.value;
              final rim = g.rim(j.tube);
              children.add(
                Positioned(
                  left: rim.dx - 80,
                  top: rim.dy - g.lift - g.ball * 0.6 - t * g.ball * 1.6,
                  width: 160,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: t < 0.75 ? 1 : (1 - t) / 0.25,
                      child: Transform.scale(
                        scale: 0.6 + 0.5 * Curves.elasticOut.transform(math.min(1, t * 2.5)),
                        child: Text(
                          'Sorted!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: j.color, blurRadius: 12),
                              Shadow(color: j.color, blurRadius: 24),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }
            children.add(
              Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: ConfettiPainter(_confetti))),
              ),
            );

            return SizedBox(
              width: size.width,
              height: size.height,
              child: Stack(clipBehavior: Clip.none, children: children),
            );
          },
        );
      },
    );
  }
}

/// Glass shelf with a neon edge and a soft reflection glow underneath.
class _ShelfPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final slabH = size.height * 0.3;
    final slab = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, slabH), Radius.circular(slabH / 2));

    // Reflection glow spilling below the shelf.
    canvas.drawRect(
      Rect.fromLTWH(w * 0.05, slabH * 0.5, w * 0.9, size.height - slabH * 0.5),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Neon.violet.withValues(alpha: 0.28), Neon.violet.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, slabH * 0.5, w, size.height))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, slabH * 0.8),
    );
    // Glass slab.
    canvas.drawRRect(
      slab,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.18), Colors.white.withValues(alpha: 0.04)],
        ).createShader(slab.outerRect),
    );
    // Neon top edge (cyan → violet → pink).
    final edge = Rect.fromLTWH(slabH * 0.4, 0, w - slabH * 0.8, math.max(2, slabH * 0.16));
    final edgePaint = Paint()..shader = const LinearGradient(colors: [Neon.cyan, Neon.violet, Neon.pink]).createShader(edge);
    canvas.drawRRect(
      RRect.fromRectAndRadius(edge.inflate(slabH * 0.12), Radius.circular(slabH)),
      Paint()
        ..shader = edgePaint.shader
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, slabH * 0.35),
    );
    canvas.drawRRect(RRect.fromRectAndRadius(edge, Radius.circular(slabH)), edgePaint);
  }

  @override
  bool shouldRepaint(covariant _ShelfPainter old) => false;
}

/// Frosted glass test tube with an open rim and a shine stripe. Glows when selected or complete.
class _TubePainter extends CustomPainter {
  _TubePainter({required this.selected, required this.completeColor, required this.invalid, required this.skin});
  final bool selected;
  final Color? completeColor;
  final bool invalid;
  final String skin; // tube_glass | tube_neon | tube_crystal | tube_gold

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = w / 2;
    final body = Path()
      ..moveTo(0, w * 0.08)
      ..lineTo(0, h - r)
      ..arcToPoint(Offset(w, h - r), radius: Radius.circular(r), clockwise: false)
      ..lineTo(w, w * 0.08);

    final highlighted = invalid || completeColor != null || selected;
    final edge = invalid
        ? const Color(0xFFFF4D6D)
        : completeColor != null
        ? Neon.lime
        : selected
        ? Neon.cyan
        : switch (skin) {
            'tube_neon' => Neon.violet,
            'tube_crystal' => Colors.white.withValues(alpha: 0.75),
            'tube_gold' => const Color(0xFFFFC93C),
            _ => Colors.white.withValues(alpha: 0.38),
          };
    // Skins with a gradient edge (when not highlighted).
    final Shader? edgeShader = highlighted
        ? null
        : switch (skin) {
            'tube_neon' => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Neon.cyan, Neon.violet, Neon.pink],
            ).createShader(Offset.zero & size),
            'tube_gold' => const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFE8A3), Color(0xFFFFC93C), Color(0xFFB7791F), Color(0xFFFFD873)],
            ).createShader(Offset.zero & size),
            _ => null,
          };
    final thick = skin == 'tube_gold' || skin == 'tube_neon' ? 1.35 : 1.0;

    if (highlighted || skin == 'tube_neon') {
      canvas.drawPath(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.14
          ..color = edge.withValues(alpha: 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.12),
      );
    }

    final fill = Path.from(body)..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Colors.white.withValues(alpha: 0.13), Colors.white.withValues(alpha: 0.04), Colors.white.withValues(alpha: 0.10)],
        ).createShader(Offset.zero & size),
    );
    if (completeColor != null) {
      // Liquid-like glow rising from the bottom of a completed tube.
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [completeColor!.withValues(alpha: 0.35), completeColor!.withValues(alpha: 0.02)],
          ).createShader(Offset.zero & size),
      );
    }

    if (skin == 'tube_crystal') {
      canvas.drawPath(fill, Paint()..color = Neon.cyan.withValues(alpha: 0.07));
      final facet = Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..strokeWidth = math.max(1, w * 0.025);
      canvas.drawLine(Offset(w * 0.68, w * 0.15), Offset(w * 0.68, h - w * 0.35), facet);
      canvas.drawLine(Offset(w * 0.82, w * 0.3), Offset(w * 0.82, h - w * 0.6), facet);
    }

    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, w * 0.045 * thick)
        ..strokeCap = StrokeCap.round
        ..color = edge
        ..shader = edgeShader,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-w * 0.1, -w * 0.02, w * 1.2, w * 0.1), Radius.circular(w * 0.05)),
      Paint()
        ..color = edge
        ..shader = edgeShader,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.16, w * 0.22, w * 0.09, h * 0.62), Radius.circular(w * 0.05)),
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant _TubePainter old) =>
      old.selected != selected || old.completeColor != completeColor || old.invalid != invalid || old.skin != skin;
}

/// A single tube in the given skin with a few balls: used by the shop.
class TubePreview extends StatelessWidget {
  const TubePreview({super.key, required this.skin, this.width = 34});
  final String skin;
  final double width;

  @override
  Widget build(BuildContext context) {
    final ball = width * 0.74;
    final h = ball * 3.3 + width * 0.45;
    return SizedBox(
      width: width,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _TubePainter(selected: false, completeColor: null, invalid: false, skin: skin)),
          ),
          for (var k = 0; k < 3; k++)
            Positioned(
              left: (width - ball) / 2,
              top: h - width * 0.13 - ball - k * (ball + width * 0.06),
              child: NeonBall(color: Neon.balls[(k * 3 + 1) % Neon.balls.length], size: ball, skin: 'ball_neon'),
            ),
        ],
      ),
    );
  }
}
