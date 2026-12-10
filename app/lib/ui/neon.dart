import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'cosmetics.dart';

/// Sort Lab's modern "neon lab" look: deep navy/violet, aurora glows, frosted glass, glowing balls.
abstract final class Neon {
  static const bgTop = Color(0xFF0A0A1F);
  static const bgMid = Color(0xFF170F3A);
  static const bgBottom = Color(0xFF0B1636);

  static const violet = Color(0xFFA66CFF);
  static const pink = Color(0xFFFF4D9D);
  static const cyan = Color(0xFF22D3EE);
  static const lime = Color(0xFFA3E635);
  static const amber = Color(0xFFFFC93C);

  static const glass = Color(0x14FFFFFF); // 8% white
  static const glassBorder = Color(0x2EFFFFFF); // 18% white
  static const textDim = Color(0xB3E9E5FF);

  /// Ball colours: vivid, distinct, readable on dark glass.
  static const balls = <Color>[
    Color(0xFFFF4D6D), // red-pink
    Color(0xFF4F8BFF), // blue
    Color(0xFF84E534), // lime
    Color(0xFFFFC93C), // amber
    Color(0xFFB06CFF), // violet
    Color(0xFF22D3EE), // cyan
    Color(0xFFFF8A3D), // orange
    Color(0xFFFF6FD8), // magenta
  ];

  static const primaryGradient = LinearGradient(colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)]);
  static const secondaryGradient = LinearGradient(colors: [Color(0xFF06B6D4), Color(0xFF6366F1)]);
  static const goldGradient = LinearGradient(colors: [Color(0xFFFFC93C), Color(0xFFFF8A3D)]);
  static const titleGradient = LinearGradient(colors: [Color(0xFF67E8F9), Color(0xFFC4B5FD), Color(0xFFF9A8D4)]);

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(seedColor: violet, brightness: Brightness.dark).copyWith(
      primary: violet,
      secondary: cyan,
      tertiary: pink,
      surface: const Color(0xFF141230),
      surfaceContainerLowest: const Color(0xFF0E0C24),
      surfaceContainerLow: const Color(0xFF17143A),
      surfaceContainer: const Color(0xFF1C1844),
      surfaceContainerHigh: const Color(0xFF231E52),
      surfaceContainerHighest: const Color(0xFF2B2560),
      primaryContainer: const Color(0xFF3B2A7A),
      onPrimaryContainer: Colors.white,
      outline: glassBorder,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: Brightness.dark);
    final text = base.textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white);
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent, // the aurora shows through every screen
      canvasColor: const Color(0xFF141230),
      textTheme: text.copyWith(
        displayMedium: text.displayMedium?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -1),
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.2),
      ),
      cardTheme: CardThemeData(
        color: glass,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: glassBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xF2171436),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: glassBorder),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xF2171436),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2B2560),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: const BorderSide(color: glassBorder),
          foregroundColor: Colors.white,
          backgroundColor: glass,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glass,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: cyan, width: 2),
        ),
      ),
      listTileTheme: const ListTileThemeData(iconColor: textDim),
      dividerTheme: const DividerThemeData(color: glassBorder),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: cyan, linearTrackColor: glass),
      // Every page carries its own aurora, so transitions never show the previous page through it.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: AuroraPageTransitionsBuilder(), TargetPlatform.iOS: AuroraPageTransitionsBuilder()},
      ),
    );
  }
}

class AuroraPageTransitionsBuilder extends PageTransitionsBuilder {
  const AuroraPageTransitionsBuilder();
  static const _inner = ZoomPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _inner.buildTransitions(route, context, animation, secondaryAnimation, AuroraBackground(child: child));
}

/// Animated aurora background: dark gradient with slowly drifting coloured glows and faint stars.
class AuroraBackground extends StatefulWidget {
  const AuroraBackground({super.key, required this.child});
  final Widget child;

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: RepaintBoundary(child: CustomPaint(painter: _AuroraPainter(_c, Cosmetics.background))),
      ),
      widget.child,
    ],
  );
}

