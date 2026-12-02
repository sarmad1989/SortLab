import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The player's equipped cosmetics. Read by the painters (balls, tubes, background).
/// Cached on the device so the right look shows instantly, even offline; the server is the source of truth.
abstract final class Cosmetics {
  static final ball = ValueNotifier<String>('ball_neon');
  static final tube = ValueNotifier<String>('tube_glass');
  static final background = ValueNotifier<String>('bg_aurora');

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    ball.value = p.getString('cos.ball') ?? ball.value;
    tube.value = p.getString('cos.tube') ?? tube.value;
    background.value = p.getString('cos.bg') ?? background.value;
  }

  static Future<void> apply({String? ball, String? tube, String? background}) async {
    final p = await SharedPreferences.getInstance();
    if (ball != null && ball != Cosmetics.ball.value) {
      Cosmetics.ball.value = ball;
      await p.setString('cos.ball', ball);
    }
    if (tube != null && tube != Cosmetics.tube.value) {
      Cosmetics.tube.value = tube;
      await p.setString('cos.tube', tube);
    }
    if (background != null && background != Cosmetics.background.value) {
      Cosmetics.background.value = background;
      await p.setString('cos.bg', background);
    }
  }

  static void applyItem(String id, String kind) {
    switch (kind) {
      case 'ball':
        apply(ball: id);
      case 'tube':
        apply(tube: id);
      default:
        apply(background: id);
    }
  }
}
