import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:http/http.dart' as http;
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/file_access.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_save.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/sp_page_parser.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/gacha_item_detail_dialog.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/gallery_chip_bar.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/zoomable_image_overlay.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/scroll/scroll_affordance.dart';
import '../../helpers/fake_url_launcher.dart';
import '../../helpers/gacha_record_helpers.dart';
import '../../helpers/sp_fixtures.dart';

GachaRecord _rec({
  required String name,
  int qualityLevel = 5,
  String resourceType = '角色',
  String languageCode = '',
}) => GachaRecord(
  level: levelForRank(qualityLevel),
  resourceType: resourceType,
  cardPoolType: '1',
  name: name,
  time: DateTime(2026, 5, 24),
  languageCode: languageCode,
);

/// 雙欄版面左欄（資訊欄）的 key。
const detailsColumnKey = ValueKey('detail-info-column');

/// 找 label 文字為 [text] 的詳情 tag [Chip]（與 [ChoiceChip] 切換器 chip 區隔）。
Finder _chipWithText(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(Chip));

/// 永不解析的 fetcher：[downloadImage] 回傳 never-complete future，讓重抓後
/// 的 loading 狀態維持不變（測試才能穩定觀察到 spinner，而非瞬間轉 failed）。
class _HangingFetcher extends ItemImageFetcher {
  @override
  Future<Uint8List?> downloadImage(String url, http.Client client) =>
      Completer<Uint8List?>().future;
}

/// 在 [dir] 內建立一個指定路徑的假圖檔（內容隨意，僅供 existsSync 命中）。
Future<File> _touchFile(Directory dir, String relative) async {
  final f = File('${dir.path}/$relative');
  await f.create(recursive: true);
  await f.writeAsBytes([0x89, 0x50, 0x4E, 0x47]); // PNG magic, 4 bytes
  return f;
}

