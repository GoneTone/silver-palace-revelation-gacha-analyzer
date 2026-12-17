import 'dart:convert';
import 'dart:io';

import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';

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
