import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fx/game_fx.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../ui/cosmetics.dart';
import '../../ui/neon.dart';
import '../../widgets/board_view.dart';
import 'engagement_models.dart';
import 'engagement_widgets.dart';

/// Spend coins on ball skins, tube skins and backgrounds.
class ShopScreen extends ConsumerWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    final summary = ref.watch(summaryProvider).value;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Shop'),
          actions: [if (summary != null) Padding(padding: const EdgeInsets.only(right: 12), child: CoinPill(coins: summary.coins))],
          bottom: TabBar(
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            tabs: [for (final l in ['Balls', 'Tubes', 'Backgrounds']) Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(l)))],
          ),
        ),
        body: shop.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text(e is ApiException ? e.friendly : 'Could not load the shop.')),
          data: (items) => TabBarView(children: [
            for (final kind in ['ball', 'tube', 'background'])
              GridView.count(
                padding: const EdgeInsets.all(16),
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.78,
                children: [
                  for (final item in items.where((i) => i.kind == kind))
                    _ItemCard(item: item, coins: summary?.coins ?? 0, level: summary?.level ?? 1),
                ],
              ),
          ]),
        ),
      ),
    );
  }
}

class _ItemCard extends ConsumerStatefulWidget {
  const _ItemCard({required this.item, required this.coins, required this.level});
  final ShopItem item;
  final int coins, level;

  @override
  ConsumerState<_ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends ConsumerState<_ItemCard> {
  bool _busy = false;

  Future<void> _act() async {
    final item = widget.item;
    final api = ref.read(apiProvider);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (item.owned) {
        await api.post('/shop/${item.id}/equip');
        GameFx.instance.play(Sfx.pick);
      } else {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Buy ${item.name}?'),
            content: Text('${item.price} coins'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Buy')),
            ],
          ),
        );
        if (ok != true) return;
        await api.post('/shop/${item.id}/buy');
        GameFx.instance.play(Sfx.win);
        messenger.showSnackBar(SnackBar(content: Text('${item.name} unlocked and equipped!')));
      }
      Cosmetics.applyItem(item.id, item.kind);
      ref.invalidate(shopProvider);
      ref.invalidate(summaryProvider);
      ref.invalidate(profileProvider);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(switch (e.code) {
        'not_enough_coins' => 'Not enough coins yet. Win battles and missions to earn more!',
        'level_too_low' => 'Reach level ${item.minLevel} to unlock this.',
        _ => e.friendly,
      })));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _preview() {
    final item = widget.item;
    return switch (item.kind) {
      // FittedBox: three balls shrink to fit narrow cards instead of overflowing.
      'ball' => FittedBox(child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final c in [0, 1, 3]) Padding(padding: const EdgeInsets.all(3), child: NeonBall(color: Neon.balls[c], size: 36, skin: item.id)),
        ])),
      'tube' => TubePreview(skin: item.id),
      _ => ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 110, height: 90, child: BackgroundSwatch(id: item.id))),
    };
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final locked = !item.owned && widget.level < item.minLevel;
    final label = item.equipped
        ? 'Equipped'
        : item.owned
            ? 'Equip'
            : locked
                ? 'Level ${item.minLevel}'
                : '${item.price}';
    return GlassCard(
      glow: item.equipped ? Neon.lime : null,
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Expanded(child: Center(child: _preview())),
        Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: item.equipped || locked || _busy ? null : _act,
            style: FilledButton.styleFrom(
              backgroundColor: item.owned ? Neon.cyan : Neon.amber,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            icon: Icon(
              item.equipped ? Icons.check_rounded : (item.owned ? Icons.brush_rounded : (locked ? Icons.lock_rounded : Icons.toll_rounded)),
              size: 18,
            ),
            label: Text(label),
          ),
        ),
      ]),
    );
  }
}
