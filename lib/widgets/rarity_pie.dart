import 'package:material_ui/material_ui.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/chart_card.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/distribution_legend.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/distribution_ring_pie.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rank_palette.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_stats_section.dart';

/// 將 [stats] 轉為 5★／4★／3★ 三筆 [DistributionEntry]，供圖例使用；有 [upStats]
/// 時 5★、4★ 帶非 UP 色，圖例畫成雙色色塊。
List<DistributionEntry> rarityDistributionEntries(
  GachaStats stats,
  GachaTokens tokens,
  AppLocalizations l, {
  UpStats? upStats,
}) {
  return [
    DistributionEntry(
      color: tokens.fiveStar,
      secondaryColor: upStats == null ? null : nonUpColor(tokens.fiveStar),
      name: l.rarityStar(5),
      count: stats.fiveStarCount,
      rate: stats.fiveStarRate,
    ),
    DistributionEntry(
      color: tokens.fourStar,
      secondaryColor: upStats == null ? null : nonUpColor(tokens.fourStar),
      name: l.rarityStar(4),
      count: stats.fourStarCount,
      rate: stats.fourStarRate,
    ),
    DistributionEntry(
      color: tokens.threeStar,
      name: l.rarityStar(3),
      count: stats.threeStarCount,
      rate: stats.threeStarRate,
    ),
  ];
}

/// 圓環用的稀有度分段：沒有 [upStats] 時同 [rarityDistributionEntries]；有時依序為
/// 5★ UP、5★ 非 UP、4★ UP、4★ 非 UP、3★，非 UP＝[stats] 該星級件數減 UP 件數。
List<DistributionEntry> rarityRingEntries(
  GachaStats stats,
  GachaTokens tokens,
  AppLocalizations l, {
  UpStats? upStats,
}) {
  final plain = rarityDistributionEntries(stats, tokens, l);
  if (upStats == null) return plain;

  /// [e] 拆成 UP、非 UP 兩段。
  List<DistributionEntry> split(DistributionEntry e, RankUpStats up) {
    final nonUp = e.count - up.upCount;
    return [
      DistributionEntry(
        color: e.color,
        name: e.name,
        count: up.upCount,
        rate: stats.total == 0 ? 0 : up.upCount / stats.total,
      ),
      DistributionEntry(
        color: nonUpColor(e.color),
        name: e.name,
        count: nonUp,
        rate: stats.total == 0 ? 0 : nonUp / stats.total,
      ),
    ];
  }

  return [
    ...split(plain[0], upStats.fiveStar),
    ...split(plain[1], upStats.fourStar),
    plain[2],
  ];
}

/// 以圓環 Pie chart 呈現稀有度分佈的 widget。
class RarityPie extends StatelessWidget {
  /// 建立 [RarityPie]。
  const RarityPie({
    super.key,
    required this.stats,
    this.upStats,
    this.animationDuration = const Duration(milliseconds: 600),
    this.diameter = kDefaultRingDiameter,
  });

  /// 限時卡池的 UP 統計；非 null 時 5★、4★ 各切成 UP／非 UP 兩段。
  final UpStats? upStats;

  /// 圓環直徑。
  final double diameter;

  /// 用於計算各 Pie 區塊比例的統計資料。
  final GachaStats stats;

  /// Pie chart 動畫時長。
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    return DistributionRingPie(
      entries: rarityRingEntries(stats, tokens, l, upStats: upStats),
      total: stats.total,
      animationDuration: animationDuration,
      diameter: diameter,
    );
  }
}

/// 稀有度分佈 ChartCard（標題 + [RarityPie] + 圖例），overview / banner 兩頁共用。
class RarityChartCard extends StatelessWidget {
  /// 建立 [RarityChartCard]。
  const RarityChartCard({
    super.key,
    required this.stats,
    this.upStats,
    this.showLimitedPoolNote = false,
    this.layout = ChartCardLayout.standard,
  });

  /// 稀有度統計資料。
  final GachaStats stats;

  /// 限時卡池的 UP 統計；非 null 時圓環切段、圖例雙色。單欄（[ChartCardLayout.compact]）時
  /// 件數與比例接在卡片底部，其他版面由頁面另放 `UpStatsCard`。
  final UpStats? upStats;

  /// 卡片底部的 UP 統計是否註明只計限時卡池（綜合頁）。
  final bool showLimitedPoolNote;

  /// 卡片版面。
  final ChartCardLayout layout;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    return ChartCard(
      layout: layout,
      title: l.statsRarityDistribution,
      icon: Icons.pie_chart_outline,
      chart: RarityPie(
        stats: stats,
        upStats: upStats,
        diameter: layout.chartDiameter,
      ),
      legend: DistributionLegend(
        compact: layout.isCompact,
        entries: rarityDistributionEntries(stats, tokens, l, upStats: upStats),
      ),
      footer: upStats == null || layout != ChartCardLayout.compact
          ? null
          : UpStatsSection(
              upStats: upStats!,
              showLimitedPoolNote: showLimitedPoolNote,
              showDivider: true,
            ),
    );
  }
}
