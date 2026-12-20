import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/chart_card.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/distribution_legend.dart';

void main() {
  testWidgets('renders title and chart child', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(
          body: ChartCard(
            title: 'Rarity',
            chart: Center(child: Text('chart-content')),
          ),
        ),
      ),
    );
    expect(find.text('Rarity'), findsOneWidget);
    expect(find.text('chart-content'), findsOneWidget);
  });

  testWidgets('renders leading icon when provided', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(
          body: ChartCard(
            title: 'Rarity',
            icon: Icons.pie_chart_outline,
            chart: Center(child: Text('chart-content')),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.pie_chart_outline), findsOneWidget);
    expect(find.text('Rarity'), findsOneWidget);
  });

  testWidgets('renders no icon when icon is null', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(
          body: ChartCard(
            title: 'Rarity',
            chart: Center(child: Text('chart-content')),
          ),
        ),
      ),
    );
    expect(find.byType(Icon), findsNothing);
  });

  /// 以 [layout] 呈現的卡片；[rows] 為圖例列數，[width] 為卡片寬。
  Widget card(ChartCardLayout layout, {int rows = 3, double width = 340}) =>
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ChartCard(
                key: ValueKey('card-$rows'),
                title: 'Rarity',
                layout: layout,
                chart: const ColoredBox(
                  key: ValueKey('chart'),
                  color: Colors.red,
                ),
                legend: DistributionLegend(
                  compact: true,
                  entries: [
                    for (var i = 0; i < rows; i++)
                      DistributionEntry(
                        color: Colors.blue,
                        name: 'Name $i',
                        count: 10 + i,
                        rate: 0.25,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('compact puts a 112 square chart left of the legend', (
    tester,
  ) async {
    await tester.pumpWidget(card(ChartCardLayout.compact));
    expect(tester.getSize(find.byType(ChartCard)).height, lessThan(260));
    expect(
      tester.getSize(find.byKey(const ValueKey('chart'))),
      const Size(112, 112),
    );
    expect(
      tester.getTopLeft(find.byType(DistributionLegend)).dx,
      greaterThan(tester.getTopRight(find.byKey(const ValueKey('chart'))).dx),
    );
    for (final t in ['Name 0', '10', '25.00%', 'Name 2', '12']) {
      expect(find.text(t), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('compactTitleBeside stacks title above the legend', (
    tester,
  ) async {
    await tester.pumpWidget(card(ChartCardLayout.compactTitleBeside));
    expect(
      tester.getSize(find.byKey(const ValueKey('chart'))),
      const Size(96, 96),
    );
    expect(
      tester.getTopLeft(find.text('Rarity')).dx,
      tester.getTopLeft(find.byType(DistributionLegend)).dx,
    );
    expect(
      tester.getTopLeft(find.text('Rarity')).dy,
      lessThan(tester.getTopLeft(find.byType(DistributionLegend)).dy),
    );
  });

  testWidgets('compactTitleBeside cards top-align across legend lengths', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final rows in [3, 2])
                Expanded(
                  child: ChartCard(
                    key: ValueKey('c$rows'),
                    title: 'T$rows',
                    layout: ChartCardLayout.compactTitleBeside,
                    chart: const SizedBox(),
                    legend: DistributionLegend(
                      compact: true,
                      entries: [
                        for (var i = 0; i < rows; i++)
                          DistributionEntry(
                            color: Colors.blue,
                            name: 'N$rows-$i',
                            count: 1,
                            rate: 0.5,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('T3')).dy,
      tester.getTopLeft(find.text('T2')).dy,
    );
    expect(
      tester.getTopLeft(find.text('N3-0')).dy,
      tester.getTopLeft(find.text('N2-0')).dy,
    );
  });

  group('footer', () {
    /// 在寬 [width] 的頁面頂端呈現 [card]。
    Future<void> pumpCard(WidgetTester tester, Widget card, double width) =>
        tester.pumpWidget(
          MaterialApp(
            theme: buildDarkTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(width: width, child: card),
                ),
              ),
            ),
          ),
        );

    testWidgets('standard card without a footer keeps its fixed height', (
      tester,
    ) async {
      await pumpCard(
        tester,
        const ChartCard(
          title: 't',
          chart: SizedBox.expand(key: Key('chart')),
          legend: SizedBox(height: 72),
        ),
        500,
      );
      expect(tester.getSize(find.byType(ChartCard)).height, kChartCardHeight);
    });

    testWidgets(
      'a footer adds height below an unchanged chart and legend in a stretched row',
      (tester) async {
        /// 一張標準版卡片；[id] 區分元件 key，[footer] 為選用底部內容。
        Widget standard(String id, {Widget? footer}) => Expanded(
          child: ChartCard(
            key: Key('card$id'),
            title: 't',
            chart: SizedBox.expand(key: Key('chart$id')),
            legend: SizedBox(key: Key('legend$id'), height: 72),
            footer: footer,
          ),
        );
        await pumpCard(
          tester,
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                standard(
                  'A',
                  footer: const SizedBox(key: Key('footer'), height: 120),
                ),
                const SizedBox(width: AppSpacing.m),
                standard('B'),
              ],
            ),
          ),
          1000,
        );
        Rect rect(String key) => tester.getRect(find.byKey(Key(key)));

        // 有 footer 的卡只在下方多出 footer 的高度，同列另一張被撐到一樣高。
        expect(
          tester.getSize(find.byKey(const Key('cardA'))).height,
          kChartCardHeight + 120,
        );
        expect(
          tester.getSize(find.byKey(const Key('cardB'))).height,
          kChartCardHeight + 120,
        );
        // 圓餅與圖例和沒有 footer 的卡完全對齊，不會被撐高而浮在中間。
        expect(rect('chartA').top, rect('chartB').top);
        expect(rect('chartA').height, rect('chartB').height);
        expect(rect('legendA').top, rect('legendB').top);
        expect(
          rect('footer').top,
          greaterThanOrEqualTo(rect('legendA').bottom),
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final layout in [
      ChartCardLayout.compact,
      ChartCardLayout.compactTitleBeside,
    ]) {
      testWidgets(
        '$layout card puts the footer under the chart at full width',
        (tester) async {
          await pumpCard(
            tester,
            ChartCard(
              layout: layout,
              title: 't',
              chart: const SizedBox.expand(key: Key('chart')),
              legend: const SizedBox(height: 40),
              footer: const SizedBox(key: Key('footer'), height: 80),
            ),
            400,
          );
          expect(
            tester.getSize(find.byKey(const Key('footer'))).width,
            // 內容寬＝卡寬扣掉左右 padding 與 1px 邊框。
            400 - AppSpacing.m * 2 - 2,
          );
          expect(
            tester.getTopLeft(find.byKey(const Key('footer'))).dy,
            greaterThanOrEqualTo(
              tester.getBottomLeft(find.byKey(const Key('chart'))).dy,
            ),
          );
        },
      );
    }
  });
}
