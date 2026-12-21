import 'package:material_ui/material_ui.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/utils/stat_format.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/distribution_legend.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rank_palette.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_tag.dart';

/// UP 統計列的膠囊標籤字級，比紀錄列表的 [kUpTagFontSize] 大，才配得上旁邊的大字件數。
const double kUpStatsTagFontSize = 13;

/// 沒有分母時比例的顯示文字。
const String _kNoRate = '—';

/// 「UP 統計」區：標題、綜合頁的限時卡池註記、5★／4★ 兩列，底部是圓環深淺說明。
///
/// 分享圖與單欄版面放在稀有度方框／卡片裡，其餘版面包成 `UpStatsCard`。這裡不用 `LayoutBuilder`，
/// 兩列要不要並排由外層依寬度決定（[sideBySide]），窄欄換行一律交給 [CompactLegendRow]。
class UpStatsSection extends StatelessWidget {
  /// 建立 [UpStatsSection]。
  const UpStatsSection({
    super.key,
    required this.upStats,
    this.showLimitedPoolNote = false,
    this.titleStyle,
    this.showTitle = true,
    this.sideBySide = false,
    this.showDivider = false,
  });

  /// 限時卡池的 UP 統計。
  final UpStats upStats;

  /// 標題下是否另起一行註明「只計限時卡池，共 N 抽」；綜合頁與綜合分享圖為 true。
  final bool showLimitedPoolNote;

  /// 「UP 統計」標題的字型；預設 bodyMedium 粗體。分享圖的方框標題是 labelSmall，
  /// 要傳同一個字型，免得小節標題比方框標題還大。
  final TextStyle? titleStyle;

  /// 是否顯示「UP 統計」標題；外層卡片已有同名標題時為 false。
  final bool showTitle;

  /// 5★、4★ 兩列是否左右並排（寬卡片）；否則上下排。
  final bool sideBySide;

  /// 是否在最上方加分隔線；放進稀有度卡或分享圖方框、接在圖例下方時為 true。
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final muted = theme.textTheme.bodySmall?.copyWith(color: tokens.textMuted);
    final note = showLimitedPoolNote
        ? l.statsUpLimitedNote(upStats.pulls)
        : null;

    /// 圓環深淺說明的一格：[color] 色塊加 [label]。
    Widget keyItem(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Text(label, style: muted)),
      ],
    );

    final rows = [(5, upStats.fiveStar), (4, upStats.fourStar)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showDivider) ...[
          const SizedBox(height: AppSpacing.m),
          Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
          const SizedBox(height: AppSpacing.s),
        ],
        if (showTitle)
          Text(
            l.statsUpStatsTitle,
            style:
                titleStyle ??
                theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
          ),
        if (note != null) Text(note, style: muted),
        if (showTitle || note != null) const SizedBox(height: AppSpacing.s),
        if (sideBySide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, (rank, stats)) in rows.indexed) ...[
                if (i > 0) const SizedBox(width: AppSpacing.l),
                Expanded(
                  child: _UpRow(rank: rank, stats: stats),
                ),
              ],
            ],
          )
        else
          for (final (i, (rank, stats)) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpacing.s),
            _UpRow(rank: rank, stats: stats),
          ],
        const SizedBox(height: AppSpacing.s),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.s,
            children: [
              keyItem(tokens.textMuted, 'UP'),
              keyItem(nonUpColor(tokens.textMuted), l.statsNonUp),
            ],
          ),
        ),
      ],
    );
  }
}

/// UP 統計的一列：膠囊標籤、件數、兩個比例與比例條。
class _UpRow extends StatelessWidget {
  /// 建立 [_UpRow]。
  const _UpRow({required this.rank, required this.stats});

  /// 星級，決定顏色與標籤。
  final int rank;

  /// 該星級的 UP 統計。
  final RankUpStats stats;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final color = accentForRank(rank, tokens);
    final star = l.rarityStar(rank);
    final muted = theme.textTheme.bodySmall?.copyWith(color: tokens.textMuted);
    final value = theme.textTheme.bodyMedium?.copyWith(
      color: tokens.textPrimary,
      fontFeatures: kTabularFigures,
    );

    /// 「標籤（淡色）＋比例（主色）」。
    Widget share(String label, double? rate) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label ', style: muted),
          TextSpan(
            text: rate == null ? _kNoRate : '${formatPercent(rate)}%',
            style: value,
          ),
        ],
      ),
    );

    final up = stats.upCount;
    final nonUp = stats.rankCount - up;
    final faint = nonUpColor(color);

    /// 比例條的一段。
    Widget segment(String key, int flex, Color c) => Expanded(
      flex: flex,
      child: Container(
        key: Key('upStatsBar$rank$key'),
        height: 6,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        CompactLegendRow(
          name: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              UpTag(
                rank: rank,
                label: l.statsUpRowLabel(star),
                fontSize: kUpStatsTagFontSize,
              ),
              const SizedBox(width: AppSpacing.s),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$up',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      TextSpan(
                        text: ' / ${stats.rankCount}',
                        style: muted?.copyWith(fontFeatures: kTabularFigures),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          numbers: Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.m,
            children: [
              share(l.statsUpShareOfRank(star), stats.shareOfRank),
              share(l.statsUpShareOfPulls, stats.shareOfPulls),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            if (up > 0) segment('Up', up, color),
            if (up > 0 && nonUp > 0) const SizedBox(width: 2),
            // 還沒有這個星級時整條淡色，讓兩列位置固定。
            if (nonUp > 0 || stats.rankCount == 0)
              segment('NonUp', nonUp > 0 ? nonUp : 1, faint),
          ],
        ),
      ],
    );
  }
}
