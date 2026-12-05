import 'dart:io';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_service.dart';
import '../utils/logger.dart';

/// Exit confirmation dialog with a medium rectangle ad.
/// Returns `true` when the user chooses to exit.
class ExitDialog extends StatefulWidget {
  const ExitDialog({super.key});

  static Future<bool> show(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => const ExitDialog(),
    );
    return result == true;
  }

  @override
  State<ExitDialog> createState() => _ExitDialogState();
}

class _ExitDialogState extends State<ExitDialog> {
  BannerAd? _bannerAd;
  bool _isAdLoaded = false;

  @override
  void initState() {
    super.initState();
    _initExitAd();
  }

  Future<void> _initExitAd() async {
    final showAd = await AdService.shouldShowExitAd();
    if (!showAd || !mounted) return;

    final preloaded = AdService.takeExitAd();
    if (preloaded != null) {
      setState(() {
        _bannerAd = preloaded;
        _isAdLoaded = true;
      });
    } else {
      _loadAd();
    }
  }

  Future<void> _loadAd() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;

    await AdService.ensureInitialized();
    if (!mounted) return;

    _bannerAd = BannerAd(
      adUnitId: AdService.bannerAdUnitId,
      request: const AdRequest(),
      size: AdSize.mediumRectangle, // Larger ad for visibility in dialog
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() {
            _isAdLoaded = true;
          });
        },
        onAdFailedToLoad: (ad, err) {
          ad.dispose();
          print('Failed to load a banner ad: ${err.message}');
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    // 사용자가 Cancel을 눌러 앱에 남을 경우 다음 종료 팝업을 위해 미리 재로드
    if (AdService.policy.bannerClose) {
      AdService.preloadExitAd();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showExitAd =
        (Platform.isAndroid || Platform.isIOS) && AdService.policy.bannerClose;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      title: const Text('Exit App'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Do you want to exit?'),
          if (showExitAd) const SizedBox(height: 16),
          if (showExitAd && _isAdLoaded && _bannerAd != null)
            Center(
              child: SizedBox(
                width: _bannerAd!.size.width.toDouble(),
                height: _bannerAd!.size.height.toDouble(),
                child: AdWidget(ad: _bannerAd!),
              ),
            )
          else if (showExitAd)
            const SizedBox(
              height: 250,
              width: 300,
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Exit'),
        ),
      ],
    );
  }
}
