import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_keys.dart';
import '../../core/network/signalr_service.dart';
import '../../core/providers.dart';
import '../multiplayer/battle_controller.dart';
import '../multiplayer/battle_screen.dart';
import '../multiplayer/models.dart';
import 'social_models.dart';

/// Keeps the hub connected while the app is open (so friends see you online and invites
/// arrive) and shows friend requests / room invites from anywhere in the app.
class SocialListener extends ConsumerStatefulWidget {
  const SocialListener({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SocialListener> createState() => _SocialListenerState();
}

class _SocialListenerState extends ConsumerState<SocialListener> {
  StreamSubscription<HubEvent>? _sub;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    final hub = ref.read(signalRProvider);
    _sub = hub.events.listen(_onEvent);
    _lifecycle = AppLifecycleListener(onResume: _connect);
    _connect();
  }

  Future<void> _connect() async {
    try {
      await ref.read(authProvider).ensureSession();
      await ref.read(signalRProvider).ensureConnected();
    } catch (_) {
      // Offline is fine: single player still works. We retry on next resume.
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  void _onEvent(HubEvent e) {
    switch (e.name) {
      case HubEvents.friendRequestReceived:
        final r = FriendRequest.fromJson(e.args[0]);
        ref.invalidate(friendsProvider);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(content: Text('${r.displayName} sent you a friend request')));
      case HubEvents.friendInvite:
        _showInvite(FriendInvite.fromJson(e.args[0]));
      case HubEvents.rematchOffer:
        _showInvite(FriendInvite.fromJson(e.args[0]), rematch: true);
    }
  }

  Future<void> _showInvite(FriendInvite invite, {bool rematch = false}) async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final battle = ref.read(battleProvider);
    // Already in that room (both players tapped Rematch at the same time): nothing to ask.
    if (battle.roomCode != null && battle.roomCode!.toUpperCase() == invite.roomCode.toUpperCase()) return;
    if (battle.phase != BattlePhase.idle && battle.phase != BattlePhase.completed && battle.phase != BattlePhase.cancelled) {
      // Busy in a match: don't interrupt, just mention it.
      scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(content: Text('${invite.fromDisplayName} invited you (room ${invite.roomCode})')));
      return;
    }
    final join = await showDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: Text(rematch ? 'Rematch? ⚔️' : 'Room invite'),
        content: Text(rematch
            ? '${invite.fromDisplayName} wants a rematch!'
            : '${invite.fromDisplayName} invited you to a ${MatchType.label(invite.matchType)} room.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(rematch ? 'Accept' : 'Join')),
        ],
      ),
    );
    if (join != true) return;
    final controller = ref.read(battleProvider.notifier);
    final before = ref.read(battleProvider).phase;
    // From the results screen go straight into the room; otherwise start clean.
    if (before != BattlePhase.idle && before != BattlePhase.completed) await controller.leave();
    await controller.joinRoom(invite.roomCode);
    final phase = ref.read(battleProvider).phase;
    if (phase != BattlePhase.idle && phase != BattlePhase.cancelled) {
      if (BattleScreen.openCount > 0) return; // already on the battle screen (e.g. results): it switches to the room
      navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const BattleScreen()));
    } else {
      final msg = ref.read(battleProvider).message;
      scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(content: Text(msg ?? 'Could not join the room.')));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
