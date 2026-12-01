import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import 'battle_controller.dart';
import 'battle_screen.dart';
import 'models.dart';

/// Mode selection: global quick match (1v1 / 4 players) or a private room with a code.
class LobbyScreen extends ConsumerStatefulWidget {
  const LobbyScreen({super.key});

  @override
  ConsumerState<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends ConsumerState<LobbyScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _go(Future<void> Function(BattleController c) action) async {
    final c = ref.read(battleProvider.notifier);
    await action(c);
    if (!mounted) return;
    final s = ref.read(battleProvider);
    if (s.phase != BattlePhase.idle && s.phase != BattlePhase.cancelled) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const BattleScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(battleProvider);
    final theme = Theme.of(context);

    ref.listen(battleProvider.select((s) => s.message), (_, msg) {
      if (msg != null && ModalRoute.of(context)?.isCurrent == true) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        ref.read(battleProvider.notifier).dismissMessage();
      }
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Multiplayer')),
      bottomNavigationBar: const AdBanner(),
      body: AbsorbPointer(
        absorbing: state.busy,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Quick match', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            const Text('Race players worldwide on the same puzzle. Fastest correct solve wins.'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: _ModeCard(
                  icon: Icons.person,
                  title: '1 vs 1',
                  subtitle: '90 seconds',
                  onTap: () => _go((c) => c.quickMatch(MatchType.oneVsOne)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ModeCard(
                  icon: Icons.groups,
                  title: '4 players',
                  subtitle: '120 seconds',
                  onTap: () => _go((c) => c.quickMatch(MatchType.fourPlayers)),
                ),
              ),
            ]),
            const SizedBox(height: 32),
            Text('Play with friends', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            const Text('Create a private room and share the 6-character code.'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => _go((c) => c.createRoom(MatchType.oneVsOne)),
                  child: const Text('Room for 2'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => _go((c) => c.createRoom(MatchType.fourPlayers)),
                  child: const Text('Room for 4'),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  decoration: const InputDecoration(labelText: 'Room code', counterText: '', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: () {
                  if (_code.text.trim().length == 6) _go((c) => c.joinRoom(_code.text));
                },
                child: const Text('Join'),
              ),
            ]),
            if (state.busy) const Padding(padding: EdgeInsets.only(top: 24), child: Center(child: CircularProgressIndicator())),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(children: [
            Icon(icon, size: 36, color: scheme.onPrimaryContainer),
            const SizedBox(height: 8),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ),
    );
  }
}
