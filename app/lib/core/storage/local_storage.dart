import 'package:shared_preferences/shared_preferences.dart';

class LevelRecord {
  const LevelRecord({required this.bestMoves, required this.bestTimeMs});
  final int bestMoves;
  final int bestTimeMs;
}

/// Offline progress. Works without a network connection or an account.
class LocalStorage {
  LocalStorage(this._prefs);

  final SharedPreferences _prefs;

  static Future<LocalStorage> open() async => LocalStorage(await SharedPreferences.getInstance());

  int get highestUnlockedLevel => _prefs.getInt('levels.unlocked') ?? 1;

  LevelRecord? record(int level) {
    final moves = _prefs.getInt('levels.$level.moves');
    final time = _prefs.getInt('levels.$level.time');
    return moves == null || time == null ? null : LevelRecord(bestMoves: moves, bestTimeMs: time);
  }

  Future<void> saveCompletion(int level, {required int moves, required int timeMs}) async {
    final prev = record(level);
    if (prev == null || moves < prev.bestMoves) await _prefs.setInt('levels.$level.moves', moves);
    if (prev == null || timeMs < prev.bestTimeMs) await _prefs.setInt('levels.$level.time', timeMs);
    if (level + 1 > highestUnlockedLevel) await _prefs.setInt('levels.unlocked', level + 1);
  }
}
