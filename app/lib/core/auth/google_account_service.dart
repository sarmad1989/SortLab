import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';
import '../network/api_client.dart';
import '../network/signalr_service.dart';
import 'guest_auth_service.dart';

enum GoogleLinkResult { linked, switchedAccount, cancelled, inUseByOtherAccount, notConfigured }

/// Links the guest to a Google account, or restores a linked account on a new device.
class GoogleAccountService {
  GoogleAccountService(this._auth, this._api, this._hub);

  final GuestAuthService _auth;
  final ApiClient _api;
  final SignalRService _hub;
  bool _initialized = false;
  String? _pendingIdToken;

  Future<String?> _idToken() async {
    if (!_initialized) {
      await GoogleSignIn.instance.initialize(serverClientId: AppConfig.googleServerClientId);
      _initialized = true;
    }
    try {
      final account = await GoogleSignIn.instance.authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) return null;
      rethrow;
    }
  }

  /// Link this guest. If the Google account already belongs to another Sort Lab profile,
  /// returns [GoogleLinkResult.inUseByOtherAccount]; call [switchToLinkedAccount] to move to it.
  Future<GoogleLinkResult> link() async {
    if (!AppConfig.googleEnabled) return GoogleLinkResult.notConfigured;
    final token = await _idToken();
    if (token == null) return GoogleLinkResult.cancelled;
    try {
      await _api.post('/auth/google/link', {'idToken': token});
      return GoogleLinkResult.linked;
    } on ApiException catch (e) {
      if (e.code == 'google_account_in_use') {
        _pendingIdToken = token;
        return GoogleLinkResult.inUseByOtherAccount;
      }
      rethrow;
    }
  }

  /// "Restore my progress": sign in to the profile linked to this Google account.
  /// If none exists yet, links the current guest instead.
  Future<GoogleLinkResult> restore() async {
    if (!AppConfig.googleEnabled) return GoogleLinkResult.notConfigured;
    final token = await _idToken();
    if (token == null) return GoogleLinkResult.cancelled;
    if (await _auth.signInWithGoogle(token)) {
      await _reconnect();
      return GoogleLinkResult.switchedAccount;
    }
    await _api.post('/auth/google/link', {'idToken': token});
    return GoogleLinkResult.linked;
  }

  /// After [link] reported the account is in use: abandon this guest and use that profile.
  Future<bool> switchToLinkedAccount() async {
    final token = _pendingIdToken;
    if (token == null) return false;
    _pendingIdToken = null;
    final ok = await _auth.signInWithGoogle(token);
    if (ok) await _reconnect();
    return ok;
  }

  /// The hub connection carries the old identity; reconnect with the new token.
  Future<void> _reconnect() async {
    await _hub.disconnect();
    try {
      await _hub.ensureConnected();
    } catch (_) {}
  }
}
