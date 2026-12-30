import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../core/services/ad_service.dart';
import '../../state/app_providers.dart';

/// Compliant, non-obstructive Google AdMob test banner placement (SRS FR-13 & §10).
/// NEVER placed on Add Expense, Split Editor, Balances/Settle Up, or Payment Confirmation screens.
class NonObstructiveBannerAd extends ConsumerStatefulWidget {
  const NonObstructiveBannerAd({super.key, this.placementLabel = 'Dashboard'});

  final String placementLabel;

  @override
  ConsumerState<NonObstructiveBannerAd> createState() =>
      _NonObstructiveBannerAdState();
}

class _NonObstructiveBannerAdState
    extends ConsumerState<NonObstructiveBannerAd> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;

  bool get _isAndroidRuntime => !kIsWeb && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _loadBanner();
  }

  void _loadBanner() {
    if (!_isAndroidRuntime || !AdService.isInitialized) return;
    final personalized =
        ref.read(easySplitProvider).currentUser?.preferences.personalizedAdsConsent ??
        false;
    try {
      final ad = BannerAd(
        adUnitId: AdService.testBannerUnitId,
        size: AdSize.banner,
        request: AdService.buildRequest(personalizedAdsConsent: personalized),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (mounted) setState(() => _isLoaded = true);
          },
          onAdFailedToLoad: (ad, _) {
            ad.dispose();
          },
        ),
      );
      ad.load();
      _bannerAd = ad;
    } catch (_) {
      // Gracefully render compliant test placeholder when offline or in tests.
    }
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoaded && _bannerAd != null) {
      return SizedBox(
        width: _bannerAd!.size.width.toDouble(),
        height: _bannerAd!.size.height.toDouble(),
        child: AdWidget(ad: _bannerAd!),
      );
    }

    // Subtle, non-obstructive test ad indicator when running offline / in tests.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF0F766E).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'TEST AD',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F766E),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Easy Split is free & ad-supported (${widget.placementLabel} banner • AdMob Test ID)',
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
