import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/share_image_options.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/stat_card.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/timeline_vertical.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/inline_section_title.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/luck_legend.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rarity_pie.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/share/left_driven_equal_height.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/share/share_card.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_stats_section.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_tag.dart';
import '../../helpers/gacha_record_helpers.dart';

Future<ui.Image> _img() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 4, 4),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  return recorder.endRecording().toImage(4, 4);
}

GachaRecord _r(String cpt, int rank, String name, {DateTime? time}) =>
    GachaRecord(
      level: levelForRank(rank),
      resourceType: rank == 5 ? '角色' : '武器',
      cardPoolType: cpt,
      name: name,
      time: time ?? DateTime(2026, 5, 10, 12),
    );

/// 造跨月 5★ 紀錄：第 i 筆時間落在不同年月（遞減），使 TimelineVertical
/// 幾乎每筆都帶月份 tag（較高的 row），自然高遠超左欄高。共 [count] 筆。
List<GachaRecord> _crossMonthFives(int count) => [
  for (var i = 0; i < count; i++)
    _r(
      '1',
      5,
      '五星$i',
      // 從 2026-01 往前每筆退一個月，產生 count 個不同年月。
      time: DateTime(2026, 1, 1, 12).subtract(Duration(days: 31 * i + 1)),
    ),
];

Future<void> _pump(
  WidgetTester t,
  Widget card,
  ProviderContainer container, {
  Locale locale = const Locale('zh'),
}) async {
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 1200, child: card),
          ),
        ),
      ),
    ),
  );
  await t.pump();
}

/// 左欄兩 _PieBox 疊起來的總高（第一張頂端 → 第二張底端）。
double _leftColumnHeight(WidgetTester t, AppLocalizations l) {
  final rarityBox = find
      .ancestor(
        of: find.text(l.statsRarityDistribution),
        matching: find.byType(Container),
      )
      .first;
  final itemTypeBox = find
      .ancestor(
        of: find.text(l.statsItemTypeDistribution),
        matching: find.byType(Container),
      )
      .first;
  return t.getBottomLeft(itemTypeBox).dy - t.getTopLeft(rarityBox).dy;
}

