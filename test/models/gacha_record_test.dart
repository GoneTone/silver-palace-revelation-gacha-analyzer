import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';

/// 測試輔助：只指定 [level] 的紀錄，其餘欄位固定。
GachaRecord _at(int level) => GachaRecord(
  level: level,
  resourceType: '角色',
  cardPoolType: '2001',
  name: 'x',
  time: DateTime(2026),
);

void main() {
  test('serverWallTimeToUtc subtracts the server offset', () {
    expect(
      serverWallTimeToUtc(DateTime(2026, 12, 16, 7), const Duration(hours: -5)),
      DateTime.utc(2026, 12, 16, 12),
    );
    expect(
      serverWallTimeToUtc(DateTime(2026, 12, 16, 20), const Duration(hours: 8)),
      DateTime.utc(2026, 12, 16, 12),
    );
  });

  group('parseGachaTime / formatGachaTime', () {
    test('parse "YYYY-MM-DD HH:mm:ss" → DateTime（本地時間語意）', () {
      final t = parseGachaTime('2026-05-21 11:03:18');
      expect(t, DateTime(2026, 5, 21, 11, 3, 18));
    });

    test('format DateTime → "YYYY-MM-DD HH:mm:ss" 補零', () {
      final s = formatGachaTime(DateTime(2026, 2, 7, 16, 19, 41));
      expect(s, '2026-02-07 16:19:41');
    });

    test('format 個位數月日時分秒皆補零', () {
      final s = formatGachaTime(DateTime(2026, 1, 2, 3, 4, 5));
      expect(s, '2026-01-02 03:04:05');
    });

    test('parse → format roundtrip', () {
      const raw = '2026-05-21 10:39:03';
      expect(formatGachaTime(parseGachaTime(raw)), raw);
    });
  });

  group('GachaRecord.fromApiJson', () {
    test('fromApiJson logs a warning for a level outside 0..4', () {
      final logs = <LogRecord>[];
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);

      final r = GachaRecord.fromApiJson(
        {
          'item_name': '法索',
          'item_type_name': '角色',
          'date': '2026-12-15 11:01:12',
          'level': 7,
        },
        cardPoolType: '2001',
        languageCode: 'zh-Hant',
      );

      expect(r.level, 7);
      expect(
        logs.where(
          (e) => e.level == Level.WARNING && e.message.contains('level=7'),
        ),
        hasLength(1),
      );
    });

    test('fromApiJson reads a Silver Palace log_data row', () {
      final r = GachaRecord.fromApiJson(
        {
          'pool_type_name': '限時劇目',
          'item_name': '法索',
          'item_type_name': '角色',
          'date': '2026-12-15 11:01:12',
          'level': 2,
        },
        cardPoolType: '2001',
        languageCode: 'zh-Hant',
      );
      expect(r.name, '法索');
      expect(r.resourceType, '角色');
      expect(r.cardPoolType, '2001');
      expect(r.languageCode, 'zh-Hant');
      expect(r.time, DateTime(2026, 12, 15, 11, 1, 12));
      expect([r.level, r.qualityLevel, r.isUp], [2, 4, true]);
      expect(r.resourceId, syntheticResourceIdForName('法索'));
    });

    test('cardPoolType 以呼叫端傳入值為準（不讀 pool_type_name）', () {
      final r = GachaRecord.fromApiJson(
        {
          'pool_type_name': '固定劇目',
          'item_name': '阿芙',
          'item_type_name': '角色',
          'date': '2026-12-14 13:19:51',
          'level': 1,
        },
        cardPoolType: '1001',
        languageCode: 'ja',
      );
      expect(r.cardPoolType, '1001');
      expect(r.languageCode, 'ja');
    });
  });

  group('level', () {
    test('level maps to rarity and rate-up', () {
      expect(
        [for (var l = 0; l <= 4; l++) _at(l).qualityLevel],
        [3, 4, 4, 5, 5],
      );
      expect(
        [for (var l = 0; l <= 4; l++) _at(l).isUp],
        [false, false, true, false, true],
      );
    });

    test('unknown level falls back to three-star without rate-up', () {
      expect([_at(7).qualityLevel, _at(7).isUp], [3, false]);
    });
  });

  group('GachaRecord 存檔序列化', () {
    test('storage round trip keeps level and drops resource_id', () {
      final original = GachaRecord(
        level: 4,
        resourceType: '角色',
        cardPoolType: '2001',
        name: '法索',
        time: DateTime(2026, 12, 15, 11, 1, 12),
        languageCode: 'zh-Hant',
      );
      final json = original.toStorageJson();
      expect(json, {
        'level': 4,
        'resource_type': '角色',
        'card_pool_type': '2001',
        'name': '法索',
        'time': '2026-12-15 11:01:12',
        'language_code': 'zh-Hant',
      });
      final restored = GachaRecord.fromStorageJson(json);
      expect(restored.level, 4);
      expect(restored.resourceType, original.resourceType);
      expect(restored.cardPoolType, original.cardPoolType);
      expect(restored.name, original.name);
      expect(restored.time, original.time);
      expect(restored.languageCode, 'zh-Hant');
    });

    test('fromStorageJson rejects a record without level', () {
      expect(
        () => GachaRecord.fromStorageJson({
          'resource_id': 1211,
          'quality_level': 5,
          'resource_type': '角色',
          'card_pool_type': '1',
          'name': 'x',
          'count': 1,
          'time': '2026-12-15 11:01:12',
          'language_code': 'zh-Hant',
        }),
        throwsA(anything),
      );
    });

    test('fromStorageJson 缺 language_code 或為空字串時用 fallbackLanguageCode', () {
      final json = _at(0).toStorageJson()..remove('language_code');
      expect(
        GachaRecord.fromStorageJson(
          json,
          fallbackLanguageCode: 'en',
        ).languageCode,
        'en',
      );
      json['language_code'] = '';
      expect(
        GachaRecord.fromStorageJson(
          json,
          fallbackLanguageCode: 'en',
        ).languageCode,
        'en',
      );
    });

    test('copyWith 換名稱時 resourceId 跟著新名稱', () {
      final r = _at(3).copyWith(name: 'Faso', languageCode: 'en');
      expect(r.name, 'Faso');
      expect(r.languageCode, 'en');
      expect(r.level, 3);
      expect(r.resourceId, syntheticResourceIdForName('Faso'));
    });
  });

  group('syntheticResourceIdForName', () {
    test('同名決定性且為負', () {
      final a = syntheticResourceIdForName('Camellya');
      final b = syntheticResourceIdForName('Camellya');
      expect(a, b);
      expect(a, isNegative);
    });

    test('不同名得不同 id', () {
      expect(
        syntheticResourceIdForName('Camellya'),
        isNot(syntheticResourceIdForName('Jinhsi')),
      );
    });
  });
}
