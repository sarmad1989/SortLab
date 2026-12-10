import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/local_storage.dart';
import '../../game_engine/puzzle_generator.dart';
import '../../ui/neon.dart';
import 'single_player_screen.dart';

class LevelSelectScreen extends ConsumerStatefulWidget {
  const LevelSelectScreen({super.key});

  @override
  ConsumerState<LevelSelectScreen> createState() => _LevelSelectScreenState();
}

class _LevelSelectScreenState extends ConsumerState<LevelSelectScreen> {
  static const _tiers = ['Warm-up', 'Easy', 'Medium', 'Tricky', 'Hard', 'Expert'];

  @override
  Widget build(BuildContext context) {
    final storage = ref.watch(localStorageProvider);
    // Rebuilds whenever progress is saved, including levels played via "Next level".
    return ListenableBuilder(listenable: storage, builder: (context, _) => _build(context, storage));
  }

  Widget _build(BuildContext context, LocalStorage storage) {
    final unlocked = storage.highestUnlockedLevel;
    final done = List.generate(Levels.count, (i) => storage.record(i + 1) != null).where((d) => d).length;
    final stars = storage.totalStars(Levels.count);
    // Endless pages shown: up to the page containing the next level to play (at least one page).
    final endlessReached = (unlocked - Levels.count).clamp(1, 1 << 30);
    final endlessShown = ((endlessReached + Levels.endlessPage - 1) ~/ Levels.endlessPage) * Levels.endlessPage;
    var endlessDone = 0;
    for (var l = Levels.count + 1; l < unlocked; l++) {
      if (storage.record(l) != null) endlessDone++;
    }

    Future<void> open(int level) => Navigator.push(context, MaterialPageRoute(builder: (_) => SinglePlayerScreen(level: level)));

    return Scaffold(
      appBar: AppBar(title: const Text('Levels')),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: GlassCard(
                child: Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded, color: Neon.amber),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$done of ${Levels.count} solved', style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(Icons.star_rounded, color: Neon.amber, size: 16),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  '$stars / ${Levels.count * 3}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Neon.textDim, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Flexible: on narrow phones / large fonts the button shrinks its label instead of overflowing.
                    Flexible(
                      child: GlowButton(
                        label: 'Continue',
                        height: 42,
                        icon: Icons.play_arrow_rounded,
                        onPressed: () => open(unlocked < 1 ? 1 : unlocked), // continues into endless levels after 120
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (var tier = 0; tier < _tiers.length; tier++) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                child: Row(
                  children: [
                    Text(_tiers[tier], style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(width: 8),
                    for (var d = 0; d <= tier; d++)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Neon.balls[d % Neon.balls.length]),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 72,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: 20,
                itemBuilder: (context, i) {
                  final level = tier * 20 + i + 1;
                  return _LevelTile(
                    level: level,
                    open: level <= unlocked,
                    solved: storage.record(level) != null,
                    stars: storage.record(level)?.stars,
                    current: level == unlocked,
                    onTap: () => open(level),
                  );
                },
              ),
            ),
          ],
          // Endless: grows a page at a time as the player gets through it.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
              child: Row(
                children: [
                  Text('Endless ∞', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      unlocked > Levels.count ? '$endlessDone solved' : 'Solve level ${Levels.count} to unlock',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: Neon.textDim, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 72, mainAxisSpacing: 12, crossAxisSpacing: 12),
              itemCount: endlessShown,
              itemBuilder: (context, i) {
                final level = Levels.count + i + 1;
                return _LevelTile(
                  level: level,
                  open: level <= unlocked,
                  solved: storage.record(level) != null,
                  stars: storage.record(level)?.stars,
                  current: level == unlocked,
                  onTap: () => open(level),
                );
              },
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}

class _LevelTile extends StatelessWidget {
  const _LevelTile({required this.level, required this.open, required this.solved, required this.current, required this.onTap, this.stars});
  final int level;
  final bool open, solved, current;
  final int? stars; // null: solved before stars existed (shows a tick)
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: solved ? Neon.primaryGradient : null,
      color: solved ? null : (open ? Neon.glass : const Color(0x0AFFFFFF)),
      border: Border.all(color: current ? Neon.cyan : (solved ? Colors.transparent : Neon.glassBorder), width: current ? 2 : 1),
      boxShadow: [
        if (current) BoxShadow(color: Neon.cyan.withValues(alpha: 0.5), blurRadius: 18),
        if (solved) BoxShadow(color: Neon.violet.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4)),
      ],
    );
    return GestureDetector(
      onTap: open ? onTap : null,
      child: Container(
        decoration: decoration,
        child: Center(
          child: open
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      child: Text(
                        '$level',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white, height: 1.1),
                      ),
                    ),
                    if (solved && stars != null)
                      FittedBox(child: StarRow(stars: stars!, size: 13))
                    else if (solved)
                      const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                  ],
                )
              : Icon(Icons.lock_rounded, size: 18, color: Colors.white.withValues(alpha: 0.3)),
        ),
      ),
    );
  }
}
