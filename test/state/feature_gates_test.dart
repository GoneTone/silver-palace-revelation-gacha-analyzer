import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/app_info.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/accounts_bundle.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/settings_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_language_converter.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/feature_gates.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_language_converter.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/gacha_item_detail_dialog.dart';

import '../helpers/capture_fakes.dart';
import '../helpers/fake_gacha_fetcher.dart';
import '../helpers/wait_until.dart';

/// 記錄呼叫次數、不打網路的 fetcher。
class _CountingFetcher extends ItemImageFetcher {
  /// 任何方法被呼叫的總次數。
  int calls = 0;

  @override
  Future<EncoreCatalog> fetchCatalog({
    required String lang,
    required Set<String> kinds,
    required http.Client client,
  }) async {
    calls++;
    return const EncoreCatalog(iconByKindId: {});
  }

  @override
  Future<EncoreItemDetail?> fetchItemDetail({
    required int resourceId,
    required String kind,
    required String lang,
    required http.Client client,
  }) async {
    calls++;
    return null;
  }

  @override
  Future<Uint8List?> downloadImage(String url, http.Client client) async {
    calls++;
    return null;
  }
}

/// 每個卡池回一筆紀錄（達妮婭）的抓取器。
FakeGachaFetcher _fetcher() => FakeGachaFetcher(
  (cred) async => FetchedPoolResult([
    GachaRecord.fromApiJson(
      const {
        'pool_type_name': '限時劇目',
        'item_name': '達妮婭',
        'item_type_name': '角色',
        'level': 4,
        'date': '2026-05-21 10:39:03',
      },
      cardPoolType: cred.poolId,
      languageCode: cred.languageCode,
    ),
  ]),
);