/// Background themes from the shop: base gradient, three drifting glows, star density.
class _BgTheme {
  const _BgTheme(this.base, this.glows, this.stars, this.glowAlpha);
  final List<Color> base;
  final List<Color> glows;
  final int stars;
  final double glowAlpha;

  static const themes = {
    'bg_aurora': _BgTheme([Neon.bgTop, Neon.bgMid, Neon.bgBottom], [Color(0xFF7C3AED), Color(0xFF06B6D4), Color(0xFFEC4899)], 40, 0.42),
    'bg_space': _BgTheme(
      [Color(0xFF03030C), Color(0xFF090920), Color(0xFF04040F)],
      [Color(0xFF4C1D95), Color(0xFF0E7490), Color(0xFF312E81)],
      110,
      0.28,
    ),
    'bg_sunset': _BgTheme(
      [Color(0xFF1C0A2E), Color(0xFF45123F), Color(0xFF5A1F24)],
      [Color(0xFFFF8A3D), Color(0xFFEC4899), Color(0xFFFFC93C)],
      25,
      0.38,
    ),
    'bg_ocean': _BgTheme(
      [Color(0xFF021320), Color(0xFF052A3A), Color(0xFF081A40)],
      [Color(0xFF06B6D4), Color(0xFF3B82F6), Color(0xFF14B8A6)],
      30,
      0.40,
    ),
  };
  static _BgTheme of(String id) => themes[id] ?? themes['bg_aurora']!;
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.anim, this.theme) : super(repaint: Listenable.merge([anim, theme]));
  final Animation<double> anim;
  final ValueListenable<String> theme;
  static final _stars = List.generate(110, (i) {
    final r = math.Random(i * 7919);
    return (r.nextDouble(), r.nextDouble(), 0.6 + r.nextDouble() * 1.4, r.nextDouble());
  });

  @override
  void paint(Canvas canvas, Size size) {
    final th = _BgTheme.of(theme.value);
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: th.base).createShader(rect),
    );
    final t = anim.value * 2 * math.pi;
    void glow(Color c, double cx, double cy, double r) {
      final center = Offset(cx * size.width, cy * size.height);
      final radius = r * size.longestSide;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              c.withValues(alpha: th.glowAlpha),
              c.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(th.glows[0], 0.2 + 0.12 * math.sin(t), 0.18 + 0.06 * math.cos(t * 1.3), 0.45);
    glow(th.glows[1], 0.85 + 0.1 * math.cos(t * 0.8), 0.55 + 0.08 * math.sin(t), 0.40);
    glow(th.glows[2], 0.3 + 0.15 * math.cos(t * 0.6), 0.92 + 0.05 * math.sin(t * 1.7), 0.38);

    // Soft bokeh lights drifting slowly upwards.
    for (final (i, (x, y, r, phase)) in _bokeh.indexed) {
      final yy = ((y - anim.value * (0.15 + phase * 0.2)) % 1.0 + 1.0) % 1.0;
      final center = Offset((x + 0.03 * math.sin(t + phase * 6)) * size.width, yy * size.height);
      final radius = r * size.shortestSide;
      final c = th.glows[i % 3];
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [c.withValues(alpha: 0.13), c.withValues(alpha: 0.05), c.withValues(alpha: 0)],
            stops: const [0, 0.7, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    final star = Paint()..color = Colors.white;
    for (final (x, y, r, phase) in _stars.take(th.stars)) {
      final a = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(t * 2 + phase * 6.28));
      canvas.drawCircle(Offset(x * size.width, y * size.height), r, star..color = Colors.white.withValues(alpha: a));
    }

    // Vignette: darker edges pull the eye to the centre.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.45)],
          stops: const [0.55, 1],
        ).createShader(rect),
    );
  }

  static final _bokeh = List.generate(12, (i) {
    final r = math.Random(i * 4513 + 11);
    return (r.nextDouble(), r.nextDouble(), 0.04 + r.nextDouble() * 0.09, r.nextDouble());
  });

  @override
  bool shouldRepaint(covariant _AuroraPainter old) => false;
}

