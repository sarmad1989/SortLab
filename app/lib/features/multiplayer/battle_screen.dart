import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/network/api_client.dart';
import '../../core/network/signalr_service.dart';
import '../../core/ads/ad_service.dart';
import '../../core/fx/game_fx.dart';
import '../../core/providers.dart';
import '../social/friends_screen.dart';
import '../engagement/engagement_widgets.dart';
import '../social/report_dialog.dart';
import '../../ui/neon.dart';
import '../../widgets/board_view.dart';
import '../../widgets/mini_board.dart';
import 'battle_controller.dart';
import 'models.dart';

/// One screen for the whole match: searching → room → countdown → race → results.
class BattleScreen extends ConsumerStatefulWidget {
  const BattleScreen({super.key});

  /// How many battle screens are open (so invites/rematches don't push a second one).
  static int openCount = 0;

  @override
  ConsumerState<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends ConsumerState<BattleScreen> {
  Timer? _ticker;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    BattleScreen.openCount++;
    // Drives the countdown / match clock display.
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    BattleScreen.openCount--;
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
      child: Tooltip(
        message: tip,
        child: Icon(icon, color: color),
      ),
    );
  }
}

class _Searching extends StatelessWidget {
  const _Searching({required this.state, required this.onCancel});
  final BattleState state;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 24),
        Text(
          'Finding ${state.matchType == MatchType.oneVsOne ? 'an opponent' : '3 opponents'}…',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text('Matching players of similar skill'),
        const SizedBox(height: 24),
        OutlinedButton(onPressed: onCancel, child: const Text('Cancel')),
      ],
    ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (code != null) ...[
            Text('Room code', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            SelectableText(
              code,
              textAlign: TextAlign.center,
              style: theme.textTheme.displaySmall?.copyWith(letterSpacing: 8, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                  onPressed: () => Clipboard.setData(ClipboardData(text: code)),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.share),
                  label: const Text('Invite'),
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(text: '🧪 Race me in Sort Lab! Open Multiplayer → Join and enter room code $code'),
                  ),
                ),
              ],
            ),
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
            FilledButton(onPressed: connected >= 2 ? onStart : null, child: Text('Start now with $connected players')),
          ],
        ],
      ),
    );
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown({required this.state});
  final BattleState state;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  int? _lastSecs;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final left = s.countdownEndsAt == null ? 0 : s.countdownEndsAt!.difference(s.serverNow).inMilliseconds;
    final secs = (left / 1000).ceil().clamp(0, 99);
    if (secs != _lastSecs) {
      _lastSecs = secs;
      GameFx.instance.play(secs == 0 ? Sfx.go : Sfx.tick);
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'GET READY',
            style: TextStyle(color: Neon.textDim, letterSpacing: 4, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          TweenAnimationBuilder<double>(
            key: ValueKey(secs),
            tween: Tween(begin: 1.8, end: 1),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
            child: GradientText(
              secs == 0 ? 'GO!' : '$secs',
              gradient: secs == 0 ? Neon.goldGradient : Neon.titleGradient,
              style: const TextStyle(fontSize: 120, fontWeight: FontWeight.w900, height: 1),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Everyone gets the same puzzle', style: TextStyle(color: Neon.textDim)),
        ],
      ),
    );
  }
}

class _Race extends StatelessWidget {
  const _Race({required this.state, required this.myId, required this.onMove, required this.onEmote});
  final BattleState state;
  final String? myId;
  final bool Function(int, int) onMove;
  final void Function(String) onEmote;

