import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/neon.dart';

/// A small live view of an opponent's board in "fog mode": every ball is shown as a grey
/// marble (so you can see how full each tube is) except tubes the opponent has completed,
/// which light up in their colour. Shows progress without revealing moves to copy.
class MiniBoard extends StatelessWidget {
  const MiniBoard({super.key, required this.fog, required this.capacity, this.finished = false});

  /// Tubes bottom-to-top; -1 = hidden ball, >= 0 = colour of a completed tube.
  final List<List<int>> fog;
  final int capacity;
  final bool finished;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        // Re-animates the glow whenever the number of completed tubes changes.
        key: ValueKey(fog.where((t) => t.isNotEmpty && t.first >= 0).length),
        tween: Tween(begin: 1.6, end: 1),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOut,
        builder: (context, glow, _) => CustomPaint(painter: _MiniPainter(fog, capacity, glow, finished), size: Size.infinite),
      );
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.fog, this.capacity, this.glow, this.finished);
  final List<List<int>> fog;
  final int capacity;
  final double glow;
  final bool finished;

  @override
  void paint(Canvas canvas, Size size) {
    final n = fog.length;
    if (n == 0) return;
    // Fit n tubes in the width and `capacity` balls in the height.
    var tubeW = size.width / (n + (n - 1) * 0.35);
    double hFor(double w) => capacity * w * 0.78 + w * 0.35;
    if (hFor(tubeW) > size.height) tubeW = size.height / (capacity * 0.78 + 0.35);
    final gap = tubeW * 0.35;
    final ball = tubeW * 0.72;
    final tubeH = hFor(tubeW);
    final totalW = n * tubeW + (n - 1) * gap;
    final x0 = (size.width - totalW) / 2;
    final y0 = (size.height - tubeH) / 2;

    for (var i = 0; i < n; i++) {
      final x = x0 + i * (tubeW + gap);
      final tube = fog[i];
      final complete = tube.length == capacity && tube.first >= 0;
      final color = complete ? Neon.balls[tube.first % Neon.balls.length] : null;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, y0, tubeW, tubeH),
        bottomLeft: Radius.circular(tubeW / 2),
        bottomRight: Radius.circular(tubeW / 2),
        topLeft: Radius.circular(tubeW * 0.15),
        topRight: Radius.circular(tubeW * 0.15),
      );
      if (complete) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = Neon.lime.withValues(alpha: 0.35 * glow)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, tubeW * 0.35 * glow),
        );
      }
      canvas.drawRRect(rect, Paint()..color = Colors.white.withValues(alpha: 0.07));
      canvas.drawRRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, tubeW * 0.07)
          ..color = complete ? Neon.lime : Colors.white.withValues(alpha: 0.35),
      );
      for (var k = 0; k < tube.length; k++) {
        final c = Offset(x + tubeW / 2, y0 + tubeH - tubeW * 0.16 - ball / 2 - k * tubeW * 0.78);
        if (color != null) {
          canvas.drawCircle(c, ball * 0.62, Paint()..color = color.withValues(alpha: 0.4)..maskFilter = MaskFilter.blur(BlurStyle.normal, ball * 0.3));
          canvas.drawCircle(c, ball / 2, Paint()..color = color);
          canvas.drawCircle(c + Offset(-ball * 0.15, -ball * 0.17), ball * 0.13, Paint()..color = Colors.white.withValues(alpha: 0.7));
        } else {
          canvas.drawCircle(c, ball / 2, Paint()..color = Colors.white.withValues(alpha: finished ? 0.15 : 0.32));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniPainter old) => true;
}