/// Frosted-glass panel.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 22, this.glow});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? glow;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: glow == null ? null : [BoxShadow(color: glow!.withValues(alpha: 0.35), blurRadius: 24, spreadRadius: -4)],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Neon.glass,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: glow?.withValues(alpha: 0.6) ?? Neon.glassBorder),
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// Pill button with a gradient fill and a soft neon glow. Press feedback: slight shrink.
class GlowButton extends StatefulWidget {
  const GlowButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.gradient = Neon.primaryGradient,
    this.height = 58,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Gradient gradient;
  final double height;

  @override
  State<GlowButton> createState() => _GlowButtonState();
}

class _GlowButtonState extends State<GlowButton> with SingleTickerProviderStateMixin {
  bool _down = false;
  // A sweep of light crosses the button every few seconds.
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400))..repeat();

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final glowColor = (widget.gradient as LinearGradient).colors.first;
    return AnimatedScale(
      scale: _down ? 0.96 : 1,
      duration: const Duration(milliseconds: 90),
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapCancel: () => setState(() => _down = false),
          onTapUp: enabled
              ? (_) {
                  setState(() => _down = false);
                  widget.onPressed!();
                }
              : null,
          child: Container(
            height: widget.height,
            decoration: BoxDecoration(
              gradient: widget.gradient,
              borderRadius: BorderRadius.circular(widget.height / 2),
              boxShadow: [BoxShadow(color: glowColor.withValues(alpha: 0.5), blurRadius: 22, offset: const Offset(0, 6))],
            ),
            child: Stack(
              children: [
                // Side padding keeps the label clear of the rounded ends; scaleDown shrinks it instead of
                // cutting it off on narrow phones or with large system font sizes.
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.height * 0.4),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[Icon(widget.icon, color: Colors.white), const SizedBox(width: 10)],
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.label,
                                maxLines: 1,
                                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                              ),
                              if (widget.subtitle != null)
                                Text(
                                  widget.subtitle!,
                                  maxLines: 1,
                                  style: const TextStyle(color: Color(0xDDFFFFFF), fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (enabled)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(widget.height / 2),
                        child: AnimatedBuilder(
                          animation: _shine,
                          builder: (context, _) {
                            final t = _shine.value;
                            if (t > 0.4) return const SizedBox.shrink(); // rest of the cycle: no shine
                            return Align(
                              alignment: Alignment(-1.6 + 3.2 * (t / 0.4), 0),
                              child: Transform.rotate(
                                angle: 0.4,
                                child: Container(
                                  width: widget.height * 0.7,
                                  height: widget.height * 2,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white.withValues(alpha: 0),
                                        Colors.white.withValues(alpha: 0.35),
                                        Colors.white.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Text filled with a gradient.
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, required this.style, this.gradient = Neon.titleGradient, this.textAlign});
  final String text;
  final TextStyle? style;
  final Gradient gradient;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: (r) => gradient.createShader(r),
    child: Text(text, style: style, textAlign: textAlign),
  );
}

/// A ball in the player's equipped skin (or [skin] for shop previews):
/// - ball_neon: glossy gem (deep core, inner bounce light, specular highlight, rim, halo)
/// - ball_candy: soft pastel sweet with a white swirl
/// - ball_planet: glowing planet with a tilted ring
/// - ball_emoji: glossy ball with a cute face
class NeonBall extends StatelessWidget {
  const NeonBall({super.key, required this.color, required this.size, this.glow = 1, this.skin});
  final Color color;
  final double size;
  final double glow;
  final String? skin;

  @override
  // RepaintBoundary: the ball (with its blurred glow) is drawn once and reused while it moves,
  // instead of being repainted every animation frame.
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BallPainter(color, glow, skin ?? Cosmetics.ball.value)),
    ),
  );
}

class _BallPainter extends CustomPainter {
  _BallPainter(this.color, this.glow, this.skin);
  final Color color;
  final double glow;
  final String skin;

  @override
  void paint(Canvas canvas, Size s) {
    final r = s.width / 2;
    final c = Offset(r, r);
    switch (skin) {
      case 'ball_candy':
        _candy(canvas, c, r);
      case 'ball_planet':
        _planet(canvas, c, r);
      case 'ball_emoji':
        _gem(canvas, c, r, highlight: 0.75);
        _face(canvas, c, r);
      default:
        _gem(canvas, c, r);
    }
  }

  void _halo(Canvas canvas, Offset c, double r, double strength) => canvas.drawCircle(
    c,
    r * 0.95,
    Paint()
      ..color = color.withValues(alpha: strength * glow)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.55 * glow),
  );

  void _gem(Canvas canvas, Offset c, double r, {double highlight = 1}) {
    final rect = Rect.fromCircle(center: c, radius: r);
    _halo(canvas, c, r, 0.5);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.32, -0.38),
          radius: 1.05,
          colors: [Color.lerp(color, Colors.white, 0.62)!, color, Color.lerp(color, Colors.black, 0.5)!],
          stops: const [0, 0.48, 1],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.1, 0.75),
          radius: 0.6,
          colors: [Color.lerp(color, Colors.white, 0.45)!.withValues(alpha: 0.75), color.withValues(alpha: 0)],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r - r * 0.03,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.06
        ..color = Color.lerp(color, Colors.black, 0.55)!.withValues(alpha: 0.45),
    );
    _shine(canvas, c, r, highlight);
  }

  void _shine(Canvas canvas, Offset c, double r, double strength) {
    canvas.save();
    canvas.translate(c.dx - r * 0.33, c.dy - r * 0.4);
    canvas.rotate(-0.55);
    final oval = Rect.fromCenter(center: Offset.zero, width: r * 0.7, height: r * 0.38);
    canvas.drawOval(
      oval,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.95 * strength),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(oval),
    );
    canvas.restore();
    canvas.drawCircle(c + Offset(r * 0.38, -r * 0.12), r * 0.07, Paint()..color = Colors.white.withValues(alpha: 0.75 * strength));
  }

  void _candy(Canvas canvas, Offset c, double r) {
    final rect = Rect.fromCircle(center: c, radius: r);
    final pastel = Color.lerp(color, Colors.white, 0.25)!;
    _halo(canvas, c, r, 0.3);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.2, -0.3),
          colors: [Color.lerp(pastel, Colors.white, 0.35)!, pastel, Color.lerp(color, Colors.black, 0.2)!],
          stops: const [0, 0.6, 1],
        ).createShader(rect),
    );
    // White swirl stripes, clipped to the ball.
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    final swirl = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * 0.22
      ..color = Colors.white.withValues(alpha: 0.6);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.55), -2.6, 2.2, false, swirl);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.55), 0.55, 2.2, false, swirl..color = Colors.white.withValues(alpha: 0.35));
    canvas.restore();
    canvas.drawCircle(c + Offset(-r * 0.35, -r * 0.42), r * 0.14, Paint()..color = Colors.white.withValues(alpha: 0.9));
  }

  void _planet(Canvas canvas, Offset c, double r) {
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.14
      ..color = Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: 0.9);
    final ring = Rect.fromCenter(center: Offset.zero, width: r * 2.5, height: r * 0.7);
    // Back half of the ring, then the planet, then the front half.
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.4);
    canvas.drawArc(ring, math.pi, math.pi, false, ringPaint);
    canvas.restore();
    _gem(canvas, c, r * 0.86, highlight: 0.8);
    // A darker band across the planet.
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r * 0.86)));
    canvas.drawRect(
      Rect.fromCenter(center: c + Offset(0, r * 0.25), width: r * 2, height: r * 0.18),
      Paint()..color = Color.lerp(color, Colors.black, 0.35)!.withValues(alpha: 0.35),
    );
    canvas.restore();
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.4);
    canvas.drawArc(ring, 0, math.pi, false, ringPaint);
    canvas.restore();
  }

  void _face(Canvas canvas, Offset c, double r) {
    final ink = Paint()..color = const Color(0xFF1B1035);
    canvas.drawOval(Rect.fromCenter(center: c + Offset(-r * 0.3, -r * 0.05), width: r * 0.16, height: r * 0.24), ink);
    canvas.drawOval(Rect.fromCenter(center: c + Offset(r * 0.3, -r * 0.05), width: r * 0.16, height: r * 0.24), ink);
    canvas.drawCircle(c + Offset(-r * 0.27, -r * 0.1), r * 0.035, Paint()..color = Colors.white);
    canvas.drawCircle(c + Offset(r * 0.33, -r * 0.1), r * 0.035, Paint()..color = Colors.white);
    canvas.drawArc(
      Rect.fromCenter(center: c + Offset(0, r * 0.18), width: r * 0.55, height: r * 0.4),
      0.25,
      math.pi - 0.5,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = r * 0.08
        ..color = const Color(0xFF1B1035),
    );
    final blush = Paint()..color = const Color(0xFFFF6FA8).withValues(alpha: 0.45);
    canvas.drawCircle(c + Offset(-r * 0.52, r * 0.2), r * 0.11, blush);
    canvas.drawCircle(c + Offset(r * 0.52, r * 0.2), r * 0.11, blush);
  }

  @override
  bool shouldRepaint(covariant _BallPainter old) => old.color != color || old.glow != glow || old.skin != skin;
}

