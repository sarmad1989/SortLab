import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/ads/ad_service.dart';
import '../../core/providers.dart';
import '../../game_engine/puzzle_state.dart';
import '../../widgets/board_view.dart';
import '../multiplayer/models.dart';
import '../social/social_models.dart';

String _left(Duration d) {
  if (d.isNegative) return 'ended';
  if (d.inDays >= 1) return '${d.inDays}d ${d.inHours % 24}h left';
  if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes % 60}m left';
  return '${d.inMinutes}m left';
}

class TournamentsScreen extends ConsumerWidget {
  const TournamentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(tournamentsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tournaments')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(tournamentsProvider.future),
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            Padding(padding: const EdgeInsets.all(32), child: Text(e is ApiException ? e.friendly : 'Could not load tournaments.', textAlign: TextAlign.center)),
          ]),
          data: (list) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Everyone gets the same puzzle. Your best time counts. Prizes are paid when the tournament ends.'),
              const SizedBox(height: 12),
              for (final t in list) _TournamentCard(t: t),
            ],
          ),
        ),
      ),
    );
  }
}

class _TournamentCard extends ConsumerWidget {
  const _TournamentCard({required this.t});
  final TournamentSummary t;

  Future<void> _bonus(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final earned = await ref.read(adServiceProvider).showRewarded();
    if (!earned) {
      messenger.showSnackBar(const SnackBar(content: Text('Ad not available right now. Try again shortly.')));
      return;
    }
    try {
      await ref.read(apiProvider).post('/tournaments/${t.id}/bonus-attempt');
      ref.invalidate(tournamentsProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Extra attempt unlocked!')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.code == 'bonus_already_used' ? 'Bonus already used.' : e.friendly)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final left = t.endsAt.difference(t.serverTime);
    final best = t.myBest;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(t.kind == 'daily' ? Icons.today : Icons.emoji_events, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(t.title, style: theme.textTheme.titleLarge)),
            Text(_left(left)),
          ]),
          const SizedBox(height: 8),
          Text('${t.participants} players · Prizes: ${t.prizes.take(3).join(' / ')} 🪙 for the top 3'),
          const SizedBox(height: 8),
          Text(best == null ? 'No valid solve yet' : 'Your best: ${formatMs(best.timeMs)} · ${best.moves} moves · rank #${best.rank}',
              style: theme.textTheme.titleSmall),
          Text('Attempts left: ${t.attemptsLeft} of ${t.attemptsAllowed}'),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TournamentRankingScreen(t: t))),
                child: const Text('Rankings'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: t.attemptsLeft > 0
                  ? FilledButton(
                      onPressed: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => TournamentPlayScreen(t: t)));
                        ref.invalidate(tournamentsProvider);
                      },
                      child: const Text('Play'),
                    )
                  : FilledButton.tonal(
                      onPressed: AdService.enabled && t.bonusAvailable ? () => _bonus(context, ref) : null,
                      child: Text(AdService.enabled && t.bonusAvailable ? '▶ Ad: +1 attempt' : 'No attempts left'),
                    ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// One timed attempt. The server starts the clock; moves are replayed by the server on submit.
class TournamentPlayScreen extends ConsumerStatefulWidget {
  const TournamentPlayScreen({super.key, required this.t});
  final TournamentSummary t;

  @override
  ConsumerState<TournamentPlayScreen> createState() => _TournamentPlayScreenState();
}

class _TournamentPlayScreenState extends ConsumerState<TournamentPlayScreen> {
  String? _attemptId;
  PuzzleState? _board;
  final _moves = <Move>[];
  DateTime? _deadline; // server clock
  Duration _offset = Duration.zero;
  DateTime? _startedAtServer;
  Timer? _ticker;
  bool _submitting = false;
  bool _done = false;
  String? _error;

  DateTime get _serverNow => DateTime.now().toUtc().add(_offset);

  @override
  void initState() {
    super.initState();
    _start();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _done) return;
      if (_deadline != null && _serverNow.isAfter(_deadline!)) {
        _submit(timeUp: true);
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final j = await ref.read(apiProvider).post('/tournaments/${widget.t.id}/attempts') as Map;
      final p = PuzzleDto.fromJson(j['puzzle']);
      final serverTime = DateTime.parse(j['serverTime'] as String).toUtc();
      setState(() {
        _attemptId = j['attemptId'] as String;
        _board = PuzzleState(p.tubes, capacity: p.capacity, colorCount: p.colors);
        _offset = serverTime.difference(DateTime.now().toUtc());
        _deadline = DateTime.parse(j['deadline'] as String).toUtc();
        _startedAtServer = DateTime.parse(j['startedAt'] as String).toUtc();
      });
    } on ApiException catch (e) {
      setState(() => _error = e.code == 'no_attempts_left' ? 'No attempts left.' : e.code == 'tournament_closed' ? 'This tournament has ended.' : e.friendly);
    }
  }

  bool _move(int from, int to) {
    final b = _board;
    if (b == null || _done || b.checkMove(from, to) != MoveCheck.ok) return false;
    setState(() {
      b.applyMove(from, to);
      _moves.add(Move(from, to));
    });
    if (b.isSolved) _submit();
    return true;
  }

  // Undo drops the move from the submitted list, so the server's replay matches the board.
  void _undo() {
    if (_moves.isEmpty || _done) return;
    setState(() {
      final m = _moves.removeLast();
      _board!.forceMove(m.to, m.from);
    });
  }

  Future<void> _submit({bool timeUp = false}) async {
    if (_submitting || _done || _attemptId == null) return;
    _submitting = true;
    setState(() => _done = true);
    try {
      final j = await ref.read(apiProvider).post('/tournaments/attempts/$_attemptId/submit', {
        'moves': [for (final m in _moves) [m.from, m.to]],
      }) as Map;
      if (!mounted) return;
      final solved = j['solved'] as bool;
      final best = MyTournamentResult.fromJson(j['myBest']);
      final newBest = j['newBest'] as bool? ?? false;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: Text(solved ? (newBest ? 'New best! 🏆' : 'Solved!') : (timeUp ? 'Time\'s up' : 'Not solved')),
          content: Text([
            if (solved) 'Time ${formatMs((j['timeMs'] as num).toInt())} · ${_moves.length} moves',
            if (best != null) 'Your best: ${formatMs(best.timeMs)} · rank #${best.rank}',
          ].join('\n')),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.friendly);
    }
  }

  Future<bool> _confirmQuit() async {
    if (_done || _attemptId == null) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave this attempt?'),
        content: const Text('The attempt still counts and the clock keeps running. You can come back before it runs out, but the board restarts.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final elapsed = _startedAtServer == null ? Duration.zero : _serverNow.difference(_startedAtServer!);
    final remaining = _deadline == null ? Duration.zero : _deadline!.difference(_serverNow);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmQuit()) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.t.title),
          actions: [IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo), onPressed: _moves.isEmpty || _done ? null : _undo)],
        ),
        body: SafeArea(
          child: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : _board == null
                  ? const Center(child: CircularProgressIndicator())
                  : Column(children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Text('⏱ ${formatMs(elapsed.inMilliseconds.clamp(0, 1 << 31))}', style: theme.textTheme.titleLarge),
                          Text('Moves ${_moves.length}', style: theme.textTheme.titleMedium),
                          Text('${remaining.inMinutes}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')} left',
                              style: TextStyle(color: remaining.inSeconds < 30 ? Colors.red : null)),
                        ]),
                      ),
                      Expanded(child: BoardView(board: _board!, onMove: _move, enabled: !_done, introKey: _attemptId)),
                      if (_submitting) const LinearProgressIndicator(),
                    ]),
        ),
      ),
    );
  }
}

