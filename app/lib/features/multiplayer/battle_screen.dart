import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/network/api_client.dart';
import '../../core/network/signalr_service.dart';
import '../../core/ads/ad_service.dart';
import '../../core/providers.dart';
import '../social/friends_screen.dart';
import '../social/report_dialog.dart';
import '../../widgets/board_view.dart';
import 'battle_controller.dart';
import 'models.dart';

/// One screen for the whole match: searching → room → countdown → race → results.
class BattleScreen extends ConsumerStatefulWidget {
  const BattleScreen({super.key});

  @override
  ConsumerState<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends ConsumerState<BattleScreen> {
  Timer? _ticker;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    // Drives the countdown / match clock display.
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<bool> _confirmLeave(BattleState s) async {
    if (s.phase == BattlePhase.completed || s.phase == BattlePhase.cancelled || s.phase == BattlePhase.idle) return true;
    if (s.phase == BattlePhase.searching) {
      await ref.read(battleProvider.notifier).cancelSearch();
      return true;
    }
    final playing = s.phase == BattlePhase.playing || s.phase == BattlePhase.countdown;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(playing ? 'Forfeit the match?' : 'Leave the room?'),
        content: Text(playing ? 'You will be ranked last and earn no rewards.' : 'You can rejoin with the code while the room is open.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok == true) await ref.read(battleProvider.notifier).leave();
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(battleProvider);
    final controller = ref.read(battleProvider.notifier);

    ref.listen(battleProvider.select((s) => s.message), (_, msg) {
      // Cancellation reasons are shown on the cancelled view itself.
      if (msg != null && ref.read(battleProvider).phase != BattlePhase.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        controller.dismissMessage();
      }
    });

    if (s.phase == BattlePhase.idle && !_leaving) {
      // Search timed out (the controller reset itself): go back to the lobby, which shows the message.
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }

    void exit() {
      _leaving = true;
      final finishedMatch = s.phase == BattlePhase.completed;
      controller.leave();
      Navigator.pop(context);
      // Interstitial only after a finished match, and only every Nth time.
      if (finishedMatch) ref.read(adServiceProvider).onMatchFinished();
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _leaving) return;
        final nav = Navigator.of(context);
        _leaving = true;
        if (await _confirmLeave(s)) {
          nav.pop();
        } else {
          _leaving = false;
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.matchType == null ? 'Battle' : MatchType.label(s.matchType!)),
          actions: [_ConnectionBadge(status: s.hubStatus)],
        ),
        body: SafeArea(
          child: switch (s.phase) {
            BattlePhase.searching => _Searching(state: s, onCancel: controller.cancelSearch),
            BattlePhase.lobby => _Room(state: s, myId: controller.myId, onStart: controller.startRoom),
            BattlePhase.countdown => _Countdown(state: s),
            BattlePhase.playing => _Race(state: s, myId: controller.myId, onMove: controller.move, onEmote: controller.sendEmote),
            BattlePhase.completed => _Results(state: s, myId: controller.myId, onDone: exit),
            BattlePhase.cancelled => _Cancelled(message: s.message, onDone: exit),
            BattlePhase.idle => const SizedBox.shrink(),
          },
        ),
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.status});
  final HubStatus status;

  @override
  Widget build(BuildContext context) {
    final (icon, color, tip) = switch (status) {
      HubStatus.connected => (Icons.wifi, Colors.green, 'Connected'),
      HubStatus.reconnecting => (Icons.wifi_find, Colors.orange, 'Reconnecting…'),
      HubStatus.connecting => (Icons.wifi_find, Colors.orange, 'Connecting…'),
      HubStatus.disconnected => (Icons.wifi_off, Colors.red, 'Offline'),
    };
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Tooltip(message: tip, child: Icon(icon, color: color)),
    );
  }
}

class _Searching extends StatelessWidget {
  const _Searching({required this.state, required this.onCancel});
  final BattleState state;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 24),
          Text('Finding ${state.matchType == MatchType.oneVsOne ? 'an opponent' : '3 opponents'}…',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Matching players of similar skill'),
          const SizedBox(height: 24),
          OutlinedButton(onPressed: onCancel, child: const Text('Cancel')),
        ]),
      );
}

