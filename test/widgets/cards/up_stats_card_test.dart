import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/up_stats_card.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_tag.dart';

import '../../helpers/gacha_record_helpers.dart';

/// 由 [levels]（限時劇目紀錄的 level，由新到舊）算出的 UP 統計。
UpStats _up(List<int> levels) => computeUpStats(recordsFromLevels(levels))!;

/// 以深色主題、語系 zh、寬 [width] 呈現 [child]。
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required double width,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildDarkTheme(),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      ),
    ),
  ),
);

/// [rank] 星那一列的 UP 標籤左上角。
Offset _tag(WidgetTester tester, int rank) => tester.getTopLeft(
  find.byWidgetPredicate((w) => w is UpTag && w.rank == rank),
);

void main() {
  final up = _up([4, 3, 4, 2, 1, 1, 0, 0, 0, 0]);

  testWidgets('a wide card puts the 5★ and 4★ rows side by side', (
    tester,
  ) async {
    await _pump(tester, UpStatsCard(upStats: up), width: 1000);
    expect(_tag(tester, 4).dy, _tag(tester, 5).dy);
    expect(_tag(tester, 4).dx, greaterThan(_tag(tester, 5).dx + 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow card stacks the rows', (tester) async {
    await _pump(tester, UpStatsCard(upStats: up), width: 600);
    expect(_tag(tester, 4).dy, greaterThan(_tag(tester, 5).dy));
    expect(_tag(tester, 4).dx, _tag(tester, 5).dx);
  });

  testWidgets('the title shows once, with the limited-pool note below it', (
    tester,
  ) async {
    await _pump(
      tester,
      UpStatsCard(upStats: up, showLimitedPoolNote: true),
      width: 1000,
    );
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    expect(find.text(l.statsUpStatsTitle), findsOneWidget);
    final note = find.textContaining(l.statsUpLimitedNote(up.pulls));
    expect(note, findsOneWidget);
    expect(
      tester.getTopLeft(note).dy,
      greaterThan(tester.getTopLeft(find.text(l.statsUpStatsTitle)).dy),
    );
  });

  testWidgets('without the note the card shows no limited-pool text', (
    tester,
  ) async {
    await _pump(tester, UpStatsCard(upStats: up), width: 1000);
    expect(find.textContaining('只計限時卡池'), findsNothing);
  });
}