class TournamentRankingScreen extends ConsumerStatefulWidget {
  const TournamentRankingScreen({super.key, required this.t});
  final TournamentSummary t;

  @override
  ConsumerState<TournamentRankingScreen> createState() => _TournamentRankingScreenState();
}

class _TournamentRankingScreenState extends ConsumerState<TournamentRankingScreen> {
  late Future<Map> _load = _fetch();

  Future<Map> _fetch() async => await ref.read(apiProvider).get('/tournaments/${widget.t.id}/leaderboard') as Map;

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(authProvider).current?.playerId;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.t.title} rankings')),
      body: FutureBuilder<Map>(
        future: _load,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: TextButton(onPressed: () => setState(() => _load = _fetch()), child: const Text('Retry')));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final top = [for (final r in snap.data!['top'] as List) TournamentRankRow.fromJson(r)!];
          final me = TournamentRankRow.fromJson(snap.data!['me']);
          if (top.isEmpty) return const Center(child: Text('No solves yet. Be the first!'));
          return ListView(children: [
            if (me != null && top.every((r) => r.playerId != me.playerId))
              ListTile(tileColor: scheme.primaryContainer, leading: Text('#${me.rank}'), title: const Text('You'), trailing: Text(formatMs(me.timeMs))),
            for (final r in top)
              ListTile(
                tileColor: r.playerId == myId ? scheme.primaryContainer : null,
                leading: SizedBox(width: 40, child: Text(switch (r.rank) { 1 => '🥇', 2 => '🥈', 3 => '🥉', _ => '#${r.rank}' })),
                title: Text(r.displayName),
                subtitle: Text('${r.moves} moves'),
                trailing: Text(formatMs(r.timeMs), style: Theme.of(context).textTheme.titleMedium),
              ),
          ]);
        },
      ),
    );
  }
}
