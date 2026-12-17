import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';

/// 從 `test/fixtures/sp/` 的物品清單樣本讀出角色與動機（與 `fetchItems` 的篩選相同）。
List<SpItem> _spItems(String file) {
  final json =
      jsonDecode(File('test/fixtures/sp/$file').readAsStringSync())
          as Map<String, dynamic>;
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

void main() {
  final en = LangCatalog.fromSp(
    lang: 'en',
    fetchedAt: DateTime.utc(2026, 12, 17),
    items: _spItems('items-en.json'),
    titleNumbers: const {'Cinderella': 1501, 'Doctor': 1003, 'Nobody': 1999},
  );
  final zhHant = LangCatalog.fromSp(
    lang: 'zh-Hant',
    fetchedAt: DateTime.utc(2026, 12, 17),
    items: _spItems('items-zhtw.json'),
    titleNumbers: const {},
  );

  test('fromSp maps typeKey to kind and title numbers to item ids', () {
    expect(en.byId[11051501]!.kind, kItemKindCharacter);
    expect(en.byId[12052002]!.kind, kItemKindWeapon);
    expect(en.byId[12052002]!.typeName, 'Motive');
    expect(en.byId[11051501]!.iconUrl, startsWith('https://sp.csxylic.com/'));
    expect(en.titleIds, {'Cinderella': 11051501, 'Doctor': 11041003});
  });

  test('matches by name within characters and motives', () {
    expect(en.match('Firtho', 'Character'), (
      id: 11041003,
      kind: kItemKindCharacter,
      viaTitle: false,
    ));
    expect(en.match('The Cinderella Mystery', 'Motive')!.id, 12052002);
    expect(zhHant.match('厄什栗', '角色')!.id, 11051501);
  });

  test('ignores non-gacha types with the same name', () {
    // 启示「Cinderella」不在目錄裡，所以 "Cinderella" 走稱號。
    expect(en.match('Cinderella', 'Character'), (
      id: 11051501,
      kind: kItemKindCharacter,
      viaTitle: true,
    ));
  });

  test('falls back to the title when the name misses', () {
    expect(en.match('Cinderella', 'Characters'), (
      id: 11051501,
      kind: kItemKindCharacter,
      viaTitle: true,
    ));
    expect(en.match('Doctor', '')!.id, 11041003);
  });

  test('uses typeName only to break ties', () {
    final c = LangCatalog(
      lang: 'en',
      fetchedAt: DateTime.utc(2026),
      byId: {
        1: (
          name: 'X',
          kind: kItemKindCharacter,
          typeName: 'Character',
          iconUrl: '',
        ),
        2: (name: 'X', kind: kItemKindWeapon, typeName: 'Motive', iconUrl: ''),
        3: (name: 'Y', kind: kItemKindWeapon, typeName: 'Motive', iconUrl: ''),
      },
    );
    expect(c.match('X', 'Motive'), (
      id: 2,
      kind: kItemKindWeapon,
      viaTitle: false,
    ));
    expect(c.match('X', 'Unknown'), isNull);
    // 只有一個同名項目時，類型字串不同也照樣命中。
    expect(c.match('Y', 'Motif')!.id, 3);
  });

  test('returns null for ambiguous names', () {
    expect(en.match('The Lucidity Mystery', 'Motive'), isNull);
    expect(zhHant.match('偵探', '角色'), isNull);
  });

  test('returns null for unknown names', () {
    expect(en.match('Nobody Here', 'Character'), isNull);
    expect(en.match('', 'Character'), isNull);
  });

  test('round-trips through json', () {
    final back = LangCatalog.fromJson(
      jsonDecode(jsonEncode(en.toJson())) as Map<String, dynamic>,
    );
    expect(back.lang, 'en');
    expect(back.fetchedAt, en.fetchedAt);
    expect(back.byId, en.byId);
    expect(back.titleIds, en.titleIds);
    expect(back.match('Cinderella', 'Character')!.viaTitle, isTrue);
  });
}
