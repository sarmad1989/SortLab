import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import 'report_dialog.dart';
import 'social_models.dart';

class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _run(Future<void> Function() body) async {
    setState(() => _busy = true);
    try {
      await body();
      ref.invalidate(friendsProvider);
    } on ApiException catch (e) {
      _toast(switch (e.code) {
        'friend_code_not_found' => 'No player with that code.',
        'cannot_add_self' => 'That\'s your own code 🙂',
        'friend_limit_reached' => 'Friend list is full.',
        'too_many_pending_requests' => 'Too many pending requests.',
        _ => e.friendly,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() => _run(() async {
        final code = _code.text.trim();
        if (code.length < 6) return;
        final res = await ref.read(apiProvider).post('/friends/requests', {'friendCode': code}) as Map;
        _code.clear();
        _toast(switch (res['status']) {
          'accepted' => 'You are now friends!',
          'already_friends' => 'Already friends.',
          'request_pending' => 'Request already sent.',
          _ => 'Friend request sent.',
        });
      });

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(friendsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Friends')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(friendsProvider.future),
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(e is ApiException ? e.friendly : 'Could not load friends.', textAlign: TextAlign.center),
            ),
          ]),
          data: (d) => ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Your friend code', style: theme.textTheme.titleSmall),
                  Row(children: [
                    Expanded(
                      child: SelectableText(d.myFriendCode,
                          style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: 4, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      tooltip: 'Copy',
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: d.myFriendCode));
                        _toast('Copied');
                      },
                    ),
                    IconButton(
                      tooltip: 'Share',
                      icon: const Icon(Icons.share),
                      onPressed: () => SharePlus.instance.share(ShareParams(
                        text: 'Add me on Sort Lab! Friends → Add friend → code ${d.myFriendCode}',
                      )),
                    ),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 12,
                  decoration: const InputDecoration(labelText: 'Friend\'s code', counterText: '', border: OutlineInputBorder()),
                  onSubmitted: (_) => _add(),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(onPressed: _busy ? null : _add, child: const Text('Add')),
            ]),
            if (d.incoming.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Requests', style: theme.textTheme.titleMedium),
              for (final r in d.incoming)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person_add)),
                  title: Text(r.displayName),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'Decline',
                      icon: const Icon(Icons.close),
                      onPressed: _busy ? null : () => _run(() => ref.read(apiProvider).post('/friends/requests/${r.requestId}/decline')),
                    ),
                    IconButton.filled(
                      tooltip: 'Accept',
                      icon: const Icon(Icons.check),
                      onPressed: _busy ? null : () => _run(() => ref.read(apiProvider).post('/friends/requests/${r.requestId}/accept')),
                    ),
                  ]),
                ),
            ],
            const SizedBox(height: 24),
            Text('Friends (${d.friends.length})', style: theme.textTheme.titleMedium),
            if (d.friends.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('Share your code to add friends, then invite them to private rooms.')),
            for (final f in d.friends)
              _FriendTile(
                friend: f,
                onRemove: () => _confirmRemove(f),
                onReport: () => showReportDialog(context, ref, playerId: f.playerId, displayName: f.displayName),
              ),
            if (d.outgoing.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Sent requests', style: theme.textTheme.titleSmall),
              for (final r in d.outgoing)
                ListTile(
                  dense: true,
                  title: Text(r.displayName),
                  subtitle: const Text('Waiting for them to accept'),
                  trailing: TextButton(
                    onPressed: _busy ? null : () => _run(() => ref.read(apiProvider).post('/friends/requests/${r.requestId}/decline')),
                    child: const Text('Cancel'),
                  ),
                ),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _confirmRemove(Friend f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove ${f.displayName}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) await _run(() => ref.read(apiProvider).delete('/friends/${f.playerId}'));
  }
}

class _FriendTile extends StatelessWidget {
  const _FriendTile({required this.friend, required this.onRemove, required this.onReport});
  final Friend friend;
  final VoidCallback onRemove;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final status = friend.inMatch ? 'In a match' : friend.online ? 'Online' : 'Offline';
    final color = friend.inMatch ? Colors.orange : friend.online ? Colors.green : Colors.grey;
    return ListTile(
      leading: Stack(children: [
        CircleAvatar(child: Text(friend.displayName.characters.first.toUpperCase())),
        Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 6, backgroundColor: color)),
      ]),
      title: Text(friend.displayName),
      subtitle: Text('$status · ${friend.rating}'),
      trailing: PopupMenuButton<String>(
        onSelected: (v) => v == 'remove' ? onRemove() : onReport(),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'remove', child: ListTile(leading: Icon(Icons.person_remove_outlined), title: Text('Remove friend'))),
          PopupMenuItem(value: 'report', child: ListTile(leading: Icon(Icons.flag_outlined), title: Text('Report'))),
        ],
      ),
    );
  }
}

/// Bottom sheet shown in a private room: invite online friends.
class InviteFriendsSheet extends ConsumerStatefulWidget {
  const InviteFriendsSheet({super.key, required this.matchId});
  final String matchId;

  @override
  ConsumerState<InviteFriendsSheet> createState() => _InviteFriendsSheetState();
}

class _InviteFriendsSheetState extends ConsumerState<InviteFriendsSheet> {
  final _sent = <String>{};

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(friendsProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: data.when(
          loading: () => const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
          error: (_, _) => const Text('Could not load friends.'),
          data: (d) {
            final online = d.friends.where((f) => f.online && !f.inMatch).toList();
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Invite friends', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              if (online.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No friends are online right now. Share the room code instead.')),
              for (final f in online)
                ListTile(
                  leading: const CircleAvatar(radius: 6, backgroundColor: Colors.green),
                  title: Text(f.displayName),
                  trailing: _sent.contains(f.playerId)
                      ? const Text('Invited ✓')
                      : FilledButton.tonal(
                          onPressed: () async {
                            try {
                              await ref.read(apiProvider).post('/friends/${f.playerId}/invite', {'matchId': widget.matchId});
                              setState(() => _sent.add(f.playerId));
                            } on ApiException catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.code == 'friend_offline' ? '${f.displayName} just went offline.' : e.friendly)));
                              }
                            }
                          },
                          child: const Text('Invite'),
                        ),
                ),
            ]);
          },
        ),
      ),
    );
  }
}
