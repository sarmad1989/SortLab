import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class AuthSession {
  AuthSession({
    required this.playerId,
    required this.displayName,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String playerId;
  final String displayName;
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  bool get isExpiring => DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));

  factory AuthSession.fromJson(Map<String, dynamic> j) => AuthSession(
        playerId: j['playerId'] as String,
        displayName: j['displayName'] as String,
        accessToken: j['accessToken'] as String,
        refreshToken: j['refreshToken'] as String,
        expiresAt: DateTime.now().add(Duration(seconds: (j['expiresIn'] as num).toInt())),
      );
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Creates and restores the guest identity. Only the refresh token is persisted
/// (in the platform keystore); access tokens live in memory.
class GuestAuthService {
  GuestAuthService({FlutterSecureStorage? storage, http.Client? client})
      : _storage = storage ?? const FlutterSecureStorage(),
        _http = client ?? http.Client();

  static const _refreshKey = 'sortlab.refresh_token';
  static const _playerKey = 'sortlab.player_id';

  final FlutterSecureStorage _storage;
  final http.Client _http;
  AuthSession? _session;
  Future<AuthSession>? _inFlight;

  AuthSession? get current => _session;

  /// Returns a valid session, refreshing or creating a guest as needed.
  /// Concurrent callers share one network request.
  Future<AuthSession> ensureSession() {
    final s = _session;
    if (s != null && !s.isExpiring) return Future.value(s);
    return _inFlight ??= _obtain().whenComplete(() => _inFlight = null);
  }

  Future<String> accessToken() async => (await ensureSession()).accessToken;

  /// Forces a refresh on the next call (e.g. after a 401).
  void invalidate() => _session = null;

  Future<AuthSession> _obtain() async {
    final stored = _session?.refreshToken ?? await _storage.read(key: _refreshKey);
    if (stored != null) {
      final res = await _http.post(
        Uri.parse('${AppConfig.apiBaseUrl}/api/v1/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': stored}),
      );
      if (res.statusCode == 200) return _save(res.body);
      if (res.statusCode != 401) throw AuthException('Server unavailable (${res.statusCode})');
      // 401: token revoked or expired. Fall through to a new guest.
      // Progress on the old guest is unrecoverable without account linking.
    }

    final res = await _http.post(
      Uri.parse('${AppConfig.apiBaseUrl}/api/v1/auth/guest'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'countryCode': deviceCountry()}),
    );
    if (res.statusCode != 200) throw AuthException('Could not create guest (${res.statusCode})');
    return _save(res.body);
  }

  /// ISO country from the device locale (e.g. en_PK -> PK). Used for region matchmaking.
  static String? deviceCountry() {
    try {
      final parts = Platform.localeName.split(RegExp(r'[_\-.]'));
      final c = parts.length > 1 ? parts[1].toUpperCase() : null;
      return c != null && RegExp(r'^[A-Z]{2}$').hasMatch(c) ? c : null;
    } catch (_) {
      return null;
    }
  }

  /// Restores a Google-linked account on this device. Returns false if no account is linked.
  Future<bool> signInWithGoogle(String idToken) async {
    final res = await _http.post(
      Uri.parse('${AppConfig.apiBaseUrl}/api/v1/auth/google/signin'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'idToken': idToken}),
    );
    if (res.statusCode == 404) return false;
    if (res.statusCode != 200) throw AuthException('Google sign-in failed (${res.statusCode})');
    await _save(res.body);
    return true;
  }

  /// Forgets this device's identity (after account deletion). The next call creates a fresh guest.
  Future<void> signOutLocal() async {
    _session = null;
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _playerKey);
  }

  Future<AuthSession> _save(String body) async {
    final s = AuthSession.fromJson(jsonDecode(body) as Map<String, dynamic>);
    _session = s;
    await _storage.write(key: _refreshKey, value: s.refreshToken);
    await _storage.write(key: _playerKey, value: s.playerId);
    return s;
  }
}
