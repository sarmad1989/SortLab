import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_keys.dart';
import 'core/ads/ad_service.dart';
import 'core/fx/game_fx.dart';
import 'core/providers.dart';
import 'core/reminders/reminder_service.dart';
import 'core/storage/local_storage.dart';
import 'core/update/update_gate.dart';
import 'features/home/home_screen.dart';
import 'features/social/social_listener.dart';
import 'ui/cosmetics.dart';
import 'ui/neon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Neon.bgBottom,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  final storage = await LocalStorage.open();
  await GameFx.instance.init();
  await Cosmetics.load();
  await ReminderService.instance.init();
  final ads = AdService();
  ads.init();
  runApp(
    ProviderScope(
      overrides: [localStorageProvider.overrideWithValue(storage), adServiceProvider.overrideWithValue(ads)],
      child: const SortLabApp(),
    ),
  );
  // Re-plan the daily reminders from now, at launch and whenever the player comes back.
  ReminderService.instance.reschedule(storage);
  _lifecycle = AppLifecycleListener(onResume: () => ReminderService.instance.reschedule(storage));
}

// ignore: unused_element  (kept alive for the whole app lifetime)
AppLifecycleListener? _lifecycle;

class SortLabApp extends StatelessWidget {
  const SortLabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sort Lab',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: Neon.theme(),
      darkTheme: Neon.theme(),
      themeMode: ThemeMode.dark,
      // Scaffolds are transparent; each page route paints its own aurora (see AuroraPageTransitionsBuilder).
      builder: (context, child) => UpdateGate(child: SocialListener(child: child!)),
      home: const HomeScreen(),
    );
  }
}