/// Small glass pill used for HUD values (timer, moves, progress).
class StatPill extends StatelessWidget {
  const StatPill({super.key, required this.icon, required this.value, this.color});
  final IconData icon;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => GlassCard(
    radius: 999,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: color ?? Neon.cyan),
        const SizedBox(width: 6),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 16,
            color: color ?? Colors.white,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// Static preview of a background theme (shop).
class BackgroundSwatch extends StatelessWidget {
  const BackgroundSwatch({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _SwatchPainter(_BgTheme.of(id)), size: Size.infinite);
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.th);
  final _BgTheme th;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: th.base).createShader(rect),
    );
    void glow(Color c, double x, double y, double r) {
      final center = Offset(x * size.width, y * size.height);
      final radius = r * size.longestSide;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              c.withValues(alpha: th.glowAlpha + 0.1),
              c.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(th.glows[0], 0.2, 0.2, 0.6);
    glow(th.glows[1], 0.85, 0.6, 0.55);
    glow(th.glows[2], 0.3, 0.95, 0.5);
    final star = Paint()..color = Colors.white.withValues(alpha: 0.5);
    for (var i = 0; i < th.stars ~/ 4; i++) {
      final r = math.Random(i * 31);
      canvas.drawCircle(Offset(r.nextDouble() * size.width, r.nextDouble() * size.height), 0.8 + r.nextDouble(), star);
    }
  }

  @override
  bool shouldRepaint(covariant _SwatchPainter old) => old.th != th;
}

