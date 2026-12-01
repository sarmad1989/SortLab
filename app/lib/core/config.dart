/// Build-time configuration. Override any value with --dart-define=NAME=value.
class AppConfig {
  static const String liveServer = 'https://sortlab-501644792458.asia-south1.run.app';

  /// Backend address. Defaults to the live Cloud Run server in every build, so a plain
  /// `flutter build` can never ship pointing at a development address.
  /// For a server on this PC: --dart-define=SORTLAB_API=http://10.0.2.2:5087 (emulator)
  /// or `http://<PC-LAN-IP>:5087` (phone on the same Wi-Fi).
  static const String apiBaseUrl = String.fromEnvironment('SORTLAB_API', defaultValue: liveServer);

  static String get hubUrl => '$apiBaseUrl/hubs/battle';

  /// Public pages served by the backend (linked from Play Console and the app).
  static const String privacyPolicyUrl = '$liveServer/privacy';
  static const String accountDeletionUrl = '$liveServer/delete-account';
  static const String contactEmail = 'sarmad.rehman89@gmail.com';

  /// Google Cloud *Web* OAuth client ID (same value as the server's Google:ClientIds).
  /// Empty = Google account linking is hidden.
  static const String googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  static bool get googleEnabled => googleServerClientId.isNotEmpty;
}
