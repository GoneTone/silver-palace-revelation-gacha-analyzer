import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_service.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';

/// 不連網的抓取器：回固定的物品清單與稱號，並記錄呼叫次數。
class _FakeFetcher extends ItemImageFetcher {
  /// 建立 [_FakeFetcher]；[items]／[titles] 為 null 時模擬抓取失敗。
  _FakeFetcher({
    this.items = _ashley,
    this.titles = const {'Cinderella': 1501},
  });

  /// 預設物品清單：只有 Ashley。
  static const _ashley = <SpItem>[
    (
      id: 11051501,
      name: 'Ashley',
      typeKey: '角色',
      typeName: 'Character',
      rarity: 5,
      iconUrl: 'https://sp.csxylic.com/icons/a.webp',
    ),
  ];

  /// 要回的物品清單。
  final List<SpItem>? items;

  /// 要回的稱號表。
  final Map<String, int>? titles;

  /// `fetchItems` 被呼叫的次數。
  int itemCalls = 0;

  @override
  Future<List<SpItem>?> fetchItems({
    required String lang,
    required http.Client client,
  }) async {
    itemCalls++;
    return items;
  }

  @override
  Future<Map<String, int>?> fetchCharacterTitles({
    required String lang,
    required http.Client client,
  }) async => titles;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('langsvc'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// 建立使用 [fetcher] 的服務；用戶端不會被真的呼叫。
  LangCatalogService service(_FakeFetcher fetcher) => LangCatalogService(
    storage: LangCatalogStorage(dir),
    fetcher: fetcher,
    clientFactory: () => MockClient((_) async => http.Response('', 404)),
  );

  /// 把抓取時間為 [age] 以前的 en 目錄寫到磁碟。
  Future<void> seedDisk(Duration age) => LangCatalogStorage(dir).save(
    LangCatalog(
      lang: 'en',
      fetchedAt: DateTime.now().toUtc().subtract(age),
      byId: const {
        1: (name: 'Old', kind: kItemKindCharacter, typeName: '', iconUrl: ''),
      },
    ),
  );

  test(
    'miss => fetch + persist; second call hits disk, no extra fetch',
    () async {
      final f1 = _FakeFetcher();
      final c1 = await service(f1).ensure('en');
      expect(c1.byId[11051501]!.name, 'Ashley');
      expect(c1.titleIds, {'Cinderella': 11051501});
      expect(f1.itemCalls, 1);

      final f2 = _FakeFetcher();
      final c2 = await service(f2).ensure('en');
      expect(c2.byId[11051501]!.name, 'Ashley');
      expect(c2.match('Cinderella', 'Character')!.viaTitle, isTrue);
      expect(f2.itemCalls, 0);
    },
  );

  test('memo serves repeat calls on the same instance', () async {
    final f = _FakeFetcher();
    final svc = service(f);
    await svc.ensure('en');
    await svc.ensure('en');
    expect(f.itemCalls, 1);
  });

  test('forceRefresh refetches and overwrites', () async {
    await seedDisk(const Duration(hours: 1));
    final f = _FakeFetcher();
    final c = await service(f).ensure('en', forceRefresh: true);
    expect(f.itemCalls, 1);
    expect(c.byId.containsKey(11051501), isTrue);
    expect((await LangCatalogStorage(dir).load('en'))!.byId.keys, [11051501]);
  });

  test('refreshIfStale refetches a catalog older than a day', () async {
    await seedDisk(const Duration(hours: 25));
    final f = _FakeFetcher();
    final c = await service(f).refreshIfStale('en');
    expect(f.itemCalls, 1);
    expect(c.byId.containsKey(11051501), isTrue);
  });

  test('refreshIfStale keeps a fresh catalog', () async {
    await seedDisk(const Duration(hours: 1));
    final f = _FakeFetcher();
    final c = await service(f).refreshIfStale('en');
    expect(f.itemCalls, 0);
    expect(c.byId.keys, [1]);
  });

  test('ensure throws when the item list is unavailable', () async {
    expect(
      () => service(_FakeFetcher(items: null)).ensure('en'),
      throwsStateError,
    );
  });

  test('missing titles still build a catalog', () async {
    final c = await service(_FakeFetcher(titles: null)).ensure('en');
    expect(c.byId.containsKey(11051501), isTrue);
    expect(c.titleIds, isEmpty);
  });

  test('a catalog without titles counts as stale and refetches on the next '
      'miss', () async {
    final fetcher = _FakeFetcher(titles: null);
    final svc = service(fetcher);
    await svc.ensure('en');
    await svc.refreshIfStale('en');
    expect(fetcher.itemCalls, 2);
  });
}
