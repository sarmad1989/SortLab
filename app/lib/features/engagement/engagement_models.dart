// Wire models for daily rewards, missions, levels, leagues, shop and achievements.

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
Map<String, dynamic> _map(Object? v) => (v as Map).cast<String, dynamic>();

class League {
  League(this.name, this.min, this.next);
  final String name;
  final int min;
  final int? next;

  factory League.fromJson(Object? j) {
    final m = _map(j);
    return League(m['name'] as String, _int(m['min']), (m['next'] as num?)?.toInt());
  }
}

class DailyStatus {
  DailyStatus({required this.streak, required this.canClaim, required this.dayIndex, required this.rewards});
  final int streak;
  final bool canClaim;
  final int dayIndex;
  final List<int> rewards;

  factory DailyStatus.fromJson(Object? j) {
    final m = _map(j);
    return DailyStatus(
      streak: _int(m['streak']),
      canClaim: m['canClaim'] as bool? ?? false,
      dayIndex: _int(m['dayIndex']),
      rewards: [for (final r in m['rewards'] as List) _int(r)],
    );
  }
}

class Mission {
  Mission({required this.code, required this.title, required this.target, required this.progress, required this.coins, required this.xp, required this.claimed});
  final String code;
  final String title;
  final int target;
  final int progress;
  final int coins;
  final int xp;
  final bool claimed;

  bool get complete => progress >= target;

  factory Mission.fromJson(Object? j) {
    final m = _map(j);
    return Mission(
      code: m['code'] as String,
      title: m['title'] as String,
      target: _int(m['target']),
      progress: _int(m['progress']),
      coins: _int(m['coins']),
      xp: _int(m['xp']),
      claimed: m['claimed'] as bool? ?? false,
    );
  }
}

class Summary {
  Summary({
    required this.level,
    required this.xp,
    required this.xpLevelStart,
    required this.xpNextLevel,
    required this.rating,
    required this.league,
    required this.coins,
    required this.daily,
    required this.missions,
    required this.achievements,
    required this.ball,
    required this.tube,
    required this.background,
  });

  final int level;
  final int xp;
  final int xpLevelStart;
  final int xpNextLevel;
  final int rating;
  final League league;
  final int coins;
  final DailyStatus daily;
  final List<Mission> missions;
  final List<String> achievements;
  final String ball, tube, background;

  double get levelProgress => xpNextLevel <= xpLevelStart ? 1 : ((xp - xpLevelStart) / (xpNextLevel - xpLevelStart)).clamp(0, 1);
  int get claimableMissions => missions.where((m) => m.complete && !m.claimed).length;

  factory Summary.fromJson(Object? j) {
    final m = _map(j);
    final eq = _map(m['equipped']);
    return Summary(
      level: _int(m['level']),
      xp: _int(m['xp']),
      xpLevelStart: _int(m['xpLevelStart']),
      xpNextLevel: _int(m['xpNextLevel']),
      rating: _int(m['rating']),
      league: League.fromJson(m['league']),
      coins: _int(m['coins']),
      daily: DailyStatus.fromJson(m['daily']),
      missions: [for (final x in m['missions'] as List) Mission.fromJson(x)],
      achievements: [for (final a in m['achievements'] as List) a as String],
      ball: eq['ball'] as String,
      tube: eq['tube'] as String,
      background: eq['background'] as String,
    );
  }
}

class ClaimResult {
  ClaimResult(this.coins, this.xp, this.coinBalance, this.newAchievements);
  final int coins;
  final int xp;
  final int coinBalance;
  final List<String> newAchievements;

  factory ClaimResult.fromJson(Object? j) {
    final m = _map(j);
    return ClaimResult(_int(m['coins']), _int(m['xp']), _int(m['coinBalance']),
        [for (final a in (m['newAchievements'] as List? ?? const [])) a as String]);
  }
}

class ShopItem {
  ShopItem({required this.id, required this.kind, required this.name, required this.price, required this.minLevel, required this.owned, required this.equipped});
  final String id, kind, name;
  final int price, minLevel;
  final bool owned, equipped;

  factory ShopItem.fromJson(Object? j) {
    final m = _map(j);
    return ShopItem(
      id: m['id'] as String,
      kind: m['kind'] as String,
      name: m['name'] as String,
      price: _int(m['price']),
      minLevel: _int(m['minLevel']),
      owned: m['owned'] as bool? ?? false,
      equipped: m['equipped'] as bool? ?? false,
    );
  }
}

class Achievement {
  Achievement({required this.code, required this.title, required this.description, required this.target, required this.progress, required this.coins, required this.unlocked});
  final String code, title, description;
  final int target, progress, coins;
  final bool unlocked;

  factory Achievement.fromJson(Object? j) {
    final m = _map(j);
    return Achievement(
      code: m['code'] as String,
      title: m['title'] as String,
      description: m['description'] as String,
      target: _int(m['target']),
      progress: _int(m['progress']),
      coins: _int(m['coins']),
      unlocked: m['unlocked'] as bool? ?? false,
    );
  }
}
