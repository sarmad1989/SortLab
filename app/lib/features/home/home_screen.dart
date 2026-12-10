import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../core/providers.dart';
import '../../ui/neon.dart';
import '../engagement/achievements_screen.dart';
import '../engagement/daily_and_missions.dart';
import '../engagement/engagement_models.dart';
import '../engagement/engagement_widgets.dart';
import '../engagement/shop_screen.dart';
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
    final summary = ref.watch(summaryProvider).value;
    final pendingRequests = ref.watch(friendsProvider).maybeWhen(data: (d) => d.incoming.length, orElse: () => 0);

    Future<void> open(Widget screen) async {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
      ref.invalidate(summaryProvider); // coins, missions, achievements may have changed
    }

    return EngagementWatcher(
      child: Scaffold(
        bottomNavigationBar: const AdBanner(),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(profileProvider);
              await ref.refresh(summaryProvider.future).catchError((_) => summary!);
            },
            child: LayoutBuilder(builder: (context, c) {
              final compact = c.maxHeight < 700;
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: c.maxHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Player bar: level ring, name + league, coins.
                            GestureDetector(
                              onTap: () => open(const ProfileScreen()),
                              child: Row(children: [
                                LevelBadge(level: summary?.level ?? 1, progress: summary?.levelProgress ?? 0),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(profile.maybeWhen(data: (p) => p.displayName, orElse: () => 'Guest'),
                                        overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                                    const SizedBox(height: 3),
                                    if (summary != null) LeagueChip(league: summary.league.name, rating: summary.rating, compact: true),
                                  ]),
                                ),
                                CoinPill(coins: summary?.coins ?? profile.maybeWhen(data: (p) => p.coins, orElse: () => 0)),
                              ]),
                            ),
                            SizedBox(height: compact ? 4 : 16),
                            _Hero(size: compact ? 120 : 165),
                            GradientText('Sort Lab',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.displayMedium?.copyWith(fontSize: compact ? 42 : 52)),
                            const Text('Sort the balls. Race the world.',
                                textAlign: TextAlign.center, style: TextStyle(color: Neon.textDim, fontSize: 15, letterSpacing: 0.3)),
                            SizedBox(height: compact ? 14 : 26),
                            GlowButton(
                              label: 'Play',
                              subtitle: 'Solo levels',
                              icon: Icons.play_arrow_rounded,
                              onPressed: () => open(const LevelSelectScreen()),
                            ),
                            const SizedBox(height: 12),
                            GlowButton(
                              label: 'Battle',
                              subtitle: '1 vs 1 · 4 players · friends',
                              icon: Icons.bolt_rounded,
                              gradient: Neon.secondaryGradient,
                              onPressed: () => open(const LobbyScreen()),
                            ),
                            const SizedBox(height: 12),
                            // Daily gift + missions.
                            Row(children: [
                              Expanded(child: _DailyCard(summary: summary, onTap: () => showDailyGift(context))),
                              const SizedBox(width: 10),
                              Expanded(child: _MissionsCard(summary: summary, onTap: () => showMissions(context))),
                            ]),
                            const SizedBox(height: 12),
                            Row(children: [
                              _Tile(icon: Icons.emoji_events_rounded, label: 'Cups', color: Neon.amber, onTap: () => open(const TournamentsScreen())),
                              _Tile(icon: Icons.people_alt_rounded, label: 'Friends', color: Neon.pink, badge: pendingRequests, onTap: () => open(const FriendsScreen())),
                              _Tile(icon: Icons.storefront_rounded, label: 'Shop', color: Neon.lime, onTap: () => open(const ShopScreen())),
                              _Tile(icon: Icons.military_tech_rounded, label: 'Awards', color: Neon.violet, onTap: () => open(const AchievementsScreen())),
                              _Tile(icon: Icons.leaderboard_rounded, label: 'Ranks', color: Neon.cyan, onTap: () => open(const LeaderboardScreen())),
                            ]),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _DailyCard extends StatelessWidget {
  const _DailyCard({required this.summary, required this.onTap});
  final Summary? summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final can = summary?.daily.canClaim ?? false;
    return GestureDetector(
      onTap: onTap,
      child: _Pulse(
        active: can,
        child: GlassCard(
          glow: can ? Neon.amber : null,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(children: [
            Badge(isLabelVisible: can, smallSize: 10, backgroundColor: Neon.pink, child: const Text('🎁', style: TextStyle(fontSize: 26))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const _FitLine(Text('Daily gift', style: TextStyle(fontWeight: FontWeight.w800))),
                _FitLine(Text(
                  summary == null ? '…' : (can ? 'Ready to claim!' : '${summary!.daily.streak}-day streak 🔥'),
                  style: TextStyle(fontSize: 12, color: can ? Neon.amber : Neon.textDim, fontWeight: FontWeight.w600),
                )),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MissionsCard extends StatelessWidget {
  const _MissionsCard({required this.summary, required this.onTap});
  final Summary? summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final claimable = s?.claimableMissions ?? 0;
    final done = s?.missions.where((m) => m.claimed).length ?? 0;
    return GestureDetector(
      onTap: onTap,
      child: _Pulse(
        active: claimable > 0,
        child: GlassCard(
          glow: claimable > 0 ? Neon.lime : null,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(children: [
            Badge(
              isLabelVisible: claimable > 0,
              label: Text('$claimable'),
              backgroundColor: Neon.pink,
              child: const Text('🎯', style: TextStyle(fontSize: 26)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const _FitLine(Text('Missions', style: TextStyle(fontWeight: FontWeight.w800))),
                _FitLine(Text(
                  s == null ? '…' : (claimable > 0 ? 'Rewards waiting!' : '$done/${s.missions.length} done today'),
                  style: TextStyle(fontSize: 12, color: claimable > 0 ? Neon.lime : Neon.textDim, fontWeight: FontWeight.w600),
                )),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One line of text that shrinks to fit (never wraps mid-word on narrow phones / large fonts).
class _FitLine extends StatelessWidget {
  const _FitLine(this.child);
  final Text child;

  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: child);
}

/// Gentle breathing scale to draw attention to something claimable.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.active
      ? AnimatedBuilder(
          animation: _c,
          builder: (context, child) => Transform.scale(scale: 1 + 0.025 * math.sin(_c.value * 2 * math.pi), child: child),
          child: widget.child,
        )
      : widget.child;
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
  Widget build(BuildContext context) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: GestureDetector(
            onTap: onTap,
            child: GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 12),
              radius: 18,
              child: Column(children: [
                Badge(
                  isLabelVisible: badge > 0,
                  label: Text('$badge'),
                  backgroundColor: Neon.pink,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.16),
                      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 14)],
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}
