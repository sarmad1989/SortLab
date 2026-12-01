import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../game_engine/puzzle_generator.dart';
import 'single_player_screen.dart';

class LevelSelectScreen extends ConsumerStatefulWidget {
  const LevelSelectScreen({super.key});

  @override
  ConsumerState<LevelSelectScreen> createState() => _LevelSelectScreenState();
}

class _LevelSelectScreenState extends ConsumerState<LevelSelectScreen> {
  @override
  Widget build(BuildContext context) {
    final storage = ref.watch(localStorageProvider);
    final unlocked = storage.highestUnlockedLevel;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Levels')),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 72, mainAxisSpacing: 12, crossAxisSpacing: 12),
        itemCount: Levels.count,
        itemBuilder: (context, i) {
          final level = i + 1;
          final open = level <= unlocked;
          final done = storage.record(level) != null;
          return Material(
            color: done ? scheme.primaryContainer : open ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: open
                  ? () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => SinglePlayerScreen(level: level)));
                      setState(() {}); // refresh unlocks
                    }
                  : null,
              child: Center(
                child: open
                    ? Text('$level', style: Theme.of(context).textTheme.titleMedium)
                    : Icon(Icons.lock, size: 18, color: scheme.outline),
              ),
            ),
          );
        },
      ),
    );
  }
}
