import 'dart:async';

import 'package:signalr_netcore/signalr_client.dart';

import '../auth/guest_auth_service.dart';
import '../config.dart';

/// Every server-to-client event name (matches IBattleClient on the server).
abstract final class HubEvents {
  static const matchFound = 'MatchFound';
  static const matchmakingTimeout = 'MatchmakingTimeout';
  static const playerJoined = 'PlayerJoined';
  static const playerLeft = 'PlayerLeft';
  static const roomUpdated = 'RoomUpdated';
  static const matchCountdown = 'MatchCountdown';
  static const matchStarted = 'MatchStarted';
  static const playerProgressUpdated = 'PlayerProgressUpdated';
  static const playerFinished = 'PlayerFinished';
  static const leaderboardUpdated = 'LeaderboardUpdated';
  static const playerDisconnected = 'PlayerDisconnected';
  static const playerReconnected = 'PlayerReconnected';
  static const matchCompleted = 'MatchCompleted';
  static const matchCancelled = 'MatchCancelled';
  static const rewardGranted = 'RewardGranted';
  static const emoteReceived = 'EmoteReceived';
  static const sessionReplaced = 'SessionReplaced';
  static const friendRequestReceived = 'FriendRequestReceived';
  static const friendInvite = 'FriendInvite';
  static const rematchOffer = 'RematchOffer';

  static const all = [
    matchFound, matchmakingTimeout, playerJoined, playerLeft, roomUpdated, matchCountdown,
    matchStarted, playerProgressUpdated, playerFinished, leaderboardUpdated, playerDisconnected,
    playerReconnected, matchCompleted, matchCancelled, rewardGranted, emoteReceived, sessionReplaced,
    friendRequestReceived, friendInvite, rematchOffer,
  ];
}

class HubEvent {
  HubEvent(this.name, this.args);
  final String name;
  final List<Object?> args;
}

enum HubStatus { disconnected, connecting, connected, reconnecting }

/// One long-lived connection to /hubs/battle. Exposes events as a stream and
/// tells listeners when the connection comes back so they can resync.
class SignalRService {
  SignalRService(this._auth);

  final GuestAuthService _auth;
  HubConnection? _conn;
  final _events = StreamController<HubEvent>.broadcast();
  final _status = StreamController<HubStatus>.broadcast();
  final _reconnected = StreamController<void>.broadcast();
  HubStatus _current = HubStatus.disconnected;

  Stream<HubEvent> get events => _events.stream;
  Stream<HubStatus> get statusChanges => _status.stream;
  Stream<void> get reconnected => _reconnected.stream;
  HubStatus get status => _current;

  void _setStatus(HubStatus s) {
    _current = s;
    _status.add(s);
  }

  Future<void> ensureConnected() async {
    if (_conn?.state == HubConnectionState.Connected) return;
    if (_conn == null) _build();
    if (_conn!.state == HubConnectionState.Disconnected) {
      _setStatus(HubStatus.connecting);
      try {
        await _conn!.start();
        _setStatus(HubStatus.connected);
      } catch (e) {
        _setStatus(HubStatus.disconnected);
        rethrow;
      }
    }
  }

  void _build() {
    final conn = HubConnectionBuilder()
        .withUrl(
          AppConfig.hubUrl,
          options: HttpConnectionOptions(
            transport: HttpTransportType.WebSockets,
            accessTokenFactory: () => _auth.accessToken(),
            requestTimeout: 10000,
          ),
        )
        // Retry quickly at first; the server keeps a seat for 30 s.
        .withAutomaticReconnect(retryDelays: [0, 1000, 2000, 3000, 5000, 5000, 5000, 10000])
        .build();

    conn.serverTimeoutInMilliseconds = 25000;
    conn.keepAliveIntervalInMilliseconds = 10000;

    for (final name in HubEvents.all) {
      conn.on(name, (args) => _events.add(HubEvent(name, args ?? const [])));
    }
    conn.onreconnecting(({error}) => _setStatus(HubStatus.reconnecting));
    conn.onreconnected(({connectionId}) {
      _setStatus(HubStatus.connected);
      _reconnected.add(null);
    });
    conn.onclose(({error}) => _setStatus(HubStatus.disconnected));
    _conn = conn;
  }

  Future<Object?> invoke(String method, List<Object> args) async {
    await ensureConnected();
    return _conn!.invoke(method, args: args);
  }

  Future<void> disconnect() async {
    await _conn?.stop();
    _setStatus(HubStatus.disconnected);
  }
}