void main() {
  late Directory tempDir;
  late ProviderContainer container;

  /// 以 [tempDir] 為快取根重建 [container]。重建會 dispose 舊 container，
  /// 故新 container 以 [addTearDown] 收尾。
  ///
  /// 僅建立 container、不 await index 載入：在 `testWidgets` 的 fake-async 區內
  /// 直接 await 真實磁碟 I/O 會卡住，故載入交由呼叫端在 [WidgetTester.runAsync]
  /// 內呼叫 `waitForLoad()`（見 [loadIndex]）。
  void rebuildContainer({ItemImageFetcher? fetcher, bool android = false}) {
    container = ProviderContainer(
      overrides: [
        isAndroidProvider.overrideWithValue(android),
        itemImageIndexStorageProvider.overrideWithValue(
          ItemImageIndexStorage(tempDir),
        ),
        itemImageCacheDirProvider.overrideWithValue(tempDir),
        if (fetcher != null)
          itemImageFetcherProvider.overrideWithValue(fetcher),
      ],
    );
    addTearDown(container.dispose);
  }

  /// 等 [container] 的 index 從磁碟載入完成；務必在 [WidgetTester.runAsync] 內呼叫。
  Future<void> loadIndex() =>
      container.read(itemImageIndexProvider.notifier).waitForLoad();

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('gacha_item_detail_test_');
    rebuildContainer();
    await loadIndex();
  });

  tearDown(() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  /// 把 hasItemDetailContent 包成 widget context 內可呼叫的 helper。
  Future<bool> checkContent(WidgetTester tester, GachaRecord r) async {
    bool? out;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            out = hasItemDetailContent(ref, r);
            return const SizedBox();
          },
        ),
      ),
    );
    return out!;
  }

  group('hasItemDetailContent', () {
    testWidgets('空 index → false（武器/道具均同）', (tester) async {
      expect(
        await checkContent(tester, _rec(name: 'WeaponX', resourceType: '武器')),
        isFalse,
      );
    });

    testWidgets('lookup miss → false', (tester) async {
      expect(await checkContent(tester, _rec(name: 'Unknown')), isFalse);
    });

    testWidgets('entry iconUrl 空 → false', (tester) async {
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('X'),
              iconUrl: '',
              noImage: true,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
      });
      expect(await checkContent(tester, _rec(name: 'X')), isFalse);
    });

    testWidgets('icon URL 存在但 cache file 未到 → false', (tester) async {
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('X'),
              iconUrl: 'https://cdn.example.com/x_icon.png',
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
      });
      expect(await checkContent(tester, _rec(name: 'X')), isFalse);
    });

    testWidgets('icon file 存在 → true', (tester) async {
      const iconUrl = 'https://cdn.example.com/x_icon.png';
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('X'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        final cacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('X'),
          url: iconUrl,
        );
        await _touchFile(tempDir, cacheFile.uri.pathSegments.last);
      });
      expect(await checkContent(tester, _rec(name: 'X')), isTrue);
    });
  });

  Future<void> pumpDialog(
    WidgetTester tester,
    GachaRecord record, {
    ThemeData? theme,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          // 鎖繁中：圖示 chip、網站連結等斷言均比對 app_zh.arb 文案。
          locale: const Locale('zh'),
          theme: theme ?? buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SizedBox()),
        ),
      ),
    );
    final navigatorState = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      showDialog<void>(
        context: navigatorState.context,
        builder: (_) => GachaItemDetailDialog(record: record),
      ),
    );
    // 立繪載入中的 CircularProgressIndicator 會永久播動畫、令 pumpAndSettle
    // timeout，故改以固定 frame 推進。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('GachaItemDetailDialog 渲染', () {
    testWidgets('icon 存在 → title row 有 icon Image + name', (tester) async {
      const iconUrl = 'https://cdn.example.com/x_icon.png';
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('X'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        final cacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('X'),
          url: iconUrl,
        );
        await _touchFile(tempDir, cacheFile.uri.pathSegments.last);
      });

      await pumpDialog(tester, _rec(name: 'X'));

      expect(find.byType(GachaItemDetailDialog), findsOneWidget);
      expect(find.text('X'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byType(Image),
        ),
        findsAtLeastNWidgets(1),
      );
    });

    testWidgets('icon 不存在 → dialog 只顯示 name，title 無 Image', (tester) async {
      await pumpDialog(tester, _rec(name: 'NoImage'));

      expect(find.byType(GachaItemDetailDialog), findsOneWidget);
      expect(find.text('NoImage'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
    });

    testWidgets('小視窗 (640x480) 不會 vertical overflow', (tester) async {
      tester.view.physicalSize = const Size(640, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await pumpDialog(tester, _rec(name: 'X'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('長簡介在寬視窗下換行、不把 dialog 撐寬（保持 ≤ md 寬）', (tester) async {
      // 寬度未達雙欄門檻（1000），維持單欄：簡介在 title 區。
      tester.view.physicalSize = const Size(990, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      rebuildContainer();
      const iconUrl = 'https://cdn.example.com/long_icon.png';
      final longIntro = '這是一段刻意很長的角色簡介，用來驗證在寬視窗下會換行而非撐寬 dialog。' * 20;
      await tester.runAsync(() async {
        await loadIndex();
        final notifier = container.read(itemImageIndexProvider.notifier);
        await notifier.mergeIcon(
          resourceId: syntheticResourceIdForName('LongIntro'),
          iconUrl: iconUrl,
          noImage: false,
          permanentNoImage: false,
          sourceId: 11051501,
          kind: kItemKindCharacter,
        );
        await notifier.mergeItemDetail(
          resourceId: syntheticResourceIdForName('LongIntro'),
          lang: 'zh-Hant',
          detail: ItemDetailL10n(
            title: '',
            tags: [],
            intro: longIntro,
            gallery: [],
          ),
        );
        final cacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('LongIntro'),
          url: iconUrl,
        );
        await _touchFile(tempDir, cacheFile.uri.pathSegments.last);
      });

      await pumpDialog(
        tester,
        _rec(name: 'LongIntro', languageCode: 'zh-Hant'),
      );

      // 長簡介確實渲染（width 測試才有意義）。
      expect(find.byType(Html), findsOneWidget);
      // AppDialog 把 title 鎖在 md(640) 寬 → 簡介 Html 被限制在 title 內（約
      // 640 扣掉 icon／間距／padding ≈ 560px）換行，不會以 intrinsic 單行寬度
      // 擴張到接近視窗寬(990)。修壞時 Html 會 >900px。
      expect(tester.getSize(find.byType(Html)).width, lessThan(700));
    });

    testWidgets('no site link when the item is not matched to the site', (
      tester,
    ) async {
      await pumpDialog(tester, _rec(name: 'X'));
      expect(find.byIcon(Icons.open_in_new), findsNothing);
    });

    testWidgets('武器（僅 icon、無立繪）→ 無 chip 列、無 spinner、放大顯示 icon', (tester) async {
      const iconUrl = 'https://cdn.example.com/w_icon.webp';
      late File iconFile;
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('WeaponX'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        iconFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('WeaponX'),
          url: iconUrl,
        );
        await _touchFile(tempDir, iconFile.uri.pathSegments.last);
      });

      await pumpDialog(tester, _rec(name: 'WeaponX', resourceType: '武器'));

      // 單一 chip → chip 列隱藏。
      expect(find.byType(ChoiceChip), findsNothing);
      // Icon chip 永遠 ready → 無永久 spinner。
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // content 大圖即 icon（以 ValueKey(file.path) 辨識）。
      expect(find.byKey(ValueKey(iconFile.path)), findsOneWidget);
    });

    testWidgets('角色（立繪+icon）→ 2 chips、icon 在最後（切到最後一個顯示 icon）', (tester) async {
      const iconUrl = 'https://cdn.example.com/c_icon.png';
      const illustUrl = 'https://cdn.example.com/c_illust.png';
      late File iconFile;
      late File illustFile;
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('Char'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeItemDetail(
              resourceId: syntheticResourceIdForName('Char'),
              lang: 'zh-Hant',
              detail: const ItemDetailL10n(
                title: '',
                tags: [],
                intro: '',
                gallery: [ItemGalleryImage(url: illustUrl, label: '新綠致意')],
              ),
            );
        iconFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Char'),
          url: iconUrl,
        );
        await _touchFile(tempDir, iconFile.uri.pathSegments.last);
        illustFile = itemIllustrationCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Char'),
          url: illustUrl,
        );
        await _touchFile(tempDir, illustFile.uri.pathSegments.last);
      });
      rebuildContainer();
      await tester.runAsync(loadIndex);

      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));

      // 2 chips。
      expect(find.byType(ChoiceChip), findsNWidgets(2));
      // 預設（index 0）顯示立繪。
      expect(find.byKey(ValueKey(illustFile.path)), findsOneWidget);

      // 切到最後一個 chip → 顯示 icon（證明 icon 排最後）。
      await tester.tap(find.byType(ChoiceChip).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(ValueKey(iconFile.path)), findsOneWidget);
    });
  });

  group('GachaItemDetailDialog 詳情（稱號、標籤、圖庫、網站連結）', () {
    /// 在 index 寫入 [resourceId] 的 icon（並建立 icon cache 檔）＋ [lang] 的詳情。
    Future<void> seedWithDetail(
      WidgetTester tester, {
      required int resourceId,
      required String lang,
      required ItemDetailL10n detail,
      String iconUrl = 'https://cdn.example.com/x_icon.png',
      String kind = kItemKindCharacter,
    }) async {
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: resourceId,
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kind,
            );
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeItemDetail(
              resourceId: resourceId,
              lang: lang,
              detail: detail,
            );
        final cacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: resourceId,
          url: iconUrl,
        );
        await _touchFile(tempDir, cacheFile.uri.pathSegments.last);
      });
    }

    /// 用網站樣本 [page] 解析出的 [lang] 詳情。
    ItemDetailL10n fixtureDetail(String page, String kind, String lang) =>
        parseItemPage(spFixture(page), kind: kind)[lang]!;

    /// 寫入 [name] 的 icon（類型 [kind]）與 [lang] 詳情，重建 container 後開啟詳情；
    /// 圖庫圖片的下載永不完成，測試不連網。
    Future<void> openWith(
      WidgetTester tester, {
      required String name,
      required String lang,
      required ItemDetailL10n detail,
      String kind = kItemKindCharacter,
    }) async {
      await seedWithDetail(
        tester,
        resourceId: syntheticResourceIdForName(name),
        lang: lang,
        detail: detail,
        kind: kind,
      );
      rebuildContainer(fetcher: _HangingFetcher());
      await tester.runAsync(loadIndex);
      await pumpDialog(tester, _rec(name: name, languageCode: lang));
    }

    testWidgets('shows title and tags for a character', (tester) async {
      await openWith(
        tester,
        name: 'Ashley',
        lang: 'en',
        detail: fixtureDetail('character_1501.html', kItemKindCharacter, 'en'),
      );
      expect(find.text('Ashley'), findsOneWidget);
      // 稱號在標題區、排在最前；後面還有時裝頁籤與服裝說明的同名文字。
      expect(find.text('Cinderella'), findsWidgets);
      expect(
        tester.getRect(find.text('Cinderella').first).top,
        greaterThanOrEqualTo(tester.getRect(find.text('Ashley')).bottom),
      );
      for (final tag in ['5★', 'Ignis', 'Outlaw', 'Skill Striker']) {
        expect(_chipWithText(tag), findsOneWidget, reason: tag);
      }
      expect(
        tester.widget<Html>(find.byType(Html).first).data,
        startsWith('A Gravelkin woman'),
      );
    });

    testWidgets('shows stat tag and story for a motive', (tester) async {
      await openWith(
        tester,
        name: '灰姑娘之謎',
        lang: 'zh-Hant',
        kind: kItemKindWeapon,
        detail: fixtureDetail(
          'motive_12052002.html',
          kItemKindWeapon,
          'zh-Hant',
        ),
      );
      expect(_chipWithText('護衛'), findsOneWidget);
      expect(_chipWithText('攻擊力百分比 · 14.00%'), findsOneWidget);
      expect(
        tester.widget<Html>(find.byType(Html)).data,
        startsWith('「多實用的舊圍裙！'),
      );
    });

    group('two-tier gallery tabs', () {
      final groupBarFinder = find.byKey(const ValueKey('gallery-group-bar'));
      final imageBarFinder = find.byKey(const ValueKey('gallery-image-bar'));
      final captionFinder = find.byKey(const ValueKey('gallery-caption'));

      /// 第一列（時裝＋圖示）頁籤。
      GalleryChipBar groupBar(WidgetTester tester) =>
          tester.widget<GalleryChipBar>(groupBarFinder);

      /// 第二列（目前這套的各張圖）頁籤。
      GalleryChipBar imageBar(WidgetTester tester) =>
          tester.widget<GalleryChipBar>(imageBarFinder);

      /// 以網站樣本開啟灰姑娘（英文）的詳情。
      Future<void> openCinderella(WidgetTester tester) => openWith(
        tester,
        name: 'Ashley',
        lang: 'en',
        detail: fixtureDetail('character_1501.html', kItemKindCharacter, 'en'),
      );

      /// 在圖片區往左滑一張。
      Future<void> swipeToNext(WidgetTester tester) async {
        await tester.drag(
          find.byType(CircularProgressIndicator),
          const Offset(-120, 0),
        );
        await tester.pump();
      }

      testWidgets('first row lists the outfits then the icon, second row the '
          'images of the current outfit', (tester) async {
        await openCinderella(tester);
        expect(groupBar(tester).labels, [
          'Cinderella',
          'Night of Enchantment',
          'The New Assistant',
          '圖示',
        ]);
        expect(groupBar(tester).selectedIndex, 0);
        expect(imageBar(tester).labels, hasLength(8));
        expect(imageBar(tester).labels.first, 'Apparel Preview');
        expect(imageBar(tester).selectedIndex, 0);
      });

      testWidgets('choosing an outfit jumps to its first image', (
        tester,
      ) async {
        await openCinderella(tester);
        imageBar(tester).onSelected(3);
        await tester.pump();
        groupBar(tester).onSelected(1);
        await tester.pump();
        expect(groupBar(tester).selectedIndex, 1);
        expect(imageBar(tester).labels, hasLength(7));
        expect(imageBar(tester).selectedIndex, 0);
      });

      testWidgets('swiping past the last image of an outfit moves both rows', (
        tester,
      ) async {
        await openCinderella(tester);
        imageBar(tester).onSelected(7);
        await tester.pump();
        await swipeToNext(tester);
        expect(groupBar(tester).selectedIndex, 1);
        expect(imageBar(tester).selectedIndex, 0);
      });

      testWidgets('one column: outfit name and description under the image', (
        tester,
      ) async {
        await openCinderella(tester);
        expect(captionFinder, findsOneWidget);
        expect(
          find.descendant(of: captionFinder, matching: find.text('Cinderella')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Html>(
                find.descendant(of: captionFinder, matching: find.byType(Html)),
              )
              .data,
          startsWith("This character's usual attire"),
        );
        expect(
          tester.getRect(captionFinder).top,
          greaterThanOrEqualTo(
            tester.getRect(find.byType(CircularProgressIndicator)).bottom,
          ),
        );
        groupBar(tester).onSelected(1);
        await tester.pump();
        expect(
          find.descendant(
            of: captionFinder,
            matching: find.text('Night of Enchantment'),
          ),
          findsOneWidget,
        );
      });

      testWidgets(
        'two columns: the outfit caption sits in the details column',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          await openCinderella(tester);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('detail-info-column')),
              matching: captionFinder,
            ),
            findsOneWidget,
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );

      testWidgets('page dots cover every image across outfits', (tester) async {
        await openCinderella(tester);
        expect(
          find.byWidgetPredicate((w) {
            final k = w.key;
            return k is ValueKey<String> && k.value.startsWith('page-dot-');
          }),
          findsNWidgets(23),
        );
      });

      testWidgets('page dots fit a phone in portrait', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await openCinderella(tester);
        final pill = tester.getRect(
          find.byKey(const ValueKey('page-dots-scrim')),
        );
        final image = tester.getRect(
          find
              .ancestor(
                of: find.byType(CircularProgressIndicator),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        expect(pill.left, greaterThanOrEqualTo(image.left));
        expect(pill.right, lessThanOrEqualTo(image.right));
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('the second row uses the secondary style, close to the '
          'first row', (tester) async {
        await openCinderella(tester);
        expect(imageBar(tester).secondary, isTrue);
        expect(groupBar(tester).secondary, isFalse);

        /// 該列第一個頁籤看得到的外框（不含觸控區留白）。
        Rect firstChip(Finder bar) => tester.getRect(
          find
              .descendant(
                of: find
                    .descendant(of: bar, matching: find.byType(ChoiceChip))
                    .first,
                matching: find.byType(Material),
              )
              .first,
        );
        expect(
          firstChip(imageBarFinder).top - firstChip(groupBarFinder).bottom,
          lessThanOrEqualTo(10),
        );
      });

      testWidgets('the icon has no caption', (tester) async {
        await openCinderella(tester);
        groupBar(tester).onSelected(3);
        await tester.pump();
        expect(captionFinder, findsNothing);
      });

      testWidgets('motive images are grouped as initial and resolved', (
        tester,
      ) async {
        await openWith(
          tester,
          name: '灰姑娘之謎',
          lang: 'zh-Hant',
          kind: kItemKindWeapon,
          detail: fixtureDetail(
            'motive_12052002.html',
            kItemKindWeapon,
            'zh-Hant',
          ),
        );
        expect(groupBar(tester).labels, ['初始', '心謎揭示', '圖示']);
        expect(imageBar(tester).labels.first, '大圖');
        expect(captionFinder, findsNothing);
      });

      testWidgets('images without a group each get their own first-row tab', (
        tester,
      ) async {
        await openWith(
          tester,
          name: 'Ashley',
          lang: 'en',
          detail: const ItemDetailL10n(
            title: '',
            tags: [],
            intro: '',
            gallery: [
              ItemGalleryImage(
                url: 'https://cdn.example.com/a.webp',
                label: 'A',
              ),
              ItemGalleryImage(
                url: 'https://cdn.example.com/b.webp',
                label: '',
              ),
            ],
          ),
        );
        expect(groupBar(tester).labels, ['A', '2', '圖示']);
        expect(imageBarFinder, findsNothing);
      });
    });

    testWidgets('opens the item page on sp.csxylic.com', (tester) async {
      final launcher = installFakeUrlLauncher();
      await openWith(
        tester,
        name: 'Ashley',
        lang: 'en',
        detail: const ItemDetailL10n(
          title: '',
          tags: [],
          intro: '',
          gallery: [],
        ),
      );
      await tester.tap(find.text('在白銀之城 Wiki 查看'));
      await tester.pump();
      expect(launcher.launched, ['https://sp.csxylic.com/characters/1501/']);
    });

    testWidgets('no site link when the item kind is unknown', (tester) async {
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('Char'),
              iconUrl: 'https://cdn.example.com/c_icon.png',
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
            );
      });
      await pumpDialog(tester, _rec(name: 'Char'));
      expect(find.byIcon(Icons.open_in_new), findsNothing);
    });

    testWidgets('record lang 無詳情、他 lang 有 → fallback 到 values.first 仍渲染 Html', (
      tester,
    ) async {
      await seedWithDetail(
        tester,
        resourceId: syntheticResourceIdForName('Char'),
        lang: 'en',
        detail: const ItemDetailL10n(
          title: '',
          tags: ['Ignis'],
          intro: '<p>English intro</p>',
          gallery: [],
        ),
      );
      rebuildContainer();
      await tester.runAsync(loadIndex);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      expect(find.byType(Html), findsOneWidget);
      expect(_chipWithText('Ignis'), findsOneWidget);
    });

    testWidgets('falls back to icon, name, stars and type without details', (
      tester,
    ) async {
      const iconUrl = 'https://cdn.example.com/c_icon.png';
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('Char'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        final iconCacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Char'),
          url: iconUrl,
        );
        await _touchFile(tempDir, iconCacheFile.uri.pathSegments.last);
      });

      await pumpDialog(tester, _rec(name: 'Char'));

      expect(tester.takeException(), isNull);
      expect(find.text('Char'), findsOneWidget);
      expect(find.text('在白銀之城 Wiki 查看'), findsOneWidget);
      expect(find.byType(Html), findsNothing);
      expect(_chipWithText('5★'), findsOneWidget);
    });

    for (final (name, size, platform) in [
      ('phone portrait', const Size(360, 740), TargetPlatform.android),
      ('phone landscape', const Size(740, 360), TargetPlatform.android),
      ('desktop', const Size(1280, 800), TargetPlatform.windows),
    ]) {
      testWidgets('long German tags and title do not overflow ($name)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await openWith(
          tester,
          name: 'Aschenputtel',
          lang: 'de',
          detail: const ItemDetailL10n(
            title: 'Eine sehr lange Ehrenbezeichnung für das Layout',
            tags: [
              'Unglaublich lange Identitätsbezeichnung',
              'Fertigkeitsangreiferin mit Spezialisierung',
              'Angriffsprozentsatz · 14.00% Hauptattribut',
            ],
            intro: '<p>Eine kurze Einleitung.</p>',
            gallery: [],
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.text('Eine sehr lange Ehrenbezeichnung für das Layout'),
          findsOneWidget,
        );
      }, variant: TargetPlatformVariant.only(platform));
    }

    for (final (name, size, platform, capped) in [
      ('phone portrait', const Size(360, 740), TargetPlatform.android, true),
      ('narrow desktop', const Size(900, 800), TargetPlatform.windows, true),
      ('phone landscape', const Size(740, 360), TargetPlatform.android, false),
      ('desktop', const Size(1280, 800), TargetPlatform.windows, false),
    ]) {
      testWidgets(
        'long intro is ${capped ? '' : 'not '}capped at four lines ($name)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          await openWith(
            tester,
            name: 'Char',
            lang: 'zh-Hant',
            detail: ItemDetailL10n(
              title: '',
              tags: const [],
              intro: '<p>${'很長的簡介' * 60}</p>',
              gallery: const [],
            ),
          );
          expect(tester.takeException(), isNull);
          final html = find.byType(Html);
          final style = Theme.of(tester.element(html)).textTheme.bodyMedium!;
          final fourLines = style.fontSize! * style.height! * 4;
          final box = tester.getSize(
            find.ancestor(of: html, matching: find.byType(Scrollbar)).first,
          );
          if (capped) {
            expect(box.height, closeTo(fourLines, 0.5));
          } else {
            expect(tester.getSize(html).height, greaterThan(fourLines * 2));
          }
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }

    testWidgets('short intro box shrinks to its text (phone portrait)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await openWith(
        tester,
        name: 'Char',
        lang: 'zh-Hant',
        detail: const ItemDetailL10n(
          title: '',
          tags: [],
          intro: '<p>短簡介</p>',
          gallery: [],
        ),
      );
      final html = find.byType(Html);
      final style = Theme.of(tester.element(html)).textTheme.bodyMedium!;
      final box = tester.getSize(
        find.ancestor(of: html, matching: find.byType(Scrollbar)).first,
      );
      expect(box.height, tester.getSize(html).height);
      expect(box.height, lessThan(style.fontSize! * style.height! * 2));
      expect(find.byIcon(Icons.expand_more), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final (name, size, platform) in [
      ('phone portrait', const Size(360, 740), TargetPlatform.android),
      ('desktop', const Size(1280, 800), TargetPlatform.windows),
    ]) {
      testWidgets('long Thai tags and title do not overflow ($name)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await openWith(
          tester,
          name: 'ซินเดอเรลล่า',
          lang: 'th',
          detail: const ItemDetailL10n(
            title: 'ฉายาที่ยาวมากเป็นพิเศษสำหรับทดสอบการจัดวางหน้าจอ',
            tags: [
              'ตำแหน่งที่ยาวมากเป็นพิเศษสำหรับทดสอบ',
              'ผู้โจมตีด้วยทักษะที่มีความเชี่ยวชาญเฉพาะทาง',
              'เปอร์เซ็นต์พลังโจมตี · 14.00% คุณสมบัติหลัก',
            ],
            intro: '<p>บทนำสั้น ๆ</p>',
            gallery: [],
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.text('ฉายาที่ยาวมากเป็นพิเศษสำหรับทดสอบการจัดวางหน้าจอ'),
          findsOneWidget,
        );
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('a record saved under its title shows the title only once', (
      tester,
    ) async {
      await openWith(
        tester,
        name: '偵探',
        lang: 'zh-Hant',
        detail: const ItemDetailL10n(
          title: '偵探',
          tags: [],
          intro: '',
          gallery: [],
        ),
      );
      expect(find.text('偵探'), findsOneWidget);
    });

    /// 量測 dialog 簡介說明文字「第一個 glyph 頂端」與「名稱底部」的視覺間距。
    ///
    /// flutter_html 會以環境 [DefaultTextStyle] 當作 root 行高來源；簡介位在
    /// AlertDialog 的 title 區、環境字級是大行高的 titleTextStyle，未修正時單行簡介
    /// 會比多行簡介多沉約 8px。此 helper 供回歸測試比對單行／多行間距是否一致。
    Future<double> introGapAboveGlyph(WidgetTester tester, String intro) async {
      // 換掉 root widget type，徹底卸載前一次 pumpDialog 的 Navigator／overlay
      // （imperative showDialog 的 dialog route 會跨 pumpWidget 留存）。
      await tester.pumpWidget(const SizedBox());
      rebuildContainer();
      await tester.runAsync(() async {
        await loadIndex();
        final n = container.read(itemImageIndexProvider.notifier);
        await n.mergeIcon(
          resourceId: syntheticResourceIdForName('NameX'),
          iconUrl: 'https://x/i.png',
          noImage: false,
          permanentNoImage: false,
          sourceId: 11051501,
          kind: kItemKindCharacter,
        );
        await n.mergeItemDetail(
          resourceId: syntheticResourceIdForName('NameX'),
          lang: 'zh-Hant',
          detail: ItemDetailL10n(
            title: '',
            tags: ['Ignis', 'Outlaw'],
            intro: intro,
            gallery: const [],
          ),
        );
        final f = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('NameX'),
          url: 'https://x/i.png',
        );
        await _touchFile(tempDir, f.uri.pathSegments.last);
      });
      await pumpDialog(
        tester,
        _rec(name: 'NameX', resourceType: '角色', languageCode: 'zh-Hant'),
      );
      final nameBottom = tester.getRect(find.text('NameX')).bottom;
      final rich = find
          .descendant(of: find.byType(Html), matching: find.byType(RichText))
          .first;
      final rect = tester.getRect(rich);
      final para = tester.renderObject<RenderParagraph>(rich);
      final glyph = para
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 1),
            boxHeightStyle: ui.BoxHeightStyle.tight,
          )
          .first;
      return rect.top + glyph.top - nameBottom;
    }

    testWidgets('簡介換行與不換行時、與名稱的間距一致（flutter_html 單行 leading 修正）', (
      tester,
    ) async {
      final singleLine = await introGapAboveGlyph(tester, '短簡介');
      final multiLine = await introGapAboveGlyph(tester, '長' * 200);
      expect(
        (singleLine - multiLine).abs(),
        lessThan(1.0),
        reason: '單行簡介間距=$singleLine、多行簡介間距=$multiLine，兩者應一致',
      );
    });
  });

  group('GachaItemTapTarget', () {
    testWidgets('icon file 存在 → 可點、點下去 dialog 出現', (tester) async {
      const iconUrl = 'https://cdn.example.com/x_icon.png';
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('X'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        final cacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('X'),
          url: iconUrl,
        );
        await _touchFile(tempDir, cacheFile.uri.pathSegments.last);
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildDarkTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: GachaItemTapTarget(
                record: _rec(name: 'X'),
                child: const Text('tap-me'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(GachaItemDetailDialog), findsNothing);
      await tester.tap(find.text('tap-me'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(GachaItemDetailDialog), findsOneWidget);
    });

    testWidgets('武器（無 icon）→ 點下去不出 dialog，passthrough 無 click cursor', (
      tester,
    ) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: GachaItemTapTarget(
                record: _rec(name: 'WeaponX', resourceType: '武器'),
                child: const Text('tap-me'),
              ),
            ),
          ),
        ),
      );

      final mouseRegions = tester.widgetList<MouseRegion>(
        find.descendant(
          of: find.byType(GachaItemTapTarget),
          matching: find.byType(MouseRegion),
        ),
      );
      expect(
        mouseRegions.any((m) => m.cursor == SystemMouseCursors.click),
        isFalse,
      );

      await tester.tap(find.text('tap-me'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(GachaItemDetailDialog), findsNothing);
    });

    testWidgets('lookup miss → passthrough，點下去不出 dialog', (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: GachaItemTapTarget(
                record: _rec(name: 'Unknown'),
                child: const Text('tap-me'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('tap-me'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(GachaItemDetailDialog), findsNothing);
    });
  });

  group('GachaItemDetailDialog illustration 可縮放', () {
    testWidgets(
      '有 illustration cache 檔 → 顯示可點 GestureDetector（含 click cursor）',
      (tester) async {
        const iconUrl = 'https://cdn.example.com/x_icon.png';
        const illustUrl = 'https://cdn.example.com/x_illust.png';
        await tester.runAsync(() async {
          await container
              .read(itemImageIndexProvider.notifier)
              .mergeIcon(
                resourceId: syntheticResourceIdForName('Char'),
                iconUrl: iconUrl,
                noImage: false,
                permanentNoImage: false,
                sourceId: 11051501,
                kind: kItemKindCharacter,
              );
          await container
              .read(itemImageIndexProvider.notifier)
              .mergeItemDetail(
                resourceId: syntheticResourceIdForName('Char'),
                lang: 'zh-Hant',
                detail: const ItemDetailL10n(
                  title: '',
                  tags: [],
                  intro: '',
                  gallery: [ItemGalleryImage(url: illustUrl, label: '新綠致意')],
                ),
              );
          // 建立 icon cache 檔
          final iconCacheFile = itemIconCacheFile(
            baseDir: tempDir,
            resourceId: syntheticResourceIdForName('Char'),
            url: iconUrl,
          );
          await _touchFile(tempDir, iconCacheFile.uri.pathSegments.last);
          // 建立 illustration cache 檔
          final illustCacheFile = itemIllustrationCacheFile(
            baseDir: tempDir,
            resourceId: syntheticResourceIdForName('Char'),
            url: illustUrl,
          );
          await _touchFile(tempDir, illustCacheFile.uri.pathSegments.last);
        });
        rebuildContainer();
        await tester.runAsync(loadIndex);

        await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));

        final mouseRegions = tester.widgetList<MouseRegion>(
          find.descendant(
            of: find.byType(GachaItemDetailDialog),
            matching: find.byType(MouseRegion),
          ),
        );
        expect(
          mouseRegions.any((m) => m.cursor == SystemMouseCursors.click),
          isTrue,
        );
      },
    );

    testWidgets('點 illustration → 開啟 ZoomableImageOverlay', (tester) async {
      const iconUrl = 'https://cdn.example.com/x_icon.png';
      const illustUrl = 'https://cdn.example.com/x_illust.png';
      late File illustFile;
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('Char'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeItemDetail(
              resourceId: syntheticResourceIdForName('Char'),
              lang: 'zh-Hant',
              detail: const ItemDetailL10n(
                title: '',
                tags: [],
                intro: '',
                gallery: [
                  ItemGalleryImage(url: illustUrl, label: '立繪', group: '新綠致意'),
                ],
              ),
            );
        final iconCacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Char'),
          url: iconUrl,
        );
        await _touchFile(tempDir, iconCacheFile.uri.pathSegments.last);
        illustFile = itemIllustrationCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Char'),
          url: illustUrl,
        );
        await _touchFile(tempDir, illustFile.uri.pathSegments.last);
      });
      rebuildContainer();
      await tester.runAsync(loadIndex);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildDarkTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showGachaItemDetailDialog(
                  ctx,
                  _rec(name: 'Char', languageCode: 'zh-Hant'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // illustration area に GestureDetector がある
      final mainImage = find.descendant(
        of: find.byType(GachaItemDetailDialog),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is FileImage &&
              (w.image as FileImage).file.path == illustFile.path,
        ),
      );
      expect(mainImage, findsOneWidget);

      await tester.tap(mainImage);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(ZoomableImageOverlay), findsOneWidget);
      final overlay = tester.widget<ZoomableImageOverlay>(
        find.byType(ZoomableImageOverlay),
      );
      // 帶時裝名，不同時裝的同名圖片存檔時不會撞名。
      expect(overlay.suggestedFileName, 'Char_新綠致意_立繪.png');
    });
  });

  group('GachaItemDetailDialog 圖片選單與重抓', () {
    /// seed 一個「角色 icon + 單一造型立繪」並建立兩個 cache 檔，回傳造型檔。
    /// [fetcher] 非空時覆寫 [itemImageFetcherProvider]（例如塞 [_HangingFetcher]）。
    Future<File> seedCharacterWithSkin(
      WidgetTester tester, {
      ItemImageFetcher? fetcher,
      bool android = false,
      String intro = '',
      String name = 'Char',
    }) async {
      const iconUrl = 'https://cdn.example.com/m_icon.png';
      const illustUrl = 'https://cdn.example.com/m_illust.png';
      late File illustFile;
      await tester.runAsync(() async {
        final n = container.read(itemImageIndexProvider.notifier);
        await n.mergeIcon(
          resourceId: syntheticResourceIdForName(name),
          iconUrl: iconUrl,
          noImage: false,
          permanentNoImage: false,
          sourceId: 11051501,
          kind: kItemKindCharacter,
        );
        await n.mergeItemDetail(
          resourceId: syntheticResourceIdForName(name),
          lang: 'zh-Hant',
          detail: ItemDetailL10n(
            title: '',
            tags: [],
            intro: intro,
            gallery: [ItemGalleryImage(url: illustUrl, label: '造型A')],
          ),
        );
        final iconCacheFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName(name),
          url: iconUrl,
        );
        await _touchFile(tempDir, iconCacheFile.uri.pathSegments.last);
        illustFile = itemIllustrationCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName(name),
          url: illustUrl,
        );
        await _touchFile(tempDir, illustFile.uri.pathSegments.last);
      });
      rebuildContainer(fetcher: fetcher, android: android);
      await tester.runAsync(loadIndex);
      return illustFile;
    }

    testWidgets('ready 圖 → 圖片區有溢出選單按鈕（more_vert）', (tester) async {
      await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      expect(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byIcon(Icons.more_vert),
        ),
        findsOneWidget,
      );
    });

    testWidgets('選單三項：複製圖片 / 儲存圖片 / 重抓圖片', (tester) async {
      await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await tester.tap(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('複製圖片'), findsOneWidget);
      expect(find.text('儲存圖片'), findsOneWidget);
      expect(find.text('重抓圖片'), findsOneWidget);
    });

    testWidgets('右鍵圖片 → 叫出同一選單（複製 / 儲存 / 重抓）', (tester) async {
      final illustFile = await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      // 右鍵（secondary button）點圖。
      await tester.tap(
        find.byKey(ValueKey(illustFile.path)),
        buttons: kSecondaryButton,
      );
      await tester.pump();
      // 等 showMenu 開場動畫（約 300ms）完整跑完。
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('複製圖片'), findsOneWidget);
      expect(find.text('儲存圖片'), findsOneWidget);
      expect(find.text('重抓圖片'), findsOneWidget);
    });

    testWidgets('mouse long press on the image does not open the menu', (
      tester,
    ) async {
      final illustFile = await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await tester.longPressAt(
        tester.getCenter(find.byKey(ValueKey(illustFile.path))),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('儲存圖片'), findsNothing);
    });

    testWidgets('long press on the image opens the image menu', (tester) async {
      final illustFile = await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await tester.longPress(find.byKey(ValueKey(illustFile.path)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('儲存圖片'), findsOneWidget);
    });

    /// 以 [size] 的畫面開啟詳情（平台由 test variant 決定），回傳名稱與圖片的位置。
    Future<(Rect, Rect)> pumpAt(
      WidgetTester tester,
      Size size, {
      String intro = '',
      ThemeData? theme,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final illustFile = await seedCharacterWithSkin(tester, intro: intro);
      await pumpDialog(
        tester,
        _rec(name: 'Char', languageCode: 'zh-Hant'),
        theme: theme,
      );
      expect(tester.takeException(), isNull);
      return (
        tester.getRect(find.text('Char')),
        tester.getRect(find.byKey(ValueKey(illustFile.path))),
      );
    }

    testWidgets('phone landscape puts details and image side by side', (
      tester,
    ) async {
      final (name, image) = await pumpAt(tester, const Size(800, 360));
      expect(name.right, lessThan(image.left));
      expect((name.top - image.top).abs(), lessThan(100));
      expect(tester.getSize(find.byKey(detailsColumnKey)).width, 240);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('phone portrait stacks details above the image', (
      tester,
    ) async {
      final (name, image) = await pumpAt(tester, const Size(360, 800));
      expect(name.bottom, lessThan(image.top));
      expect(find.byKey(detailsColumnKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('wide desktop window puts details and image side by side', (
      tester,
    ) async {
      final (name, image) = await pumpAt(tester, const Size(1280, 800));
      expect(name.right, lessThan(image.left));
      expect(tester.getSize(find.byKey(detailsColumnKey)).width, 320);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('desktop window under 1000 wide stays single column', (
      tester,
    ) async {
      final (name, image) = await pumpAt(tester, const Size(900, 700));
      expect(name.bottom, lessThan(image.top));
      expect(find.byKey(detailsColumnKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    group('close button', () {
      final close = find.byType(AppDialogCloseButton);

      /// [a] 與 [b] 在垂直方向有重疊（同一列）。
      bool sameRow(Rect a, Rect b) => a.top < b.bottom && b.top < a.bottom;

      /// 點 ✕ 後詳情應關閉。
      Future<void> tapClosesDialog(WidgetTester tester) async {
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(find.byType(GachaItemDetailDialog), findsNothing);
      }

      testWidgets('phone portrait: at the right end of the header row', (
        tester,
      ) async {
        final (name, _) = await pumpAt(tester, const Size(360, 800));
        expect(close, findsOneWidget);
        final rect = tester.getRect(close);
        expect(sameRow(rect, name), isTrue);
        expect(rect.left, greaterThanOrEqualTo(name.right));
        expect(tester.getSize(close), const Size(44, 44));
        final icon = tester.getCenter(
          find.descendant(of: close, matching: find.byIcon(Icons.close)),
        );
        expect((icon.dy - name.center.dy).abs(), lessThanOrEqualTo(2));
        await tapClosesDialog(tester);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      /// 圖片區（圖片最近的 [Expanded]）頂端與 ✕ 所在頂列底端的距離。
      double gapBelowClose(WidgetTester tester, Finder image) =>
          tester
              .getTopLeft(
                find.ancestor(of: image, matching: find.byType(Expanded)).first,
              )
              .dy -
          tester
              .getRect(
                find.ancestor(of: close, matching: find.byType(Row)).first,
              )
              .bottom;

      testWidgets('two columns with a chip bar: gap under the top row', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final illustFile = await seedCharacterWithSkin(tester);
        await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
        expect(
          gapBelowClose(tester, find.byKey(ValueKey(illustFile.path))),
          closeTo(AppSpacing.m, 0.5),
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets('two columns, single image: X row without the extra gap', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        const iconUrl = 'https://cdn.example.com/w_icon.webp';
        late File iconFile;
        await tester.runAsync(() async {
          await container
              .read(itemImageIndexProvider.notifier)
              .mergeIcon(
                resourceId: syntheticResourceIdForName('WeaponX'),
                iconUrl: iconUrl,
                noImage: false,
                permanentNoImage: false,
                sourceId: 11051501,
                kind: kItemKindCharacter,
              );
          iconFile = itemIconCacheFile(
            baseDir: tempDir,
            resourceId: syntheticResourceIdForName('WeaponX'),
            url: iconUrl,
          );
          await _touchFile(tempDir, iconFile.uri.pathSegments.last);
        });
        await pumpDialog(tester, _rec(name: 'WeaponX', resourceType: '武器'));
        expect(find.byType(ChoiceChip), findsNothing);
        expect(close, findsOneWidget);
        expect(
          gapBelowClose(tester, find.byKey(ValueKey(iconFile.path))),
          closeTo(0, 0.5),
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      for (final (label, size, platform) in [
        ('phone landscape', const Size(914, 411), TargetPlatform.android),
        ('desktop', const Size(1280, 800), TargetPlatform.windows),
      ]) {
        testWidgets('two columns: right of the chip bar arrow ($label)', (
          tester,
        ) async {
          final (_, image) = await pumpAt(tester, size);
          expect(close, findsOneWidget);
          final rect = tester.getRect(close);
          final arrow = tester.getRect(find.byTooltip('下一個'));
          expect(sameRow(rect, arrow), isTrue);
          expect(rect.left, greaterThanOrEqualTo(arrow.right));
          expect(rect.bottom, lessThanOrEqualTo(image.top));
          expect(rect.width, greaterThanOrEqualTo(44));
          await tapClosesDialog(tester);
        }, variant: TargetPlatformVariant.only(platform));
      }
    });

    group('two-column details scroll as one region', () {
      /// 超過原本內層捲動上限的長簡介（使用者以「千咲」回報的情境）。
      final longIntro = '<p>${'千咲的簡介很長。' * 120}</p>';

      /// 簡介的 [Html]（左欄第一個 Html）。
      Finder intro() => find.byType(Html).first;

      /// 左欄底部的漸層提示。
      Finder bottomFade() => find.byWidgetPredicate(
        (w) => w is ScrollEdgeFade && w.side == ScrollSide.bottom,
      );

      testWidgets('dragging on the intro scrolls the whole column', (
        tester,
      ) async {
        await pumpAt(tester, const Size(1280, 800), intro: longIntro);
        final scrollables = find.ancestor(
          of: intro(),
          matching: find.byType(Scrollable),
        );
        expect(scrollables, findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(detailsColumnKey),
            matching: find.byType(Scrollable),
          ),
          findsOneWidget,
        );
        final introTop = tester.getRect(intro()).top;
        final siteLink = tester.getRect(find.text('在白銀之城 Wiki 查看'));
        final close = tester.getRect(find.text('關閉'));

        await tester.dragFrom(
          tester.getTopLeft(intro()) + const Offset(40, 20),
          const Offset(0, -200),
        );
        await tester.pump();

        final position = tester.state<ScrollableState>(scrollables).position;
        expect(position.pixels, greaterThan(0));
        expect(tester.getRect(intro()).top, lessThan(introTop));
        expect(tester.getRect(find.text('在白銀之城 Wiki 查看')).top, siteLink.top);
        expect(tester.getRect(find.text('關閉')).top, close.top);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      for (final (name, size, platform) in [
        ('desktop', const Size(1280, 800), TargetPlatform.windows),
        ('phone landscape', const Size(914, 411), TargetPlatform.android),
      ]) {
        testWidgets('bottom fade shows until scrolled to the end ($name)', (
          tester,
        ) async {
          await pumpAt(tester, size, intro: longIntro);
          await tester.pump();
          expect(find.byKey(detailsColumnKey), findsOneWidget);
          expect(bottomFade(), findsOneWidget);
          final position = tester
              .state<ScrollableState>(
                find.ancestor(of: intro(), matching: find.byType(Scrollable)),
              )
              .position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          expect(bottomFade(), findsNothing);
        }, variant: TargetPlatformVariant.only(platform));
      }

      /// 左欄往下捲的箭頭按鈕。
      Finder scrollDown() => find.byTooltip('往下捲動');

      /// 以左欄捲軸的 painter 在其實際尺寸上作畫的函式，供 `paints` 比對。
      void Function(Canvas) paintDetailsScrollbar(WidgetTester tester) {
        final finder = find.descendant(
          of: find.byKey(detailsColumnKey),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
          ),
        );
        final painter = tester.widget<CustomPaint>(finder).foregroundPainter!;
        final size = tester.getSize(finder);
        return (canvas) => painter.paint(canvas, size);
      }

      /// 畫出不透明度大於 0 的捲軸 thumb（淡出時仍會以全透明色作畫）。
      final visibleThumb = paints
        ..something((_, args) => args.last is Paint && args.last.color.a > 0);

      for (final (name, size, platform) in [
        ('desktop', const Size(1280, 800), TargetPlatform.windows),
        ('phone landscape', const Size(914, 411), TargetPlatform.android),
      ]) {
        testWidgets('scrollbar thumb shows without interaction ($name)', (
          tester,
        ) async {
          await pumpAt(tester, size, intro: longIntro);
          await tester.pump(const Duration(milliseconds: 500));
          expect(paintDetailsScrollbar(tester), visibleThumb);
        }, variant: TargetPlatformVariant.only(platform));

        testWidgets('scroll-down chevron pages the column until the end '
            '($name)', (tester) async {
          await pumpAt(tester, size, intro: longIntro);
          await tester.pump();
          expect(scrollDown(), findsOneWidget);
          expect(tester.getSize(scrollDown()).width, greaterThanOrEqualTo(44));
          expect(tester.getSize(scrollDown()).height, greaterThanOrEqualTo(44));
          final position = tester
              .state<ScrollableState>(
                find.ancestor(of: intro(), matching: find.byType(Scrollable)),
              )
              .position;
          await tester.tap(scrollDown());
          await tester.pumpAndSettle();
          expect(position.pixels, closeTo(position.viewportDimension * 0.8, 1));
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          expect(scrollDown(), findsNothing);
          expect(bottomFade(), findsNothing);
        }, variant: TargetPlatformVariant.only(platform));

        testWidgets('no scrollbar thumb or chevron when the column fits '
            '($name)', (tester) async {
          await pumpAt(tester, size, intro: '<p>短</p>');
          await tester.pump(const Duration(milliseconds: 500));
          expect(scrollDown(), findsNothing);
          expect(paintDetailsScrollbar(tester), isNot(visibleThumb));
        }, variant: TargetPlatformVariant.only(platform));
      }

      for (final (name, theme) in [
        ('light', buildLightTheme()),
        ('dark', buildDarkTheme()),
      ]) {
        testWidgets('bottom fade blends into the dialog surface ($name)', (
          tester,
        ) async {
          await pumpAt(
            tester,
            const Size(1280, 800),
            intro: longIntro,
            theme: theme,
          );
          await tester.pump();
          final dialogColor = tester
              .widget<Material>(
                find
                    .descendant(
                      of: find.byType(Dialog),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color;
          final box = tester.widget<DecoratedBox>(
            find.descendant(
              of: bottomFade(),
              matching: find.byType(DecoratedBox),
            ),
          );
          final gradient =
              (box.decoration as BoxDecoration).gradient! as LinearGradient;
          expect(gradient.colors.first, dialogColor);
        }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
      }

      testWidgets('no bottom fade when the column fits', (tester) async {
        await pumpAt(tester, const Size(1280, 800), intro: '<p>短</p>');
        await tester.pump();
        expect(bottomFade(), findsNothing);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets('phone portrait keeps the capped inner intro scroll', (
        tester,
      ) async {
        await pumpAt(tester, const Size(360, 800), intro: longIntro);
        final inner = find.ancestor(
          of: intro(),
          matching: find.byType(SingleChildScrollView),
        );
        expect(inner, findsOneWidget);
        expect(tester.getSize(inner).height, lessThanOrEqualTo(120));
        expect(tester.getSize(intro()).height, greaterThan(120));
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('phone portrait: long intro shows the scroll hint and the '
          'chevron pages it', (tester) async {
        await pumpAt(tester, const Size(360, 800), intro: longIntro);
        await tester.pump(const Duration(milliseconds: 500));
        expect(bottomFade(), findsOneWidget);
        expect(scrollDown(), findsOneWidget);
        final scrollbar = find.ancestor(
          of: intro(),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
          ),
        );
        final painter = tester
            .widget<CustomPaint>(scrollbar)
            .foregroundPainter!;
        final size = tester.getSize(scrollbar);
        expect((Canvas c) => painter.paint(c, size), visibleThumb);
        final position = tester
            .state<ScrollableState>(
              find.ancestor(of: intro(), matching: find.byType(Scrollable)),
            )
            .position;
        await tester.tap(scrollDown());
        await tester.pumpAndSettle();
        expect(position.pixels, closeTo(position.viewportDimension * 0.8, 1));
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        expect(scrollDown(), findsNothing);
        expect(bottomFade(), findsNothing);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('phone portrait: short intro keeps its own height, no hint', (
        tester,
      ) async {
        await pumpAt(tester, const Size(360, 800), intro: '<p>短</p>');
        await tester.pump();
        expect(bottomFade(), findsNothing);
        expect(scrollDown(), findsNothing);
        final inner = find.ancestor(
          of: intro(),
          matching: find.byType(SingleChildScrollView),
        );
        expect(tester.getSize(inner).height, lessThan(60));
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    });

    group('swipe between images', () {
      const iconUrl = 'https://cdn.example.com/m_icon.png';

      /// 以 [theme]（預設深色）開啟「造型A＋Icon」兩張圖的詳情，回傳 (造型檔, icon 檔)。
      Future<(File, File)> openTwoImages(
        WidgetTester tester, {
        ThemeData? theme,
      }) async {
        final skin = await seedCharacterWithSkin(tester);
        final icon = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Char'),
          url: iconUrl,
        );
        await pumpDialog(
          tester,
          _rec(name: 'Char', languageCode: 'zh-Hant'),
          theme: theme,
        );
        return (skin, icon);
      }

      /// 圖片區目前顯示 [file] 的那張。
      Finder shown(File file) => find.byKey(ValueKey(file.path));

      /// 頁點（key 為 `page-dot-N`）。
      Finder dots() => find.byWidgetPredicate((w) {
        final k = w.key;
        return k is ValueKey<String> && k.value.startsWith('page-dot-');
      });

      /// 第 [i] 個頁點的寬度。
      double dotWidth(WidgetTester tester, int i) =>
          tester.getSize(find.byKey(ValueKey('page-dot-$i'))).width;

      testWidgets('swipe left goes to the next image, right goes back', (
        tester,
      ) async {
        final (skin, icon) = await openTwoImages(tester);
        expect(shown(skin), findsOneWidget);
        await tester.drag(shown(skin), const Offset(-120, 0));
        await tester.pump();
        expect(shown(icon), findsOneWidget);
        expect(shown(skin), findsNothing);
        await tester.drag(shown(icon), const Offset(120, 0));
        await tester.pump();
        expect(shown(skin), findsOneWidget);
      });

      testWidgets('no wrap-around at either end', (tester) async {
        final (skin, icon) = await openTwoImages(tester);
        await tester.drag(shown(skin), const Offset(120, 0));
        await tester.pump();
        expect(shown(skin), findsOneWidget);
        await tester.drag(shown(skin), const Offset(-120, 0));
        await tester.pump();
        await tester.drag(shown(icon), const Offset(-120, 0));
        await tester.pump();
        expect(shown(icon), findsOneWidget);
      });

      testWidgets('vertical drag never switches', (tester) async {
        final (skin, _) = await openTwoImages(tester);
        await tester.drag(shown(skin), const Offset(0, -120));
        await tester.pump();
        expect(shown(skin), findsOneWidget);
      });

      testWidgets('short slow drag does not switch', (tester) async {
        final (skin, _) = await openTwoImages(tester);
        await tester.timedDrag(
          shown(skin),
          const Offset(-20, 0),
          const Duration(seconds: 1),
        );
        await tester.pump();
        expect(shown(skin), findsOneWidget);
      });

      testWidgets('short fast flick switches', (tester) async {
        final (skin, icon) = await openTwoImages(tester);
        await tester.timedDrag(
          shown(skin),
          const Offset(-40, 0),
          const Duration(milliseconds: 60),
        );
        await tester.pump();
        expect(shown(icon), findsOneWidget);
      });

      testWidgets('trackpad horizontal pan switches', (tester) async {
        final (skin, icon) = await openTwoImages(tester);
        final center = tester.getCenter(shown(skin));
        final pointer = TestPointer(1, PointerDeviceKind.trackpad);
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, pan: const Offset(-60, 0)),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, pan: const Offset(-120, 0)),
        );
        await tester.sendEventToBinding(pointer.panZoomEnd());
        await tester.pump();
        expect(shown(icon), findsOneWidget);
      });

      testWidgets('tap still opens zoom and the menu button stays', (
        tester,
      ) async {
        final (skin, _) = await openTwoImages(tester);
        expect(find.byIcon(Icons.more_vert), findsOneWidget);
        await tester.tap(shown(skin));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ZoomableImageOverlay), findsOneWidget);
      });

      testWidgets('page dots: one per image, selected one is wider', (
        tester,
      ) async {
        final (skin, _) = await openTwoImages(tester);
        expect(dots(), findsNWidgets(2));
        expect(dotWidth(tester, 0), 18);
        expect(dotWidth(tester, 1), 6);
        await tester.drag(shown(skin), const Offset(-120, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(dotWidth(tester, 0), 6);
        expect(dotWidth(tester, 1), 18);
      });

      /// 第 [i] 個頁點的底色。
      Color dotColor(WidgetTester tester, int i) =>
          ((tester
                      .widget<AnimatedContainer>(
                        find.byKey(ValueKey('page-dot-$i')),
                      )
                      .decoration!
                  as BoxDecoration)
              .color)!;

      for (final (name, theme) in [
        ('light', buildLightTheme()),
        ('dark', buildDarkTheme()),
      ]) {
        testWidgets('page dots sit on a dark pill readable over any image '
            '($name)', (tester) async {
          // 頁點直接畫在圖上，深色圖會吃掉 borderEmphasis 色的點；比照 ⋮ 鈕墊半透明黑底。
          await openTwoImages(tester, theme: theme);
          final pill = find.byKey(const ValueKey('page-dots-scrim'));
          expect(pill, findsOneWidget);
          for (final i in [0, 1]) {
            expect(
              find.descendant(
                of: pill,
                matching: find.byKey(ValueKey('page-dot-$i')),
              ),
              findsOneWidget,
            );
          }
          final decoration =
              tester.widget<DecoratedBox>(pill).decoration as ShapeDecoration;
          expect(decoration.color, Colors.black.withValues(alpha: 0.4));
          expect(dotColor(tester, 0), theme.colorScheme.primary);
          expect(dotColor(tester, 1), Colors.white70);
        });
      }

      /// 頁點的半透明底。
      Finder pill() => find.byKey(const ValueKey('page-dots-scrim'));

      testWidgets('tap on the page-dots pill still opens zoom', (tester) async {
        // 頁點墊了底色但不接手勢，點在上面仍要放大圖片。
        await openTwoImages(tester);
        await tester.tapAt(tester.getCenter(pill()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ZoomableImageOverlay), findsOneWidget);
      });

      testWidgets('swipe starting on the page-dots pill switches the image', (
        tester,
      ) async {
        final (_, icon) = await openTwoImages(tester);
        await tester.dragFrom(tester.getCenter(pill()), const Offset(-120, 0));
        await tester.pump();
        expect(shown(icon), findsOneWidget);
      });

      testWidgets('single image: no dots, swipe does not throw', (
        tester,
      ) async {
        await tester.runAsync(() async {
          await container
              .read(itemImageIndexProvider.notifier)
              .mergeIcon(
                resourceId: syntheticResourceIdForName('Weapon'),
                iconUrl: iconUrl,
                noImage: false,
                permanentNoImage: false,
                sourceId: 11051501,
                kind: kItemKindCharacter,
              );
          final f = itemIconCacheFile(
            baseDir: tempDir,
            resourceId: syntheticResourceIdForName('Weapon'),
            url: iconUrl,
          );
          await _touchFile(tempDir, f.uri.pathSegments.last);
        });
        rebuildContainer();
        await tester.runAsync(loadIndex);
        await pumpDialog(tester, _rec(name: 'Weapon', resourceType: '武器'));
        final icon = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('Weapon'),
          url: iconUrl,
        );
        expect(dots(), findsNothing);
        await tester.drag(shown(icon), const Offset(-120, 0));
        await tester.drag(shown(icon), const Offset(120, 0));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(shown(icon), findsOneWidget);
      });
    });

    testWidgets('點 dialog 外圍 → barrier 仍能關閉（Scaffold 包裹不擋 barrier）', (
      tester,
    ) async {
      await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      expect(find.byType(GachaItemDetailDialog), findsOneWidget);
      // 點視窗左上角 (5,5)，落在置中 dialog 之外 → barrierDismissible 關閉。
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(GachaItemDetailDialog), findsNothing);
    });

    testWidgets('點複製圖片 → 在 dialog 之上彈出 toast（不被 dialog 蓋住）', (tester) async {
      addTearDown(resetItemImageSaveSeams);
      addTearDown(resetFileAccessSeams);
      itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
      pngClipboardWriter = (_) async => true;
      await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await tester.tap(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('複製圖片'));
      await tester.pump(); // 啟動 overlay toast 淡入
      // toast 為 overlay entry，疊在 dialog／modal barrier 之上、不被蓋住。
      expect(find.byKey(const ValueKey('dialogToast')), findsOneWidget);
      expect(find.text('已複製圖片到剪貼簿'), findsOneWidget);
      // flush 停留計時器與淡出動畫，避免測試結束時殘留 pending timer。
      await tester.pump(const Duration(milliseconds: 2200));
      await tester.pumpAndSettle();
    });

    /// 開啟 ready 圖的溢出選單。
    Future<void> openImageMenu(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('item image menu offers share only on Android', (tester) async {
      await seedCharacterWithSkin(tester, android: true);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await openImageMenu(tester);
      expect(find.text('分享'), findsOneWidget);
    });

    testWidgets('item image menu hides share on desktop', (tester) async {
      await seedCharacterWithSkin(tester);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await openImageMenu(tester);
      expect(find.text('分享'), findsNothing);
    });

    testWidgets('sharing an item image sends a png named after the item', (
      tester,
    ) async {
      addTearDown(resetItemImageSaveSeams);
      addTearDown(resetFileAccessSeams);
      itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
      String? name;
      String? mime;
      fileSharer = (bytes, fileName, mimeType) async {
        name = fileName;
        mime = mimeType;
      };
      await seedCharacterWithSkin(tester, android: true);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await openImageMenu(tester);
      await tester.tap(find.text('分享'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(name, 'Char_造型A.png');
      expect(mime, 'image/png');
    });

    testWidgets(
      'saving and sharing replace illegal file name characters with underscores',
      (tester) async {
        addTearDown(resetItemImageSaveSeams);
        addTearDown(resetFileAccessSeams);
        itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
        final names = <String>[];
        fileSaveDialog = (_, name, _, _, _) async {
          names.add(name);
          return null;
        };
        fileSharer = (_, name, _) async => names.add(name);
        await seedCharacterWithSkin(tester, android: true, name: 'Ch:ar/x');
        await pumpDialog(
          tester,
          _rec(name: 'Ch:ar/x', languageCode: 'zh-Hant'),
        );
        for (final label in ['儲存圖片', '分享']) {
          await openImageMenu(tester);
          await tester.tap(find.text(label));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(names, ['Ch_ar_x_造型A.png', 'Ch_ar_x_造型A.png']);
      },
    );

    testWidgets('item image share failure shows shareFailed', (tester) async {
      addTearDown(resetItemImageSaveSeams);
      addTearDown(resetFileAccessSeams);
      itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
      fileSharer = (_, _, _) async => throw Exception('boom');
      await seedCharacterWithSkin(tester, android: true);
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await openImageMenu(tester);
      await tester.tap(find.text('分享'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final l = AppLocalizations.of(
        tester.element(find.byType(GachaItemDetailDialog)),
      )!;
      expect(find.text(l.shareFailed), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2200));
      await tester.pumpAndSettle();
    });

    /// 開 dialog、選單點 [label]，並等動作與 toast 動畫跑完。
    Future<void> runMenuAction(WidgetTester tester, String label) async {
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      await openImageMenu(tester);
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    /// 結束前 flush toast 的停留計時器。
    Future<void> flushToast(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 2200));
      await tester.pumpAndSettle();
    }

    testWidgets('Windows save toast shows the full path and logs the outcome', (
      tester,
    ) async {
      addTearDown(resetItemImageSaveSeams);
      addTearDown(resetFileAccessSeams);
      itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
      fileSaveDialog = (_, _, _, _, _) async => r'C:\out\Char_造型A.png';
      final messages = <String>[];
      final sub = Logger.root.onRecord
          .where((r) => r.loggerName == 'gacha.itemimage.save')
          .listen((r) => messages.add(r.message));
      addTearDown(sub.cancel);
      await seedCharacterWithSkin(tester);
      await runMenuAction(tester, '儲存圖片');
      final l = AppLocalizations.of(
        tester.element(find.byType(GachaItemDetailDialog)),
      )!;
      expect(
        find.text(l.itemImageSavedTo(r'C:\out\Char_造型A.png')),
        findsOneWidget,
      );
      expect(messages, ['item image action=save name=Char_造型A.png outcome=ok']);
      await flushToast(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Android save toast shows only the file name', (tester) async {
      addTearDown(resetItemImageSaveSeams);
      addTearDown(resetFileAccessSeams);
      itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
      fileSaveDialog = (_, _, _, _, _) async =>
          '/document/primary:Download/Char_造型A.png';
      await seedCharacterWithSkin(tester, android: true);
      await runMenuAction(tester, '儲存圖片');
      final l = AppLocalizations.of(
        tester.element(find.byType(GachaItemDetailDialog)),
      )!;
      expect(find.text(l.itemImageSavedTo('Char_造型A.png')), findsOneWidget);
      await flushToast(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('sharing successfully shows no toast', (tester) async {
      addTearDown(resetItemImageSaveSeams);
      addTearDown(resetFileAccessSeams);
      itemImageEncoder = (_) async => Uint8List.fromList([1, 2, 3, 4]);
      fileSharer = (_, _, _) async {};
      await seedCharacterWithSkin(tester, android: true);
      await runMenuAction(tester, '分享');
      expect(find.byKey(const ValueKey('dialogToast')), findsNothing);
    });

    testWidgets('點重抓圖片 → 造型圖切回 loading（spinner 出現）', (tester) async {
      // 用永不解析的 fetcher，重抓後 loading 狀態維持不動，spinner 才穩定可觀察
      // （真實 fetcher 在 fake test 下 HTTP 回 400 → null → 瞬間轉 failed）。
      final illustFile = await seedCharacterWithSkin(
        tester,
        fetcher: _HangingFetcher(),
      );
      await pumpDialog(tester, _rec(name: 'Char', languageCode: 'zh-Hant'));
      expect(find.byKey(ValueKey(illustFile.path)), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(GachaItemDetailDialog),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pump();
      // 等 PopupMenu 開場動畫（約 300ms）完整跑完，選單項才完全可命中。
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('重抓圖片'));
      // 等 PopupMenu route 退場動畫結束，dialog 重建為 loading 狀態的 spinner。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(ValueKey(illustFile.path)), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('icon 重抓成功 → cache revision++、標題縮圖換 key', (tester) async {
      const iconUrl = 'https://cdn.example.com/w_icon.png';
      late File iconFile;
      await tester.runAsync(() async {
        await container
            .read(itemImageIndexProvider.notifier)
            .mergeIcon(
              resourceId: syntheticResourceIdForName('WeaponX'),
              iconUrl: iconUrl,
              noImage: false,
              permanentNoImage: false,
              sourceId: 11051501,
              kind: kItemKindCharacter,
            );
        iconFile = itemIconCacheFile(
          baseDir: tempDir,
          resourceId: syntheticResourceIdForName('WeaponX'),
          url: iconUrl,
        );
        await _touchFile(tempDir, iconFile.uri.pathSegments.last);
      });
      rebuildContainer();
      await tester.runAsync(loadIndex);

      await pumpDialog(
        tester,
        _rec(name: 'WeaponX', resourceType: '武器', languageCode: 'zh-Hant'),
      );

      // 初始 revision 0：標題縮圖 key 帶 #0。
      expect(find.byKey(ValueKey('${iconFile.path}#0')), findsOneWidget);

      // 直接 bump revision（不實際跑網路），驗證標題縮圖換 key 重建。
      container.read(itemImageCacheRevisionProvider.notifier).bump();
      await tester.pump();

      expect(find.byKey(ValueKey('${iconFile.path}#1')), findsOneWidget);
    });
  });
}
