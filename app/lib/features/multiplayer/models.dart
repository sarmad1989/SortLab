// Wire models mirroring SortLab.Server.Live.Contracts (camelCase JSON).

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();
int _int(Object? v) => (v as num?)?.toInt() ?? 0;
Map<String, dynamic> _map(Object? v) => (v as Map).cast<String, dynamic>();
List<List<int>> _tubes(Object? v) =>
    [for (final t in v as List) [for (final c in t as List) (c as num).toInt()]];

abstract final class MatchType {
  static const oneVsOne = 'one_vs_one';
  static const fourPlayers = 'four_players';
  static String label(String t) => t == oneVsOne ? '1 vs 1' : '4 players';
}

abstract final class MatchStatus {
  static const waiting = 'waiting';
  static const countdown = 'countdown';
  static const playing = 'playing';
  static const completed = 'completed';
  static const cancelled = 'cancelled';
}

class PuzzleDto {
  PuzzleDto({required this.puzzleId, required this.capacity, required this.colors, required this.tubes});
  final String puzzleId;
  final int capacity;
  final int colors;
  final List<List<int>> tubes;

  factory PuzzleDto.fromJson(Object? j) {
    final m = _map(j);
    return PuzzleDto(
      puzzleId: m['puzzleId'] as String,
      capacity: _int(m['capacity']),
      colors: _int(m['colors']),
      tubes: _tubes(m['tubes']),
    );
  }
}

class PlayerSummary {
  PlayerSummary({
    required this.playerId,
    required this.displayName,
    required this.position,
    required this.connected,
    required this.status,
    required this.progress,
    required this.moves,
    this.place,
    this.timeMs,
    this.fog,
  });

  final String playerId;
  final String displayName;
  final int position;
  final bool connected;
  final String status;
  final int progress;
  final int moves;
  final int? place;
  final int? timeMs;

  /// Opponent's board with unfinished balls hidden (-1): fill levels + completed tubes only.
  final List<List<int>>? fog;

  PlayerSummary copyWith({bool? connected, String? status, int? progress, int? moves, int? place, int? timeMs, List<List<int>>? fog}) =>
      PlayerSummary(
        playerId: playerId,
        displayName: displayName,
        position: position,
        connected: connected ?? this.connected,
        status: status ?? this.status,
        progress: progress ?? this.progress,
        moves: moves ?? this.moves,
        place: place ?? this.place,
        timeMs: timeMs ?? this.timeMs,
        fog: fog ?? this.fog,
      );

  factory PlayerSummary.fromJson(Object? j) {
    final m = _map(j);
    return PlayerSummary(
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      position: _int(m['position']),
      connected: m['connected'] as bool? ?? false,
      status: m['status'] as String,
      progress: _int(m['progress']),
      moves: _int(m['moves']),
      place: (m['place'] as num?)?.toInt(),
      timeMs: (m['timeMs'] as num?)?.toInt(),
      fog: m['fog'] == null ? null : _tubes(m['fog']),
    );
  }
}

class YourBoard {
  YourBoard({required this.tubes, required this.nextSequence, required this.moves, required this.finished});
  final List<List<int>> tubes;
  final int nextSequence;
  final int moves;
  final bool finished;

  factory YourBoard.fromJson(Object? j) {
    final m = _map(j);
    return YourBoard(
      tubes: _tubes(m['tubes']),
      nextSequence: _int(m['nextSequence']),
      moves: _int(m['moves']),
      finished: m['finished'] as bool? ?? false,
    );
  }
}

class MatchSnapshot {
  MatchSnapshot({
    required this.matchId,
    required this.roomCode,
    required this.matchType,
    required this.isPrivate,
    required this.status,
    required this.maxPlayers,
    required this.durationSeconds,
    required this.hostPlayerId,
    required this.countdownEndsAt,
    required this.startedAt,
    required this.endsAt,
    required this.serverTime,
    required this.players,
    required this.puzzle,
    required this.you,
  });

  final String matchId;
  final String? roomCode;
  final String matchType;
  final bool isPrivate;
  final String status;
  final int maxPlayers;
  final int durationSeconds;
  final String hostPlayerId;
  final DateTime? countdownEndsAt;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime serverTime;
  final List<PlayerSummary> players;
  final PuzzleDto? puzzle;
  final YourBoard? you;

  factory MatchSnapshot.fromJson(Object? j) {
    final m = _map(j);
    return MatchSnapshot(
      matchId: m['matchId'] as String,
      roomCode: m['roomCode'] as String?,
      matchType: m['matchType'] as String,
      isPrivate: m['isPrivate'] as bool? ?? false,
      status: m['status'] as String,
      maxPlayers: _int(m['maxPlayers']),
      durationSeconds: _int(m['durationSeconds']),
      hostPlayerId: m['hostPlayerId'] as String,
      countdownEndsAt: _date(m['countdownEndsAt']),
      startedAt: _date(m['startedAt']),
      endsAt: _date(m['endsAt']),
      serverTime: _date(m['serverTime'])!,
      players: [for (final p in m['players'] as List) PlayerSummary.fromJson(p)],
      puzzle: m['puzzle'] == null ? null : PuzzleDto.fromJson(m['puzzle']),
      you: m['you'] == null ? null : YourBoard.fromJson(m['you']),
    );
  }
}

