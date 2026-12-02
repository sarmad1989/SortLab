import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// AdMob ad units. Builds use Google's TEST units unless built for Play with
/// `--dart-define=REAL_ADS=true` (tools/build-release.ps1 does that). Never tap real ads on
/// your own phone: AdMob suspends accounts for self-clicks.
abstract final class AdUnits {
  static const bool real = bool.fromEnvironment('REAL_ADS');

  // Sort Lab (Android), AdMob app ca-app-pub-1071035360642387~8226663624.
  static const _banner = 'ca-app-pub-1071035360642387/4710712561'; // Menu banner
  static const _interstitial = 'ca-app-pub-1071035360642387/4703632842'; // After match
  static const _rewarded = 'ca-app-pub-1071035360642387/2012609064'; // Rewards

  // Google's public test units.
  static const _testBanner = 'ca-app-pub-3940256099942544/9214589741';
  static const _testInterstitial = 'ca-app-pub-3940256099942544/1033173712';
  static const _testRewarded = 'ca-app-pub-3940256099942544/5224354917';

  static String get banner => real ? _banner : _testBanner;
  static String get interstitial => real ? _interstitial : _testInterstitial;
  static String get rewarded => real ? _rewarded : _testRewarded;
}

/// Ads, outside matches only: menu banner, an interstitial after every 3rd finished match,
/// and rewarded ads the player chooses to watch (double coins, extra tournament attempt).
/// Google's consent form (EEA/UK) is shown first when required.
class AdService {
  static const bool enabled = true;
  static const int interstitialEveryMatches = 3;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  bool _ready = false;
  InterstitialAd? _interstitial;
  RewardedAd? _rewarded;
  int _finishedMatches = 0;

  bool get ready => _ready;
  bool get rewardedAvailable => _rewarded != null;

  /// Gathers consent (if needed), then starts the SDK. Safe to call without awaiting.
  Future<void> init() async {
    if (!supported || _ready) return;
    try {
      await _gatherConsent();
      if (!await ConsentInformation.instance.canRequestAds()) return;
      await MobileAds.instance.initialize();
      _ready = true;
      _loadInterstitial();
      _loadRewarded();
    } catch (e) {
      debugPrint('AdMob init failed: $e');
    }
  }

  Future<void> _gatherConsent() {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((error) {
        if (error != null) debugPrint('Consent form: ${error.message}');
        if (!done.isCompleted) done.complete();
      }),
      (error) {
        debugPrint('Consent info update failed: ${error.message}');
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future.timeout(const Duration(seconds: 20), onTimeout: () {});
  }

  /// Whether Profile must show a "Privacy options (ads)" entry (EEA/UK players).
  Future<bool> privacyOptionsRequired() async {
    if (!supported) return false;
    try {
      return await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  Future<void> showPrivacyOptions() => ConsentForm.showPrivacyOptionsForm((error) {
        if (error != null) debugPrint('Privacy options: ${error.message}');
      });

  void _loadInterstitial() {
    if (!_ready) return;
    InterstitialAd.load(
      adUnitId: AdUnits.interstitial,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) => _interstitial = ad,
        onAdFailedToLoad: (e) {
          _interstitial = null;
          Future.delayed(const Duration(seconds: 60), _loadInterstitial);
        },
      ),
    );
  }

  void _loadRewarded() {
    if (!_ready) return;
    RewardedAd.load(
      adUnitId: AdUnits.rewarded,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => _rewarded = ad,
        onAdFailedToLoad: (e) {
          _rewarded = null;
          Future.delayed(const Duration(seconds: 60), _loadRewarded);
        },
      ),
    );
  }

  /// Call when the player leaves a results screen. Shows an interstitial every Nth match.
  Future<void> onMatchFinished() async {
    _finishedMatches++;
    if (_finishedMatches % interstitialEveryMatches != 0) return;
    final ad = _interstitial;
    if (ad == null) return;
    _interstitial = null;
    final done = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete();
      },
      onAdFailedToShowFullScreenContent: (ad, e) {
        ad.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete();
      },
    );
    await ad.show();
    await done.future.timeout(const Duration(minutes: 2), onTimeout: () {});
  }

  /// Shows a rewarded ad. Completes with true only if AdMob reports the reward was earned.
  Future<bool> showRewarded() async {
    final ad = _rewarded;
    if (ad == null) {
      _loadRewarded();
      return false;
    }
    _rewarded = null;
    var earned = false;
    final done = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _loadRewarded();
        if (!done.isCompleted) done.complete();
      },
      onAdFailedToShowFullScreenContent: (ad, e) {
        ad.dispose();
        _loadRewarded();
        if (!done.isCompleted) done.complete();
      },
    );
    await ad.show(onUserEarnedReward: (_, _) => earned = true);
    await done.future.timeout(const Duration(minutes: 2), onTimeout: () {});
    return earned;
  }
}

/// Adaptive anchored banner for menus. Renders nothing when ads are unavailable or not consented.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;
  bool _requested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_requested && AdService.supported) {
      _requested = true;
      _load(MediaQuery.sizeOf(context).width.truncate());
    }
  }

  Future<void> _load(int width) async {
    try {
      if (!await ConsentInformation.instance.canRequestAds()) return;
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
      if (size == null || !mounted) return;
      final ad = BannerAd(
        adUnitId: AdUnits.banner,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (mounted) setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, _) => ad.dispose(),
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (e) {
      debugPrint('Banner failed: $e');
    }
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: SizedBox(width: ad.size.width.toDouble(), height: ad.size.height.toDouble(), child: AdWidget(ad: ad)),
    );
  }
}
