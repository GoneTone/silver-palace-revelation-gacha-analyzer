import 'package:flutter/foundation.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_pity.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/timeline_entries.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';

/// OverviewPage 與 ShareCard 共用的破幕紀錄彙整結果（所有卡池合成一段）。
///
/// 扁平結構（R8）：直接持有所有卡池的彙整欄位，無 `GachaSectionData` wrapper、
/// 無 `.gacha` 中介層。消費端（plan 07 的 `overview_page`／`share_card`）直接用
/// `sec.stats`／`sec.banners`／`sec.timeline` 直取。
@immutable
class OverviewSections {
  /// 建立 [OverviewSections]。
  const OverviewSections({
    required this.types,
    required this.banners,
    required this.stats,
    required this.timeline,
    required this.timelineRank,
    required this.timelineNowPulls,
    required this.fiveStarAvg,
    required this.fourStarAvg,
    required this.fiveStarUpAvg,
    required this.fourStarUpAvg,
    required this.upStats,
  });

  /// 包含的卡池類型清單（全部 5 池）。
  final List<GachaType> types;

  /// 各卡池的破幕紀錄，key 為 cardPoolType 字串。
  final Map<String, List<GachaRecord>> banners;

  /// 全部卡池合計統計。
  final GachaStats stats;

  /// 跨卡池合併的時間軸條目。
  final List<TimelineEntry> timeline;

  /// 時間軸目標星級（目前所有卡池主保底皆 5★）。
  final int timelineRank;

  /// 距上次 timelineRank 出貨的累積抽數（供 TimelineVertical「現在」row 顯示）。
  final int timelineNowPulls;

  /// 5★ 平均間隔抽數（含歪）；無出貨紀錄時為 null。
  final double? fiveStarAvg;

  /// 4★ 以上平均間隔抽數（5★ 也算出貨，與 4★ 保底一致）；無出貨紀錄時為 null。
  final double? fourStarAvg;

  /// 限時池 UP 5★ 平均間隔抽數；沒有 UP 5★ 時為 null。
  final double? fiveStarUpAvg;

  /// 限時池 UP 4★ 平均間隔抽數；沒有 UP 4★ 時為 null。
  final double? fourStarUpAvg;

  /// 限時卡池的 UP 統計；限時卡池沒有任何紀錄時為 null（不顯示 UP 部分）。
  final UpStats? upStats;
}

/// 從 [activeBanners]（key = cardPoolType 字串）建構 [OverviewSections]，供
/// OverviewPage 與 ShareCard 共用，避免兩處複製分組邏輯。
/// [index] 提供 網站目錄歸屬的 kind，供統計語言無關分類。
OverviewSections buildOverviewSections(
  Map<String, List<GachaRecord>> activeBanners,
  ItemImageIndex index,
) {
  final gachaList = gachaTypes.toList(growable: false);

  final gachaBanners = <String, List<GachaRecord>>{
    for (final t in gachaList)
      t.key: activeBanners[t.key] ?? const <GachaRecord>[],
  };
  final gachaAll = gachaBanners.values.expand((r) => r).toList(growable: false);

  final typesByKey = <String, GachaType>{for (final t in gachaList) t.key: t};
  final timelineRank = gachaList.first.primaryPity.rank;
  int rankFor(String key) => typesByKey[key]!.primaryPity.rank;
  bool upOnlyFor(String key) => typesByKey[key]!.primaryPity.upOnly;

  final timeline = buildTimelineEntriesAcrossBanners(
    gachaBanners,
    rankFor: rankFor,
    upOnlyFor: upOnlyFor,
  );
  // 跨卡池「從上次 5★ 至今」不是某一池的保底，歪的 5★ 也算，不傳 upOnly。
  final timelineNowPulls = pullsSinceLastRankedAcrossBanners(
    gachaBanners,
    rankFor: rankFor,
  );

  return OverviewSections(
    types: gachaList,
    banners: gachaBanners,
    stats: computeGachaStats(gachaAll, index),
    timeline: timeline,
    timelineRank: timelineRank,
    timelineNowPulls: timelineNowPulls,
    fiveStarAvg: averageIntervalAcrossBanners(gachaBanners, rank: 5),
    fourStarAvg: averageIntervalAcrossBanners(gachaBanners, rank: 4),
    // 沒有 UP 的卡池命中與分子都是 0，不影響 UP 平均，不必先篩卡池。
    fiveStarUpAvg: averageIntervalAcrossBanners(
      gachaBanners,
      rank: 5,
      upOnly: true,
    ),
    fourStarUpAvg: averageIntervalAcrossBanners(
      gachaBanners,
      rank: 4,
      upOnly: true,
    ),
    upStats: computeUpStats([
      for (final t in gachaList)
        if (upOnlyFor(t.key)) ...gachaBanners[t.key]!,
    ]),
  );
}