class MoveAck {
  MoveAck({required this.accepted, required this.reason, required this.nextSequence, required this.progress, required this.moves, required this.finished});
  final bool accepted;
  final String? reason;
  final int nextSequence;
  final int progress;
  final int moves;
  final bool finished;

  factory MoveAck.fromJson(Object? j) {
    final m = _map(j);
    return MoveAck(
      accepted: m['accepted'] as bool,
      reason: m['reason'] as String?,
      nextSequence: _int(m['nextSequence']),
      progress: _int(m['progress']),
      moves: _int(m['moves']),
      finished: m['finished'] as bool? ?? false,
    );
  }
}

class HubResult<T> {
  HubResult(this.ok, this.error, this.data);
  final bool ok;
  final String? error;
  final T? data;

  static HubResult<T> parse<T>(Object? j, T Function(Object?) parseData) {
    final m = _map(j);
    final ok = m['ok'] as bool? ?? false;
    return HubResult(ok, m['error'] as String?, ok && m['data'] != null ? parseData(m['data']) : null);
  }
}

class StandingEntry {
  StandingEntry({required this.playerId, required this.displayName, required this.rank, required this.progress, required this.moves, required this.finished, this.timeMs});
  final String playerId;
  final String displayName;
  final int rank;
  final int progress;
  final int moves;
  final bool finished;
  final int? timeMs;

  factory StandingEntry.fromJson(Object? j) {
    final m = _map(j);
    return StandingEntry(
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      rank: _int(m['rank']),
      progress: _int(m['progress']),
      moves: _int(m['moves']),
      finished: m['finished'] as bool? ?? false,
      timeMs: (m['timeMs'] as num?)?.toInt(),
    );
  }
}

class ResultEntry {
  ResultEntry({
    required this.playerId,
    required this.displayName,
    required this.rank,
    required this.status,
    required this.progress,
    required this.moves,
    required this.timeMs,
    required this.coins,
    required this.xp,
    required this.ratingDelta,
  });

  final String playerId;
  final String displayName;
  final int rank;
  final String status;
  final int progress;
  final int moves;
  final int? timeMs;
  final int coins;
  final int xp;
  final int ratingDelta;

  factory ResultEntry.fromJson(Object? j) {
    final m = _map(j);
    return ResultEntry(
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      rank: _int(m['rank']),
      status: m['status'] as String,
      progress: _int(m['progress']),
      moves: _int(m['moves']),
      timeMs: (m['timeMs'] as num?)?.toInt(),
      coins: _int(m['coins']),
      xp: _int(m['xp']),
      ratingDelta: _int(m['ratingDelta']),
    );
  }
}

class MatchResult {
  MatchResult({required this.matchId, required this.winnerPlayerId, required this.isDraw, required this.results});
  final String matchId;
  final String? winnerPlayerId;
  final bool isDraw;
  final List<ResultEntry> results;

  factory MatchResult.fromJson(Object? j) {
    final m = _map(j);
    return MatchResult(
      matchId: m['matchId'] as String,
      winnerPlayerId: m['winnerPlayerId'] as String?,
      isDraw: m['isDraw'] as bool? ?? false,
      results: [for (final r in m['results'] as List) ResultEntry.fromJson(r)],
    );
  }
}

class RewardGranted {
  RewardGranted({required this.coins, required this.xp, required this.coinBalance, required this.rating});
  final int coins;
  final int xp;
  final int coinBalance;
  final int rating;

  factory RewardGranted.fromJson(Object? j) {
    final m = _map(j);
    return RewardGranted(coins: _int(m['coins']), xp: _int(m['xp']), coinBalance: _int(m['coinBalance']), rating: _int(m['rating']));
  }
}

class PlayerProfile {
  PlayerProfile({
    required this.playerId,
    required this.displayName,
    required this.coins,
    required this.totalXp,
    required this.totalMatches,
    required this.totalWins,
    required this.rating,
    required this.accountType,
    this.friendCode,
    this.region,
    this.email,
  });
  final String playerId;
  final String displayName;
  final int coins;
  final int totalXp;
  final int totalMatches;
  final int totalWins;
  final int rating;
  final String accountType;
  final String? friendCode;
  final String? region;
  final String? email;

  bool get isLinked => accountType == 'google';

  factory PlayerProfile.fromJson(Object? j) {
    final m = _map(j);
    return PlayerProfile(
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      coins: _int(m['coins']),
      totalXp: _int(m['totalXp']),
      totalMatches: _int(m['totalMatches']),
      totalWins: _int(m['totalWins']),
      rating: _int(m['rating']),
      accountType: m['accountType'] as String? ?? 'guest',
      friendCode: m['friendCode'] as String?,
      region: m['region'] as String?,
      email: m['email'] as String?,
    );
  }
}

class LeaderboardRow {
  LeaderboardRow({required this.rank, required this.playerId, required this.displayName, required this.rating, required this.wins, required this.games});
  final int rank;
  final String playerId;
  final String displayName;
  final int rating;
  final int wins;
  final int games;

  factory LeaderboardRow.fromJson(Object? j) {
    final m = _map(j);
    return LeaderboardRow(
      rank: _int(m['rank']),
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      rating: _int(m['rating']),
      wins: _int(m['wins']),
      games: _int(m['games']),
    );
  }
}

String formatMs(int ms) {
  final d = Duration(milliseconds: ms);
  final m = d.inMinutes.toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  final t = ((ms % 1000) ~/ 100).toString();
  return '$m:$s.$t';
}
