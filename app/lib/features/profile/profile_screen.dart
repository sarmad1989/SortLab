import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/google_account_service.dart';
import '../../core/reminders/reminder_service.dart';
import '../../core/config.dart';
import '../../core/fx/game_fx.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../multiplayer/battle_controller.dart';
import '../multiplayer/models.dart';

const _regionNames = {
  'auto': 'Automatic (from my country)',
  'na': 'North America',
  'sa': 'South America',
  'eu': 'Europe',
  'me': 'Middle East',
  'af': 'Africa',
  'sas': 'South Asia',
  'as': 'East & Southeast Asia',
  'oc': 'Oceania',
};

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _name = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _patch(Map<String, Object> body, String ok) async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).patch('/players/me', body);
      ref.invalidate(profileProvider);
      _toast(ok);
    } on ApiException catch (e) {
      _toast(e.code == 'invalid_region' ? 'Unknown region.' : e.friendly);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _refreshAll() {
    _name.clear();
    ref.invalidate(profileProvider);
    ref.invalidate(friendsProvider);
    ref.invalidate(tournamentsProvider);
    ref.invalidate(leaderboardProvider);
  }

  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently erases your online profile: name, friend code, friends, Google link, rating, '
          'coins, XP and tournament entries. It can\'t be undone.\n\n'
          'Your single-player level progress stays on this phone. You\'ll continue as a new guest.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      await ref.read(battleProvider.notifier).leave();
      await ref.read(apiProvider).delete('/players/me');
      await ref.read(signalRProvider).disconnect();
      await ref.read(authProvider).signOutLocal();
      _refreshAll();
      if (!mounted) return;
      _toast('Your account was deleted.');
      Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      _toast('Could not delete the account: ${e.friendly}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _google({required bool restore}) async {
    final svc = ref.read(googleAccountProvider);
    setState(() => _saving = true);
    try {
      final r = restore ? await svc.restore() : await svc.link();
      switch (r) {
        case GoogleLinkResult.linked:
          _toast('Google account linked. Your progress is safe.');
          _refreshAll();
        case GoogleLinkResult.switchedAccount:
          _toast('Welcome back! Progress restored.');
          _refreshAll();
        case GoogleLinkResult.inUseByOtherAccount:
          if (!mounted) return;
          final sw = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Account already exists'),
              content: const Text(
                  'This Google account is linked to another Sort Lab profile. Switch to it? '
                  'This guest profile will be left behind.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Switch')),
              ],
            ),
          );
          if (sw == true && await svc.switchToLinkedAccount()) {
            _toast('Switched to your Google profile.');
            _refreshAll();
          }
        case GoogleLinkResult.cancelled:
          break;
        case GoogleLinkResult.notConfigured:
          _toast('Google sign-in is not configured for this build.');
      }
    } on ApiException catch (e) {
      _toast(e.code == 'already_linked' ? 'This profile is linked to a different Google account.' : e.friendly);
    } catch (e) {
      _toast('Google sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: profile.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(e is ApiException ? e.friendly : 'Offline'),
            TextButton(onPressed: () => ref.invalidate(profileProvider), child: const Text('Retry')),
          ]),
        ),
        data: (p) {
          if (_name.text.isEmpty) _name.text = p.displayName;
          return AbsorbPointer(
            absorbing: _saving,
            child: ListView(padding: const EdgeInsets.all(20), children: [
              TextField(
                controller: _name,
                maxLength: 20,
                decoration: InputDecoration(
                  labelText: 'Display name',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.check),
                    onPressed: () => _patch({'displayName': _name.text.trim()}, 'Name updated'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 12, runSpacing: 12, children: [
                _Stat('Coins', '${p.coins} 🪙'),
                _Stat('XP', '${p.totalXp}'),
                _Stat('Rating', '${p.rating}'),
                _Stat('Matches', '${p.totalMatches}'),
                _Stat('Wins', '${p.totalWins}'),
              ]),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: p.region != null && _regionNames.containsKey(p.region) ? p.region : 'auto',
                decoration: const InputDecoration(
                  labelText: 'Matchmaking region',
                  helperText: 'You are matched in your region first, then worldwide after ~10 s.',
                  border: OutlineInputBorder(),
                ),
                items: [for (final e in _regionNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) {
                  if (v != null) _patch({'region': v}, 'Region updated');
                },
              ),
              const SizedBox(height: 20),
              _AccountCard(profile: p, onLink: () => _google(restore: false), onRestore: () => _google(restore: true)),
              if (_saving) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
              const SizedBox(height: 16),
              ValueListenableBuilder<bool>(
                valueListenable: GameFx.instance.sound,
                builder: (context, on, _) => SwitchListTile(
                  secondary: const Icon(Icons.volume_up_rounded),
                  title: const Text('Sound effects'),
                  value: on,
                  onChanged: GameFx.instance.setSound,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: GameFx.instance.haptics,
                builder: (context, on, _) => SwitchListTile(
                  secondary: const Icon(Icons.vibration_rounded),
                  title: const Text('Vibration'),
                  value: on,
                  onChanged: GameFx.instance.setHaptics,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: ReminderService.instance.enabled,
                builder: (context, on, _) => SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_rounded),
                  title: const Text('Daily reminders'),
                  subtitle: const Text('Gift, daily challenge and level reminders'),
                  value: on,
                  onChanged: (v) => ReminderService.instance.setEnabled(v, ref.read(localStorageProvider)),
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder<bool>(
                future: ref.read(adServiceProvider).privacyOptionsRequired(),
                builder: (context, snap) => snap.data == true
                    ? ListTile(
                        leading: const Icon(Icons.tune_rounded),
                        title: const Text('Privacy options (ads)'),
                        subtitle: const Text('Change your ad consent choices'),
                        onTap: () => ref.read(adServiceProvider).showPrivacyOptions(),
                      )
                    : const SizedBox.shrink(),
              ),
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text('Privacy policy'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => launchUrl(Uri.parse(AppConfig.privacyPolicyUrl), mode: LaunchMode.externalApplication),
              ),
              ListTile(
                leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
                title: Text('Delete account', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                subtitle: const Text('Erases your online profile, friends, rating and rewards'),
                onTap: _deleteAccount,
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.profile, required this.onLink, required this.onRestore});
  final PlayerProfile profile;
  final VoidCallback onLink;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (profile.isLinked) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.verified_user, color: Colors.green),
          title: const Text('Linked to Google'),
          subtitle: Text(profile.email ?? 'Your progress is backed up.'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Guest account', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Your progress lives on this device. If you uninstall or lose this phone it cannot be recovered '
            'unless you link a Google account.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (AppConfig.googleEnabled) ...[
            FilledButton.icon(icon: const Icon(Icons.link), label: const Text('Link Google account'), onPressed: onLink),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: onRestore, child: const Text('Restore progress from Google')),
          ] else
            Text('Google linking is not configured in this build.', style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 100,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}