void main() {
  late Directory tempDir;
  late ProviderContainer container;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('share_card_test_');
    container = ProviderContainer(
      overrides: [
        itemImageIndexStorageProvider.overrideWithValue(
          ItemImageIndexStorage(tempDir),
        ),
        itemImageCacheDirProvider.overrideWithValue(tempDir),
      ],
    );
    await container.read(itemImageIndexProvider.notifier).waitForLoad();
  });

  tearDown(() async {
    container.dispose();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('卡池模式渲染且無 overflow（遮罩 UID）', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: [_r('1', 5, '那維萊特'), _r('1', 4, '菲謝爾'), _r('1', 3, '冷刃')],
      targetRank: 5,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);
    expect(find.textContaining('800••••••'), findsOneWidget);
    expect(find.textContaining('800123456'), findsNothing);
  });

  testWidgets(
    'limited-pool share image tags UP five-stars and names the rate-up one',
    (t) async {
      final l = await AppLocalizations.delegate.load(const Locale('zh'));
      final card = ShareCard.banner(
        l: l,
        appVersion: '1.0.0',
        appIcon: await _img(),
        options: const ShareImageOptions(),
        uid: '800123456',
        updatedAt: DateTime(2026, 5, 18, 14, 30),
        title: '限時劇目',
        records: wailThenUp(),
        targetRank: 5,
        upOnly: true,
        index: const ItemImageIndex.empty(),
      );
      await _pump(t, card, container);
      expect(t.takeException(), isNull);
      // 時間軸兩筆 5★（先歪再出 UP），只有 UP 那筆 pull5 的名稱旁有標籤。
      final timeline = find.byType(TimelineVertical);
      final tag = find.descendant(of: timeline, matching: find.byType(UpTag));
      expect(tag, findsOneWidget);
      expect(
        find.descendant(of: timeline, matching: find.text('pull36')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.ancestor(of: tag, matching: find.byType(Row)).first,
          matching: find.text('pull5'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          l.timelineNowSinceLast(l.rarityUpStar(l.rarityStar(5)), 5),
          findRichText: true,
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('limited-pool share image splits the UP and overall averages', (
    t,
  ) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: wailThenUp(),
      targetRank: 5,
      upOnly: true,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);
    expect(
      find.textContaining('UP 平均 52.00 抽出\n全部平均 26.00 抽出'),
      findsOneWidget,
    );
  });

  testWidgets('頂部 stat 為水平橫排（三張同一橫列）', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: [_r('1', 5, '那維萊特'), _r('1', 4, '菲謝爾'), _r('1', 3, '冷刃')],
      targetRank: 5,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);

    // 結構斷言：stat 橫排 Row 帶 Key('shareStatRow')。
    final statRow = find.byKey(const Key('shareStatRow'));
    expect(statRow, findsOneWidget);

    // 版面斷言：三個 stat label（總計 / 5★ / 4★）位於同一橫列，
    // y 座標相近（同列），且 x 座標遞增（左→右排列）。
    final labels = <Finder>[
      find.text(l.statsTotal),
      find.text(l.statsRankCount(l.rarityStar(5))),
      find.text(l.statsRankCount(l.rarityStar(4))),
    ];
    final tops = labels
        .map((f) => t.getTopLeft(f.first).dy)
        .toList(growable: false);
    final lefts = labels
        .map((f) => t.getTopLeft(f.first).dx)
        .toList(growable: false);
    expect((tops[0] - tops[1]).abs(), lessThan(2));
    expect((tops[1] - tops[2]).abs(), lessThan(2));
    expect(lefts[0], lessThan(lefts[1]));
    expect(lefts[1], lessThan(lefts[2]));
  });

  testWidgets('卡池模式重用 App 元件（StatCard ×3 + TimelineVertical ×1）', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: [_r('1', 5, '那維萊特'), _r('1', 4, '菲謝爾'), _r('1', 3, '冷刃')],
      targetRank: 5,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);

    // 鎖住「已改用 App 元件」：回退到自製 _StatTile/_ShareTimeline 會失敗。
    expect(find.byType(StatCard), findsNWidgets(3));
    expect(find.byType(TimelineVertical), findsOneWidget);
    // 右欄時間軸標題改用與其他卡片一致的低調小標題（labelSmall），
    // 不再用視覺權重過重的 InlineSectionTitle（titleLarge + icon）。
    expect(find.byType(InlineSectionTitle), findsNothing);
    // 時間軸標題現在進到 TimelineVertical 卡片內（border 內）。
    expect(
      find.descendant(
        of: find.byType(TimelineVertical),
        matching: find.text(l.timelineTopRarityTitle(l.rarityStar(5), 1)),
      ),
      findsOneWidget,
    );
  });

  testWidgets('分享圖含歐非色圖例（LuckLegend）', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: [_r('1', 5, '那維萊特'), _r('1', 4, '菲謝爾'), _r('1', 3, '冷刃')],
      targetRank: 5,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);
    expect(find.byType(LuckLegend), findsOneWidget);
  });

  testWidgets('綜合模式重用 App 元件（聚合單段：StatCard ×3 + TimelineVertical ×1）', (
    t,
  ) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.overview(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(showFullUid: true),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      banners: {
        '2001': [_r('2001', 5, '那維萊特'), _r('2001', 3, '冷刃')],
        '1001': [_r('1001', 5, '某五星')],
      },
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);

    // 綜合模式為全部卡池聚合單段：總計 / 5★ / 4★ 共 3 張 StatCard、1 條時間軸。
    expect(find.byType(StatCard), findsNWidgets(3));
    expect(find.byType(TimelineVertical), findsOneWidget);
    expect(find.byType(InlineSectionTitle), findsNothing);
    // 聚合段共 2 筆 5★（兩池各 1）→ 時間軸標題顯示 2。
    expect(
      find.descendant(
        of: find.byType(TimelineVertical),
        matching: find.text(l.timelineTopRarityTitle(l.rarityStar(5), 2)),
      ),
      findsOneWidget,
    );
  });

  testWidgets('時間軸超出左欄高：右欄卡恆 = 左欄高、內容被裁、無 overflow', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    // 12 筆跨月 5★ → 時間軸自然高遠超左欄（只有 5★ → 左欄各 1 legend 行，較矮）。
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: _crossMonthFives(12),
      targetRank: 5,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    // 直接裁切方案：不可有 RenderFlex overflow 或任何 error。
    expect(t.takeException(), isNull);

    // 右欄時間軸卡外框高度恆 == 左欄兩 _PieBox 疊高（LeftDrivenEqualHeight
    // 量左欄高後強制右欄等高；超出由 TimelineVertical 自身 ClipRect 裁掉）。
    expect(find.byType(LeftDrivenEqualHeight), findsOneWidget);
    final cardFinder = find
        .descendant(
          of: find.byType(TimelineVertical),
          matching: find.byType(Container),
        )
        .first;
    final rightHeight = t.getSize(cardFinder).height;
    final leftHeight = _leftColumnHeight(t, l);
    expect(rightHeight, closeTo(leftHeight, 0.5));

    // 圖例釘在卡片底部：即使 entries 溢出被裁，圖例仍在卡內、未被裁掉。
    expect(find.byType(LuckLegend), findsOneWidget);
    expect(
      t.getBottomLeft(find.byType(LuckLegend)).dy,
      lessThanOrEqualTo(t.getBottomLeft(cardFinder).dy + 0.5),
    );

    // 標題數字為實際總筆數（12），即使時間軸視覺上至多畫 10 筆並裁切；
    // 與 App overview/banner 標題語意一致。
    expect(
      find.descendant(
        of: find.byType(TimelineVertical),
        matching: find.text(l.timelineTopRarityTitle(l.rarityStar(5), 12)),
      ),
      findsOneWidget,
    );
  });

  testWidgets('資料少：右欄卡恆 = 左欄高（卡內底部留白，不縮小）', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.banner(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      title: '限時劇目',
      records: [_r('1', 5, '那維萊特'), _r('1', 4, '菲謝爾'), _r('1', 3, '冷刃')],
      targetRank: 5,
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);

    // 資料少時，右欄卡仍被強制撐到左欄高（卡內底部為留白，非縮小、
    // 非外部背景空白）—— 即使用者確認的目標行為。
    expect(find.byType(LeftDrivenEqualHeight), findsOneWidget);
    final rightHeight = t
        .getSize(
          find
              .descendant(
                of: find.byType(TimelineVertical),
                matching: find.byType(Container),
              )
              .first,
        )
        .height;
    final leftHeight = _leftColumnHeight(t, l);
    expect(rightHeight, closeTo(leftHeight, 0.5));
  });

  testWidgets('跨月 5★ 大量資料（overview）：聚合單段渲染、無 overflow', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.overview(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      banners: {
        '1': _crossMonthFives(16),
        '8': [_r('8', 5, '某五星')],
      },
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);

    expect(find.byType(TimelineVertical), findsOneWidget);
    expect(find.byType(LeftDrivenEqualHeight), findsOneWidget);
  });

  testWidgets('綜合模式聚合單段：showFullUid 顯示完整 UID', (t) async {
    final l = await AppLocalizations.delegate.load(const Locale('zh'));
    final card = ShareCard.overview(
      l: l,
      appVersion: '1.0.0',
      appIcon: await _img(),
      options: const ShareImageOptions(showFullUid: true),
      uid: '800123456',
      updatedAt: DateTime(2026, 5, 18, 14, 30),
      banners: {
        '2001': [_r('2001', 5, '那維萊特'), _r('2001', 3, '冷刃')],
        '1001': [_r('1001', 5, '某五星')],
      },
      index: const ItemImageIndex.empty(),
    );
    await _pump(t, card, container);
    expect(t.takeException(), isNull);
    expect(find.textContaining('800123456'), findsOneWidget);
  });

  testWidgets('由右往左語言整張鏡像：圓餅在右、時間軸在左，icon 在右', (t) async {
    for (final (locale, rtl) in [
      (const Locale('zh'), false),
      (const Locale('ar'), true),
    ]) {
      final l = await AppLocalizations.delegate.load(locale);
      final card = ShareCard.banner(
        l: l,
        appVersion: '1.0.0',
        appIcon: await _img(),
        options: const ShareImageOptions(),
        uid: '800123456',
        updatedAt: DateTime(2026, 5, 18, 14, 30),
        title: l.gachaTypeLimitedRepertoire,
        records: [_r('1', 5, '那維萊特'), _r('1', 4, '菲謝爾')],
        targetRank: 5,
        index: const ItemImageIndex.empty(),
      );
      await _pump(t, card, container, locale: locale);
      expect(t.takeException(), isNull, reason: '$locale');

      final pieX = t.getCenter(find.byType(RarityPie)).dx;
      final timelineX = t.getCenter(find.byType(TimelineVertical)).dx;
      final iconX = t.getCenter(find.byType(RawImage)).dx;
      final uidX = t.getCenter(find.textContaining('UID')).dx;
      expect(pieX > timelineX, rtl, reason: '$locale 圓餅與時間軸');
      expect(iconX > uidX, rtl, reason: '$locale icon 與 UID');
      // 網址與 UID 固定由左往右，遮蔽用的圓點不會被重排到數字前面。
      // 更新時間以 LRI…PDI 隔離，阿拉伯文裡日期不會被重排。
      expect(
        find.textContaining('\u20662026-05-18 14:30\u2069'),
        findsOneWidget,
        reason: '$locale',
      );
      for (final text in ['UID 800••••••', 'https://']) {
        final widget = t.widget<Text>(find.textContaining(text));
        expect(widget.textDirection, TextDirection.ltr, reason: text);
      }
    }
  });

  group('UP stats', () {
    /// 卡池模式分享圖；[upOnly] 為 true 表示限時池。
    Future<ShareCard> bannerCard(
      List<GachaRecord> records, {
      bool upOnly = false,
    }) async {
      final l = await AppLocalizations.delegate.load(const Locale('zh'));
      return ShareCard.banner(
        l: l,
        appVersion: '1.0.0',
        appIcon: await _img(),
        options: const ShareImageOptions(),
        uid: '123456789',
        updatedAt: DateTime(2026, 5, 18),
        title: '限時劇目',
        records: records,
        targetRank: 5,
        index: const ItemImageIndex.empty(),
        upOnly: upOnly,
      );
    }

    testWidgets('limited banner share shows UP stats without the pool note', (
      t,
    ) async {
      await _pump(
        t,
        await bannerCard(recordsFromLevels([4, 2, 0, 3, 1, 0]), upOnly: true),
        container,
      );
      expect(t.takeException(), isNull);
      expect(find.byType(UpStatsSection), findsOneWidget);
      expect(find.textContaining('只計限時卡池'), findsNothing);
      // UP 統計是稀有度方框裡的小節，標題不能比方框標題「稀有度分布」大。
      final title = t.widget<Text>(find.text('UP 統計'));
      final box = t.widget<Text>(find.text('稀有度分布'));
      expect(title.style?.fontSize, box.style?.fontSize);
    });

    testWidgets('standard banner share has no UP stats', (t) async {
      await _pump(
        t,
        await bannerCard(recordsFromLevels([4, 2, 0, 3, 1, 0], pool: '1001')),
        container,
      );
      expect(t.takeException(), isNull);
      expect(find.byType(UpStatsSection), findsNothing);
    });

    testWidgets('overview share shows UP stats with the limited-pool note', (
      t,
    ) async {
      final l = await AppLocalizations.delegate.load(const Locale('zh'));
      final card = ShareCard.overview(
        l: l,
        appVersion: '1.0.0',
        appIcon: await _img(),
        options: const ShareImageOptions(),
        uid: '123456789',
        updatedAt: DateTime(2026, 5, 18),
        banners: {
          '2001': recordsFromLevels([4, 2, 0, 0]),
          '1001': recordsFromLevels([3, 1], pool: '1001'),
        },
        index: const ItemImageIndex.empty(),
      );
      await _pump(t, card, container);
      expect(t.takeException(), isNull);
      expect(find.byType(UpStatsSection), findsOneWidget);
      expect(find.textContaining('只計限時卡池，共 4 抽'), findsOneWidget);
    });
  });
}
