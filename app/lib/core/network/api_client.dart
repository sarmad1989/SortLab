import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/guest_auth_service.dart';
import '../config.dart';

class ApiException implements Exception {
  ApiException(this.statusCode, this.code);
  final int statusCode;
  final String code;

  String get friendly => switch (code) {
        'room_not_found' => 'No room with that code.',
        'room_full' => 'That room is full.',
        'match_already_started' => 'That match has already started.',
        'already_in_match' => 'You are already in a match.',
        'invalid_display_name' => 'Names are 3–20 letters, numbers, spaces or _.',
        'network' => 'Can\'t reach the Sort Lab server.',
        _ => 'Something went wrong ($code).',
      };

  @override
  String toString() => 'ApiException($statusCode, $code)';
}

/// REST client. Attaches the guest JWT and retries once after refreshing on 401.
class ApiClient {
  ApiClient(this._auth, {http.Client? client}) : _http = client ?? http.Client();

  final GuestAuthService _auth;
  final http.Client _http;

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body);
  Future<dynamic> patch(String path, Object body) => _send('PATCH', path, body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path, [Object? body, bool retried = false]) async {
    final token = await _auth.accessToken();
    final req = http.Request(method, Uri.parse('${AppConfig.apiBaseUrl}/api/v1$path'))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Content-Type'] = 'application/json';
    if (body != null) req.body = jsonEncode(body);

    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 10)));
    } catch (_) {
      throw ApiException(0, 'network');
    }

    if (res.statusCode == 401 && !retried) {
      _auth.invalidate();
      return _send(method, path, body, true);
    }
    if (res.statusCode == 204 || res.body.isEmpty) return null;
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 400) {
      final code = decoded is Map && decoded['error'] is String ? decoded['error'] as String : 'http_${res.statusCode}';
      throw ApiException(res.statusCode, code);
    }
    return decoded;
  }
}
