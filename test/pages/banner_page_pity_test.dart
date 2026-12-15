import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/banner_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';

import '../helpers/gacha_record_helpers.dart';
import '../helpers/native_ad_fakes.dart';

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
    final container = ProviderContainer(
      overrides: [
        gachaRepositoryProvider.overrideWith(
          () => FixedGachaRepository({'2001': records}),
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
          home: const Scaffold(body: BannerPage(cardPoolType: '2001')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final l = AppLocalizations.of(tester.element(find.byType(BannerPage)))!;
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
}
