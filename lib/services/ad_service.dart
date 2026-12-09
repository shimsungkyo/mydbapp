import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ad_policy.dart';
import '../utils/logger.dart';
import 'api_service.dart';

class AdService {
  static const int gracePeriodDays = 0; // 0: 바로시작, 7: 7일 후 시작
  static const String _firstLaunchPrefKey = 'ad_first_launch_utc';
  static const String _dumpCountPrefKey = 'ad_dump_count';
  static const String _restoreCountPrefKey = 'ad_restore_count';
  static const String _exportCountPrefKey = 'ad_export_count';
  static const String _importCountPrefKey = 'ad_import_count';
  static const String _resumeAdDailyDatePrefKey = 'ad_resume_daily_date';
  static const String _resumeAdDailyCountPrefKey = 'ad_resume_daily_count';

  static Future<InitializationStatus>? _mobileAdsInitFuture;
  static DateTime? _cachedFirstLaunch;

  static AdPolicyModel _policy = AdPolicyModel.defaultPolicy();
  static Future<AdPolicyModel>? _policyLoadFuture;
  static bool _noticeShownThisSession = false;

  static AdPolicyModel get policy => _policy;
  static bool get noticeShownThisSession => _noticeShownThisSession;
  static void markNoticeShown() {
    _noticeShownThisSession = true;
  }

  // 배너광고 단위ID
  static String get bannerAdUnitId {
    if (kReleaseMode) {
      return 'ca-app-pub-1022634240413589/9086355706';
    }
    return Platform.isAndroid
        ? 'ca-app-pub-3940256099942544/6300978111'
        : 'ca-app-pub-3940256099942544/2934735716';
  }

  // 전면광고ID
  static String get fullAdUnitId {
    if (kReleaseMode) {
      return 'ca-app-pub-1022634240413589/9119328497';
    }
    return Platform.isAndroid
        ? 'ca-app-pub-3940256099942544/1033173712'
        : 'ca-app-pub-3940256099942544/4411468910';
  }

  static BannerAd? _exitAd;
  static bool _exitAdReady = false;
  static bool _exitAdLoading = false;

  static InterstitialAd? _interstitialAd;
  static bool _interstitialLoading = false;
  static bool _isShowingInterstitial = false;
  static bool _isCheckingResumeAd = false;
  static bool _isDialogOpen = false;

  /// 전면 광고가 현재 표시 중인지 여부 (라이프사이클 재진입 방지용)
  static bool get isShowingInterstitial => _isShowingInterstitial;

  /// 다이얼로그가 현재 열려 있는지 여부 (중복 노출 방지용)
  static bool get isDialogOpen => _isDialogOpen;
  static void setDialogOpen(bool open) {
    _isDialogOpen = open;
  }

  /// 전면 광고가 미리 로드되어 즉시 표시 가능한지 여부
  static bool get isInterstitialAdReady => _interstitialAd != null;

  /// 종료 팝업 광고가 미리 로드되어 즉시 표시 가능한지 여부
  static bool get isExitAdReady => _exitAdReady && _exitAd != null;

  /// 종료 팝업 광고를 백그라운드에서 미리 로드
  static Future<void> preloadExitAd() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (_exitAdLoading || isExitAdReady) return;
    _exitAdLoading = true;

    await ensureInitialized();

    // 초기화 대기 중 다른 경로로 이미 로드되었을 수 있음
    if (isExitAdReady) {
      _exitAdLoading = false;
      return;
    }

