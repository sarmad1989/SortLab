int _int(Object? v) => (v as num?)?.toInt() ?? 0;
Map<String, dynamic> _map(Object? v) => (v as Map).cast<String, dynamic>();

class Friend {
  Friend({required this.playerId, required this.displayName, required this.rating, required this.online, required this.inMatch});
  final String playerId;
  final String displayName;
  final int rating;
  final bool online;
  final bool inMatch;

  factory Friend.fromJson(Object? j) {
    final m = _map(j);
    return Friend(
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      rating: _int(m['rating']),
      online: m['online'] as bool? ?? false,
      inMatch: m['inMatch'] as bool? ?? false,
    );
  }
}

class FriendRequest {
  FriendRequest({required this.requestId, required this.playerId, required this.displayName});
  final int requestId;
  final String playerId;
  final String displayName;

  factory FriendRequest.fromJson(Object? j) {
    final m = _map(j);
    return FriendRequest(requestId: _int(m['requestId']), playerId: m['playerId'] as String, displayName: m['displayName'] as String);
  }
}

class FriendsData {
  FriendsData({required this.myFriendCode, required this.friends, required this.incoming, required this.outgoing});
  final String myFriendCode;
  final List<Friend> friends;
  final List<FriendRequest> incoming;
  final List<FriendRequest> outgoing;

  factory FriendsData.fromJson(Object? j) {
    final m = _map(j);
    return FriendsData(
      myFriendCode: m['myFriendCode'] as String,
      friends: [for (final f in m['friends'] as List) Friend.fromJson(f)],
      incoming: [for (final f in m['incoming'] as List) FriendRequest.fromJson(f)],
      outgoing: [for (final f in m['outgoing'] as List) FriendRequest.fromJson(f)],
    );
  }
}

class FriendInvite {
  FriendInvite({required this.fromDisplayName, required this.roomCode, required this.matchType});
  final String fromDisplayName;
  final String roomCode;
  final String matchType;

  factory FriendInvite.fromJson(Object? j) {
    final m = _map(j);
    return FriendInvite(
      fromDisplayName: m['fromDisplayName'] as String,
      roomCode: m['roomCode'] as String,
      matchType: m['matchType'] as String,
    );
  }
}

// ---------- Tournaments ----------

class MyTournamentResult {
  MyTournamentResult({required this.timeMs, required this.moves, required this.rank});
  final int timeMs;
  final int moves;
  final int rank;

  static MyTournamentResult? fromJson(Object? j) {
    if (j == null) return null;
    final m = _map(j);
    return MyTournamentResult(timeMs: _int(m['timeMs']), moves: _int(m['moves']), rank: _int(m['rank']));
  }
}

class TournamentSummary {
  TournamentSummary({
    required this.id,
    required this.kind,
    required this.endsAt,
    required this.serverTime,
    required this.participants,
    required this.attemptsUsed,
    required this.attemptsAllowed,
    required this.bonusAvailable,
    required this.prizes,
    required this.myBest,
  });

  final String id;
  final String kind;
  final DateTime endsAt;
  final DateTime serverTime;
  final int participants;
  final int attemptsUsed;
  final int attemptsAllowed;
  final bool bonusAvailable;
  final List<int> prizes;
  final MyTournamentResult? myBest;

  int get attemptsLeft => attemptsAllowed - attemptsUsed;
  String get title => kind == 'daily' ? 'Daily Challenge' : 'Weekly Cup';

  factory TournamentSummary.fromJson(Object? j) {
    final m = _map(j);
    return TournamentSummary(
      id: m['id'] as String,
      kind: m['kind'] as String,
      endsAt: DateTime.parse(m['endsAt'] as String).toUtc(),
      serverTime: DateTime.parse(m['serverTime'] as String).toUtc(),
      participants: _int(m['participants']),
      attemptsUsed: _int(m['attemptsUsed']),
      attemptsAllowed: _int(m['attemptsAllowed']),
      bonusAvailable: m['bonusAvailable'] as bool? ?? false,
      prizes: [for (final p in m['prizes'] as List) _int(p)],
      myBest: MyTournamentResult.fromJson(m['myBest']),
    );
  }
}

class TournamentRankRow {
  TournamentRankRow({required this.playerId, required this.displayName, required this.timeMs, required this.moves, required this.rank});
  final String playerId;
  final String displayName;
  final int timeMs;
  final int moves;
  final int rank;

  static TournamentRankRow? fromJson(Object? j) {
    if (j == null) return null;
    final m = _map(j);
    return TournamentRankRow(
      playerId: m['playerId'] as String,
      displayName: m['displayName'] as String,
      timeMs: _int(m['timeMs']),
      moves: _int(m['moves']),
      rank: _int(m['rank']),
    );
  }
}
