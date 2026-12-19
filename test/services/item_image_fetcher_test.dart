import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';

void main() {
  group('spAbsoluteUrl', () {
    test('keeps absolute and empty urls', () {
      expect(
        spAbsoluteUrl('https://cdn.example.com/a.webp'),
        'https://cdn.example.com/a.webp',
      );
      expect(spAbsoluteUrl(''), '');
    });

    test('resolves root, relative and protocol-relative paths', () {
      expect(
        spAbsoluteUrl('/icons/a.webp'),
        'https://sp.csxylic.com/icons/a.webp',
      );
      expect(
        spAbsoluteUrl('icons/a.webp'),
        'https://sp.csxylic.com/icons/a.webp',
      );
      expect(
        spAbsoluteUrl('//cdn.example.com/a.webp'),
        'https://cdn.example.com/a.webp',
      );
    });
  });

  group('ItemImageFetcher.downloadImage', () {
    test('200 OK → 回 bytes', () async {
      final bytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
      final mock = MockClient((_) async => http.Response.bytes(bytes, 200));
      final out = await ItemImageFetcher().downloadImage(
        'https://x/icon.png',
        mock,
      );
      expect(out, bytes);
    });

    test('downloads exactly the given url once', () async {
      final requested = <String>[];
      final mock = MockClient((req) async {
        requested.add(req.url.toString());
        return http.Response('<!DOCTYPE html><html></html>', 200);
      });
      await ItemImageFetcher().downloadImage(
        'https://sp.csxylic.com/icons/a.webp',
        mock,
      );
      expect(requested, ['https://sp.csxylic.com/icons/a.webp']);
    });

    test('200 但內容是 HTML（不是圖片）→ null，不寫快取', () async {
      final mock = MockClient(
        (_) async => http.Response('<!DOCTYPE html><html></html>', 200),
      );
      final out = await ItemImageFetcher().downloadImage(
        'https://x/icon.webp',
        mock,
      );
      expect(out, isNull);
    });

    test('404 → null', () async {
      final mock = MockClient((_) async => http.Response('', 404));
      final out = await ItemImageFetcher().downloadImage(
        'https://x/icon.png',
        mock,
      );
      expect(out, isNull);
    });

    test('throw → null', () async {
      final mock = MockClient(
        (_) async => throw const SocketException('refused'),
      );
      final out = await ItemImageFetcher().downloadImage(
        'https://x/icon.png',
        mock,
      );
      expect(out, isNull);
    });
  });

  group('sp.csxylic.com', () {
    test('spLangOf and appLangOfSp map the 12 languages', () {
      expect(spLangOf('zh-Hans'), 'zh');
      expect(spLangOf('zh-Hant'), 'zhtw');
      expect(spLangOf('pt'), 'pt');
      expect(spLangOf('id'), 'id');
      expect(spLangOf('en-US'), isNull);
      expect(appLangOfSp('zh'), 'zh-Hans');
      expect(appLangOfSp('zhtw'), 'zh-Hant');
      expect(appLangOfSp('pt'), 'pt');
    });

    test('spItemPageUrl builds character and motive pages', () {
      expect(
        spItemPageUrl(sourceId: 11051501, kind: kItemKindCharacter),
        'https://sp.csxylic.com/characters/1501/',
      );
      expect(
        spItemPageUrl(sourceId: 12052002, kind: kItemKindWeapon),
        'https://sp.csxylic.com/motives/12052002/',
      );
    });

    test(
      'fetchItems follows home → Base → asset-manifest and keeps only characters and motives',
      () async {
        final items = await ItemImageFetcher().fetchItems(
          lang: 'en',
          client: _spClient(),
        );
        expect(items!.map((i) => i.id), containsAll([11051501, 12052002]));
        expect(items.any((i) => i.id == 72500017), isFalse); // 启示不收
        final ashley = items.firstWhere((i) => i.id == 11051501);
        expect(ashley.name, 'Ashley');
        expect(ashley.typeKey, '角色');
        expect(ashley.typeName, 'Character');
        expect(ashley.rarity, 5);
        expect(ashley.iconUrl, startsWith('https://sp.csxylic.com/icons/'));
        final motive = items.firstWhere((i) => i.id == 12052002);
        expect(motive.typeKey, '动机');
      },
    );

    test('fetchItems maps zh-Hant to the zhtw file', () async {
      final items = await ItemImageFetcher().fetchItems(
        lang: 'zh-Hant',
        client: _spClient(),
      );
      expect(items!.firstWhere((i) => i.id == 11051501).name, '厄什栗');
    });

    test(
      'fetchItems reads data paths straight from Base when it has no asset-manifest import',
      () async {
        final seen = <String>[];
        final items = await ItemImageFetcher().fetchItems(
          lang: 'en',
          client: _spClient(
            seen: seen,
            overrides: {
              _basePath: () => _utf8Response(
                'const a={data:{items:{en:"/data/items-en.bf2730cf.json"}}};',
              ),
            },
          ),
        );
        expect(items, isNotNull);
        expect(seen, isNot(contains(_manifestPath)));
      },
    );

    test('fetchItems returns null when any discovery step fails', () async {
      final cases = <Map<String, http.Response Function()>>[
        {'/': () => http.Response('', 404)},
        {'/': () => _utf8Response('<html></html>')},
        {_basePath: () => _utf8Response('const g={};')},
        {_manifestPath: () => http.Response('', 500)},
      ];
      for (final overrides in cases) {
        final items = await ItemImageFetcher().fetchItems(
          lang: 'en',
          client: _spClient(overrides: overrides),
        );
        expect(items, isNull, reason: '$overrides');
      }
      // 資產清單裡沒有該語言的檔案。
      expect(
        await ItemImageFetcher().fetchItems(lang: 'ja', client: _spClient()),
        isNull,
      );
    });

    test(
      'fetchItems returns null when the list has no characters or motives',
      () async {
        final items = await ItemImageFetcher().fetchItems(
          lang: 'en',
          client: _spClient(
            overrides: {
              '/data/items-en.bf2730cf.json': () => _utf8Response(
                '{"items":[{"id":1,"name":"A","typeKey":"character"}]}',
              ),
            },
          ),
        );
        expect(items, isNull);
      },
    );

    test('fetchItems rediscovers once when a data file returns 404', () async {
      final seen = <String>[];
      var manifestCalls = 0;
      final fetcher = ItemImageFetcher();
      final client = _spClient(
        seen: seen,
        overrides: {
          _manifestPath: () {
            manifestCalls++;
            final js = _fixture('asset-manifest.js');
            return _utf8Response(
              manifestCalls == 1
                  ? js.replaceFirst('items-en.bf2730cf', 'items-en.stale000')
                  : js,
            );
          },
        },
      );
      expect(await fetcher.fetchItems(lang: 'en', client: client), isNotNull);
      expect(seen.where((p) => p == '/').length, 2);
      // 探索結果在同一實例內快取，不再打首頁。
      expect(await fetcher.fetchItems(lang: 'en', client: client), isNotNull);
      expect(seen.where((p) => p == '/').length, 2);
    });

    test('fetchItems returns null for an unsupported language', () async {
      final seen = <String>[];
      final items = await ItemImageFetcher().fetchItems(
        lang: 'xx',
        client: _spClient(seen: seen),
      );
      expect(items, isNull);
      expect(seen, isEmpty);
    });

    test(
      'fetchCharacterTitles maps a unique title to the character number',
      () async {
        final titles = await ItemImageFetcher().fetchCharacterTitles(
          lang: 'en',
          client: _spClient(),
        );
        expect(titles!['Cinderella'], 1501);
        expect(titles['Doctor'], 1003);
        expect(titles.containsKey('Detective'), isFalse); // 1001、1002 同稱號
        // 角色共用的元素、定位、星等不能當稱號。
        expect(titles.containsKey('5★'), isFalse);
        expect(titles.containsKey('Hero'), isFalse);
      },
    );

    test('fetchCharacterTitles finds the title wherever it sits', () async {
      String row(int id, String summary) =>
          '[0, $id, "n$id", "$summary", 5, "", "x.webp"]';
      final search =
          '{"v": "1", "m": ["characters"], "r": ['
          '${row(1501, '燃燒 · 兇手 · 5★ · 灰姑娘 · 俱焚之車')}, '
          '${row(1001, '重力 · 英雄 · 5★ · 偵探 · 劍')}, '
          '${row(1002, '重力 · 英雄 · 5★ · 偵探 · 盾')}]}';
      final titles = await ItemImageFetcher().fetchCharacterTitles(
        lang: 'en',
        client: _spClient(
          overrides: {
            '/search/index-en.e5423cc4.json': () => _utf8Response(search),
          },
        ),
      );
      expect(titles!['灰姑娘'], 1501);
      expect(titles['俱焚之車'], 1501); // 只屬於單一角色的武器名，無害
      expect(titles.containsKey('偵探'), isFalse);
      expect(titles.containsKey('燃燒'), isTrue); // 此資料裡只有 1501 是燃燒
      expect(titles.containsKey('5★'), isFalse);
      expect(titles.containsKey('英雄'), isFalse);
    });

    test('fetchItemPage returns the page html and null on non-2xx', () async {
      final fetcher = ItemImageFetcher();
      final html = await fetcher.fetchItemPage(
        sourceId: 11051501,
        kind: kItemKindCharacter,
        client: _spClient(),
      );
      expect(html, contains('char-stage-name'));
      expect(
        await fetcher.fetchItemPage(
          sourceId: 12099999,
          kind: kItemKindWeapon,
          client: _spClient(),
        ),
        isNull,
      );
    });
  });
}

