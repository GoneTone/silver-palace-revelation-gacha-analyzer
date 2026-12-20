import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/theme/layout.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/distribution_ring_pie.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/inline_section_title.dart';

/// [ChartCard] 標準版的預設固定高度（電腦版同列卡片等高用）。
const double kChartCardHeight = 380;

/// [ChartCard] 的版面：標準（圖在上、圖例在下）與手機精簡（圖例在圓餅側邊）。
enum ChartCardLayout {
  /// 標準版：固定高度，圖表在上、圖例在下。
  standard(kDefaultRingDiameter),

  /// 精簡版：標題在上，下方為圓餅與右側圖例，高度依內容。
  compact(112),

  /// 手機橫向精簡版：圓餅在左，標題與圖例疊在右側欄。
  compactTitleBeside(96);

  const ChartCardLayout(this.chartDiameter);

  /// 此版面下圓餅的直徑（邏輯像素）。
  final double chartDiameter;

  /// 是否為精簡版（圖例在圓餅側邊）。
  bool get isCompact => this != standard;

  /// 依頁面內容寬 [width] 與裝置方向挑選圓餅卡版面：手機橫向優先，其次寬度小於 800。
  static ChartCardLayout of(BuildContext context, double width) {
    if (phoneOrientationOf(context) == PhoneOrientation.landscape) {
      return compactTitleBeside;
    }
    return width < 800 ? compact : standard;
  }
}

/// 包裹圖表的統一卡片容器，含標題列與可選圖例。
class ChartCard extends StatelessWidget {
  /// 建立 [ChartCard]。
  const ChartCard({
    super.key,
    required this.title,
    required this.chart,
    this.legend,
    this.height = kChartCardHeight,
    this.icon,
    this.layout = ChartCardLayout.standard,
    this.footer,
  });

  /// 卡片標題文字。
  final String title;

  /// 圖表 widget，[height] 有值時以 [Expanded] 填滿剩餘高度。
  final Widget chart;

  /// 可選圖例，顯示於圖表下方。
  final Widget? legend;

  /// 卡片固定高度；傳 `null` 則改為依內容 shrink-wrap，chart 不會被
  /// `Expanded` 撐滿（適合非圓形、自身有 intrinsic height 的圖表）。
  final double? height;

  /// 可選的標題前置圖示。
  final IconData? icon;

  /// 卡片版面；非 [ChartCardLayout.standard] 時忽略 [height]，圖表固定為
  /// [ChartCardLayout.chartDiameter] 見方，圖例排在圖表右側。
  final ChartCardLayout layout;

  /// 可選的卡片底部內容，三種版面都放在最下方、佔滿內容寬（稀有度卡的 UP 統計）。
  /// 標準版有 [height] 時，footer 接在固定高的「標題＋圖表＋圖例」區塊下方，
  /// 卡片只多出 footer 的高度。
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    const padding = EdgeInsets.all(AppSpacing.m);
    final border = Border.all(color: tokens.borderSubtle);
    final titleText = icon == null
        ? Text(title, style: theme.textTheme.titleLarge)
        : InlineSectionTitle(icon: icon!, title: title);

    /// 精簡版用的固定尺寸圓餅。
    Widget chartBox() =>
        SizedBox.square(dimension: layout.chartDiameter, child: chart);

    /// 標準版圖表下方的圖例（含間距）。
    final legendBelow = [
      if (legend != null) ...[const SizedBox(height: AppSpacing.s), legend!],
    ];

    final Widget body = switch (layout) {
      // 有 height 時標題、圖表、圖例固定在卡片頂端同樣的高度裡：同列卡片被
      // IntrinsicHeight 撐高（例如旁邊那張多了 footer）時，多出來的空間落在下方，
      // 各卡的圓餅與圖例仍然對齊。
      ChartCardLayout.standard => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (height == null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                titleText,
                const SizedBox(height: AppSpacing.l),
                chart,
                ...legendBelow,
              ],
            )
          else
            SizedBox(
              height: height! - padding.vertical - border.dimensions.vertical,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleText,
                  const SizedBox(height: AppSpacing.l),
                  Expanded(child: chart),
                  ...legendBelow,
                ],
              ),
            ),
          ?footer,
        ],
      ),
      ChartCardLayout.compact => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          titleText,
          const SizedBox(height: AppSpacing.m),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              chartBox(),
              const SizedBox(width: AppSpacing.m),
              Expanded(child: legend ?? const SizedBox.shrink()),
            ],
          ),
          if (footer != null) SizedBox(width: double.infinity, child: footer),
        ],
      ),
      ChartCardLayout.compactTitleBeside => _withFooter(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            chartBox(),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  titleText,
                  const SizedBox(height: AppSpacing.s),
                  legend ?? const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
      ),
    };

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        border: border,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: body,
    );
  }

  /// 有 [footer] 時把 [body] 與 footer 疊成一欄，footer 佔滿內容寬。
  Widget _withFooter(Widget body) => footer == null
      ? body
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [body, footer!],
        );
}