void main() {
  late Directory tempDir;
  late _CountingFetcher fetcher;
  late int catalogRequests;
  late ScriptedCapture capture;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('feature_gates_');
    fetcher = _CountingFetcher();
    catalogRequests = 0;
    capture = ScriptedCapture();
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  /// 建立會轉換成英文、會抓圖的容器；[enabled] 非 null 時 override 閘門。
  ProviderContainer build({bool? enabled}) => ProviderContainer(
    overrides: [
      gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
      gachaCaptureProvider.overrideWithValue(capture),
      gachaFetcherProvider.overrideWithValue(_fetcher()),
      cancellableHttpClientFactoryProvider.overrideWithValue(
        () => CancellableHttpClient(
          client: MockClient((_) async => http.Response('{}', 200)),
          cancel: () {},
        ),
      ),
      itemImageFetcherProvider.overrideWithValue(fetcher),
      itemImageIndexStorageProvider.overrideWithValue(
        ItemImageIndexStorage(tempDir),
      ),
      itemImageCacheDirProvider.overrideWithValue(tempDir),
      gachaLanguageConverterProvider.overrideWithValue(
        GachaLanguageConverter(
          ensureCatalog: (lang, {bool forceRefresh = false}) async {
            catalogRequests++;
            return LangCatalog(
              lang: lang,
              fetchedAt: DateTime.utc(2026),
              byId: lang == 'en'
                  ? {
                      1211: (
                        name: 'Danjin',
                        kind: 'character',
                        typeName: '',
                        iconUrl: '',
                      ),
                    }
                  : const {},
            );
          },
        ),
      ),
      if (enabled != null) itemDataEnabledProvider.overrideWithValue(enabled),
    ],
  );

  test('item data and Android log access are disabled by default', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(itemDataEnabledProvider), isFalse);
    expect(container.read(androidLogAccessEnabledProvider), isFalse);
  });

  test('update with a data language set leaves records unconverted', () async {
    SharedPreferences.setMockInitialValues({'pref.dataLanguage': 'en'});
    final container = build();
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();

    await updateWithCapture(repo, capture, [
      testCredential(roleId: '701000000'),
    ]);

    expect(
      container.read(gachaRepositoryProvider).progress,
      isA<UpdateCompleted>(),
    );
    expect(catalogRequests, 0);
    final saved = await GachaStorage(tempDir).load('701000000');
    expect(saved!.banners['2001']!.single.name, '達妮婭');
  });

  test('update fetches no item images', () async {
    SharedPreferences.setMockInitialValues({});
    final container = build();
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();

    await updateWithCapture(repo, capture, [
      testCredential(roleId: '701000000'),
    ]);

    final progress = container.read(gachaRepositoryProvider).progress;
    expect(progress, isA<UpdateCompleted>());
    expect((progress! as UpdateCompleted).itemImagesDownloaded, 0);
    expect(fetcher.calls, 0);
  });

  test(
    'cloud sync image fetch is a no-op and leaves the repository idle',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = build();
      addTearDown(container.dispose);
      final repo = container.read(gachaRepositoryProvider.notifier);
      await repo.waitForBootstrap();
      await updateWithCapture(repo, capture, [
        testCredential(roleId: '701000000'),
      ]);
      repo.clearProgress();
      final callsAfterUpdate = fetcher.calls;

      await repo.fetchItemImagesForCloudSync();

      expect(fetcher.calls, callsAfterUpdate);
      expect(container.read(gachaRepositoryProvider).progress, isNull);
      final next = repo.update();
      expect(container.read(gachaRepositoryProvider).progress, isNotNull);
      // 第二次更新先用已存 token 抓，缺的卡池才進等待擷取。
      await waitUntil(
        () =>
            container.read(gachaRepositoryProvider).progress
                is WaitingForCapture,
      );
      await repo.cancelCapture();
      await next;
    },
  );

  test('import with a data language set leaves records unconverted', () async {
    SharedPreferences.setMockInitialValues({'pref.dataLanguage': 'en'});
    final container = build();
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    final record = GachaRecord(
      level: 3,
      resourceType: '角色',
      cardPoolType: '2001',
      name: '達妮婭',
      time: DateTime(2026, 5, 21, 10, 39, 3),
      languageCode: 'zh-Hant',
    );

    await repo.debugImportOnly(
      AccountsBundle(
        exportedAt: DateTime.utc(2026, 6, 1),
        appVersion: 'x',
        lastActiveUid: null,
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '701000000',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 6, 1),
              banners: {
                '2001': [record],
              },
            ),
          ),
        ],
      ),
    );

    expect(catalogRequests, 0);
    final saved = await GachaStorage(tempDir).load('701000000');
    expect(saved!.banners['2001']!.single.name, '達妮婭');
  });

  test(
    'unifyDataLanguage converts nothing while item data is disabled',
    () async {
      SharedPreferences.setMockInitialValues({'pref.dataLanguage': 'en'});
      final container = build();
      addTearDown(container.dispose);
      final repo = container.read(gachaRepositoryProvider.notifier);
      await repo.waitForBootstrap();
      await updateWithCapture(repo, capture, [
        testCredential(roleId: '701000000'),
      ]);
      repo.clearProgress();

      final result = await repo.unifyDataLanguage();

      expect(result.total, 0);
      expect(catalogRequests, 0);
      expect(container.read(gachaRepositoryProvider).progress, isNull);
      final saved = await GachaStorage(tempDir).load('701000000');
      expect(saved!.banners['2001']!.single.name, '達妮婭');
    },
  );

  test(
    'forceRefetchAllItemImages keeps the image cache while item data is disabled',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = build();
      addTearDown(container.dispose);
      final repo = container.read(gachaRepositoryProvider.notifier);
      await repo.waitForBootstrap();
      final cached = File('${tempDir.path}/1211_icon.png')
        ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47]);

      await repo.forceRefetchAllItemImages();

      expect(cached.existsSync(), isTrue);
      expect(fetcher.calls, 0);
      expect(container.read(gachaRepositoryProvider).progress, isNull);
    },
  );

  testWidgets('hasItemDetailContent is false while item data is disabled', (
    tester,
  ) async {
    final record = GachaRecord(
      level: 3,
      resourceType: '角色',
      cardPoolType: '2001',
      name: 'r1211',
      time: DateTime.utc(2026, 5, 21),
    );
    const url = 'https://x/1211.png';
    await tester.runAsync(() async {
      await ItemImageIndexStorage(tempDir).save(
        ItemImageIndex(
          items: {
            record.resourceId: const ItemImageEntry(
              iconUrl: url,
              noImage: false,
              permanentNoImage: false,
            ),
          },
        ),
      );
      await itemIconCacheFile(
        baseDir: tempDir,
        resourceId: record.resourceId,
        url: url,
      ).writeAsBytes([0x89, 0x50, 0x4E, 0x47]);
    });

    Future<String> probe({bool? enabled}) async {
      final container = ProviderContainer(
        overrides: [
          itemImageIndexStorageProvider.overrideWithValue(
            ItemImageIndexStorage(tempDir),
          ),
          itemImageCacheDirProvider.overrideWithValue(tempDir),
          if (enabled != null)
            itemDataEnabledProvider.overrideWithValue(enabled),
        ],
      );
      addTearDown(container.dispose);
      await tester.runAsync(
        () => container.read(itemImageIndexProvider.notifier).waitForLoad(),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Consumer(
              builder: (_, ref, _) =>
                  Text('${hasItemDetailContent(ref, record)}'),
            ),
          ),
        ),
      );
      return tester.widget<Text>(find.byType(Text)).data!;
    }

    expect(await probe(enabled: true), 'true');
    expect(await probe(), 'false');
  });

  testWidgets('settings hides data language, item data and image cache', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
        itemImageIndexStorageProvider.overrideWithValue(
          ItemImageIndexStorage(tempDir),
        ),
        itemImageCacheDirProvider.overrideWithValue(tempDir),
        appVersionProvider.overrideWithValue('0.0.0-test'),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await container.read(settingsProvider.notifier).waitForLoad();
      await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh', 'Hant'),
          theme: buildDarkTheme(),
          home: const Scaffold(body: SettingsPage()),
        ),
      ),
    );
    await tester.pump();
    final l = AppLocalizations.of(tester.element(find.byType(SettingsPage)))!;

    expect(find.text(l.settingsDataLanguage), findsNothing);
    expect(find.text(l.settingsItemData), findsNothing);
    expect(find.text(l.settingsImageCache), findsNothing);
    expect(find.text(l.settingsLogs), findsOneWidget);
  });
}
