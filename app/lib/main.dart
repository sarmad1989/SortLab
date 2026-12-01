import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_keys.dart';
import 'core/ads/ad_service.dart';
import 'core/providers.dart';
import 'core/storage/local_storage.dart';
import 'features/home/home_screen.dart';
import 'features/social/social_listener.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await LocalStorage.open();
  final ads = AdService();
  ads.init(); // don't block startup on AdMob
  runApp(ProviderScope(
    overrides: [
      localStorageProvider.overrideWithValue(storage),
      adServiceProvider.overrideWithValue(ads),
    ],
    child: const SortLabApp(),
  ));
}

class SortLabApp extends StatelessWidget {
  const SortLabApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF5E35B1);
    return MaterialApp(
      title: 'Sort Lab',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      builder: (context, child) => SocialListener(child: child!),
      home: const HomeScreen(),
    );
  }
}
