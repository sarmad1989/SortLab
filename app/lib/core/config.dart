import 'dart:io' show Platform;

/// Build-time configuration. Override any value with --dart-define=NAME=value.
class AppConfig {
  static const String liveServer = 'https://sortlab-501644792458.asia-south1.run.app';

  /// Backend address. Defaults to the live Cloud Run server in every build, so a plain
  /// `flutter build` can never ship pointing at a development address.
  /// For a server on this PC: --dart-define=SORTLAB_API=http://10.0.2.2:5087 (emulator)
  /// or http://<PC-LAN-IP>:5087 (phone on the same Wi-Fi).
  static const String apiBaseUrl = String.fromEnvironment('SORTLAB_API', defaultValue: liveServer);

  static String get hubUrl => '$apiBaseUrl/hubs/battle';

  /// Google Cloud *Web* OAuth client ID (same value as the server's Google:ClientIds).
  /// Empty = Google account linking is hidden.
  static const String googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  static bool get googleEnabled => googleServerClientId.isNotEmpty;

  // AdMob unit IDs. Defaults are Google's public TEST units: safe to click, never earn money.
  // Release builds MUST pass real IDs, e.g. --dart-define=ADMOB_BANNER_ANDROID=ca-app-pub-xxx/yyy
  static const _bannerAndroid = String.fromEnvironment('ADMOB_BANNER_ANDROID', defaultValue: 'ca-app-pub-3940256099942544/9214589741');
  static const _bannerIos = String.fromEnvironment('ADMOB_BANNER_IOS', defaultValue: 'ca-app-pub-3940256099942544/2435281174');
  static const _interstitialAndroid = String.fromEnvironment('ADMOB_INTERSTITIAL_ANDROID', defaultValue: 'ca-app-pub-3940256099942544/1033173712');
  static const _interstitialIos = String.fromEnvironment('ADMOB_INTERSTITIAL_IOS', defaultValue: 'ca-app-pub-3940256099942544/4411468910');
  static const _rewardedAndroid = String.fromEnvironment('ADMOB_REWARDED_ANDROID', defaultValue: 'ca-app-pub-3940256099942544/5224354917');
  static const _rewardedIos = String.fromEnvironment('ADMOB_REWARDED_IOS', defaultValue: 'ca-app-pub-3940256099942544/1712485313');

  static String get bannerUnit => Platform.isIOS ? _bannerIos : _bannerAndroid;
  static String get interstitialUnit => Platform.isIOS ? _interstitialIos : _interstitialAndroid;
  static String get rewardedUnit => Platform.isIOS ? _rewardedIos : _rewardedAndroid;

  /// Show an interstitial after every Nth finished match (never during a match).
  static const int interstitialEveryMatches = 3;
}
