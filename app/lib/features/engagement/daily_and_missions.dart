import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../ui/neon.dart';
import 'engagement_models.dart';
import 'engagement_widgets.dart';

/// 7-day login calendar with a claim button.
Future<void> showDailyGift(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _DailyGiftSheet(),
    );

class _DailyGiftSheet extends ConsumerStatefulWidget {
  const _DailyGiftSheet();

  @override
  ConsumerState<_DailyGiftSheet> createState() => _DailyGiftSheetState();
}

class _DailyGiftSheetState extends ConsumerState<_DailyGiftSheet> {
  bool _busy = false;

  Future<void> _claim() async {
    setState(() => _busy = true);
    try {
      final r = ClaimResult.fromJson(await ref.read(apiProvider).post('/me/daily/claim'));
      if (!mounted) return;
      showRewardBurst(context, coins: r.coins, xp: r.xp);
      ref.invalidate(summaryProvider);
      ref.invalidate(profileProvider);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.code == 'already_claimed' ? 'Already claimed today.' : e.friendly)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(summaryProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: summary.when(
          loading: () => const SizedBox(height: 240, child: Center(child: CircularProgressIndicator())),
          error: (e, _) => SizedBox(height: 160, child: Center(child: Text(e is ApiException ? e.friendly : 'Offline'))),
          data: (s) {
            final d = s.daily;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('🎁', style: TextStyle(fontSize: 44)),
              GradientText('Daily gift', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(d.streak > 0 ? '${d.streak}-day streak 🔥  Come back tomorrow for more!' : 'Claim every day for bigger rewards',
                  style: const TextStyle(color: Neon.textDim)),
              const SizedBox(height: 18),
              Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
                for (var i = 0; i < 7; i++) _DayTile(day: i + 1, coins: d.rewards[i], state: _stateOf(d, i)),
              ]),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: GlowButton(
                  label: d.canClaim ? 'Claim ${d.rewards[d.dayIndex]} coins' : 'Claimed today ✓',
                  icon: d.canClaim ? Icons.card_giftcard_rounded : null,
                  gradient: Neon.goldGradient,
                  onPressed: d.canClaim && !_busy ? _claim : null,
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }

  static _Day _stateOf(DailyStatus d, int i) {
    if (d.canClaim) return i < d.dayIndex ? _Day.done : (i == d.dayIndex ? _Day.today : _Day.future);
    return i <= d.dayIndex ? _Day.done : _Day.future;
  }
}

enum _Day { done, today, future }

class _DayTile extends StatelessWidget {
  const _DayTile({required this.day, required this.coins, required this.state});
  final int day, coins;
  final _Day state;

  @override
  Widget build(BuildContext context) {
    final big = day == 7;
    return Container(
      width: big ? 156 : 72,
      height: 88,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: state == _Day.today ? Neon.goldGradient : null,
        color: state == _Day.today ? null : (state == _Day.done ? const Color(0x3384E534) : Neon.glass),
        border: Border.all(color: state == _Day.done ? Neon.lime : Neon.glassBorder),
        boxShadow: state == _Day.today ? [BoxShadow(color: Neon.amber.withValues(alpha: 0.6), blurRadius: 18)] : null,
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('Day $day', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: state == _Day.today ? Colors.black : Neon.textDim)),
        const SizedBox(height: 4),
        state == _Day.done
            ? const Icon(Icons.check_circle_rounded, color: Neon.lime, size: 28)
            : Icon(big ? Icons.redeem_rounded : Icons.toll_rounded, color: state == _Day.today ? Colors.black : Neon.amber, size: big ? 30 : 24),
        const SizedBox(height: 2),
        Text('$coins', style: TextStyle(fontWeight: FontWeight.w900, color: state == _Day.today ? Colors.black : Colors.white)),
      ]),
    );
  }
}

/// Today's three missions with progress and claim buttons.
Future<void> showMissions(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _MissionsSheet(),
    );

class _MissionsSheet extends ConsumerStatefulWidget {
  const _MissionsSheet();

  @override
  ConsumerState<_MissionsSheet> createState() => _MissionsSheetState();
}

class _MissionsSheetState extends ConsumerState<_MissionsSheet> {
  String? _claiming;

  Future<void> _claim(Mission m) async {
    setState(() => _claiming = m.code);
    try {
      final r = ClaimResult.fromJson(await ref.read(apiProvider).post('/me/missions/${m.code}/claim'));
      if (!mounted) return;
      showRewardBurst(context, coins: r.coins, xp: r.xp);
      ref.invalidate(summaryProvider);
      ref.invalidate(profileProvider);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.friendly)));
    } finally {
      if (mounted) setState(() => _claiming = null);
    }
  }

  static IconData _icon(String code) => switch (code) {
        'solve_levels' => Icons.grid_view_rounded,
        'fast_level' => Icons.timer_rounded,
        'play_battles' => Icons.bolt_rounded,
        'win_battles' => Icons.emoji_events_rounded,
        _ => Icons.today_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(summaryProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: summary.when(
          loading: () => const SizedBox(height: 240, child: Center(child: CircularProgressIndicator())),
          error: (e, _) => SizedBox(height: 160, child: Center(child: Text(e is ApiException ? e.friendly : 'Offline'))),
          data: (s) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('🎯', textAlign: TextAlign.center, style: TextStyle(fontSize: 44)),
            GradientText('Daily missions', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
            const Text('New missions every day at midnight (UTC)', textAlign: TextAlign.center, style: TextStyle(color: Neon.textDim)),
            const SizedBox(height: 16),
            for (final m in s.missions)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  glow: m.complete && !m.claimed ? Neon.lime : null,
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Neon.violet.withValues(alpha: 0.2)),
                      child: Icon(_icon(m.code), color: Neon.cyan),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(m.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: m.target == 0 ? 1 : m.progress / m.target,
                            minHeight: 8,
                            color: m.complete ? Neon.lime : Neon.cyan,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('${m.progress}/${m.target} · +${m.coins} coins · +${m.xp} XP',
                            style: const TextStyle(fontSize: 12, color: Neon.textDim)),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    m.claimed
                        ? const Icon(Icons.check_circle_rounded, color: Neon.lime, size: 30)
                        : FilledButton(
                            onPressed: m.complete && _claiming == null ? () => _claim(m) : null,
                            style: FilledButton.styleFrom(backgroundColor: Neon.lime, foregroundColor: Colors.black),
                            child: const Text('Claim'),
                          ),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
