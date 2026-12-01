import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sound effects made by tools/make_sounds.py (assets/sounds/*.wav).
enum Sfx { pick, drop, invalid, complete, win, tick, go, lose }

/// Sounds + haptics for game events. One global instance; both can be switched off in Profile.
class GameFx {
  GameFx._();
  static final GameFx instance = GameFx._();

  static const _soundKey = 'fx.sound';
  static const _hapticsKey = 'fx.haptics';

  final ValueNotifier<bool> sound = ValueNotifier(true);
  final ValueNotifier<bool> haptics = ValueNotifier(true);
  final Map<Sfx, AudioPlayer> _players = {};

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      sound.value = prefs.getBool(_soundKey) ?? true;
      haptics.value = prefs.getBool(_hapticsKey) ?? true;
      // Mix with the user's music instead of pausing it.
      await AudioPlayer.global.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
      );
      // Warm up the most frequent sounds so the first tap isn't delayed.
      for (final s in [Sfx.pick, Sfx.drop]) {
        final p = _player(s);
        await p.setSource(AssetSource('sounds/${s.name}.wav'));
      }
    } catch (e) {
      debugPrint('Sound effects unavailable: $e');
    }
  }

  Future<void> setSound(bool on) async {
    sound.value = on;
    (await SharedPreferences.getInstance()).setBool(_soundKey, on);
  }

  Future<void> setHaptics(bool on) async {
    haptics.value = on;
    (await SharedPreferences.getInstance()).setBool(_hapticsKey, on);
  }

  AudioPlayer _player(Sfx s) => _players[s] ??= AudioPlayer()..setPlayerMode(PlayerMode.lowLatency);

  /// Plays the sound (if on) and the matching vibration (if on). Never throws.
  void play(Sfx sfx) {
    if (haptics.value) _haptic(sfx);
    if (!sound.value) return;
    () async {
      try {
        final p = _player(sfx);
        await p.stop();
        await p.play(AssetSource('sounds/${sfx.name}.wav'), volume: sfx == Sfx.win ? 0.8 : 0.6);
      } catch (e) {
        debugPrint('Could not play ${sfx.name}: $e');
      }
    }();
  }

  void _haptic(Sfx sfx) {
    switch (sfx) {
      case Sfx.pick:
      case Sfx.tick:
        HapticFeedback.selectionClick();
      case Sfx.drop:
        HapticFeedback.lightImpact();
      case Sfx.invalid:
      case Sfx.complete:
      case Sfx.go:
        HapticFeedback.mediumImpact();
      case Sfx.win:
      case Sfx.lose:
        HapticFeedback.heavyImpact();
    }
  }
}
