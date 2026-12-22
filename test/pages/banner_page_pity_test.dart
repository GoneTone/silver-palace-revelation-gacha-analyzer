import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/banner_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/pity_card.dart';

import '../helpers/gacha_record_helpers.dart';
import '../helpers/native_ad_fakes.dart';

/// 以固定紀錄在 1280×900 視窗渲染 [cardPoolType] 的卡池頁，回傳在地化字串。
Future<AppLocalizations> _pumpBanner(
  WidgetTester tester,
  String cardPoolType,
  List<GachaRecord> records,
) async {
  final container = ProviderContainer(
    overrides: [
      gachaRepositoryProvider.overrideWith(
        () => FixedGachaRepository({cardPoolType: records}),
      ),
      itemImageIndexProvider.overrideWith(EmptyItemImageIndex.new),
      itemImageCacheDirProvider.overrideWithValue(Directory.systemTemp),
      isAndroidProvider.overrideWithValue(false),
    ],
  );
  addTearDown(container.dispose);
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(body: BannerPage(cardPoolType: cardPoolType)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return AppLocalizations.of(tester.element(find.byType(BannerPage)))!;
}

void main() {
  testWidgets('limited pool pity card counts through an off-banner five-star', (
    tester,
  ) async {
    // 由新到舊：10 抽一般 → 歪 → 20 抽一般；限時劇目從上一個 UP 起算 → 31。
    final records = recordsFromLevels([
      ...List.filled(10, 0),
      3,
      ...List.filled(20, 0),
    ]);
    final l = await _pumpBanner(tester, '2001', records);
    expect(find.text(l.pityCurrent(31, 100)), findsOneWidget);
    expect(find.text(l.pityCurrent(10, 100)), findsNothing);
    // 只有歪過、還沒出 UP：文字要說「暫無 UP 5★」，不能說「暫無 5★」。
    expect(
      find.textContaining(
        l.pityNoMainRarity(l.rarityUpStar(l.rarityStar(5))),
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  testWidgets('the record table explains the UP-only count', (tester) async {
    final l = await _pumpBanner(tester, '2001', recordsFromLevels([0, 3, 0]));
    final up = find.byTooltip(
      RegExp(
        RegExp.escape(l.tableMainPityTooltip(l.rarityUpStar(l.rarityStar(5)))),
      ),
    );
    await tester.scrollUntilVisible(
      up,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(up, findsOneWidget);
  });

  testWidgets('limited pool shows UP and any-rarity pities', (tester) async {
    // 由新到舊：一般、UP 4★、一般、非 UP 4★、UP 5★、一般、歪 5★、一般。
    final records = recordsFromLevels([0, 2, 0, 1, 4, 0, 3, 0]);
    await _pumpBanner(tester, '2001', records);
    expect(tester.takeException(), isNull);

    expect(find.text('UP 5★ 保底'), findsOneWidget);
    expect(find.text('4 / 100'), findsOneWidget);
    expect(find.textContaining('UP 平均 4.00 抽出'), findsOneWidget);
    // 最近一隻 5★ 就是 UP：不重複列含歪距離，只留全部平均。
    expect(find.textContaining('含歪'), findsNothing);
    expect(find.text('全部平均 2.00 抽出'), findsOneWidget);

    expect(find.byType(PityPairCard), findsOneWidget);
    final upFour = find.text('UP 4★ 保底');
    final anyFour = find.text('4★ 以上保底');
    expect(
      tester.getTopLeft(upFour).dy,
      lessThan(tester.getTopLeft(anyFour).dy),
    );
    expect(find.text('1 / 20'), findsOneWidget);
    expect(find.text('1 / 10'), findsOneWidget);
  });

  testWidgets(
    'an off-banner five-star after the UP shows the since-last line',
    (tester) async {
      // 由新到舊：一般、歪 5★、一般、UP 5★、一般。
      final records = recordsFromLevels([0, 3, 0, 4, 0]);
      await _pumpBanner(tester, '2001', records);
      expect(find.text('3 / 100'), findsOneWidget);
      expect(
        find.textContaining('距上一個 5★（含歪）1 抽 · 全部平均 2.00 抽出'),
        findsOneWidget,
      );
    },
  );

  testWidgets('standard pool keeps the single-pity cards', (tester) async {
    final records = recordsFromLevels([0, 1, 3, 0], pool: '1001');
    await _pumpBanner(tester, '1001', records);
    expect(tester.takeException(), isNull);
    expect(find.text('5★ 保底'), findsOneWidget);
    expect(find.text('4★ 保底'), findsOneWidget);
    expect(find.byType(PityPairCard), findsNothing);
    expect(find.textContaining('含歪'), findsNothing);
    expect(find.textContaining('UP 平均'), findsNothing);
  });
}
