import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../core/providers.dart';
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
    final theme = Theme.of(context);

    void open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

    return Scaffold(
      bottomNavigationBar: const AdBanner(),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.person_outline),
                  label: Text(profile.maybeWhen(
                    data: (p) => '${p.displayName} · ${p.coins} 🪙',
                    orElse: () => 'Profile',
                  )),
                  onPressed: () => open(const ProfileScreen()),
                ),
              ),
              const Spacer(),
              Text('Sort Lab', textAlign: TextAlign.center, style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('Sort the balls. Beat your friends.', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
              const Spacer(),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Play'),
                onPressed: () => open(const LevelSelectScreen()),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                icon: const Icon(Icons.groups),
                label: const Text('Multiplayer'),
                onPressed: () => open(const LobbyScreen()),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                icon: const Icon(Icons.emoji_events),
                label: const Text('Tournaments'),
                onPressed: () => open(const TournamentsScreen()),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    icon: Badge(
                      isLabelVisible: pendingRequests > 0,
                      label: Text('$pendingRequests'),
                      child: const Icon(Icons.people),
                    ),
                    label: const Text('Friends'),
                    onPressed: () => open(const FriendsScreen()),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    icon: const Icon(Icons.leaderboard),
                    label: const Text('Ranks'),
                    onPressed: () => open(const LeaderboardScreen()),
                  ),
                ),
              ]),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
