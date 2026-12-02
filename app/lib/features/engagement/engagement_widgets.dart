import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/fx/game_fx.dart';
import '../../ui/neon.dart';

/// League colours and icons (Bronze → Diamond).
abstract final class Leagues {
  static Color color(String name) => switch (name) {
        'Silver' => const Color(0xFFD5DCEA),
        'Gold' => const Color(0xFFFFC93C),
        'Platinum' => const Color(0xFF67E8F9),
        'Diamond' => const Color(0xFFC4B5FD),
        _ => const Color(0xFFE09A5B), // Bronze
      };

  static IconData icon(String name) => switch (name) {
        'Diamond' => Icons.diamond_rounded,
        'Platinum' => Icons.workspace_premium_rounded,
        'Gold' => Icons.emoji_events_rounded,
        _ => Icons.shield_rounded,
      };

  static String forRating(int rating) => rating >= 1550
      ? 'Diamond'
      : rating >= 1400
          ? 'Platinum'
          : rating >= 1250
              ? 'Gold'
              : rating >= 1100
                  ? 'Silver'
                  : 'Bronze';
}

class LeagueChip extends StatelessWidget {
  const LeagueChip({super.key, required this.league, this.rating, this.compact = false});
  final String league;
  final int? rating;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = Leagues.color(league);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10, vertical: compact ? 2 : 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: LinearGradient(colors: [c.withValues(alpha: 0.35), c.withValues(alpha: 0.12)]),
        border: Border.all(color: c.withValues(alpha: 0.7)),
        boxShadow: [BoxShadow(color: c.withValues(alpha: 0.25), blurRadius: 10)],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Leagues.icon(league), size: compact ? 12 : 15, color: c),
        const SizedBox(width: 4),
        Text(rating == null ? league : '$league · $rating',
            style: TextStyle(fontSize: compact ? 10 : 12, fontWeight: FontWeight.w800, color: c)),
      ]),
    );
  }
}

/// Round badge with the player level and an XP progress ring.
class LevelBadge extends StatelessWidget {
  const LevelBadge({super.key, required this.level, required this.progress, this.size = 46});
  final int level;
  final double progress;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: progress),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, p, _) => CustomPaint(
            painter: _RingPainter(p),
            child: Center(
              child: Text('$level', style: TextStyle(fontSize: size * 0.38, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 3;
    canvas.drawCircle(c, r + 1, Paint()..shader = Neon.primaryGradient.createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r - 2.5, Paint()..color = const Color(0xFF1B1546));
    final rect = Rect.fromCircle(center: c, radius: r + 1);
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = Colors.white.withValues(alpha: 0.15));
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(colors: [Neon.cyan, Neon.lime, Neon.cyan]).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}

class CoinPill extends StatelessWidget {
  const CoinPill({super.key, required this.coins});
  final int coins;

  @override
  Widget build(BuildContext context) => GlassCard(
        radius: 999,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.toll_rounded, size: 18, color: Neon.amber),
          const SizedBox(width: 5),
          TweenAnimationBuilder<double>(
            tween: Tween(end: coins.toDouble()),
            duration: const Duration(milliseconds: 800),
            builder: (context, v, _) => Text('${v.round()}', style: const TextStyle(fontWeight: FontWeight.w900, color: Neon.amber)),
          ),
        ]),
      );
}

/// Coins burst out and "+N" rises: shown when a reward is claimed.
void showRewardBurst(BuildContext context, {required int coins, int xp = 0}) {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  GameFx.instance.play(Sfx.complete);
  late OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _RewardBurst(coins: coins, xp: xp, onDone: () => entry.remove()));
  overlay.insert(entry);
}

class _RewardBurst extends StatefulWidget {
  const _RewardBurst({required this.coins, required this.xp, required this.onDone});
  final int coins, xp;
  final VoidCallback onDone;

  @override
  State<_RewardBurst> createState() => _RewardBurstState();
}

class _RewardBurstState extends State<_RewardBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
    ..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            final size = MediaQuery.sizeOf(context);
            final center = Offset(size.width / 2, size.height * 0.45);
            final fade = t < 0.7 ? 1.0 : (1 - t) / 0.3;
            return Stack(children: [
              for (var i = 0; i < 14; i++)
                () {
                  final a = i / 14 * 2 * math.pi;
                  final d = 40 + 140 * Curves.easeOutCubic.transform(math.min(1, t * 1.6));
                  final p = center + Offset(math.cos(a), math.sin(a) * 0.8) * d + Offset(0, 120 * t * t);
                  return Positioned(
                    left: p.dx - 12,
                    top: p.dy - 12,
                    child: Opacity(
                      opacity: fade,
                      child: Transform.rotate(angle: t * 6 + i, child: const Icon(Icons.toll_rounded, color: Neon.amber, size: 24)),
                    ),
                  );
                }(),
              Positioned(
                left: 0,
                right: 0,
                top: center.dy - 40 - 80 * t,
                child: Opacity(
                  opacity: fade,
                  child: Transform.scale(
                    scale: 0.6 + 0.5 * Curves.elasticOut.transform(math.min(1, t * 2)),
                    child: Column(children: [
                      Text('+${widget.coins}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 54,
                            fontWeight: FontWeight.w900,
                            color: Neon.amber,
                            shadows: [Shadow(color: Color(0xFFFF8A3D), blurRadius: 24)],
                          )),
                      if (widget.xp > 0)
                        Text('+${widget.xp} XP', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Neon.cyan)),
                    ]),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}
