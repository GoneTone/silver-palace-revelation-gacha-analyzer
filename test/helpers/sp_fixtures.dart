import 'dart:convert';
import 'dart:io';

import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';

/// 讀 `test/fixtures/sp/` 的網站樣本檔。
String spFixture(String name) =>
    File('test/fixtures/sp/$name').readAsStringSync();

/// 從物品清單樣本（`items-en.json`、`items-zhtw.json`）讀出角色與動機，
/// 篩選方式與 [ItemImageFetcher.fetchItems] 相同。
List<SpItem> spFixtureItems(String file) {
  final json = jsonDecode(spFixture(file)) as Map<String, dynamic>;
  return [
    for (final e in (json['items'] as List).cast<Map<String, dynamic>>())
      if (e['typeKey'] == '角色' || e['typeKey'] == '动机')
        (
          id: e['id'] as int,
          name: e['name'] as String,
          typeKey: e['typeKey'] as String,
          typeName: e['typeName'] as String,
          rarity: e['rarity'] as int,
          iconUrl: '$kSpBaseUrl${e['icon']}',
        ),
  ];
}

/// 用物品清單樣本建立 [lang]（`en` 或 `zh-Hant`）的目錄；[titleNumbers] 是
/// 稱號 → 4 位數角色編號。
LangCatalog spFixtureCatalog(
  String lang, {
  Map<String, int> titleNumbers = const {},
}) => LangCatalog.fromSp(
  lang: lang,
  fetchedAt: DateTime.utc(2026),
  items: spFixtureItems(lang == 'en' ? 'items-en.json' : 'items-zhtw.json'),
  titleNumbers: titleNumbers,
);
