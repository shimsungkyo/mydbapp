class AdPolicyModel {
  final bool bannerAd;         // true면 배너광고 있음 
  final bool rewardDump;       // true면 보상광고 있음  
  final int  rewardDumpCnt;    // dump 횟수 이상시 보상 나옴
  final bool rewardRestore;    // true면 보상광고 있음
  final int  rewardRestoreCnt; // restore 이상시 보상광고 나옴
  final bool fullDump;       // true면 전면광고 있음  
  final int  fullDumpCnt;    // dump 횟수 이상시 전면광고 나옴
  final bool fullRestore;    // true면 전면광고 있음
  final int  fullRestoreCnt; // restore 이상시 전면광고 나옴
  final bool fullExport;     // true면 전면광고 있음  
  final int  fullExportCnt;    // export 횟수 이상시 전면광고 나옴
  final bool fullImport;    // true면 전면광고 있음
  final int  fullImportCnt; // import 이상시 전면광고 나옴
  final bool fullConn;      // true면 접속목록 추가시 전면광고 있음
  final int  fullConnCnt;   // 접속목록 가능 갯수 (이상 추가시 전면광고)
  final bool bannerClose;      // true 종료 광고
  final bool openAd;           // true면 포그라운드 복귀 전면광고 있음
  final int  openAdMin;        // 백그라운드 최소 체류 시간(분, 0 이하이면 2초)
  final int  openAdDayMax;     // 일일 최대 노출 상한 (0이면 무제한)
  final NoticeModel notice;   // 공지사항

  AdPolicyModel({
    required this.bannerAd,
    required this.rewardDump,
    required this.rewardDumpCnt,
    required this.rewardRestore,
    required this.rewardRestoreCnt,
    required this.fullDump,
    required this.fullDumpCnt,
    required this.fullRestore,
    required this.fullRestoreCnt,
    required this.fullExport,
    required this.fullExportCnt,
    required this.fullImport,
    required this.fullImportCnt,
    required this.fullConn,
    required this.fullConnCnt,
    required this.bannerClose,
    required this.openAd,
    required this.openAdMin,
    required this.openAdDayMax,
    required this.notice,
  });

  factory AdPolicyModel.defaultPolicy() {
    return AdPolicyModel(
      bannerAd: true,
      rewardDump: false,
      rewardDumpCnt: 0,
      rewardRestore: false,
      rewardRestoreCnt: 0,
      fullDump: true,
      fullDumpCnt: 0,
      fullRestore: true,
      fullRestoreCnt: 0,
      fullExport: true,
      fullExportCnt: 0,
      fullImport: true,
      fullImportCnt: 0,
      fullConn: true,
      fullConnCnt: 3,
      bannerClose: true,
      openAd: false,
      openAdMin: 0,
      openAdDayMax: 0,
      notice: NoticeModel.empty(),
    );
  }

  factory AdPolicyModel.fromJson(Map<String, dynamic> json) {
    final defaults = AdPolicyModel.defaultPolicy();
    return AdPolicyModel(
      bannerAd: json['banner_ad'] is bool ? json['banner_ad'] as bool : defaults.bannerAd,
      rewardDump: json['reward_dump'] is bool ? json['reward_dump'] as bool : defaults.rewardDump,
      rewardDumpCnt: (json['reward_dump_cnt'] as num?)?.toInt() ?? defaults.rewardDumpCnt,
      rewardRestore: json['reward_restore'] is bool ? json['reward_restore'] as bool : defaults.rewardRestore,
      rewardRestoreCnt: (json['reward_restore_cnt'] as num?)?.toInt() ?? defaults.rewardRestoreCnt,
      fullDump: json['full_dump'] is bool ? json['full_dump'] as bool : defaults.fullDump,
      fullDumpCnt: (json['full_dump_cnt'] as num?)?.toInt() ?? defaults.fullDumpCnt,
      fullRestore: json['full_restore'] is bool ? json['full_restore'] as bool : defaults.fullRestore,
      fullRestoreCnt: (json['full_restore_cnt'] as num?)?.toInt() ?? defaults.fullRestoreCnt,
      fullExport: json['full_export'] is bool ? json['full_export'] as bool : defaults.fullExport,
      fullExportCnt: (json['full_export_cnt'] as num?)?.toInt() ?? defaults.fullExportCnt,
      fullImport: json['full_import'] is bool ? json['full_import'] as bool : defaults.fullImport,
      fullImportCnt: (json['full_import_cnt'] as num?)?.toInt() ?? defaults.fullImportCnt,
      fullConn: json['full_conn'] is bool ? json['full_conn'] as bool : defaults.fullConn,
      fullConnCnt: (json['full_conn_cnt'] as num?)?.toInt() ?? defaults.fullConnCnt,
      bannerClose: json['banner_close'] is bool ? json['banner_close'] as bool :  defaults.bannerClose,
      openAd: json['open_ad'] is bool ? json['open_ad'] as bool : defaults.openAd,
      openAdMin: (json['open_ad_min'] as num?)?.toInt() ?? defaults.openAdMin,
      openAdDayMax: (json['open_ad_day_max'] as num?)?.toInt() ?? defaults.openAdDayMax,
      notice: json['notice'] is Map<String, dynamic>
          ? NoticeModel.fromJson(json['notice'] as Map<String, dynamic>)
          : NoticeModel.empty(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'banner_ad': bannerAd,
      'reward_dump': rewardDump,
      'reward_dump_cnt': rewardDumpCnt,
      'reward_restore': rewardRestore,
      'reward_restore_cnt': rewardRestoreCnt,
      'full_dump': fullDump,
      'full_dump_cnt': fullDumpCnt,
      'full_restore': fullRestore,
      'full_restore_cnt': fullRestoreCnt,
      'full_export': fullExport,
      'full_export_cnt': fullExportCnt,
      'full_import': fullImport,
      'full_import_cnt': fullImportCnt,
      'full_conn': fullConn,
      'full_conn_cnt': fullConnCnt,
      'banner_close': bannerClose,
      'open_ad': openAd,
      'open_ad_min': openAdMin,
      'open_ad_day_max': openAdDayMax,
      'notice': notice.toJson(),
    };
  }
}

class NoticeModel {
  final String title;
  final String message;
  final bool isPopup;
  final bool isBlocking;

  NoticeModel({
    required this.title,
    required this.message,
    required this.isPopup,
    required this.isBlocking,
  });

  factory NoticeModel.fromJson(Map<String, dynamic> json) {
    return NoticeModel(
      title: json['title'] ?? '',
      message: json['message'] ?? '',
      isPopup: json['is_popup'] ?? false,
      isBlocking: json['is_blocking'] ?? false,
    );
  }

  // notice 데이터가 아예 없을 때 사용할 기본 객체
  factory NoticeModel.empty() {
    return NoticeModel(
      title: '',
      message: '',
      isPopup: false,
      isBlocking: false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'message': message,
      'is_popup': isPopup,
      'is_blocking': isBlocking,
    };
  }
}
