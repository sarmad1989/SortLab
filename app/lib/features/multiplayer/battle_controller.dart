import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/signalr_service.dart';
import '../../core/providers.dart';
import '../../game_engine/puzzle_state.dart';
import 'models.dart';

enum BattlePhase { idle, searching, lobby, countdown, playing, completed, cancelled }

class Emote {
  Emote(this.playerId, this.emote, this.at);
  final String playerId;
  final String emote;
  final DateTime at;
}

class BattleState {
  const BattleState({
    this.phase = BattlePhase.idle,
    this.matchType,
    this.matchId,
    this.roomCode,
    this.isPrivate = false,
    this.hostPlayerId,
    this.maxPlayers = 0,
    this.players = const [],
    this.board,
    this.moves = 0,
    this.progress = 0,
    this.finished = false,
    this.countdownEndsAt,
    this.endsAt,
    this.clockOffset = Duration.zero,
    this.result,
    this.reward,
    this.message,
    this.busy = false,
    this.hubStatus = HubStatus.disconnected,
    this.emotes = const [],
  });

  final BattlePhase phase;
  final String? matchType;
  final String? matchId;
  final String? roomCode;
  final bool isPrivate;
  final String? hostPlayerId;
  final int maxPlayers;
  final List<PlayerSummary> players;
  final PuzzleState? board;
  final int moves;
  final int progress;
  final bool finished;
  /// Server-clock instants; compare against [serverNow].
  final DateTime? countdownEndsAt;
  final DateTime? endsAt;
  /// serverTime - localTime, measured from the last snapshot.
  final Duration clockOffset;
  final MatchResult? result;
  final RewardGranted? reward;
  final String? message;
  final bool busy;
  final HubStatus hubStatus;
  final List<Emote> emotes;

  DateTime get serverNow => DateTime.now().toUtc().add(clockOffset);

  BattleState copyWith({
    BattlePhase? phase,
    String? matchType,
    String? matchId,
    String? roomCode,
    bool? isPrivate,
    String? hostPlayerId,
    int? maxPlayers,
    List<PlayerSummary>? players,
    PuzzleState? board,
    int? moves,
    int? progress,
    bool? finished,
    DateTime? countdownEndsAt,
    DateTime? endsAt,
    Duration? clockOffset,
    MatchResult? result,
    RewardGranted? reward,
    String? message,
    bool clearMessage = false,
    bool? busy,
    HubStatus? hubStatus,
    List<Emote>? emotes,
  }) =>
      BattleState(
        phase: phase ?? this.phase,
        matchType: matchType ?? this.matchType,
        matchId: matchId ?? this.matchId,
        roomCode: roomCode ?? this.roomCode,
        isPrivate: isPrivate ?? this.isPrivate,
        hostPlayerId: hostPlayerId ?? this.hostPlayerId,
        maxPlayers: maxPlayers ?? this.maxPlayers,
        players: players ?? this.players,
        board: board ?? this.board,
        moves: moves ?? this.moves,
        progress: progress ?? this.progress,
        finished: finished ?? this.finished,
        countdownEndsAt: countdownEndsAt ?? this.countdownEndsAt,
        endsAt: endsAt ?? this.endsAt,
        clockOffset: clockOffset ?? this.clockOffset,
        result: result ?? this.result,
        reward: reward ?? this.reward,
        message: clearMessage ? null : (message ?? this.message),
        busy: busy ?? this.busy,
        hubStatus: hubStatus ?? this.hubStatus,
        emotes: emotes ?? this.emotes,
      );
}

final battleProvider = NotifierProvider<BattleController, BattleState>(BattleController.new);

/// Client side of a battle. The server is authoritative: moves are applied
/// optimistically for responsiveness, sent in order, and the board is replaced
/// by the server's copy whenever they disagree.
class BattleController extends Notifier<BattleState> {
  final _subs = <StreamSubscription<dynamic>>[];
  final Queue<Move> _pending = Queue();
  bool _sending = false;
  int _nextSeq = 1;
  Timer? _searchPoll;

  SignalRService get _hub => ref.read(signalRProvider);
  ApiClient get _api => ref.read(apiProvider);
  String? get myId => ref.read(authProvider).current?.playerId;

