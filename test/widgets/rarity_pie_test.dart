import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rank_palette.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rarity_pie.dart';

/// 全部卡池合計：5★ 3、4★ 10、3★ 87。
const _overall = GachaStats(
  total: 100,
  fiveStarCount: 3,
  fourStarCount: 10,
  threeStarCount: 87,
  byItemType: {},
);

/// 限時卡池的 UP 統計：5★ 2／2、4★ 4／6。
const _up = UpStats(
  pulls: 60,
  fiveStar: RankUpStats(upCount: 2, rankCount: 2, pulls: 60),
  fourStar: RankUpStats(upCount: 4, rankCount: 6, pulls: 60),
);

/// 以深色主題與 zh 語系呈現 [pie]。
Future<void> _pumpPie(WidgetTester tester, Widget pie) => tester.pumpWidget(
  MaterialApp(
    theme: buildDarkTheme(),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(body: SizedBox(width: 240, height: 240, child: pie)),
  ),
);

void main() {
  group('rarityDistributionEntries', () {
    late AppLocalizations zh;
    late AppLocalizations ja;

    setUpAll(() async {
      zh = await AppLocalizations.delegate.load(const Locale('zh'));
      ja = await AppLocalizations.delegate.load(const Locale('ja'));
    });

    test('returns 5★/4★/3★ entries with correct counts and rates (zh)', () {
      const stats = GachaStats(
        total: 100,
        fiveStarCount: 1,
        fourStarCount: 9,
        threeStarCount: 90,
        byItemType: {},
      );
      final entries = rarityDistributionEntries(stats, GachaTokens.dark, zh);
      expect(entries, hasLength(3));
      expect(entries[0].name, '5★');
      expect(entries[0].count, 1);
      expect(entries[0].rate, closeTo(0.01, 1e-9));
      expect(entries[0].color, GachaTokens.dark.fiveStar);
      expect(entries[1].name, '4★');
      expect(entries[1].count, 9);
      expect(entries[2].name, '3★');
      expect(entries[2].count, 90);
    });

    test('keeps zero-count entries (zh)', () {
      const stats = GachaStats(
        total: 0,
        fiveStarCount: 0,
        fourStarCount: 0,
        threeStarCount: 0,
        byItemType: {},
      );
      final entries = rarityDistributionEntries(stats, GachaTokens.dark, zh);
      expect(entries, hasLength(3));
      expect(entries.every((e) => e.count == 0), isTrue);
    });

    test('ja 用 ★N 順序', () {
      const stats = GachaStats(
        total: 10,
        fiveStarCount: 1,
        fourStarCount: 2,
        threeStarCount: 7,
        byItemType: {},
      );
      final entries = rarityDistributionEntries(stats, GachaTokens.dark, ja);
      expect(entries.map((e) => e.name).toList(), ['★5', '★4', '★3']);
    });
  });

  group('UP split', () {
    late AppLocalizations zh;

    setUpAll(() async {
      zh = await AppLocalizations.delegate.load(const Locale('zh'));
    });

    test('rarityRingEntries splits 5★ and 4★ into UP and non-UP', () {
      final e = rarityRingEntries(_overall, GachaTokens.dark, zh, upStats: _up);
      expect(e.map((x) => x.count), [2, 1, 4, 6, 87]);
      expect(e[0].color, GachaTokens.dark.fiveStar);
      expect(
        e[1].color,
        GachaTokens.dark.fiveStar.withValues(alpha: kNonUpAlpha),
      );
      expect(e[2].color, GachaTokens.dark.fourStar);
      expect(
        e[3].color,
        GachaTokens.dark.fourStar.withValues(alpha: kNonUpAlpha),
      );
      expect(e[4].color, GachaTokens.dark.threeStar);
    });

    test('rarityRingEntries without upStats keeps the three rarities', () {
      expect(
        rarityRingEntries(_overall, GachaTokens.dark, zh).map((x) => x.count),
        [3, 10, 87],
      );
    });

    test(
      'rarityDistributionEntries adds the non-UP color only with upStats',
      () {
        final withUp = rarityDistributionEntries(
          _overall,
          GachaTokens.dark,
          zh,
          upStats: _up,
        );
        expect(withUp, hasLength(3));
        expect(
          withUp[0].secondaryColor,
          GachaTokens.dark.fiveStar.withValues(alpha: kNonUpAlpha),
        );
        expect(
          withUp[1].secondaryColor,
          GachaTokens.dark.fourStar.withValues(alpha: kNonUpAlpha),
        );
        expect(withUp[2].secondaryColor, isNull);
        expect(
          rarityDistributionEntries(
            _overall,
            GachaTokens.dark,
            zh,
          ).map((x) => x.secondaryColor),
          everyElement(isNull),
        );
      },
    );

    testWidgets('RarityPie draws five sections with UP and skips empty ones', (
      tester,
    ) async {
      int sections() =>
          tester.widget<PieChart>(find.byType(PieChart)).data.sections.length;
      await _pumpPie(
        tester,
        const RarityPie(
          stats: _overall,
          upStats: _up,
          animationDuration: Duration.zero,
        ),
      );
      expect(sections(), 5);
      const allUp = UpStats(
        pulls: 60,
        fiveStar: RankUpStats(upCount: 3, rankCount: 3, pulls: 60),
        fourStar: RankUpStats(upCount: 4, rankCount: 6, pulls: 60),
      );
      await _pumpPie(
        tester,
        const RarityPie(
          stats: _overall,
          upStats: allUp,
          animationDuration: Duration.zero,
        ),
      );
      expect(sections(), 4);
      await _pumpPie(
        tester,
        const RarityPie(stats: _overall, animationDuration: Duration.zero),
      );
      expect(sections(), 3);
    });
  });
}
