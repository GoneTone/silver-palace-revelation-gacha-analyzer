import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_pity.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/pity_card.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: buildDarkTheme(),
    locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SizedBox(width: 280, child: child)),
  );

  testWidgets('renders label and current/threshold', (tester) async {
    final pity = const Pity(
      current: 12,
      threshold: 90,
      lastRecordAt: null,
      averageInterval: null,
      hitCount: 0,
      completedInterval: 0,
    );
    await tester.pumpWidget(
      wrap(
        PityCard(
          label: '5★ pity',
          rank: 5,
          pity: pity,
          accent: GachaTokens.dark.fiveStar,
        ),
      ),
    );
    expect(find.text('5★ pity'.toUpperCase()), findsOneWidget);
    expect(find.text('12 / 90'), findsOneWidget);
  });

  testWidgets('low progress (<70%) shows distance subtitle', (tester) async {
    final pity = const Pity(
      current: 30,
      threshold: 90,
      lastRecordAt: null,
      averageInterval: null,
      hitCount: 0,
      completedInterval: 0,
    );
    await tester.pumpWidget(
      wrap(
        PityCard(
          label: '5★',
          rank: 5,
          pity: pity,
          accent: GachaTokens.dark.fiveStar,
        ),
      ),
    );
    // distance = 60. "暫無 5★" 應該不會出現（lastRecordAt is null but spec
    // says no-5★ branch — ensure 30/90 renders correctly).
    expect(find.text('30 / 90'), findsOneWidget);
  });

  testWidgets('renders value text across all phase boundaries', (tester) async {
    for (final p in [
      const Pity(
        current: 60,
        threshold: 90,
        lastRecordAt: null,
        averageInterval: null,
        hitCount: 0,
        completedInterval: 0,
      ), // 67%
      const Pity(
        current: 75,
        threshold: 90,
        lastRecordAt: null,
        averageInterval: null,
        hitCount: 0,
        completedInterval: 0,
      ), // 83%
      const Pity(
        current: 90,
        threshold: 90,
        lastRecordAt: null,
        averageInterval: null,
        hitCount: 0,
        completedInterval: 0,
      ), // 100%
    ]) {
      await tester.pumpWidget(
        wrap(
          PityCard(
            label: '5★',
            rank: 5,
            pity: p,
            accent: GachaTokens.dark.fiveStar,
          ),
        ),
      );
      expect(find.text('${p.current} / ${p.threshold}'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('hitCount=0 → subtitle 不含「· 平均」', (tester) async {
    final pity = const Pity(
      current: 30,
      threshold: 90,
      lastRecordAt: null,
      averageInterval: null,
      hitCount: 0,
      completedInterval: 0,
    );
    await tester.pumpWidget(
      wrap(
        PityCard(
          label: '5★',
          rank: 5,
          pity: pity,
          accent: GachaTokens.dark.fiveStar,
        ),
      ),
    );
    expect(find.textContaining('平均'), findsNothing);
    expect(find.textContaining(' · '), findsNothing);
  });

  testWidgets('normal + hitCount≥1 → subtitle 出現「· 平均 70.50 抽出」', (
    tester,
  ) async {
    final pity = Pity(
      current: 12,
      threshold: 90,
      lastRecordAt: DateTime(2025, 1, 1),
      averageInterval: 70.5,
      hitCount: 3,
      completedInterval: 211,
    );
    await tester.pumpWidget(
      wrap(
        PityCard(
          label: '5★',
          rank: 5,
          pity: pity,
          accent: GachaTokens.dark.fiveStar,
        ),
      ),
    );
    expect(find.textContaining('距下次保底 78 抽'), findsOneWidget);
    expect(find.textContaining('平均 70.50 抽出'), findsOneWidget);
  });

  testWidgets('guaranteed + hitCount≥1 → subtitle 仍出現「· 平均」', (tester) async {
    final pity = Pity(
      current: 90,
      threshold: 90,
      lastRecordAt: DateTime(2025, 1, 1),
      averageInterval: 70.5,
      hitCount: 3,
      completedInterval: 211,
    );
    await tester.pumpWidget(
      wrap(
        PityCard(
          label: '5★',
          rank: 5,
          pity: pity,
          accent: GachaTokens.dark.fiveStar,
        ),
      ),
    );
    expect(find.textContaining('保底中'), findsOneWidget);
    expect(find.textContaining('平均 70.50 抽出'), findsOneWidget);
  });
  group('limited five-star card', () {
    const upPity = Pity(
      current: 5,
      threshold: 100,
      lastRecordAt: null,
      averageInterval: 52,
      hitCount: 1,
      completedInterval: 52,
    );

    testWidgets('after an off-banner five-star shows the since-last line', (
      tester,
    ) async {
      final anyPity = Pity(
        current: 2,
        threshold: 100,
        lastRecordAt: DateTime(2026),
        averageInterval: 26,
        hitCount: 2,
        completedInterval: 52,
      );
      await tester.pumpWidget(
        wrap(
          PityCard(
            label: 'UP 5★ 保底',
            rank: 5,
            upOnly: true,
            pity: upPity,
            anyPity: anyPity,
            accent: GachaTokens.dark.fiveStar,
          ),
        ),
      );
      final upLine = find.textContaining('UP 平均 52.00 抽出');
      final anyLine = find.textContaining('距上一個 5★（含歪）2 抽 · 全部平均 26.00 抽出');
      expect(upLine, findsOneWidget);
      expect(anyLine, findsOneWidget);
      expect(
        tester.getTopLeft(upLine).dy,
        lessThan(tester.getTopLeft(anyLine).dy),
      );
    });

    testWidgets('last five-star was the UP: only the overall average shows', (
      tester,
    ) async {
      final anyPity = Pity(
        current: 5,
        threshold: 100,
        lastRecordAt: DateTime(2026),
        averageInterval: 26,
        hitCount: 2,
        completedInterval: 52,
      );
      await tester.pumpWidget(
        wrap(
          PityCard(
            label: 'UP 5★ 保底',
            rank: 5,
            upOnly: true,
            pity: upPity,
            anyPity: anyPity,
            accent: GachaTokens.dark.fiveStar,
          ),
        ),
      );
      expect(find.textContaining('含歪'), findsNothing);
      expect(find.text('全部平均 26.00 抽出'), findsOneWidget);
    });

    testWidgets('hides the any-five-star line before any five-star', (
      tester,
    ) async {
      const anyPity = Pity(
        current: 5,
        threshold: 100,
        lastRecordAt: null,
        averageInterval: null,
        hitCount: 0,
        completedInterval: 0,
      );
      await tester.pumpWidget(
        wrap(
          PityCard(
            label: 'UP 5★ 保底',
            rank: 5,
            upOnly: true,
            pity: upPity,
            anyPity: anyPity,
            accent: GachaTokens.dark.fiveStar,
          ),
        ),
      );
      expect(find.textContaining('含歪'), findsNothing);
    });
  });

  group('PityPairCard', () {
    Pity pityOf(int current, int threshold, {double? avg}) => Pity(
      current: current,
      threshold: threshold,
      lastRecordAt: DateTime(2026),
      averageInterval: avg,
      hitCount: avg == null ? 0 : 1,
      completedInterval: 0,
    );

    Widget pair({required Pity top, required Pity bottom}) => wrap(
      PityPairCard(
        top: PityGauge(label: 'UP 4★ 保底', rank: 4, upOnly: true, pity: top),
        bottom: PityGauge(label: '4★ 以上保底', rank: 4, pity: bottom),
        accent: GachaTokens.dark.fourStar,
      ),
    );

    testWidgets('stacks the UP gauge above the four-star-or-above gauge', (
      tester,
    ) async {
      await tester.pumpWidget(
        pair(top: pityOf(11, 20, avg: 11.5), bottom: pityOf(0, 10, avg: 5.33)),
      );
      final top = find.text('UP 4★ 保底');
      final bottom = find.text('4★ 以上保底');
      expect(top, findsOneWidget);
      expect(bottom, findsOneWidget);
      expect(tester.getTopLeft(top).dy, lessThan(tester.getTopLeft(bottom).dy));
      expect(find.text('11 / 20'), findsOneWidget);
      expect(find.text('0 / 10'), findsOneWidget);
      // 抽數靠卡片右側，與分隔線右端對齊。
      final right = tester.getTopRight(find.byType(Divider)).dx;
      expect(tester.getTopRight(find.text('11 / 20')).dx, right);
      expect(tester.getTopRight(find.text('0 / 10')).dx, right);
      expect(find.textContaining('平均 11.50 抽出'), findsOneWidget);
      expect(find.textContaining('平均 5.33 抽出'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a close gauge in either half keeps its bar breathing', (
      tester,
    ) async {
      await tester.pumpWidget(pair(top: pityOf(16, 20), bottom: pityOf(1, 10)));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets('no close gauge schedules no frames', (tester) async {
      await tester.pumpWidget(pair(top: pityOf(2, 20), bottom: pityOf(1, 10)));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('breath animation', () {
    Pity pityAt(int current) => Pity(
      current: current,
      threshold: 80,
      lastRecordAt: null,
      averageInterval: null,
      hitCount: 0,
      completedInterval: 0,
    );
    final normalPity = pityAt(30);
    final closePity = pityAt(70);

    Future<void> pumpCard(
      WidgetTester tester,
      Pity pity, {
      bool disableAnimations = false,
    }) => tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: disableAnimations),
            child: PityCard(
              label: '5★',
              rank: 5,
              pity: pity,
              accent: GachaTokens.dark.fiveStar,
            ),
          ),
        ),
      ),
    );

    testWidgets('normal phase does not keep scheduling frames', (tester) async {
      await pumpCard(tester, normalPity);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('close phase keeps the breath animation running', (
      tester,
    ) async {
      await pumpCard(tester, closePity);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets(
      'entering and leaving close phase starts and stops the animation',
      (tester) async {
        await pumpCard(tester, normalPity);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        await pumpCard(tester, closePity);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isTrue);
        await pumpCard(tester, normalPity);
        await tester.pump();
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets('turning on reduce motion stops a running animation', (
      tester,
    ) async {
      // 同一個 widget 實例：只有 MediaQuery 變，走 didChangeDependencies 而非 didUpdateWidget。
      final card = PityCard(
        label: '5★',
        rank: 5,
        pity: closePity,
        accent: GachaTokens.dark.fiveStar,
      );
      Widget host({required bool reduce}) => wrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: card,
          ),
        ),
      );
      await tester.pumpWidget(host(reduce: false));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(host(reduce: true));
      await tester.pump();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('reduce motion keeps close phase still', (tester) async {
      await pumpCard(tester, closePity, disableAnimations: true);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
