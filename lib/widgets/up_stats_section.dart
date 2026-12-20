import 'package:material_ui/material_ui.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/utils/stat_format.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/distribution_legend.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rank_palette.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_tag.dart';

/// 沒有分母時比例的顯示文字。
const String _kNoRate = '—';

/// 稀有度卡下方的「UP 統計」區：分隔線、標題列（含圓環深淺說明）、5★／4★ 兩列。
///
/// 卡池頁、綜合頁的稀有度卡在 `IntrinsicHeight` 底下，所以這裡不用 `LayoutBuilder`，
/// 窄欄換行一律交給 [CompactLegendRow]。
class UpStatsSection extends StatelessWidget {
  /// 建立 [UpStatsSection]。
  const UpStatsSection({
    super.key,
    required this.upStats,
    this.showLimitedPoolNote = false,
  });

  /// 限時卡池的 UP 統計。
  final UpStats upStats;

  /// 標題後是否註明「只計限時卡池（N 抽）」；綜合頁與綜合分享圖為 true。
  final bool showLimitedPoolNote;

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
        Text(label, style: muted),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: AppSpacing.m),
        Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
        const SizedBox(height: AppSpacing.s),
        CompactLegendRow(
          name: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: l.statsUpStatsTitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                // 中日文註記自帶全形括號，其他語言要和標題隔一個空白。
                if (note != null)
                  TextSpan(
                    text: note.startsWith('（') ? note : ' $note',
                    style: muted,
                  ),
              ],
            ),
          ),
          numbers: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              keyItem(tokens.textMuted, 'UP'),
              const SizedBox(width: AppSpacing.s),
              keyItem(
                tokens.textMuted.withValues(alpha: kNonUpAlpha),
                l.statsNonUp,
              ),
            ],
          ),
        ),
        for (final (rank, stats) in [
          (5, upStats.fiveStar),
          (4, upStats.fourStar),
        ]) ...[
          const SizedBox(height: AppSpacing.s),
          _UpRow(rank: rank, stats: stats),
        ],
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
    final faint = color.withValues(alpha: kNonUpAlpha);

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
              UpTag(rank: rank, label: l.statsUpRowLabel(star)),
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
