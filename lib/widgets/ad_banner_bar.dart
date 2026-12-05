import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_service.dart';
import '../utils/logger.dart';

class AdBannerBar extends StatefulWidget {
  /// When false, the banner does not add bottom system insets (used when
  /// another bottom widget such as a NavigationBar handles them).
  final bool useSafeArea;

  const AdBannerBar({super.key, this.useSafeArea = true});

  @override
  State<AdBannerBar> createState() => _AdBannerBarState();
}

class _AdBannerBarState extends State<AdBannerBar> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;
  bool _hasRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasRequested) {
      final width = MediaQuery.sizeOf(context).width.truncate();
      if (width > 0) {
        _hasRequested = true;
        _loadBannerAd(width);
      }
    }
  }

  Future<void> _loadBannerAd(int width) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;

    final canShowAd = await AdService.shouldShowBannerAd();
    if (!canShowAd || !mounted) return;

    await AdService.ensureInitialized();
    if (!mounted) return;

    final AdSize adSize =
        await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width) ??
        AdSize.banner;

    if (!mounted) return;

    final banner = BannerAd(
      adUnitId: AdService.bannerAdUnitId,
      request: const AdRequest(),
      size: adSize,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() {
            _bannerAd = ad as BannerAd;
            _isLoaded = true;
          });
        },
        onAdFailedToLoad: (ad, err) {
          ad.dispose();
          print('Failed to load bottom banner ad: ${err.message}');
        },
      ),
    );
    await banner.load();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoaded || _bannerAd == null) {
      // Keep bottom system insets even when no ad is shown (edge-to-edge).
      return widget.useSafeArea
          ? const SafeArea(top: false, child: SizedBox.shrink())
          : const SizedBox.shrink();
    }
    final banner = SizedBox(
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      child: AdWidget(ad: _bannerAd!),
    );
    if (!widget.useSafeArea) return Center(heightFactor: 1, child: banner);
    return SafeArea(
      top: false,
      child: Center(heightFactor: 1, child: banner),
    );
  }
}
