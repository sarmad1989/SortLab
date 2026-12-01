import 'package:flutter/material.dart';

/// Ads are switched OFF for the first Google Play release ("No ads" in Play Console, no AdMob SDK
/// in the build). The full AdMob implementation (banner, interstitial every 3rd match, rewarded
/// double-coins / extra tournament attempt) is in git history: commit 82bbbb9,
/// app/lib/core/ads/ad_service.dart. To turn ads on again: restore that file, add the
/// google_mobile_ads package + AdMob app id (manifest / Info.plist), and update the Play
/// Console ads declaration, Data safety and privacy policy.
class AdService {
  /// Every ad entry point in the UI checks this, so nothing ad-related is shown.
  static const bool enabled = false;
  static bool get supported => false;

  bool get ready => false;
  bool get rewardedAvailable => false;

  Future<void> init() async {}

  Future<void> onMatchFinished() async {}

  Future<bool> showRewarded() async => false;
}

/// Placeholder for the menu banner. Renders nothing while ads are off.
class AdBanner extends StatelessWidget {
  const AdBanner({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