  static const _emotes = ['👍', '😂', '😮', '🔥', '👏'];
  static const _phrases = ['Good luck!', 'Nice!', 'So close!', 'Wow!', 'Well played!', 'GG'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final remaining = state.endsAt == null ? Duration.zero : state.endsAt!.difference(state.serverNow);
    final secs = remaining.isNegative ? 0 : remaining.inSeconds;
    final board = state.board;

    final opponents = state.players.where((p) => p.playerId != myId).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              StatPill(
                icon: Icons.timer_rounded,
                value: '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
                color: secs <= 10 ? const Color(0xFFFF4D6D) : null,
              ),
              StatPill(icon: Icons.swap_vert_rounded, value: '${state.moves}', color: Neon.lime),
              StatPill(icon: Icons.bolt_rounded, value: '${state.progress}%', color: Neon.amber),
            ],
          ),
        ),
        // Live opponents: mini fogged boards (fill levels + completed tubes) side by side.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Row(
            children: [
              for (final (index, p) in opponents.indexed) ...[
                if (index > 0) const SizedBox(width: 8),
                Expanded(
                  child: _OpponentCard(
                    player: p,
                    color: Neon.balls[(index + 1) % Neon.balls.length],
                    capacity: board?.capacity ?? 4,
                    height: opponents.length == 1 ? 96 : 70,
                    emote: state.emotes.where((e) => e.playerId == p.playerId).lastOrNull?.emote,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              if (board != null)
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: BoardView(board: board, onMove: onMove, enabled: !state.finished && secs > 0, introKey: state.matchId),
                  ),
                ),
              if (state.finished)
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeOut,
                    builder: (context, v, child) => Opacity(opacity: v, child: child),
                    child: Center(
                      child: GlassCard(
                        glow: Neon.lime,
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('🏁', style: TextStyle(fontSize: 56)),
                            GradientText('Solved!', style: theme.textTheme.headlineMedium),
                            const SizedBox(height: 6),
                            const Text('Waiting for the others…', style: TextStyle(color: Neon.textDim)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              // Emotes and quick-chat float up across the board.
              for (final e in state.emotes)
                _FlyingEmote(
                  key: ValueKey('${e.playerId}-${e.at.microsecondsSinceEpoch}'),
                  text: e.emote,
                  mine: e.playerId == myId,
                  name: state.players.where((p) => p.playerId == e.playerId).firstOrNull?.displayName ?? '',
                ),
            ],
          ),
        ),
        // Quick chat: emoji reactions + friendly phrases (no free text).
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: GlassCard(
            radius: 999,
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                children: [
                  for (final e in _emotes)
                    IconButton(
                      onPressed: () => onEmote(e),
                      icon: Text(e, style: const TextStyle(fontSize: 22)),
                    ),
                  for (final p in _phrases)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                      child: ActionChip(
                        label: Text(p, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                        onPressed: () => onEmote(p),
                        backgroundColor: Neon.violet.withValues(alpha: 0.25),
                        side: const BorderSide(color: Neon.glassBorder),
                        shape: const StadiumBorder(),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// An emote or phrase that pops up and floats across the board, then fades.
class _FlyingEmote extends StatelessWidget {
  const _FlyingEmote({super.key, required this.text, required this.mine, required this.name});
  final String text;
  final bool mine;
  final String name;

  @override
  Widget build(BuildContext context) {
    final isEmoji = text.runes.length <= 2;
    return Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 2200),
          builder: (context, t, child) => Align(
            alignment: Alignment(mine ? 0.6 - 0.1 * t : -0.6 + 0.1 * t, mine ? 0.9 - 1.3 * t : -0.85 + 0.6 * t),
            child: Opacity(
              opacity: t < 0.75 ? 1 : (1 - t) / 0.25,
              child: Transform.scale(scale: 0.4 + 0.7 * Curves.elasticOut.transform((t * 2.2).clamp(0, 1)), child: child),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!mine && name.isNotEmpty)
                Text(
                  name,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Neon.textDim),
                ),
              isEmoji
                  ? Text(text, style: const TextStyle(fontSize: 56))
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: mine ? Neon.secondaryGradient : Neon.primaryGradient,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [BoxShadow(color: (mine ? Neon.cyan : Neon.pink).withValues(alpha: 0.5), blurRadius: 18)],
                      ),
                      child: Text(
                        text,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.white),
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One opponent: name, live mini board, progress bar and status.
class _OpponentCard extends StatelessWidget {
  const _OpponentCard({required this.player, required this.color, required this.capacity, required this.height, this.emote});
  final PlayerSummary player;
  final Color color;
  final int capacity;
  final double height;
  final String? emote;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final finished = p.status == 'finished';
    final status = switch (p.status) {
      'finished' => p.place == null ? '🏁' : '🏁 ${_ordinal(p.place!)}',
      'forfeited' => 'left',
      _ => p.connected ? '${p.progress}%' : 'offline',
    };
    return GlassCard(
      glow: finished ? Neon.lime : null,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: p.connected ? Colors.white : Neon.textDim),
                ),
              ),
              if (emote != null) Text('$emote ', style: const TextStyle(fontSize: 15)),
              Text(
                status,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: finished ? Neon.lime : color),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: height,
            child: p.fog == null
                ? const SizedBox.shrink()
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      MiniBoard(fog: p.fog!, capacity: capacity, finished: finished),
                      if (finished) const Center(child: Text('🏁', style: TextStyle(fontSize: 30))),
                    ],
                  ),
          ),
          const SizedBox(height: 6),
          _NeonBar(value: p.progress / 100, color: color),
        ],
      ),
    );
  }
}

