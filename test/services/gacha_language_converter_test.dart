import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_language_converter.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';

import '../helpers/sp_fixtures.dart';

/// 建立一筆指定名稱、類型與語言的紀錄。
GachaRecord rec({
  required String name,
  required String lang,
  String type = 'Character',
}) => GachaRecord(
  level: 5,
  resourceType: type,
  cardPoolType: '1',
  name: name,
  time: DateTime.utc(2026, 1, 1),
  languageCode: lang,
);

/// 把 [records] 包成單一卡池的存檔。
BannerStorage store(List<GachaRecord> records) => BannerStorage(
  playerId: '123456789',
  languageCode: 'en',
  lastUpdated: DateTime.utc(2026, 1, 1),
  banners: {'1': records},
);

/// 用網站樣本建立的英文目錄（含稱號 Cinderella → 1501）。
final enCat = spFixtureCatalog('en', titleNumbers: const {'Cinderella': 1501});

/// 用網站樣本建立的繁中目錄（含稱號 灰姑娘 → 1501）。
final zhHantCat = spFixtureCatalog(
  'zh-Hant',
  titleNumbers: const {'灰姑娘': 1501},
);

/// 只用固定目錄、沒有刷新的轉換器。
GachaLanguageConverter converter() => GachaLanguageConverter(
  ensureCatalog: (l) async => {'en': enCat, 'zh-Hant': zhHantCat}[l]!,
);

void main() {
  test('converts names and types through the site id', () async {
    final out = await converter().convert(
      store([rec(name: 'Firtho', lang: 'en')]),
      'zh-Hant',
    );
    final r = out.data.banners['1']!.single;
    expect(r.name, '法索');
    expect(r.resourceType, '角色');
    expect(r.languageCode, 'zh-Hant');
    expect(r.resourceId, syntheticResourceIdForName('法索'));
    expect(out.result.converted, 1);
    expect(out.result.backfilledId, 0);
  });

  test(
    'rewrites a title-matched record to the real name even in the same language',
    () async {
      final same = await converter().convert(
        store([rec(name: 'Cinderella', lang: 'en')]),
        'en',
      );
      expect(same.data.banners['1']!.single.name, 'Ashley');
      expect(same.result.converted, 1);
      expect(same.result.backfilledId, 1);

      final other = await converter().convert(
        store([rec(name: 'Cinderella', lang: 'en')]),
        'zh-Hant',
      );
      final r = other.data.banners['1']!.single;
      expect(r.name, '厄什栗');
      expect(r.resourceType, '角色');
      expect(r.languageCode, 'zh-Hant');
    },
  );

  test(
    'leaves same-language name-matched records untouched and uncounted',
    () async {
      final original = rec(name: '法索', lang: 'zh-Hant', type: '角色');
      final out = await converter().convert(store([original]), 'zh-Hant');
      expect(out.data.banners['1']!.single, same(original));
      expect(out.result.total, 1);
      expect(out.result.converted, 0);
      expect(out.result.unresolved, 0);
    },
  );

  test('leaves unmatched and ambiguous records untouched', () async {
    final ambiguous = rec(
      name: 'The Lucidity Mystery',
      lang: 'en',
      type: 'Motive',
    );
    final unknown = rec(name: 'Mystery', lang: 'en');
    final out = await converter().convert(
      store([ambiguous, unknown]),
      'zh-Hant',
    );
    final records = out.data.banners['1']!;
    expect(records[0], same(ambiguous));
    expect(records[1], same(unknown));
    expect(out.result.unresolved, 2);
    expect(out.result.converted, 0);
  });

  test('refreshes stale catalogs once when something is unresolved', () async {
    final stale = LangCatalog(
      lang: 'en',
      fetchedAt: DateTime.utc(2025),
      byId: const {},
    );
    final refreshed = <String>[];
    final conv = GachaLanguageConverter(
      ensureCatalog: (l) async => l == 'en' ? stale : zhHantCat,
      refreshCatalog: (l) async {
        refreshed.add(l);
        return l == 'en' ? enCat : zhHantCat;
      },
    );
    final out = await conv.convert(
      store([
        rec(name: 'Firtho', lang: 'en'),
        rec(name: 'Mystery', lang: 'en'),
      ]),
      'zh-Hant',
    );
    final records = out.data.banners['1']!;
    expect(records[0].name, '法索');
    expect(records[1].name, 'Mystery');
    expect(out.result.converted, 1);
    expect(out.result.unresolved, 1);
    expect(refreshed..sort(), ['en', 'zh-Hant']);
  });

  test('keeps the cached catalogs when the refresh fails', () async {
    final conv = GachaLanguageConverter(
      ensureCatalog: (l) async => {'en': enCat, 'zh-Hant': zhHantCat}[l]!,
      refreshCatalog: (l) async => throw StateError('site down'),
    );
    final out = await conv.convert(
      store([
        rec(name: 'Firtho', lang: 'en'),
        rec(name: 'Mystery', lang: 'en'),
      ]),
      'zh-Hant',
    );
    expect(out.data.banners['1']![0].name, '法索');
    expect(out.result.converted, 1);
    expect(out.result.unresolved, 1);
  });

  test('LangConvertResult sums', () {
    const a = LangConvertResult(total: 1, converted: 1);
    const b = LangConvertResult(total: 1, unresolved: 1);
    final c = a + b;
    expect(c.total, 2);
    expect(c.converted, 1);
    expect(c.unresolved, 1);
  });
}