class _Room extends StatelessWidget {
  const _Room({required this.state, required this.myId, required this.onStart});
  final BattleState state;
  final String? myId;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHost = state.isPrivate && state.hostPlayerId == myId;
    final code = state.roomCode;
    final connected = state.players.where((p) => p.connected).length;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (code != null) ...[
          Text('Room code', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          SelectableText(code, textAlign: TextAlign.center, style: theme.textTheme.displaySmall?.copyWith(letterSpacing: 8, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('Copy'),
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('Invite'),
              onPressed: () => SharePlus.instance.share(ShareParams(
                text: '🧪 Race me in Sort Lab! Open Multiplayer → Join and enter room code $code',
              )),
            ),
          ]),
        ] else
          Text('Opponents found! Connecting…', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        const SizedBox(height: 16),
        if (state.isPrivate) ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add),
            label: const Text('Invite friends'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => InviteFriendsSheet(matchId: state.matchId!),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text('Players ${state.players.length}/${state.maxPlayers}', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        for (final p in state.players)
          ListTile(
            leading: CircleAvatar(child: Text('${p.position}')),
            title: Text(p.displayName + (p.playerId == myId ? ' (you)' : '')),
            subtitle: Text(p.playerId == state.hostPlayerId && state.isPrivate ? 'Host' : ''),
            trailing: Icon(p.connected ? Icons.check_circle : Icons.hourglass_empty, color: p.connected ? Colors.green : null),
          ),
        const Spacer(),
        if (state.players.length < state.maxPlayers)
          const Text('The match starts automatically when the room is full.', textAlign: TextAlign.center),
        if (isHost && state.maxPlayers > 2) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: connected >= 2 ? onStart : null,
            child: Text('Start now with $connected players'),
          ),
        ],
      ]),
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({required this.state});
  final BattleState state;

  @override
  Widget build(BuildContext context) {
    final left = state.countdownEndsAt == null ? 0 : state.countdownEndsAt!.difference(state.serverNow).inMilliseconds;
    final secs = (left / 1000).ceil().clamp(0, 99);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Get ready', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        Text(secs == 0 ? 'GO!' : '$secs', style: Theme.of(context).textTheme.displayLarge?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 16),
        Text('Everyone gets the same puzzle', style: Theme.of(context).textTheme.bodyMedium),
      ]),
    );
  }
}

class _Race extends StatelessWidget {
  const _Race({required this.state, required this.myId, required this.onMove, required this.onEmote});
  final BattleState state;
  final String? myId;
  final bool Function(int, int) onMove;
  final void Function(String) onEmote;

  static const _emotes = ['👍', '😂', '😮', '🔥', 'GG'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final remaining = state.endsAt == null ? Duration.zero : state.endsAt!.difference(state.serverNow);
    final secs = remaining.isNegative ? 0 : remaining.inSeconds;
    final board = state.board;

    final opponents = state.players.where((p) => p.playerId != myId).toList();

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('⏱ ${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
              style: theme.textTheme.titleLarge?.copyWith(color: secs <= 10 ? Colors.red : null, fontWeight: FontWeight.bold)),
          Text('Moves ${state.moves} · ${state.progress}%', style: theme.textTheme.titleMedium),
        ]),
      ),
      // Live opponent progress.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(children: [
          for (final p in opponents)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(
                  width: 110,
                  child: Text(
                    p.displayName,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.connected ? null : theme.disabledColor),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: p.progress / 100, minHeight: 10),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 72,
                  child: Text(
                    switch (p.status) {
                      'finished' => '🏁 #${p.place}',
                      'forfeited' => 'left',
                      _ => p.connected ? '${p.progress}%' : 'offline',
                    },
                    textAlign: TextAlign.end,
                  ),
                ),
                if (state.emotes.any((e) => e.playerId == p.playerId))
                  Text(' ${state.emotes.lastWhere((e) => e.playerId == p.playerId).emote}'),
              ]),
            ),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: Stack(children: [
          if (board != null)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: BoardView(board: board, onMove: onMove, enabled: !state.finished && secs > 0),
              ),
            ),
          if (state.finished)
            Positioned.fill(
              child: ColoredBox(
                color: theme.colorScheme.surface.withValues(alpha: 0.85),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('🏁', style: TextStyle(fontSize: 64)),
                    Text('Solved!', style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    const Text('Waiting for the others to finish…'),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final e in _emotes) TextButton(onPressed: () => onEmote(e), child: Text(e, style: const TextStyle(fontSize: 20))),
        ]),
      ),
    ]);
  }
}

class _Results extends ConsumerStatefulWidget {
  const _Results({required this.state, required this.myId, required this.onDone});
  final BattleState state;
  final String? myId;
  final VoidCallback onDone;

  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  bool _claimed = false;
  bool _claiming = false;
  int? _balance;

