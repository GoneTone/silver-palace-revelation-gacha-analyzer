import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';

import '../helpers/sp_fixtures.dart';

/// 一張最小的 PNG 開頭，讓 `looksLikeImageBytes` 判為圖片。
final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

/// 不連網的 sp.csxylic.com 抓取器：物品清單與稱號依語言回固定內容，
/// 詳情頁依 `sourceId` 回樣本 HTML，並記錄每個方法的呼叫。
class _FakeSpFetcher extends ItemImageFetcher {
  /// 建立 [_FakeSpFetcher]；預設資料取自 `test/fixtures/sp/` 的 en 與 zh-Hant 樣本。
  _FakeSpFetcher({
    Map<String, List<SpItem>?>? items,
    Map<String, Map<String, int>>? titles,
    Map<int, String>? pages,
  }) : items =
           items ??
           {
             'en': spFixtureItems('items-en.json'),
             'zh-Hant': spFixtureItems('items-zhtw.json'),
           },
       titles =
           titles ??
           {
             'en': const {'Cinderella': 1501, 'Doctor': 1003},
           },
       pages =
           pages ??
           {
             11041003: spFixture('character_1501.html'),
             11051501: spFixture('character_1501.html'),
             12052002: spFixture('motive_12052002.html'),
           };

  /// 語言 → 物品清單；值為 null 或缺鍵時模擬抓取失敗。
  final Map<String, List<SpItem>?> items;

  /// 語言 → 稱號 → 角色編號。
  final Map<String, Map<String, int>> titles;

  /// 網站 id → 詳情頁 HTML；缺鍵時模擬抓取失敗。
  final Map<int, String> pages;

  /// `fetchItems` 被呼叫時的語言。
  final itemCalls = <String>[];

  /// `fetchItemPage` 被呼叫時的網站 id。
  final pageCalls = <int>[];

  @override
  Future<List<SpItem>?> fetchItems({
    required String lang,
    required http.Client client,
  }) async {
    itemCalls.add(lang);
    return items[lang];
  }

  @override
  Future<Map<String, int>?> fetchCharacterTitles({
    required String lang,
    required http.Client client,
  }) async => titles[lang] ?? const {};

  @override
  Future<String?> fetchItemPage({
    required int sourceId,
    required String kind,
    required http.Client client,
  }) async {
    pageCalls.add(sourceId);
    return pages[sourceId];
  }

  @override
  Future<Uint8List?> downloadImage(String url, http.Client client) async =>
      _png;
}

/// 組一筆紀錄；`resourceId` 由 [name] 算出。
GachaRecord _rec(String name, String type, String lang, {int level = 5}) =>
    GachaRecord(
      level: level,
      resourceType: type,
      cardPoolType: '1',
      name: name,
      time: DateTime.utc(2026, 12, 17),
      languageCode: lang,
    );

