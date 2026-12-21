import 'package:material_ui/material_ui.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/chart_card.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_stats_section.dart';

/// 卡片寬達此值時 5★、4★ 兩列左右並排；卡片佔滿整列，所以和 [ChartCardLayout] 改用標準版的頁面寬度門檻相同。
const double kUpStatsSideBySideMinWidth = 800;

/// 卡池頁、綜合頁兩欄以上時的「UP 統計」卡：獨立一張、佔滿整列寬，不放進稀有度卡，
/// 同列的圖表卡就不會被拉高。單欄時改放在稀有度卡底部（見 `RarityChartCard`）。
class UpStatsCard extends StatelessWidget {
  /// 建立 [UpStatsCard]。
  const UpStatsCard({
    super.key,
    required this.upStats,
    this.showLimitedPoolNote = false,
  });

  /// 限時卡池的 UP 統計。
  final UpStats upStats;

  /// 是否註明只計限時卡池（綜合頁）。
  final bool showLimitedPoolNote;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, c) => ChartCard(
        title: l.statsUpStatsTitle,
        icon: Icons.arrow_circle_up_outlined,
        height: null,
        chart: UpStatsSection(
          upStats: upStats,
          showLimitedPoolNote: showLimitedPoolNote,
          showTitle: false,
          sideBySide: c.maxWidth >= kUpStatsSideBySideMinWidth,
        ),
      ),
    );
  }
}