/// 首頁指向的 Base 腳本路徑（與 `home.html` 樣本一致）。
const _basePath =
    '/_astro/Base.astro_astro_type_script_index_0_lang.Ds7Vg51T.js';

/// Base 腳本匯入的資產清單路徑（與 `base.js` 樣本一致）。
const _manifestPath = '/_astro/asset-manifest.sCZM771B.js';

/// 讀 `test/fixtures/sp/` 的樣本檔。
String _fixture(String name) =>
    File('test/fixtures/sp/$name').readAsStringSync();

/// 以 UTF-8 編碼回 200 的回應（樣本含中文，不能用預設的 latin1）。
http.Response _utf8Response(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'text/plain; charset=utf-8'},
);

/// 依路徑回 `test/fixtures/sp/` 樣本的 sp.csxylic.com MockClient；[overrides] 改寫
/// 特定路徑的回應，[seen] 記錄請求過的路徑，其餘路徑回 404。
http.Client _spClient({
  Map<String, http.Response Function()> overrides = const {},
  List<String>? seen,
}) => MockClient((req) async {
  final path = req.url.path;
  seen?.add(path);
  final override = overrides[path];
  if (override != null) return override();
  final file = switch (path) {
    '/' => 'home.html',
    _basePath => 'base.js',
    _manifestPath => 'asset-manifest.js',
    '/data/items-en.bf2730cf.json' => 'items-en.json',
    '/data/items-zhtw.274a24e6.json' => 'items-zhtw.json',
    '/search/index-en.e5423cc4.json' => 'search-en.json',
    '/characters/1501/' => 'character_1501.html',
    '/motives/12052002/' => 'motive_12052002.html',
    _ => null,
  };
  if (file == null) return http.Response('', 404);
  return _utf8Response(_fixture(file));
});
