import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../core/providers.dart';
import '../../ui/neon.dart';
import '../leaderboard/leaderboard_screen.dart';
import '../multiplayer/lobby_screen.dart';
import '../profile/profile_screen.dart';
import '../single_player/level_select_screen.dart';
import '../social/friends_screen.dart';
import '../tournaments/tournaments_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final pendingRequests = ref.watch(friendsProvider).maybeWhen(data: (d) => d.incoming.length, orElse: () => 0);

    void open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

    return Scaffold(
      bottomNavigationBar: const AdBanner(),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final compact = c.maxHeight < 640;
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Top bar: profile chip with coins.
                        Align(
                          alignment: Alignment.centerRight,
                          child: GestureDetector(
                            onTap: () => open(const ProfileScreen()),
                            child: GlassCard(
                              radius: 999,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.person_rounded, size: 18, color: Neon.cyan),
                                const SizedBox(width: 6),
                                Text(profile.maybeWhen(data: (p) => p.displayName, orElse: () => 'Profile'),
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                ...profile.maybeWhen(
                                  data: (p) => [
                                    const SizedBox(width: 10),
                                    const Icon(Icons.toll_rounded, size: 18, color: Neon.amber),
                                    const SizedBox(width: 4),
                                    Text('${p.coins}', style: const TextStyle(fontWeight: FontWeight.w800, color: Neon.amber)),
                                  ],
                                  orElse: () => const <Widget>[],
                                ),
                              ]),
                            ),
                          ),
                        ),
                        SizedBox(height: compact ? 8 : 24),
                        _Hero(size: compact ? 150 : 200),
                        const SizedBox(height: 8),
                        GradientText('Sort Lab',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.displayMedium?.copyWith(fontSize: compact ? 46 : 56)),
                        const SizedBox(height: 6),
                        const Text('Sort the balls. Race the world.',
                            textAlign: TextAlign.center, style: TextStyle(color: Neon.textDim, fontSize: 16, letterSpacing: 0.3)),
                        SizedBox(height: compact ? 20 : 40),
                        GlowButton(
                          label: 'Play',
                          subtitle: 'Solo levels',
                          icon: Icons.play_arrow_rounded,
                          onPressed: () => open(const LevelSelectScreen()),
                        ),
                        const SizedBox(height: 14),
                        GlowButton(
                          label: 'Battle',
                          subtitle: '1 vs 1 · 4 players · friends',
                          icon: Icons.bolt_rounded,
                          gradient: Neon.secondaryGradient,
                          onPressed: () => open(const LobbyScreen()),
                        ),
                        const SizedBox(height: 14),
                        Row(children: [
                          Expanded(child: _Tile(icon: Icons.emoji_events_rounded, label: 'Tournaments', color: Neon.amber, onTap: () => open(const TournamentsScreen()))),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _Tile(
                              icon: Icons.people_alt_rounded,
                              label: 'Friends',
                              color: Neon.pink,
                              badge: pendingRequests,
                              onTap: () => open(const FriendsScreen()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: _Tile(icon: Icons.leaderboard_rounded, label: 'Ranks', color: Neon.cyan, onTap: () => open(const LeaderboardScreen()))),
                        ]),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// The logo floating gently with a pulsing glow behind it.
class _Hero extends StatefulWidget {
  const _Hero({required this.size});
  final double size;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value * 2 * math.pi;
          return SizedBox(
            height: widget.size,
            child: Stack(alignment: Alignment.center, children: [
              Container(
                width: widget.size * (0.85 + 0.06 * math.sin(t)),
                height: widget.size * (0.85 + 0.06 * math.sin(t)),
                decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                  BoxShadow(color: Neon.violet.withValues(alpha: 0.45), blurRadius: 60, spreadRadius: 4),
                  BoxShadow(color: Neon.cyan.withValues(alpha: 0.18), blurRadius: 90, spreadRadius: 10),
                ]),
              ),
              Transform.translate(
                offset: Offset(0, 6 * math.sin(t)),
                child: Transform.rotate(angle: 0.03 * math.sin(t * 0.5), child: child),
              ),
            ]),
          );
        },
        child: Image.asset('assets/images/logo.png', height: widget.size * 0.92, filterQuality: FilterQuality.medium),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.color, required this.onTap, this.badge = 0});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              backgroundColor: Neon.pink,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.16),
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 16)],
                ),
                child: Icon(icon, color: color, size: 26),
              ),
            ),
            const SizedBox(height: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ]),
        ),
      );
}