    final ad = BannerAd(
      adUnitId: bannerAdUnitId,
      size: AdSize.mediumRectangle,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          print('[AdService] Exit ad preloaded');
          _exitAd = ad as BannerAd;
          _exitAdReady = true;
          _exitAdLoading = false;
        },
        onAdFailedToLoad: (ad, error) {
          print('[AdService] Exit ad preload failed: $error');
          ad.dispose();
          _exitAd = null;
          _exitAdReady = false;
          _exitAdLoading = false;
        },
      ),
    );
    await ad.load();
  }

  /// 미리 로드된 종료 광고를 꺼내감 (소유권 이전).
  /// 하나의 BannerAd는 한 번만 화면에 붙일 수 있으므로,
  /// 꺼내간 쪽에서 사용 후 dispose 해야 합니다.
  static BannerAd? takeExitAd() {
    if (!isExitAdReady) return null;
    final ad = _exitAd;
    _exitAd = null;
    _exitAdReady = false;
    return ad;
  }

  /// Fetches the ad policy from the API once and caches it, falling back to defaults.
  static Future<AdPolicyModel> ensurePolicyLoaded() {
    return _policyLoadFuture ??= _fetchAndCachePolicy();
  }

  static Future<AdPolicyModel> _fetchAndCachePolicy() async {
    try {
      final fetched = await ApiService().getAdPolicy();
      if (fetched != null) {
        _policy = fetched;
        return _policy;
      }
    } catch (e) {
      print('[AdService] Policy load failed, using defaults: $e');
    }
    _policy = AdPolicyModel.defaultPolicy();
    return _policy;
  }

  /// Starts MobileAds SDK initialization, fetches ad policy, and records the first launch timestamp.
  static Future<void> init() async {
    try {
      await getFirstLaunchDate();
    } catch (e) {
      print('Failed to record first launch date: $e');
    }

    final policyFuture = ensurePolicyLoaded();

    if (Platform.isAndroid || Platform.isIOS) {
      try {
        _mobileAdsInitFuture ??= MobileAds.instance.initialize();
        Future.wait([_mobileAdsInitFuture!, policyFuture]).then((_) {
          if (_policy.bannerClose) {
            preloadExitAd();
          }
          if (_policy.openAd ||
              _policy.fullDump ||
              _policy.fullRestore ||
              _policy.fullExport ||
              _policy.fullImport) {
            preloadInterstitialAd();
          }
        }).catchError((_) {});
      } catch (e) {
        print('Failed to initialize MobileAds: $e');
      }
    }
  }

  /// Waits until MobileAds SDK initialization completes before loading ads.
  static Future<void> ensureInitialized() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      _mobileAdsInitFuture ??= MobileAds.instance.initialize();
      await _mobileAdsInitFuture;
    } catch (e) {
      print('MobileAds ensureInitialized error: $e');
    }
  }

  /// Returns the persisted first launch UTC timestamp, creating it on first run.
  static Future<DateTime> getFirstLaunchDate() async {
    if (_cachedFirstLaunch != null) return _cachedFirstLaunch!;

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_firstLaunchPrefKey);
    if (raw != null) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) {
        _cachedFirstLaunch = parsed.toUtc();
        return _cachedFirstLaunch!;
      }
    }

    final now = DateTime.now().toUtc();
    await prefs.setString(_firstLaunchPrefKey, now.toIso8601String());
    _cachedFirstLaunch = now;
    return now;
  }

  /// Returns true only when policy enables banner ads and [gracePeriodDays] have elapsed.
  static Future<bool> shouldShowBannerAd() async {
    try {
      final policy = await ensurePolicyLoaded();
      if (!policy.bannerAd) return false;
      final firstLaunch = await getFirstLaunchDate();
      final elapsed = DateTime.now().toUtc().difference(firstLaunch);
      return elapsed >= const Duration(days: gracePeriodDays);
    } catch (e) {
      print('Failed to check ad grace period: $e');
      return false;
    }
  }

  static Future<bool> shouldShowExitAd() async {
    final policy = await ensurePolicyLoaded();
    return policy.bannerClose;
  }

  static Future<bool> shouldShowFirstScreenAd() => shouldShowBannerAd();

  /// Preloads an interstitial ad in the background for dump/restore.
  static Future<void> preloadInterstitialAd() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (_interstitialLoading || _interstitialAd != null) return;
    _interstitialLoading = true;

    await ensureInitialized();

    if (_interstitialAd != null) {
      _interstitialLoading = false;
      return;
    }

    await InterstitialAd.load(
      adUnitId: fullAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          print('[AdService] Interstitial ad preloaded');
          _interstitialAd = ad;
          _interstitialLoading = false;
        },
        onAdFailedToLoad: (error) {
          print('[AdService] Interstitial ad preload failed: $error');
          _interstitialAd = null;
          _interstitialLoading = false;
        },
      ),
    );
  }

  /// Shows a full-screen interstitial ad (preloaded or loaded on demand).
  /// Completes when the ad is dismissed, or immediately on failure/desktop.
  static Future<void> showInterstitialAd() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    await ensureInitialized();

    var ad = _interstitialAd;
    _interstitialAd = null;

    if (ad == null) {
      final loadCompleter = Completer<InterstitialAd?>();
      await InterstitialAd.load(
        adUnitId: fullAdUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (loaded) {
            if (!loadCompleter.isCompleted) loadCompleter.complete(loaded);
          },
          onAdFailedToLoad: (error) {
            print('[AdService] Interstitial ad load failed: $error');
            if (!loadCompleter.isCompleted) loadCompleter.complete(null);
          },
        ),
      );
      ad = await loadCompleter.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => null,
      );
    }

    if (ad == null) {
      preloadInterstitialAd();
      return;
    }

    final showCompleter = Completer<void>();
    _isShowingInterstitial = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (shownAd) {
        shownAd.dispose();
        _isShowingInterstitial = false;
        if (!showCompleter.isCompleted) showCompleter.complete();
      },
      onAdFailedToShowFullScreenContent: (shownAd, error) {
        print('[AdService] Interstitial ad show failed: $error');
        shownAd.dispose();
        _isShowingInterstitial = false;
        if (!showCompleter.isCompleted) showCompleter.complete();
      },
    );

    try {
      await ad.show();
      await showCompleter.future;
    } finally {
      _isShowingInterstitial = false;
      preloadInterstitialAd();
    }
  }

  static String _todayDateKey(DateTime localNow) {
    final y = localNow.year.toString().padLeft(4, '0');
    final m = localNow.month.toString().padLeft(2, '0');
    final d = localNow.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// 백그라운드에서 포그라운드 복귀 시 전면 광고 표시 시도
  /// - [AdPolicyModel.openAd]: 활성화 여부
  /// - [AdPolicyModel.openAdMin]: 최소 백그라운드 체류 시간 (분 단위, 0 이하이면 최소 2초)
  /// - [AdPolicyModel.openAdDayMax]: 일일 최대 노출 상한선 (0 이하이면 무제한)
  static Future<void> tryShowResumeInterstitialAd({
    Duration? backgroundDuration,
  }) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    if (_isShowingInterstitial || _isCheckingResumeAd || _isDialogOpen) return;

    _isCheckingResumeAd = true;
    try {
      final p = await ensurePolicyLoaded();
      if (!p.openAd) {
        print('[AdService] Resume ad skipped: openAd=false');
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final todayKey = _todayDateKey(DateTime.now());

      final savedDate = prefs.getString(_resumeAdDailyDatePrefKey);
      var todayCount = prefs.getInt(_resumeAdDailyCountPrefKey) ?? 0;
      if (savedDate != todayKey) {
        todayCount = 0;
        await prefs.setString(_resumeAdDailyDatePrefKey, todayKey);
        await prefs.setInt(_resumeAdDailyCountPrefKey, 0);
      }

      // 일일 상한선 체크 (openAdDayMax > 0 일 때)
      if (p.openAdDayMax > 0 && todayCount >= p.openAdDayMax) {
        print(
          '[AdService] Resume ad skipped: daily limit reached ($todayCount / ${p.openAdDayMax})',
        );
        return;
      }

      // 백그라운드 체류 시간 체크 (openAdMin: 분 단위, 0 이하이면 최소 2초)
      final requiredBg = p.openAdMin > 0
          ? Duration(minutes: p.openAdMin)
          : const Duration(seconds: 2);
      if (backgroundDuration == null || backgroundDuration < requiredBg) {
        final bgSec = backgroundDuration?.inSeconds ?? 0;
        final reqLabel = p.openAdMin > 0 ? '${p.openAdMin}m' : '2s';
        print(
          '[AdService] Resume ad skipped: bgDuration (${bgSec}s / $reqLabel)',
        );
        return;
      }

      // 미리 로드된 광고가 없으면 다음 복귀를 위해 프리로드만 요청하고 통과
      if (!isInterstitialAdReady) {
        print('[AdService] Resume ad not ready, preloading for next time');
        unawaited(preloadInterstitialAd());
        return;
      }

      // 일일 카운트 선기록 (중복 노출 방지)
      await prefs.setString(_resumeAdDailyDatePrefKey, todayKey);
      await prefs.setInt(_resumeAdDailyCountPrefKey, todayCount + 1);

      await showInterstitialAd();
    } finally {
      _isCheckingResumeAd = false;
    }
  }

  /// Checks dump quota against [AdPolicyModel.fullDump] / [AdPolicyModel.fullDumpCnt].
  /// Returns `true` if dump may proceed, `false` if user cancelled watching the ad.
  static Future<bool> handleDumpAdGate(BuildContext context) async {
    final p = await ensurePolicyLoaded();
    return _handleActionAdGate(
      context,
      actionKey: _dumpCountPrefKey,
      actionLabel: 'SQL Dump',
      enabled: p.fullDump,
      maxCount: p.fullDumpCnt,
    );
  }

  /// Checks restore quota against [AdPolicyModel.fullRestore] / [AdPolicyModel.fullRestoreCnt].
  /// Returns `true` if restore may proceed, `false` if user cancelled watching the ad.
  static Future<bool> handleRestoreAdGate(BuildContext context) async {
    final p = await ensurePolicyLoaded();
    return _handleActionAdGate(
      context,
      actionKey: _restoreCountPrefKey,
      actionLabel: 'SQL Restore',
      enabled: p.fullRestore,
      maxCount: p.fullRestoreCnt,
    );
  }

  /// Checks export quota against [AdPolicyModel.fullExport] / [AdPolicyModel.fullExportCnt].
  /// Returns `true` if export may proceed, `false` if user cancelled watching the ad.
  static Future<bool> handleExportAdGate(BuildContext context) async {
    final p = await ensurePolicyLoaded();
    return _handleActionAdGate(
      context,
      actionKey: _exportCountPrefKey,
      actionLabel: 'CSV Export',
      enabled: p.fullExport,
      maxCount: p.fullExportCnt,
    );
  }

  /// Checks import quota against [AdPolicyModel.fullImport] / [AdPolicyModel.fullImportCnt].
  /// Returns `true` if import may proceed, `false` if user cancelled watching the ad.
  static Future<bool> handleImportAdGate(BuildContext context) async {
    final p = await ensurePolicyLoaded();
    return _handleActionAdGate(
      context,
      actionKey: _importCountPrefKey,
      actionLabel: 'CSV Import',
      enabled: p.fullImport,
      maxCount: p.fullImportCnt,
    );
  }

  /// Checks saved connection count against [AdPolicyModel.fullConn] / [AdPolicyModel.fullConnCnt].
  /// Returns `true` if adding a new connection may proceed, `false` if user cancelled.
  static Future<bool> handleConnAdGate(
    BuildContext context,
    int currentConnCount,
  ) async {
    final p = await ensurePolicyLoaded();
    if (!p.fullConn || (!Platform.isAndroid && !Platform.isIOS) || p.fullConnCnt <= 0) {
      return true;
    }
    if (currentConnCount < p.fullConnCnt) {
      return true;
    }
    if (!context.mounted) return false;
    return _confirmAndShowInterstitialAd(
      context,
      title: 'Connection Limit Reached',
      message:
          'You have reached the free connection limit (${p.fullConnCnt}).\n'
          'Please watch a full-screen ad to add a new connection.',
    );
  }

  static Future<bool> _handleActionAdGate(
    BuildContext context, {
    required String actionKey,
    required String actionLabel,
    required bool enabled,
    required int maxCount,
  }) async {
    if (!enabled || (!Platform.isAndroid && !Platform.isIOS) || maxCount <= 0) {
      return true;
    }

    final prefs = await SharedPreferences.getInstance();
    final currentCount = prefs.getInt(actionKey) ?? 0;
    final nextCount = currentCount + 1;
    if (nextCount < maxCount) {
      await prefs.setInt(actionKey, currentCount + 1);
      return true;
    }

    if (!context.mounted) return false;

    final watched = await _confirmAndShowInterstitialAd(
      context,
      title: '$actionLabel Limit Reached',
      message:
          'You have exceeded the free $actionLabel limit ($maxCount).\n'
          'Please watch a full-screen ad to continue.',
    );
    if (!watched) return false;

    // Reset count after ad popup
    await prefs.setInt(actionKey, 0);
    return true;
  }

  static Future<bool> _confirmAndShowInterstitialAd(
    BuildContext context, {
    required String title,
    required String message,
  }) async {
    setDialogOpen(true);
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Watch Ad'),
            ),
          ],
        ),
      );
    } finally {
      setDialogOpen(false);
    }

    if (confirmed != true) return false;

    // Show loading overlay while ad loads/presents if needed
    var loadingOpen = false;
    if (context.mounted && _interstitialAd == null) {
      loadingOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
    }

    try {
      await showInterstitialAd();
    } finally {
      if (loadingOpen && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
    return true;
  }
}
