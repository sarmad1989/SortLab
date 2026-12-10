import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../game_engine/level_stars.dart';
import '../storage/local_storage.dart';

/// Gentle daily reminders that bring players back (local notifications, no server needed).
///
/// Every time the app is opened or resumed, the next reminders are re-planned from that moment:
///   day +1: daily gift      day +2: daily challenge      day +3: your next level
///   day +7: "we miss you"
/// So someone who plays every day gets at most one reminder a day, and only on days they
/// haven't opened the game yet by the evening. Players can turn them off in Profile.
class ReminderService {
  ReminderService._();
  static final instance = ReminderService._();

  static const _enabledKey = 'reminders.enabled';
  static const _askedKey = 'reminders.asked';
  static const _hour = 19; // local time
  static const _ids = [101, 102, 103, 107];

  final _plugin = FlutterLocalNotificationsPlugin();
  final enabled = ValueNotifier<bool>(true);
  SharedPreferences? _prefs;
  bool _ready = false;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Daily gift, daily challenge and level reminders',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      icon: 'ic_stat_sortlab',
    ),
  );

  bool get _supported => !kIsWeb && Platform.isAndroid;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    enabled.value = _prefs!.getBool(_enabledKey) ?? true;
    if (!_supported) return;
    try {
      await _plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_sortlab')));
      _ready = true;
    } catch (e) {
      debugPrint('Reminders unavailable: $e'); // never block the game
    }
  }

  Future<void> setEnabled(bool on, LocalStorage storage) async {
    enabled.value = on;
    await _prefs?.setBool(_enabledKey, on);
    if (on) await askPermission(force: true);
    await reschedule(storage);
  }

  /// Asks for the Android 13+ notification permission, once (after the player has enjoyed a level or two).
  Future<void> askPermission({bool force = false}) async {
    if (!_ready || (!force && (_prefs?.getBool(_askedKey) ?? false))) return;
    await _prefs?.setBool(_askedKey, true);
    try {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    } catch (_) {}
  }

  /// Plans the next reminders from now (call on app start and resume).
  Future<void> reschedule(LocalStorage storage) async {
    if (!_ready) return;
    try {
      for (final id in _ids) {
        await _plugin.cancel(id: id);
      }
      if (!enabled.value) return;
      final now = DateTime.now();
      for (final r in plan(storage, now)) {
        await _plugin.zonedSchedule(
          id: r.id,
          scheduledDate: tz.TZDateTime.from(r.at.toUtc(), tz.UTC),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: r.title,
          body: r.body,
        );
      }
    } catch (e) {
      debugPrint('Could not schedule reminders: $e');
    }
  }

  /// The reminders to schedule, from [now]. Pure, so it can be tested.
  @visibleForTesting
  static List<Reminder> plan(LocalStorage storage, DateTime now) {
    DateTime evening(int daysAhead) => DateTime(now.year, now.month, now.day + daysAhead, _hour);
    final next = storage.highestUnlockedLevel;
    final par = LevelStars.knownPar(next);
    return [
      Reminder(101, evening(1), '🎁 Your daily gift is ready', 'Claim it today and keep your streak going!'),
      Reminder(102, evening(2), "🏆 Today's Daily Challenge is live", 'Everyone gets the same puzzle. Can you top the rankings?'),
      Reminder(
        103,
        evening(3),
        '🧪 Level $next is waiting',
        par == null ? 'Your next puzzle is ready. Can you sort it?' : 'Can you solve it in $par moves for 3 stars?',
      ),
      Reminder(107, evening(7), 'We miss you! 💜', 'Your friends are racing in Sort Lab. Jump back in for a quick battle.'),
    ];
  }
}

class Reminder {
  const Reminder(this.id, this.at, this.title, this.body);
  final int id;
  final DateTime at;
  final String title, body;
}