/// 0-3 stars (filled gold / empty outline). With [animate], the earned stars pop in one by one.
class StarRow extends StatefulWidget {
  const StarRow({super.key, required this.stars, this.size = 20, this.animate = false});
  final int stars;
  final double size;
  final bool animate;

  @override
  State<StarRow> createState() => _StarRowState();
}

class _StarRowState extends State<StarRow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Builder(
            builder: (context) {
              final earned = i < widget.stars;
              // Stagger: star i pops during [i*0.25, i*0.25+0.5] of the animation.
              final t = ((_c.value - i * 0.25) / 0.5).clamp(0.0, 1.0);
              final scale = earned ? Curves.elasticOut.transform(t) : 1.0;
              final middle = i == 1 && widget.size > 30; // the big win-card row: raised middle star
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: widget.size * 0.06),
                child: Transform.translate(
                  offset: Offset(0, middle ? -widget.size * 0.18 : 0),
                  child: Transform.scale(
                    scale: earned && widget.animate ? scale : 1,
                    child: Icon(
                      earned ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: widget.size,
                      color: earned ? Neon.amber : Colors.white.withValues(alpha: 0.28),
                      shadows: earned ? [Shadow(color: Neon.amber.withValues(alpha: 0.7), blurRadius: widget.size * 0.4)] : null,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    ),
  );
}