  Future<void> _doubleCoins() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _claiming = true);
    try {
      final earned = await ref.read(adServiceProvider).showRewarded();
      if (!earned) {
        messenger.showSnackBar(const SnackBar(content: Text('Ad not available right now. Try again shortly.')));
        return;
      }
      final r = await ref.read(apiProvider).post('/rewards/ad-bonus', {'matchId': widget.state.matchId}) as Map;
      setState(() {
        _claimed = true;
        _balance = (r['coinBalance'] as num).toInt();
      });
      ref.invalidate(profileProvider);
      messenger.showSnackBar(SnackBar(content: Text('+${r['coins']} bonus coins!')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(switch (e.code) {
        'already_claimed' => 'Bonus already claimed.',
        'daily_cap_reached' => 'Daily bonus limit reached. Come back tomorrow!',
        'claim_expired' => 'This bonus has expired.',
        _ => e.friendly,
      })));
      if (e.code == 'already_claimed') setState(() => _claimed = true);
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final myId = widget.myId;
    final onDone = widget.onDone;
    final theme = Theme.of(context);
    final result = state.result!;
    final me = result.results.where((r) => r.playerId == myId).firstOrNull;
    final headline = result.isDraw && me?.rank == 1
        ? 'Draw!'
        : result.winnerPlayerId == myId
            ? 'You win! 🏆'
            : me == null
                ? 'Match over'
                : 'You placed #${me.rank}';

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(headline, textAlign: TextAlign.center, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(children: [
            for (final r in result.results)
              Card(
                color: r.playerId == myId ? theme.colorScheme.primaryContainer : null,
                child: ListTile(
                  leading: CircleAvatar(child: Text('#${r.rank}')),
                  title: Text(r.displayName),
                  subtitle: Text(switch (r.status) {
                    'finished' => '${formatMs(r.timeMs ?? 0)} · ${r.moves} moves',
                    'forfeited' => 'Left the match · ${r.progress}%',
                    _ => 'Did not finish · ${r.progress}% · ${r.moves} moves',
                  }),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    if (r.coins > 0) Text('+${r.coins} 🪙'),
                    if (r.ratingDelta != 0)
                      Text('${r.ratingDelta > 0 ? '+' : ''}${r.ratingDelta}',
                          style: TextStyle(color: r.ratingDelta > 0 ? Colors.green : Colors.red)),
                  ]),
                ),
              ),
          ]),
        ),
        if (state.reward != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Balance ${_balance ?? state.reward!.coinBalance} 🪙 · Rating ${state.reward!.rating}', textAlign: TextAlign.center),
          ),
        if (AdService.enabled && me != null && me.status != 'forfeited' && !_claimed) ...[
          FilledButton.tonalIcon(
            icon: const Icon(Icons.ondemand_video),
            label: Text(me.coins > 0 ? 'Watch ad: double your ${me.coins} coins' : 'Watch ad: +10 coins'),
            onPressed: _claiming ? null : _doubleCoins,
          ),
          const SizedBox(height: 8),
        ],
        FilledButton(onPressed: onDone, child: const Text('Done')),
        if (result.results.any((r) => r.playerId != myId && r.displayName != 'Deleted player'))
          TextButton.icon(
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: const Text('Report a player'),
            onPressed: () => _pickAndReport(context, result),
          ),
      ]),
    );
  }

  Future<void> _pickAndReport(BuildContext context, MatchResult result) async {
    final others = result.results.where((r) => r.playerId != widget.myId && r.displayName != 'Deleted player').toList();
    final picked = others.length == 1
        ? others.first
        : await showModalBottomSheet<ResultEntry>(
            context: context,
            builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const ListTile(title: Text('Who do you want to report?')),
                for (final r in others) ListTile(leading: const Icon(Icons.person_outline), title: Text(r.displayName), onTap: () => Navigator.pop(c, r)),
              ]),
            ),
          );
    if (picked == null || !context.mounted) return;
    await showReportDialog(context, ref, playerId: picked.playerId, displayName: picked.displayName, matchId: result.matchId);
  }
}

class _Cancelled extends StatelessWidget {
  const _Cancelled({required this.message, required this.onDone});
  final String? message;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cancel_outlined, size: 56),
          const SizedBox(height: 12),
          Text(message ?? 'The match was cancelled.', textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton(onPressed: onDone, child: const Text('Back')),
        ]),
      );
}
