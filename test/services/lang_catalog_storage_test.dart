import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('langcat'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('save/load round-trip', () async {
    final storage = LangCatalogStorage(dir);
    final c = LangCatalog(
      lang: 'ja',
      fetchedAt: DateTime.utc(2026, 6, 16),
      byId: {
        1304: (name: '今汐', kind: kItemKindCharacter, typeName: '', iconUrl: ''),
      },
    );
    await storage.save(c);
    final loaded = await storage.load('ja');
    expect(loaded, isNotNull);
    expect(loaded!.byId[1304]!.name, '今汐');
    expect(loaded.byId[1304]!.kind, kItemKindCharacter);
    expect(loaded.match('今汐', '')?.id, 1304);
  });

  test('load missing returns null', () async {
    expect(await LangCatalogStorage(dir).load('ko'), isNull);
  });

  test('load corrupt returns null', () async {
    File('${dir.path}/lang_catalog/fr.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{ not json');
    expect(await LangCatalogStorage(dir).load('fr'), isNull);
  });
}
