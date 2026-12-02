import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../engagement/engagement_widgets.dart';

class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Leaderboard'),
            bottom: const TabBar(tabs: [Tab(text: 'Global'), Tab(text: 'Friends')]),
          ),
          body: const TabBarView(children: [_Board(friendsOnly: false), _Board(friendsOnly: true)]),
        ),
      );
}

class _Board extends ConsumerWidget {
  const _Board({required this.friendsOnly});
  final bool friendsOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(leaderboardProvider(friendsOnly));
    final myId = ref.watch(authProvider).current?.playerId;
    final scheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: () => ref.refresh(leaderboardProvider(friendsOnly).future),
      child: board.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(e is ApiException ? e.friendly : 'Could not load the leaderboard.', textAlign: TextAlign.center),
          ),
        ]),
        data: (data) {
          final (top, me) = data;
          if (top.isEmpty || (friendsOnly && top.length == 1)) {
            return ListView(children: [
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(friendsOnly ? 'Add friends to compare ratings.' : 'No ranked matches yet. Be the first!', textAlign: TextAlign.center),
              ),
            ]);
          }
          return ListView(children: [
            if (me != null && top.every((r) => r.playerId != me.playerId))
              ListTile(
                tileColor: scheme.primaryContainer,
                leading: Text('#${me.rank}'),
                title: Text('${me.displayName} (you)'),
                trailing: Text('${me.rating}'),
              ),
            for (final r in top)
              ListTile(
                tileColor: r.playerId == myId ? scheme.primaryContainer : null,
                leading: SizedBox(
                  width: 40,
                  child: Text(switch (r.rank) { 1 => '🥇', 2 => '🥈', 3 => '🥉', _ => '#${r.rank}' },
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                title: Text(r.displayName),
                subtitle: Text('${r.wins} wins · ${r.games} games'),
                trailing: LeagueChip(league: Leagues.forRating(r.rating), rating: r.rating, compact: true),
              ),
          ]);
        },
      ),
    );
  }
}
