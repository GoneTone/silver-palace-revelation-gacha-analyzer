import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';

/// 某星級的 UP 件數與兩個分母。
@immutable
class RankUpStats {
  /// 建立 [RankUpStats]。
  const RankUpStats({
    required this.upCount,
    required this.rankCount,
    required this.pulls,
  });

  /// 該星級的 UP 件數。
  final int upCount;

  /// 該星級件數（「佔 N★」的分母）。
  final int rankCount;

  /// 抽數（「佔抽數」的分母）。
  final int pulls;

  /// UP 佔該星級的比例；該星級沒有紀錄時為 null。
  double? get shareOfRank => rankCount == 0 ? null : upCount / rankCount;

  /// UP 佔抽數的比例；該星級沒有紀錄時為 null（畫面兩個比例一起顯示「—」）。
  double? get shareOfPulls => rankCount == 0 ? null : upCount / pulls;
}

/// 限時卡池的 UP 統計（卡池頁、綜合頁、分享圖共用）。
@immutable
class UpStats {
  /// 建立 [UpStats]。
  const UpStats({
    required this.pulls,
    required this.fiveStar,
    required this.fourStar,
  });

  /// 限時卡池總抽數。
  final int pulls;

  /// 5★ 的 UP 統計。
  final RankUpStats fiveStar;

  /// 4★ 的 UP 統計。
  final RankUpStats fourStar;
}

/// UP 統計 logger，與 `computeGachaStats` 同一棵樹。
final _log = Logger('gacha.stats');

/// 從 [limitedRecords]（呼叫端只傳限時卡池的紀錄）算 UP 統計；沒有紀錄時回傳
/// null，代表畫面不顯示任何 UP 部分。
UpStats? computeUpStats(Iterable<GachaRecord> limitedRecords) {
  var pulls = 0, five = 0, fiveUp = 0, four = 0, fourUp = 0;
  for (final r in limitedRecords) {
    pulls++;
    switch (r.qualityLevel) {
      case 5:
        five++;
        if (r.isUp) fiveUp++;
      case 4:
        four++;
        if (r.isUp) fourUp++;
    }
  }
  if (pulls == 0) return null;
  _log.fine(
    'computeUpStats: pulls=$pulls five=$fiveUp/$five four=$fourUp/$four',
  );
  return UpStats(
    pulls: pulls,
    fiveStar: RankUpStats(upCount: fiveUp, rankCount: five, pulls: pulls),
    fourStar: RankUpStats(upCount: fourUp, rankCount: four, pulls: pulls),
  );
}
