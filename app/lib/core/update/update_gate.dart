import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/neon.dart';
import '../config.dart';

/// Keeps players on the latest version (Android, installed from Google Play):
/// 1. Google Play in-app update, IMMEDIATE mode: whenever Play has a newer version, Play's own
///    full-screen update runs and the game cannot be used until it is installed.
/// 2. Server minimum (GET /api/v1/app/config → minAndroidBuild, env App__MinAndroidBuild): an
///    emergency switch that blocks older builds even if Play has not offered the update yet.
/// If the player cancels Play's update, a blocking "Update required" screen is shown instead.
/// Checked at launch and every time the app comes back to the foreground.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  static const _playUrl = 'https://play.google.com/store/apps/details?id=com.sarmad.sortlab';
  static const _marketUrl = 'market://details?id=com.sarmad.sortlab';

  bool _blocked = false;
  bool _checking = false;
  bool _playFlowRunning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Play's update screen also lands here; don't start a second flow meanwhile.
    if (state == AppLifecycleState.resumed && !_playFlowRunning) _check();
  }

  Future<void> _check() async {
    if (kIsWeb || !Platform.isAndroid || _checking) return;
    _checking = true;
    try {
      final build = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      final minBuild = await _serverMinBuild();
      final belowMin = build > 0 && minBuild > build;

      final playResult = await _runPlayUpdate();
      // Play reported a newer version and the player cancelled, or the server says this build is too old.
      final mustUpdate = playResult == _Play.denied || belowMin;
      if (mounted && mustUpdate != _blocked) setState(() => _blocked = mustUpdate);
    } catch (e) {
      debugPrint('Update check failed: $e'); // never lock players out because a check failed
    } finally {
      _checking = false;
    }
  }

  Future<int> _serverMinBuild() async {
    try {
      final res = await http.get(Uri.parse('${AppConfig.apiBaseUrl}/api/v1/app/config')).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return 0;
      final json = jsonDecode(res.body);
      return json is Map && json['minAndroidBuild'] is num ? (json['minAndroidBuild'] as num).toInt() : 0;
    } catch (_) {
      return 0; // offline: let them play (single player works offline)
    }
  }

  Future<_Play> _runPlayUpdate() async {
    try {
      final info = await InAppUpdate.checkForUpdate();
      final pending =
          info.updateAvailability == UpdateAvailability.updateAvailable ||
          info.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress;
      if (!pending) return _Play.upToDate;
      if (!info.immediateUpdateAllowed) return _Play.denied; // can't run Play's flow: send them to the store
      _playFlowRunning = true;
      final result = await InAppUpdate.performImmediateUpdate();
      return result == AppUpdateResult.success ? _Play.upToDate : _Play.denied;
    } catch (e) {
      // Not installed from Play (debug / adb builds) or Play unavailable.
      debugPrint('Play update check unavailable: $e');
      return _Play.unavailable;
    } finally {
      _playFlowRunning = false;
    }
  }

  Future<void> _openStore() async {
    if (!await launchUrl(Uri.parse(_marketUrl), mode: LaunchMode.externalApplication)) {
      await launchUrl(Uri.parse(_playUrl), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_blocked) return widget.child;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Neon.bgTop, Neon.bgBottom]),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: GlassCard(
                  glow: Neon.violet,
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('🚀', style: TextStyle(fontSize: 64)),
                      const SizedBox(height: 8),
                      GradientText('Update required', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      const Text(
                        'A new version of Sort Lab is available. Please update to keep playing with everyone.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Neon.textDim, height: 1.4),
                      ),
                      const SizedBox(height: 22),
                      GlowButton(label: 'Update now', icon: Icons.system_update_rounded, onPressed: _openStore),
                      const SizedBox(height: 8),
                      TextButton(onPressed: _check, child: const Text('I\'ve updated – check again')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _Play { upToDate, denied, unavailable }
