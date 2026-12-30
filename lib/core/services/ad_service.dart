import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Compliant Google AdMob configuration (SRS FR-13 & §10).
/// Uses official Google test ad unit IDs during development, respects user
/// consent for personalized ads, and enforces frequency caps.
class AdService {
  /// Google official Android test ad unit IDs.
  static const String testBannerUnitId =
      'ca-app-pub-3940256099942544/6300978111';
  static const String testInterstitialUnitId =
      'ca-app-pub-3940256099942544/1033173712';

  static bool _initialized = false;
  static bool get isInitialized => _initialized;
  static DateTime? _lastInterstitialShownAt;
  static const Duration interstitialMinInterval = Duration(minutes: 5);

  static Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    try {
      await MobileAds.instance.initialize().timeout(
        const Duration(seconds: 5),
      );
      _initialized = true;
    } catch (_) {
      // Safe no-op when offline, blocked, or running in widget tests.
    }
  }

  static AdRequest buildRequest({required bool personalizedAdsConsent}) {
    return AdRequest(nonPersonalizedAds: !personalizedAdsConsent);
  }

  static bool canShowInterstitial({DateTime? now}) {
    final current = now ?? DateTime.now();
    if (_lastInterstitialShownAt == null) return true;
    return current.difference(_lastInterstitialShownAt!) >=
        interstitialMinInterval;
  }

  static void recordInterstitialShown({DateTime? now}) {
    _lastInterstitialShownAt = now ?? DateTime.now();
  }
}
