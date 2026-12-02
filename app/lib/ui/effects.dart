import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'neon.dart';

/// Burst of sparkles from a point (tube completed). Driven by an animation 0..1.
class SparkleBurstPainter extends CustomPainter {
  SparkleBurstPainter({required this.progress, required this.origin, required this.color, required this.scale})
      : super(repaint: progress);
  final Animation<double> progress;
  final Offset origin;
  final Color color;
  final double scale;

  static final _dirs = List.generate(16, (i) {
    final r = math.Random(i * 31 + 7);
    return (i / 16 * 2 * math.pi + r.nextDouble() * 0.3, 0.6 + r.nextDouble() * 0.7, r.nextBool());
  });

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOutCubic.transform(progress.value);
    final fade = (1 - progress.value).clamp(0.0, 1.0);
    // Expanding ring.
    canvas.drawCircle(
      origin,
      scale * (0.4 + 1.6 * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = scale * 0.12 * fade
        ..color = color.withValues(alpha: 0.7 * fade),
    );
    for (final (angle, speed, white) in _dirs) {
      final d = scale * 2.4 * speed * t;
      final p = origin + Offset(math.cos(angle), math.sin(angle)) * d;
      final paint = Paint()..color = (white ? Colors.white : color).withValues(alpha: fade);
      _star(canvas, p, scale * 0.16 * (1 - t * 0.5), paint);
    }
  }

  void _star(Canvas c, Offset p, double r, Paint paint) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final rr = i.isEven ? r : r * 0.35;
      final pt = p + Offset(math.cos(a), math.sin(a)) * rr;
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    c.drawPath(path..close(), paint);
  }

  @override
  bool shouldRepaint(covariant SparkleBurstPainter old) => false;
}

/// Full-screen confetti shower (level solved). Driven by an animation 0..1.
class ConfettiPainter extends CustomPainter {
  ConfettiPainter(this.progress) : super(repaint: progress);
  final Animation<double> progress;

  static final _pieces = List.generate(90, (i) {
    final r = math.Random(i * 104729 + 3);
    return (
      x: r.nextDouble(),
      delay: r.nextDouble() * 0.35,
      speed: 0.7 + r.nextDouble() * 0.6,
      drift: (r.nextDouble() - 0.5) * 0.25,
      spin: (r.nextDouble() - 0.5) * 14,
      w: 6 + r.nextDouble() * 6,
      h: 10 + r.nextDouble() * 8,
      color: Neon.balls[i % Neon.balls.length],
      circle: r.nextDouble() < 0.3,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    final v = progress.value;
    if (v <= 0 || v >= 1) return;
    for (final p in _pieces) {
      final t = ((v - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (t == 0) continue;
      final y = -20 + (size.height + 60) * t * p.speed;
      final x = p.x * size.width + math.sin(t * 6 + p.x * 10) * 24 + p.drift * size.width * t;
      final alpha = t > 0.8 ? (1 - t) / 0.2 : 1.0;
      final paint = Paint()..color = p.color.withValues(alpha: alpha);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin * t);
      if (p.circle) {
        canvas.drawCircle(Offset.zero, p.w / 2, paint);
      } else {
        // Ribbon that "flips" as it falls.
        final flip = math.cos(t * 12 + p.x * 20).abs();
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.w, height: p.h * (0.3 + 0.7 * flip)), const Radius.circular(2)),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ConfettiPainter old) => false;
}

/// Plays a one-shot confetti shower over its child when [trigger] changes to a new non-zero value.
class ConfettiOverlay extends StatefulWidget {
  const ConfettiOverlay({super.key, required this.trigger, required this.child});
  final int trigger;
  final Widget child;

  @override
  State<ConfettiOverlay> createState() => _ConfettiOverlayState();
}

class _ConfettiOverlayState extends State<ConfettiOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    if (widget.trigger != 0) _c.forward();
  }

  @override
  void didUpdateWidget(covariant ConfettiOverlay old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && widget.trigger != 0) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: ConfettiPainter(_c)))),
      ]);
}