/// [name] 的合成 `resourceId`。
int _id(String name) => syntheticResourceIdForName(name);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_item_image_');
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  /// 建立使用 [fetcher] 的容器。
  ProviderContainer build(_FakeSpFetcher fetcher) {
    final mockClient = MockClient((_) async => http.Response.bytes(_png, 200));
    return ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
        itemImageIndexStorageProvider.overrideWithValue(
          ItemImageIndexStorage(tempDir),
        ),
        itemImageCacheDirProvider.overrideWithValue(tempDir),
        itemImageFetcherProvider.overrideWithValue(fetcher),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(client: mockClient, cancel: () {}),
        ),
      ],
    );
  }

  /// 以 [records] 建一個帳號並跑一次抓圖，回傳容器。
  Future<ProviderContainer> run(
    _FakeSpFetcher fetcher,
    List<GachaRecord> records,
  ) async {
    final container = build(fetcher);
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    await container.read(itemImageIndexProvider.notifier).waitForLoad();
    repo.debugSeedAccount(
      BannerStorage(
        playerId: '123456789',
        languageCode: records.first.languageCode,
        lastUpdated: DateTime.utc(2026),
        banners: {'1': records},
      ),
    );
    await repo.debugRunItemImagesOnly();
    return container;
  }

  /// 讀 [container] 裡 [name] 的索引條目。
  ItemImageEntry? entryOf(ProviderContainer container, String name) =>
      container.read(itemImageIndexProvider).lookupImage(_id(name));

  test(
    'en "Firtho" and zh-Hant "法索" each get an entry with the same sourceId',
    () async {
      final c = await run(_FakeSpFetcher(), [
        _rec('Firtho', 'Character', 'en', level: 4),
        _rec('法索', '角色', 'zh-Hant', level: 4),
      ]);
      for (final name in ['Firtho', '法索']) {
        final e = entryOf(c, name)!;
        expect(e.sourceId, 11041003, reason: name);
        expect(e.kind, kItemKindCharacter, reason: name);
        expect(e.hasIcon, isTrue, reason: name);
        expect(
          itemIconCacheFile(
            baseDir: tempDir,
            resourceId: _id(name),
            url: e.iconUrl!,
          ).existsSync(),
          isTrue,
          reason: name,
        );
      }
    },
  );

  test('en "Cinderella" matches Ashley through the title', () async {
    final c = await run(_FakeSpFetcher(), [
      _rec('Cinderella', 'Character', 'en'),
    ]);
    final e = entryOf(c, 'Cinderella')!;
    expect(e.sourceId, 11051501);
    expect(e.detailByLang['en']!.title, 'Cinderella');
  });

  test('each sourceId page is fetched once', () async {
    final fetcher = _FakeSpFetcher();
    final c = await run(fetcher, [
      _rec('Ashley', 'Character', 'en'),
      _rec('厄什栗', '角色', 'zh-Hant'),
    ]);
    expect(fetcher.pageCalls, [11051501]);
    expect(entryOf(c, 'Ashley')!.detailByLang.keys, ['en']);
    expect(entryOf(c, '厄什栗')!.detailByLang.keys, ['zh-Hant']);
    expect(entryOf(c, '厄什栗')!.detailByLang['zh-Hant']!.tags, [
      '燃燒',
      '兇手',
      '戰技輸出',
    ]);
  });

  test('"The Lucidity Mystery" is ambiguous → noImage, no page', () async {
    final fetcher = _FakeSpFetcher();
    final c = await run(fetcher, [
      _rec('The Lucidity Mystery', 'Motive', 'en'),
    ]);
    final e = entryOf(c, 'The Lucidity Mystery')!;
    expect(e.noImage, isTrue);
    expect(e.sourceId, isNull);
    expect(fetcher.pageCalls, isEmpty);
  });

  test(
    'one name resolving to different sourceIds across languages is unmatched',
    () async {
      SpItem twin(int id, String type) => (
        id: id,
        name: 'Twin',
        typeKey: '角色',
        typeName: type,
        rarity: 5,
        iconUrl: 'https://sp.csxylic.com/icons/$id.webp',
      );
      final fetcher = _FakeSpFetcher(
        items: {
          'en': [twin(11050001, 'Character')],
          'zh-Hant': [twin(11050002, '角色')],
        },
      );
      final c = await run(fetcher, [
        _rec('Twin', 'Character', 'en'),
        _rec('Twin', '角色', 'zh-Hant'),
      ]);
      final e = entryOf(c, 'Twin')!;
      expect(e.noImage, isTrue);
      expect(e.sourceId, isNull);
      expect(fetcher.pageCalls, isEmpty);
    },
  );

  test('a later cross-language conflict clears the earlier match', () async {
    SpItem twin(int id, String type) => (
      id: id,
      name: 'Twin',
      typeKey: '角色',
      typeName: type,
      rarity: 5,
      iconUrl: 'https://sp.csxylic.com/icons/$id.webp',
    );
    final fetcher = _FakeSpFetcher(
      items: {
        'en': [twin(11050001, 'Character')],
        'zh-Hant': [twin(11050002, '角色')],
      },
      pages: {11050001: spFixture('character_1501.html')},
    );
    final first = await run(fetcher, [_rec('Twin', 'Character', 'en')]);
    expect(entryOf(first, 'Twin')!.sourceId, 11050001);
    expect(entryOf(first, 'Twin')!.detailByLang, isNotEmpty);

    final c = await run(fetcher, [
      _rec('Twin', 'Character', 'en'),
      _rec('Twin', '角色', 'zh-Hant'),
    ]);
    final e = entryOf(c, 'Twin')!;
    expect(e.sourceId, isNull);
    expect(e.kind, isNull);
    expect(e.noImage, isTrue);
    expect(e.detailByLang, isEmpty);
  });

  test(
    'missing item lists leave every record as noImage without throwing',
    () async {
      final fetcher = _FakeSpFetcher(items: const {});
      final c = await run(fetcher, [
        _rec('Firtho', 'Character', 'en'),
        _rec('法索', '角色', 'zh-Hant'),
      ]);
      expect(entryOf(c, 'Firtho')!.noImage, isTrue);
      expect(entryOf(c, '法索')!.noImage, isTrue);
      expect(fetcher.pageCalls, isEmpty);
    },
  );

  group('unmatched records refresh a stale catalog', () {
    /// 把抓取時間為 [age] 以前、只有 Firtho 的 en 目錄寫到磁碟。
    Future<void> seedCatalog(Duration age) => LangCatalogStorage(tempDir).save(
      LangCatalog(
        lang: 'en',
        fetchedAt: DateTime.now().toUtc().subtract(age),
        byId: const {
          11041003: (
            name: 'Firtho',
            kind: kItemKindCharacter,
            typeName: 'Character',
            iconUrl: 'https://sp.csxylic.com/icons/1003.webp',
          ),
        },
      ),
    );

    test('older than a day → refetched once and matched', () async {
      await seedCatalog(const Duration(hours: 25));
      final fetcher = _FakeSpFetcher();
      final c = await run(fetcher, [_rec('Ashley', 'Character', 'en')]);
      expect(fetcher.itemCalls, ['en']);
      expect(entryOf(c, 'Ashley')!.sourceId, 11051501);
    });

    test('fresher than a day → not refetched', () async {
      await seedCatalog(const Duration(hours: 1));
      final fetcher = _FakeSpFetcher();
      final c = await run(fetcher, [_rec('Ashley', 'Character', 'en')]);
      expect(fetcher.itemCalls, isEmpty);
      expect(entryOf(c, 'Ashley')!.noImage, isTrue);
    });
  });

  test(
    'a missing page still writes the icon and retries the page next time',
    () async {
      final fetcher = _FakeSpFetcher(pages: const {});
      final c = await run(fetcher, [_rec('Firtho', 'Character', 'en')]);
      final e = entryOf(c, 'Firtho')!;
      expect(e.hasIcon, isTrue);
      expect(e.detailByLang, isEmpty);
      expect(fetcher.pageCalls, [11041003]);

      await c.read(gachaRepositoryProvider.notifier).debugRunItemImagesOnly();
      expect(fetcher.pageCalls, [11041003, 11041003]);
    },
  );

  test('forceDetailRefetch refetches an existing detail', () async {
    final fetcher = _FakeSpFetcher();
    final c = await run(fetcher, [_rec('Firtho', 'Character', 'en')]);
    expect(entryOf(c, 'Firtho')!.detailByLang.keys, ['en']);
    final repo = c.read(gachaRepositoryProvider.notifier);

    await repo.debugRunItemImagesOnly();
    expect(fetcher.pageCalls, [11041003]); // 已有詳情，不重抓

    await repo.debugRunItemImagesOnly(forceDetailRefetch: true);
    expect(fetcher.pageCalls, [11041003, 11041003]);
  });

  test('forceDetailRefetch also refetches a fresh catalog', () async {
    final fetcher = _FakeSpFetcher();
    final c = await run(fetcher, [_rec('Firtho', 'Character', 'en')]);
    expect(fetcher.itemCalls, ['en']);
    await c
        .read(gachaRepositoryProvider.notifier)
        .debugRunItemImagesOnly(forceDetailRefetch: true);
    expect(fetcher.itemCalls, ['en', 'en']);
  });

  test(
    'forceDetailRefetch keeps the cached catalog when the site is down',
    () async {
      final fetcher = _FakeSpFetcher();
      final c = await run(fetcher, [_rec('Firtho', 'Character', 'en')]);
      fetcher.items.remove('en');
      await c
          .read(gachaRepositoryProvider.notifier)
          .debugRunItemImagesOnly(forceDetailRefetch: true);
      expect(entryOf(c, 'Firtho')!.sourceId, 11041003);
      expect(entryOf(c, 'Firtho')!.hasIcon, isTrue);
    },
  );

  test('forceRefetchAllItemImages refetches the catalog too', () async {
    final fetcher = _FakeSpFetcher();
    final c = await run(fetcher, [_rec('Firtho', 'Character', 'en')]);
    final repo = c.read(gachaRepositoryProvider.notifier)
      // 測試入口只跑補圖、不收尾進度；先清掉，否則強制重抓會當作有工作在跑而略過。
      ..clearProgress();
    await repo.forceRefetchAllItemImages();
    expect(fetcher.itemCalls, ['en', 'en']);
    expect(entryOf(c, 'Firtho')!.sourceId, 11041003);
  });

  test('progress counts distinct sourceIds, then icons to download', () async {
    final fetcher = _FakeSpFetcher();
    final container = build(fetcher);
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    repo.debugSeedAccount(
      BannerStorage(
        playerId: '123456789',
        languageCode: 'en',
        lastUpdated: DateTime.utc(2026),
        banners: {
          '1': [
            _rec('Ashley', 'Character', 'en'),
            _rec('Cinderella', 'Character', 'en'),
            _rec('The Cinderella Mystery', 'Motive', 'en'),
            _rec('The Lucidity Mystery', 'Motive', 'en'),
          ],
        },
      ),
    );
    final seen = <(ItemImagePhase, int)>[];
    container.listen(gachaRepositoryProvider, (prev, next) {
      final p = next.progress;
      if (p is FetchingItemImages) seen.add((p.phase, p.totalCount));
    });

    await repo.debugRunItemImagesOnly();

    // Ashley 與 Cinderella 共用 11051501，加上動機 12052002 → 2 個詳情頁。
    final checking = [
      for (final e in seen)
        if (e.$1 == ItemImagePhase.checking) e.$2,
    ];
    expect(checking, isNotEmpty);
    expect(checking, everyElement(2));
    // 3 筆對到的紀錄各有自己的 icon 檔。
    final downloading = [
      for (final e in seen)
        if (e.$1 == ItemImagePhase.downloading) e.$2,
    ];
    expect(downloading, isNotEmpty);
    expect(downloading, everyElement(3));
  });

  test('rejected incompatible v1 import does not fetch images', () async {
    final fetcher = _FakeSpFetcher();
    final container = build(fetcher);
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    await container.read(itemImageIndexProvider.notifier).waitForLoad();

    final legacyBundle = jsonEncode({
      'schema': 'legacy-export-v1',
      'accounts': [
        {
          'uid': '123456789',
          'records': [
            {'gacha_type': '301', 'item_id': '10000002', 'rank_type': '5'},
          ],
        },
      ],
    });

    final result = await repo.importAccountsAndFetchItemImages(legacyBundle);

    expect(result.successAccounts, 0);
    expect(container.read(itemImageIndexProvider).items, isEmpty);
    expect(fetcher.itemCalls, isEmpty);
  });

  test('pruneStaleLangs drops languages no record uses', () async {
    await ItemImageIndexStorage(tempDir).save(
      ItemImageIndex(
        items: {
          _id('法索'): const ItemImageEntry(
            iconUrl: 'https://sp.csxylic.com/icons/1003.webp',
            noImage: false,
            permanentNoImage: false,
            kind: kItemKindCharacter,
            sourceId: 11041003,
            detailByLang: {
              'zh-Hant': ItemDetailL10n(
                title: '',
                tags: [],
                intro: 'A',
                gallery: [],
              ),
              'en': ItemDetailL10n(
                title: '',
                tags: [],
                intro: 'B',
                gallery: [],
              ),
            },
          ),
        },
      ),
    );
    final container = build(_FakeSpFetcher());
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    await container.read(itemImageIndexProvider.notifier).waitForLoad();
    repo.debugSeedAccount(
      BannerStorage(
        playerId: '123456789',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026),
        banners: {
          '1': [_rec('法索', '角色', 'zh-Hant', level: 4)],
        },
      ),
    );

    await repo.debugRunItemImagesOnly(
      forceDetailRefetch: true,
      pruneStaleLangs: true,
    );

    final e = entryOf(container, '法索')!;
    expect(e.detailByLang.containsKey('en'), isFalse);
    expect(e.detailByLang.containsKey('zh-Hant'), isTrue);
  });

  test('refreshAllItemDetails refetches without wiping icons', () async {
    const iconUrl = 'https://sp.csxylic.com/icons/1003.webp';
    final iconFile = itemIconCacheFile(
      baseDir: tempDir,
      resourceId: _id('Firtho'),
      url: iconUrl,
    );
    await iconFile.writeAsBytes(_png);
    await ItemImageIndexStorage(tempDir).save(
      ItemImageIndex(
        items: {
          _id('Firtho'): const ItemImageEntry(
            iconUrl: iconUrl,
            noImage: false,
            permanentNoImage: false,
            kind: kItemKindCharacter,
            sourceId: 11041003,
            detailByLang: {
              'en': ItemDetailL10n(
                title: '',
                tags: [],
                intro: 'old',
                gallery: [],
              ),
            },
          ),
        },
      ),
    );
    final fetcher = _FakeSpFetcher();
    final container = build(fetcher);
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    await container.read(itemImageIndexProvider.notifier).waitForLoad();
    repo.debugSeedAccount(
      BannerStorage(
        playerId: '123456789',
        languageCode: 'en',
        lastUpdated: DateTime.utc(2026),
        banners: {
          '1': [_rec('Firtho', 'Character', 'en', level: 4)],
        },
      ),
    );

    await repo.refreshAllItemDetails();

    expect(fetcher.pageCalls, [11041003]);
    expect(
      entryOf(container, 'Firtho')!.detailByLang['en']!.intro,
      isNot('old'),
    );
    expect(iconFile.existsSync(), isTrue);
    final prog = container.read(gachaRepositoryProvider).progress;
    expect(prog, isA<UpdateCompleted>());
    expect((prog as UpdateCompleted).itemDetailsRefreshed, 1);
  });
}
