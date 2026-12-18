import 'package:flutter/foundation.dart';

import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';

/// 單一卡池的保底狀態計算結果。
@immutable
class Pity {
  /// 建立 [Pity]。
  const Pity({
    required this.current,
    required this.threshold,
    required this.lastRecordAt,
    required this.averageInterval,
    required this.hitCount,
    required this.completedInterval,
  });

  /// 距上次保底重置事件（見 [resetsPityCount]）已抽幾抽；沒有則 = 總抽數。
  /// 例如算 4★ 保底時，中途的 5★ 也會重置此計數。
  final int current;

  /// 該卡池的保底閾值。
  final int threshold;

  /// 上次保底重置事件的紀錄時間；用於判斷「暫無 N★」。
  final DateTime? lastRecordAt;

  /// 平均幾抽出一次（命中與 [current] 同採 [resetsPityCount]），
  /// hitCount == 0 時為 null。
  final double? averageInterval;

  /// 保底重置事件在 records 中的總次數，即平均間隔的分母。
  final int hitCount;

  /// 平均間隔的分子：已落地週期的總抽數，= `records.length − current`。
  /// 跨卡池合併平均時取用。
  final int completedInterval;

  /// 保底進度（0.0–1.0），超過閾值時夾到 1.0。
  double get progress {
    if (threshold <= 0) return 0;
    final raw = current / threshold;
    return raw > 1 ? 1.0 : raw;
  }

  /// 距保底還剩幾抽；已超過閾值時為 0。
  int get distance {
    final d = threshold - current;
    return d < 0 ? 0 : d;
  }
}

/// [r] 是否讓 [rank] 星的保底計數歸零：抽到 [rank] 星以上即歸零；[upOnly]（限時池
/// 「從上一個 UP 起算」）時要剛好是 [rank] 星的 UP，歪的那抽與更高星的 UP 都不算
/// （UP 5★ 不滿足「20 抽必出四星 UP」）。保底進度、平均、表格序號、時間軸抽數共用此判斷。
bool resetsPityCount(GachaRecord r, {required int rank, bool upOnly = false}) =>
    upOnly ? r.qualityLevel == rank && r.isUp : r.qualityLevel >= rank;

/// 計算單一卡池對指定 [rank] 的保底狀態。預設 rank=5，4★ pity 傳 rank=4。
///
/// 距離、進度與平均間隔都以 [resetsPityCount] 為出貨：一般保底抽到更高星也算
/// （如 4★ 保底遇到 5★），[upOnly] 時只有剛好 [rank] 星的 UP 才算。
/// records 須由新到舊排列。
Pity computePity(
  List<GachaRecord> records, {
  required int threshold,
  int rank = 5,
  bool upOnly = false,
}) {
  var current = 0;
  var hitCount = 0;
  DateTime? lastAt;
  for (final r in records) {
    if (resetsPityCount(r, rank: rank, upOnly: upOnly)) {
      hitCount++;
      lastAt ??= r.time; // 首次重置事件後鎖定，之後不再累加 current
    } else if (lastAt == null) {
      current++;
    }
  }
  final completedInterval = records.length - current;
  return Pity(
    current: current,
    threshold: threshold,
    lastRecordAt: lastAt,
    averageInterval: hitCount > 0 ? completedInterval / hitCount : null,
    hitCount: hitCount,
    completedInterval: completedInterval,
  );
}

/// 跨卡池合併平均：對每個卡池各自算 [Pity.completedInterval] 與 hitCount，
/// 把分子分母分別累加再相除，不會把各卡池「還沒出貨的那段」合計進分子。
/// [rank]、[upOnly] 與 [computePity] 相同。
double? averageIntervalAcrossBanners(
  Map<String, List<GachaRecord>> banners, {
  required int rank,
  bool upOnly = false,
}) {
  var sumCompleted = 0;
  var sumHits = 0;
  for (final records in banners.values) {
    // threshold: 0 — 跨卡池場景不需要 pity progress/distance，此參數被忽略。
    final p = computePity(records, threshold: 0, rank: rank, upOnly: upOnly);
    sumCompleted += p.completedInterval;
    sumHits += p.hitCount;
  }
  return sumHits > 0 ? sumCompleted / sumHits : null;
}