  @override
  BattleState build() {
    final hub = ref.watch(signalRProvider);
    _subs
      ..add(hub.events.listen(_onEvent))
      ..add(hub.statusChanges.listen((s) => state = state.copyWith(hubStatus: s)))
      ..add(hub.reconnected.listen((_) => _rejoin()));
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _searchPoll?.cancel();
    });
    return BattleState(hubStatus: hub.status);
  }

  // ---------- Entering a match ----------

  Future<void> quickMatch(String matchType) => _guard(() async {
        await _hub.ensureConnected();
        // Enter "searching" before the request: MatchFound can arrive before the HTTP reply.
        state = BattleState(phase: BattlePhase.searching, matchType: matchType, hubStatus: state.hubStatus, busy: true);
        try {
          await _api.post('/matches/quick-match', {'matchType': matchType});
        } catch (_) {
          state = BattleState(hubStatus: state.hubStatus, busy: true);
          rethrow;
        }
        _searchPoll?.cancel();
        // Safety net in case the MatchFound push was missed (e.g. brief disconnect).
        _searchPoll = Timer.periodic(const Duration(seconds: 3), (_) => _checkActiveMatch());
      });

  Future<void> cancelSearch() async {
    _searchPoll?.cancel();
    try {
      await _api.delete('/matches/queue');
    } catch (_) {}
    _reset();
  }

  Future<void> createRoom(String matchType) => _guard(() async {
        await _hub.ensureConnected();
        final snap = MatchSnapshot.fromJson(await _api.post('/matches', {'matchType': matchType}));
        await _joinHub(snap.matchId);
      });

  Future<void> joinRoom(String code) => _guard(() async {
        await _hub.ensureConnected();
        final snap = MatchSnapshot.fromJson(await _api.post('/matches/join', {'roomCode': code.trim().toUpperCase()}));
        await _joinHub(snap.matchId);
      });

  /// After a finished match: open a private room with the same game type and offer it to the opponents.
  Future<void> rematch() => _guard(() async {
        final id = state.matchId;
        if (id == null) return;
        await _hub.ensureConnected();
        final snap = MatchSnapshot.fromJson(await _api.post('/matches/$id/rematch'));
        // Straight from results into the new room (no idle state, so the battle screen stays open).
        await _joinHub(snap.matchId);
      });

  Future<void> startRoom() => _guard(() async {
        final id = state.matchId;
        if (id == null) return;
        final r = HubResult.parse(await _hub.invoke('StartMatch', [id]), (d) => d);
        if (!r.ok) state = state.copyWith(message: r.error == 'not_enough_players' ? 'Need at least 2 players.' : r.error);
      });

  Future<void> leave() async {
    final id = state.matchId;
    _searchPoll?.cancel();
    if (id != null && state.phase != BattlePhase.completed && state.phase != BattlePhase.cancelled) {
      try {
        await _hub.invoke('LeaveMatch', [id]);
      } catch (_) {}
    }
    _reset();
  }

  void dismissMessage() => state = state.copyWith(clearMessage: true);

  Future<void> sendEmote(String emote) async {
    final id = state.matchId;
    if (id == null) return;
    try {
      await _hub.invoke('SendEmote', [id, emote]);
    } catch (_) {}
  }

  Future<void> _checkActiveMatch() async {
    if (state.phase != BattlePhase.searching) {
      _searchPoll?.cancel();
      return;
    }
    try {
      final json = await _api.get('/matches/active');
      if (json != null) {
        _searchPoll?.cancel();
        await _joinHub(MatchSnapshot.fromJson(json).matchId);
      }
    } catch (_) {}
  }

  Future<void> _joinHub(String matchId) async {
    final r = HubResult.parse(await _hub.invoke('JoinMatch', [matchId]), MatchSnapshot.fromJson);
    if (!r.ok || r.data == null) {
      state = state.copyWith(phase: BattlePhase.cancelled, message: 'Could not join match (${r.error}).');
      return;
    }
    _searchPoll?.cancel();
    _applySnapshot(r.data!);
  }

  /// After an automatic reconnect the new connection must re-bind to the seat.
  Future<void> _rejoin() async {
    final id = state.matchId;
    if (id == null || state.phase == BattlePhase.completed || state.phase == BattlePhase.cancelled) return;
    _pending.clear(); // anything unsent is superseded by the server's board
    try {
      await _joinHub(id);
    } catch (_) {}
  }

  // ---------- Gameplay ----------

  /// Returns false if the move is illegal locally (nothing is sent).
  bool move(int from, int to) {
    final board = state.board;
    if (state.phase != BattlePhase.playing || state.finished || board == null) return false;
    if (state.endsAt != null && state.serverNow.isAfter(state.endsAt!)) return false;
    if (board.checkMove(from, to) != MoveCheck.ok) return false;

    final next = board.clone()..applyMove(from, to);
    state = state.copyWith(board: next, moves: state.moves + 1, progress: next.progress);
    _pending.add(Move(from, to));
    _pump();
    return true;
  }

  Future<void> _pump() async {
    if (_sending) return;
    _sending = true;
    try {
      while (_pending.isNotEmpty) {
        final m = _pending.first;
        final seq = _nextSeq;
        final MoveAck ack;
        try {
          ack = MoveAck.fromJson(await _hub.invoke('SubmitMove', [
            {
              'matchId': state.matchId,
              'sequence': seq,
              'fromTube': m.from,
              'toTube': m.to,
              'clientTimestamp': DateTime.now().millisecondsSinceEpoch,
            }
          ]));
        } catch (_) {
          // Connection dropped mid-send; the reconnect handler resyncs.
          return;
        }
        _pending.removeFirst();
        if (ack.accepted) {
          _nextSeq = ack.nextSequence;
          if (ack.finished) state = state.copyWith(finished: true);
        } else if (ack.reason == 'rate_limited') {
          // Server did not apply it. Put it back and slow down a little.
          _pending.addFirst(m);
          await Future<void>.delayed(const Duration(milliseconds: 120));
        } else {
          _pending.clear();
          await resync();
          return;
        }
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> resync() async {
    final id = state.matchId;
    if (id == null) return;
    try {
      final r = HubResult.parse(await _hub.invoke('RequestMatchState', [id]), MatchSnapshot.fromJson);
      if (r.ok && r.data != null) _applySnapshot(r.data!);
    } catch (_) {}
  }

  // ---------- Server events ----------

  void _onEvent(HubEvent e) {
    final a = e.args;
    switch (e.name) {
      case HubEvents.matchFound:
        final snap = MatchSnapshot.fromJson(a[0]);
        if (state.phase == BattlePhase.searching) _guard(() => _joinHub(snap.matchId));
      case HubEvents.matchmakingTimeout:
        if (state.phase == BattlePhase.searching) {
          _searchPoll?.cancel();
          _reset(message: 'No opponents found right now. Try again in a moment.');
        }
      case HubEvents.roomUpdated:
        final snap = MatchSnapshot.fromJson(a[0]);
        if (snap.matchId == state.matchId && state.phase == BattlePhase.lobby) {
          state = state.copyWith(players: snap.players);
        }
      case HubEvents.playerJoined:
        if (a[0] == state.matchId) _upsertPlayer(PlayerSummary.fromJson(a[1]));
      case HubEvents.playerLeft:
        if (a[0] != state.matchId) return;
        final id = a[1] as String;
        if (state.phase == BattlePhase.lobby) {
          state = state.copyWith(players: state.players.where((p) => p.playerId != id).toList());
        } else {
          _updatePlayer(id, (p) => p.copyWith(status: 'forfeited', connected: false));
        }
      case HubEvents.playerDisconnected:
        if (a[0] == state.matchId) _updatePlayer(a[1] as String, (p) => p.copyWith(connected: false));
      case HubEvents.playerReconnected:
        if (a[0] == state.matchId) _updatePlayer(a[1] as String, (p) => p.copyWith(connected: true));
      case HubEvents.matchCountdown:
        if (a[0] != state.matchId) return;
        final startsAt = DateTime.parse(a[1] as String).toUtc();
        final serverTime = DateTime.parse(a[2] as String).toUtc();
        state = state.copyWith(
          phase: BattlePhase.countdown,
          countdownEndsAt: startsAt,
          clockOffset: serverTime.difference(DateTime.now().toUtc()),
        );
      case HubEvents.matchStarted:
        final snap = MatchSnapshot.fromJson(a[0]);
        if (snap.matchId == state.matchId) _applySnapshot(snap);
      case HubEvents.playerProgressUpdated:
        final m = (a[0] as Map).cast<String, dynamic>();
        if (m['matchId'] != state.matchId) return;
        _updatePlayer(m['playerId'] as String, (p) => p.copyWith(
              progress: (m['progress'] as num).toInt(),
              moves: (m['moves'] as num).toInt(),
              fog: m['fog'] == null ? null : [for (final t in m['fog'] as List) [for (final c in t as List) (c as num).toInt()]],
            ));
      case HubEvents.playerFinished:
        final m = (a[0] as Map).cast<String, dynamic>();
        if (m['matchId'] != state.matchId) return;
        _updatePlayer(m['playerId'] as String, (p) => p.copyWith(
              status: 'finished',
              progress: 100,
              place: (m['place'] as num).toInt(),
              timeMs: (m['timeMs'] as num).toInt(),
            ));
        if (m['playerId'] == myId) state = state.copyWith(finished: true);
      case HubEvents.matchCompleted:
        final result = MatchResult.fromJson(a[0]);
        if (result.matchId != state.matchId) return;
        _pending.clear();
        state = state.copyWith(phase: BattlePhase.completed, result: result);
        ref.invalidate(profileProvider);
        ref.invalidate(leaderboardProvider);
      case HubEvents.rewardGranted:
        final r = RewardGranted.fromJson(a[0]);
        state = state.copyWith(reward: r);
      case HubEvents.matchCancelled:
        if (a[0] != state.matchId) return;
        state = state.copyWith(phase: BattlePhase.cancelled, message: _cancelText(a[1] as String));
      case HubEvents.sessionReplaced:
        if (a[0] != state.matchId) return;
        state = state.copyWith(phase: BattlePhase.cancelled, message: 'This match was opened on another device.');
      case HubEvents.emoteReceived:
        if (a[0] != state.matchId) return;
        final now = DateTime.now();
        final recent = state.emotes.where((x) => now.difference(x.at).inSeconds < 3).toList()
          ..add(Emote(a[1] as String, a[2] as String, now));
        state = state.copyWith(emotes: recent);
    }
  }

  void _applySnapshot(MatchSnapshot s) {
    final phase = switch (s.status) {
      MatchStatus.waiting => BattlePhase.lobby,
      MatchStatus.countdown => BattlePhase.countdown,
      MatchStatus.playing => BattlePhase.playing,
      MatchStatus.completed => BattlePhase.completed,
      _ => BattlePhase.cancelled,
    };

    PuzzleState? board = state.matchId == s.matchId ? state.board : null;
    var moves = state.matchId == s.matchId ? state.moves : 0;
    var finished = state.matchId == s.matchId && state.finished;
    if (s.you != null && s.puzzle != null) {
      // Authoritative own board (reconnect / resync).
      board = PuzzleState(s.you!.tubes, capacity: s.puzzle!.capacity, colorCount: s.puzzle!.colors);
      moves = s.you!.moves;
      finished = s.you!.finished;
      _nextSeq = s.you!.nextSequence;
      _pending.clear();
    } else if (s.puzzle != null && (board == null || state.matchId != s.matchId)) {
      board = PuzzleState(s.puzzle!.tubes, capacity: s.puzzle!.capacity, colorCount: s.puzzle!.colors);
      moves = 0;
      finished = false;
      _nextSeq = 1;
      _pending.clear();
    }

    state = BattleState(
      phase: phase,
      matchType: s.matchType,
      matchId: s.matchId,
      roomCode: s.roomCode,
      isPrivate: s.isPrivate,
      hostPlayerId: s.hostPlayerId,
      maxPlayers: s.maxPlayers,
      players: s.players,
      board: board,
      moves: moves,
      progress: board?.progress ?? 0,
      finished: finished,
      countdownEndsAt: s.countdownEndsAt,
      endsAt: s.endsAt,
      clockOffset: s.serverTime.difference(DateTime.now().toUtc()),
      // A new match (e.g. a rematch room) must not show the previous match's result or coins.
      result: state.matchId == s.matchId ? state.result : null,
      reward: state.matchId == s.matchId ? state.reward : null,
      hubStatus: state.hubStatus,
    );
  }

  void _upsertPlayer(PlayerSummary p) {
    final list = [...state.players.where((x) => x.playerId != p.playerId), p]..sort((a, b) => a.position.compareTo(b.position));
    state = state.copyWith(players: list);
  }

  void _updatePlayer(String id, PlayerSummary Function(PlayerSummary) f) {
    state = state.copyWith(players: [for (final p in state.players) p.playerId == id ? f(p) : p]);
  }

  void _reset({String? message}) {
    _pending.clear();
    _nextSeq = 1;
    state = BattleState(hubStatus: state.hubStatus, message: message);
  }

  Future<void> _guard(Future<void> Function() body) async {
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      await body();
    } on ApiException catch (e) {
      state = state.copyWith(message: e.friendly);
    } catch (e) {
      state = state.copyWith(message: 'Connection problem. Check your network and try again.');
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  static String _cancelText(String reason) => switch (reason) {
        'host_left' => 'The host closed the room.',
        'room_empty' => 'Everyone left the room.',
        'room_idle' => 'The room expired.',
        'players_did_not_join' => 'Your opponent didn\'t connect in time.',
        _ => 'The match was cancelled.',
      };
}
