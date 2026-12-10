import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LevelRecord {
  const LevelRecord({required this.bestMoves, required this.bestTimeMs, this.stars});
  final int bestMoves;
  final int bestTimeMs;

  /// Best star rating (1..3); null for levels solved before stars existed.
  final int? stars;
}

/// Offline progress. Works without a network connection or an account.
/// Notifies listeners when progress changes, so open screens (the level list) refresh.
class LocalStorage extends ChangeNotifier {
  LocalStorage(this._prefs);

  final SharedPreferences _prefs;

  static Future<LocalStorage> open() async => LocalStorage(await SharedPreferences.getInstance());

  int get highestUnlockedLevel => _prefs.getInt('levels.unlocked') ?? 1;

  LevelRecord? record(int level) {
    final moves = _prefs.getInt('levels.$level.moves');
    final time = _prefs.getInt('levels.$level.time');
    return moves == null || time == null
        ? null
        : LevelRecord(bestMoves: moves, bestTimeMs: time, stars: _prefs.getInt('levels.$level.stars'));
  }

  /// Sum of the best stars over all levels.
  int totalStars(int levelCount) {
    var sum = 0;
    for (var l = 1; l <= levelCount; l++) {
      sum += _prefs.getInt('levels.$l.stars') ?? 0;
    }
    return sum;
  }

  Future<void> saveCompletion(int level, {required int moves, required int timeMs, int? stars}) async {
    final prev = record(level);
    if (prev == null || moves < prev.bestMoves) await _prefs.setInt('levels.$level.moves', moves);
    if (prev == null || timeMs < prev.bestTimeMs) await _prefs.setInt('levels.$level.time', timeMs);
    if (stars != null && stars > (prev?.stars ?? 0)) await _prefs.setInt('levels.$level.stars', stars);
    if (level + 1 > highestUnlockedLevel) await _prefs.setInt('levels.unlocked', level + 1);
    notifyListeners();
  }
}
