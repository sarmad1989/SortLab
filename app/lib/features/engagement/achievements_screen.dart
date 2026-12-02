import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/fx/game_fx.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../ui/effects.dart';
import '../../ui/neon.dart';
import 'engagement_models.dart';

IconData achievementIcon(String code) => switch (code) {
      final c when c.startsWith('levels') => Icons.grid_view_rounded,
      final c when c.startsWith('streak') => Icons.local_fire_department_rounded,
      final c when c.startsWith('friend') => Icons.people_alt_rounded,
      final c when c.startsWith('shop') => Icons.storefront_rounded,
      final c when c.startsWith('league') => Icons.workspace_premium_rounded,
      'speed_30' => Icons.bolt_rounded,
      'missions_10' => Icons.flag_rounded,
      'podium' => Icons.emoji_events_rounded,
      'four_win' => Icons.groups_rounded,
      _ => Icons.military_tech_rounded,
    };

class AchievementsScreen extends ConsumerWidget {
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(achievementsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Achievements')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(achievementsProvider.future),
        child: list.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(32), child: Text(e is ApiException ? e.friendly : 'Offline'))]),
          data: (items) {
            final done = items.where((a) => a.unlocked).length;
            return ListView(padding: const EdgeInsets.all(16), children: [
              GlassCard(
                child: Row(children: [
                  const Icon(Icons.military_tech_rounded, color: Neon.amber, size: 34),
                  const SizedBox(width: 12),
                  Expanded(child: Text('$done of ${items.length} unlocked', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                ]),
              ),
              const SizedBox(height: 12),
              for (final a in items..sort((x, y) => (y.unlocked ? 1 : 0) - (x.unlocked ? 1 : 0))) _Tile(a: a),
            ]);
          },
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.a});
  final Achievement a;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Opacity(
          opacity: a.unlocked ? 1 : 0.75,
          child: GlassCard(
            glow: a.unlocked ? Neon.amber : null,
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: a.unlocked ? Neon.goldGradient : null,
                  color: a.unlocked ? null : Neon.glass,
                  boxShadow: a.unlocked ? [BoxShadow(color: Neon.amber.withValues(alpha: 0.5), blurRadius: 14)] : null,
                ),
                child: Icon(a.unlocked ? achievementIcon(a.code) : Icons.lock_rounded, color: a.unlocked ? Colors.black : Neon.textDim),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(a.description, style: const TextStyle(fontSize: 12, color: Neon.textDim)),
                  if (!a.unlocked && a.target > 1) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(value: a.progress / a.target, minHeight: 6),
                    ),
                    Text('${a.progress}/${a.target}', style: const TextStyle(fontSize: 11, color: Neon.textDim)),
                  ],
                ]),
              ),
              Text('+${a.coins}', style: const TextStyle(fontWeight: FontWeight.w900, color: Neon.amber)),
              const Icon(Icons.toll_rounded, color: Neon.amber, size: 16),
            ]),
          ),
        ),
      );
}

/// Watches the summary: celebrates level-ups and shows a toast for each new achievement.
/// Put it once on the home screen.
class EngagementWatcher extends ConsumerStatefulWidget {
  const EngagementWatcher({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<EngagementWatcher> createState() => _EngagementWatcherState();
}

class _EngagementWatcherState extends ConsumerState<EngagementWatcher> {
  Future<void> _check(Summary s) async {
    final prefs = await SharedPreferences.getInstance();
    final lastLevel = prefs.getInt('eng.level');
    final seen = prefs.getStringList('eng.ach');
    await prefs.setInt('eng.level', s.level);
    await prefs.setStringList('eng.ach', s.achievements);
    if (!mounted) return;

    // First run on this device: remember silently instead of replaying everything.
    if (seen != null) {
      final fresh = s.achievements.where((c) => !seen.contains(c)).toList();
      if (fresh.isNotEmpty) {
        final all = await ref.read(achievementsProvider.future).catchError((_) => <Achievement>[]);
        if (!mounted) return;
        for (final code in fresh) {
          final a = all.where((x) => x.code == code).firstOrNull;
          GameFx.instance.play(Sfx.complete);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            duration: const Duration(seconds: 3),
            content: Row(children: [
              const Icon(Icons.military_tech_rounded, color: Neon.amber),
              const SizedBox(width: 10),
              Expanded(child: Text('Achievement unlocked: ${a?.title ?? code}${a == null ? '' : '  +${a.coins} coins'}')),
            ]),
          ));
        }
      }
    }
    if (lastLevel != null && s.level > lastLevel && mounted) await _levelUp(s.level);
  }

  Future<void> _levelUp(int level) async {
    GameFx.instance.play(Sfx.win);
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Level up',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 500),
      transitionBuilder: (c, a, _, child) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.elasticOut), child: child),
      pageBuilder: (c, _, _) => ConfettiOverlay(
        trigger: level,
        child: Center(
          child: Material(
            type: MaterialType.transparency,
            child: GlassCard(
              glow: Neon.violet,
              padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('LEVEL UP!', style: TextStyle(letterSpacing: 4, fontWeight: FontWeight.w900, color: Neon.cyan)),
                GradientText('$level', style: const TextStyle(fontSize: 96, fontWeight: FontWeight.w900, height: 1.1)),
                const Text('New shop items may be unlocked!', style: TextStyle(color: Neon.textDim)),
                const SizedBox(height: 16),
                GlowButton(label: 'Awesome!', height: 48, onPressed: () => Navigator.pop(c)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<Summary>>(summaryProvider, (_, next) {
      final s = next.value;
      if (s != null) _check(s);
    });
    return widget.child;
  }
}
