import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_stats_section.dart';

import '../helpers/gacha_record_helpers.dart';

/// 由 [levels]（限時劇目紀錄的 level，由新到舊）算出的 UP 統計。
UpStats _up(List<int> levels) => computeUpStats(recordsFromLevels(levels))!;

/// 以深色主題、zh 語系、寬 [width]、方向 [dir] 呈現 [child]。
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 320,
  TextDirection dir = TextDirection.ltr,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildDarkTheme(),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Directionality(
      textDirection: dir,
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('shows counts, both shares and the bars', (tester) async {
    await _pump(
      tester,
      UpStatsSection(upStats: _up([4, 3, 4, 2, 1, 1, 0, 0, 0, 0])),
    );
    expect(find.text('UP 統計'), findsOneWidget);
    expect(find.text('5★ UP'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.textContaining('66.67%'), findsOneWidget);
    expect(find.textContaining('20.00%'), findsOneWidget);
    expect(find.textContaining('33.33%'), findsOneWidget);
    expect(find.textContaining('10.00%'), findsOneWidget);
    expect(find.byKey(const Key('upStatsBar5Up')), findsOneWidget);
    expect(find.byKey(const Key('upStatsBar5NonUp')), findsOneWidget);
    expect(find.textContaining('只計限時卡池'), findsNothing);
  });

  testWidgets('shows the limited-pool note only when asked', (tester) async {
    await _pump(
      tester,
      UpStatsSection(
        upStats: _up([4, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        showLimitedPoolNote: true,
      ),
    );
    expect(find.textContaining('（只計限時卡池，10 抽）'), findsOneWidget);
  });

  testWidgets('a rarity with no records shows 0 / 0, dashes and a faint bar', (
    tester,
  ) async {
    await _pump(tester, UpStatsSection(upStats: _up([0, 0, 0])));
    expect(find.text('0 / 0'), findsNWidgets(2));
    expect(find.textContaining('—'), findsNWidgets(4));
    expect(find.byKey(const Key('upStatsBar5Up')), findsNothing);
    expect(find.byKey(const Key('upStatsBar5NonUp')), findsOneWidget);
  });

  testWidgets('all UP draws no non-UP segment', (tester) async {
    await _pump(tester, UpStatsSection(upStats: _up([4, 0])));
    expect(find.byKey(const Key('upStatsBar5Up')), findsOneWidget);
    expect(find.byKey(const Key('upStatsBar5NonUp')), findsNothing);
  });

  testWidgets('the UP segment sits on the start side in RTL', (tester) async {
    await _pump(
      tester,
      UpStatsSection(upStats: _up([4, 3, 0])),
      dir: TextDirection.rtl,
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('upStatsBar5Up'))).dx,
      greaterThan(
        tester.getTopLeft(find.byKey(const Key('upStatsBar5NonUp'))).dx,
      ),
    );
  });

  testWidgets(
    'works under IntrinsicHeight and wraps the shares at large text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(
        tester,
        IntrinsicHeight(
          child: UpStatsSection(upStats: _up([4, 3, 4, 2, 1, 1, 0, 0, 0, 0])),
        ),
        width: 240,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.textContaining('66.67%')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('5★ UP')).dy),
      );
    },
  );

  testWidgets('stays inside IntrinsicHeight when the shares themselves wrap', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(
      tester,
      IntrinsicHeight(
        child: UpStatsSection(upStats: _up([4, 3, 4, 2, 1, 1, 0, 0, 0, 0])),
      ),
      width: 170,
    );
    expect(tester.takeException(), isNull);
  });
}