/// Glowing progress bar for opponents.
class _NeonBar extends StatelessWidget {
  const _NeonBar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    height: 10,
    decoration: BoxDecoration(color: Neon.glass, borderRadius: BorderRadius.circular(99)),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0, 1)),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => FractionallySizedBox(
          widthFactor: v,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.7), color]),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 10)],
            ),
          ),
        ),
      ),
    ),
  );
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

  @override
  void initState() {
    super.initState();
    final r = widget.state.result;
    final won = r != null && r.winnerPlayerId == widget.myId;
    GameFx.instance.play(won ? Sfx.win : Sfx.lose);
  }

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
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (e.code) {
            'already_claimed' => 'Bonus already claimed.',
            'daily_cap_reached' => 'Daily bonus limit reached. Come back tomorrow!',
            'claim_expired' => 'This bonus has expired.',
            _ => e.friendly,
          }),
        ),
      );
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
    final won = result.winnerPlayerId == myId;
    final draw = result.isDraw && me?.rank == 1;
    final headline = draw
        ? 'Draw!'
        : won
        ? 'You win!'
        : me == null
        ? 'Match over'
        : result.results.length == 2
        ? 'You lose'
        : 'You placed ${_ordinal(me.rank)}';
    // Always say the place too, so 1 vs 1 shows "1st place" / "2nd place".
    final placeLine = me == null || draw ? null : '${_medal(me.rank)} ${_ordinal(me.rank)} place';

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.elasticOut,
            builder: (context, v, child) => Transform.scale(scale: v, child: child),
            child: Text(
              won ? '🏆' : (draw ? '🤝' : (me?.rank == 2 ? '🥈' : '🎯')),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 72),
            ),
          ),
          GradientText(
            headline,
            textAlign: TextAlign.center,
            gradient: won ? Neon.goldGradient : Neon.titleGradient,
            style: theme.textTheme.headlineMedium,
          ),
          if (placeLine != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                placeLine,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: won ? Neon.amber : Neon.textDim),
              ),
            ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              children: [
                for (final r in result.results)
                  Card(
                    color: r.playerId == myId ? theme.colorScheme.primaryContainer : null,
                    child: ListTile(
                      leading: CircleAvatar(
                        child: r.rank <= 3 ? Text(_medal(r.rank), style: const TextStyle(fontSize: 22)) : Text('#${r.rank}'),
                      ),
                      title: Text(r.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${_ordinal(r.rank)}${r.playerId == result.winnerPlayerId ? ' · Winner' : ''} · ${switch (r.status) {
                          'finished' => '${formatMs(r.timeMs ?? 0)} · ${r.moves} moves',
                          'forfeited' => 'Left the match · ${r.progress}%',
                          _ => 'Did not finish · ${r.progress}%',
                        }}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (r.coins > 0) Text('+${r.coins} 🪙'),
                          if (r.ratingDelta != 0)
                            Text(
                              '${r.ratingDelta > 0 ? '+' : ''}${r.ratingDelta}',
                              style: TextStyle(color: r.ratingDelta > 0 ? Colors.green : Colors.red),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (state.reward != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Balance ${_balance ?? state.reward!.coinBalance} 🪙   '),
                  LeagueChip(league: Leagues.forRating(state.reward!.rating), rating: state.reward!.rating),
                ],
              ),
            ),
          if (AdService.enabled && me != null && me.status != 'forfeited' && !_claimed) ...[
            FilledButton.tonalIcon(
              icon: const Icon(Icons.ondemand_video),
              label: Text(me.coins > 0 ? 'Watch ad: double your ${me.coins} coins' : 'Watch ad: +10 coins'),
              onPressed: _claiming ? null : _doubleCoins,
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: GlowButton(
                  label: 'Rematch',
                  icon: Icons.replay_rounded,
                  height: 50,
                  gradient: Neon.secondaryGradient,
                  onPressed: state.busy ? null : () => ref.read(battleProvider.notifier).rematch(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(onPressed: onDone, child: const Text('Done')),
              ),
            ],
          ),
          if (result.results.any((r) => r.playerId != myId && r.displayName != 'Deleted player'))
            TextButton.icon(
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Report a player'),
              onPressed: () => _pickAndReport(context, result),
            ),
        ],
      ),
    );
  }

  Future<void> _pickAndReport(BuildContext context, MatchResult result) async {
    final others = result.results.where((r) => r.playerId != widget.myId && r.displayName != 'Deleted player').toList();
    final picked = others.length == 1
        ? others.first
        : await showModalBottomSheet<ResultEntry>(
            context: context,
            builder: (c) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ListTile(title: Text('Who do you want to report?')),
                  for (final r in others)
                    ListTile(leading: const Icon(Icons.person_outline), title: Text(r.displayName), onTap: () => Navigator.pop(c, r)),
                ],
              ),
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
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.cancel_outlined, size: 56),
        const SizedBox(height: 12),
        Text(message ?? 'The match was cancelled.', textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FilledButton(onPressed: onDone, child: const Text('Back')),
      ],
    ),
  );
}

/// 1 → "1st", 2 → "2nd", 3 → "3rd", 11 → "11th"…
String _ordinal(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  final suffix = teen
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$suffix';
}

String _medal(int rank) => switch (rank) {
  1 => '🥇',
  2 => '🥈',
  3 => '🥉',
  _ => '🎯',
};
