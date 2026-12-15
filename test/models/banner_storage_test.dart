import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import '../helpers/gacha_record_helpers.dart';

/// 以 [id] 產生名稱的五星紀錄（名稱即識別）。
GachaRecord _r(int id) => GachaRecord(
  level: 3,
  resourceType: '角色',
  cardPoolType: '1',
  name: itemNameForId(id),
  time: DateTime(2026, 5, 21, 10, 39, 3),
);

/// 同 [_r]，另指定秒數讓每筆時間不同。
GachaRecord _rt(int id, int sec) => GachaRecord(
  level: 3,
  resourceType: '角色',
  cardPoolType: '1',
  name: itemNameForId(id),
  time: DateTime(2026, 5, 21, 10, 39, sec),
);

void main() {
  test('toJson 落 player_id / language_code / 各卡池 key', () {
    final storage = BannerStorage(
      playerId: '701000000',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 5, 21, 3, 30),
      banners: {
        '2001': [_r(1211)],
        '3001': [],
        '1001': [],
        '1002': [],
        '4001': [],
      },
    );
    final json = storage.toJson();
    expect(json['player_id'], '701000000');
    expect(json['language_code'], 'zh-Hant');
    expect(json['last_updated'], '2026-05-21T03:30:00.000Z');
    expect((json['banners'] as Map).keys.toSet(), {
      '2001',
      '3001',
      '1001',
      '1002',
      '4001',
    });
    expect((json['banners'] as Map)['2001'], hasLength(1));
  });

  test('fromJson roundtrip 保留 playerId / languageCode / banners', () {
    final original = BannerStorage(
      playerId: '701000000',
      languageCode: 'en',
      lastUpdated: DateTime.utc(2026, 5, 21, 3, 30),
      banners: {
        '1': [_r(1211)],
        '8': [],
      },
    );
    final restored = BannerStorage.fromJson(original.toJson());
    expect(restored.playerId, '701000000');
    expect(restored.languageCode, 'en');
    expect(restored.lastUpdated, original.lastUpdated);
    expect(restored.banners['1']!.single.name, itemNameForId(1211));
    expect(restored.banners['8'], isEmpty);
  });

  test('allRecords 串接所有 banner', () {
    final storage = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026),
      banners: {
        '1': [_r(1), _r(2)],
        '8': [_r(3)],
      },
    );
    expect(storage.allRecords.map((e) => e.name).toSet(), {
      itemNameForId(1),
      itemNameForId(2),
      itemNameForId(3),
    });
  });

  test('copyWith 可覆寫 languageCode / lastUpdated / banners，playerId 不變', () {
    final original = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: const {'1': []},
    );
    final updated = original.copyWith(
      languageCode: 'ja',
      lastUpdated: DateTime.utc(2026, 2, 2),
    );
    expect(updated.playerId, 'p');
    expect(updated.languageCode, 'ja');
    expect(updated.lastUpdated, DateTime.utc(2026, 2, 2));
  });

  test(
    'fromJson backfills per-record languageCode from account-level value',
    () {
      final json = {
        'player_id': '701000000',
        'language_code': 'zh-Hant',
        'last_updated': '2026-05-21T00:00:00.000Z',
        'banners': {
          '1': [
            {
              'level': 3,
              'resource_type': '角色',
              'card_pool_type': '1',
              'name': '達妮婭',
              'time': '2026-05-21 10:39:03',
            },
          ],
        },
      };
      final storage = BannerStorage.fromJson(json);
      expect(storage.banners['1']!.single.languageCode, 'zh-Hant');
    },
  );

  test('mergeWith: 逐池對齊去重，保留本機並接上 incoming 較舊尾段', () {
    final local = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 5, 12),
      banners: {
        '1': [_rt(3, 30), _rt(2, 20)],
      },
    );
    final incoming = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: {
        '1': [_rt(2, 20), _rt(1, 10)],
      },
    );
    final merged = local.mergeWith(incoming);
    expect(merged.banners['1']!.map((r) => r.name).toList(), [
      itemNameForId(3),
      itemNameForId(2),
      itemNameForId(1),
    ]);
  });

  test('mergeWith: banner key 取聯集', () {
    final local = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: {
        '1': [_rt(1, 10)],
      },
    );
    final incoming = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: {
        '8': [_rt(2, 20)],
      },
    );
    final merged = local.mergeWith(incoming);
    expect(merged.banners.keys.toSet(), {'1', '8'});
    expect(merged.banners['1']!.single.name, itemNameForId(1));
    expect(merged.banners['8']!.single.name, itemNameForId(2));
  });

  test('mergeWith: lastUpdated 與 languageCode 取較新一方', () {
    final older = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: const {'1': []},
    );
    final newer = BannerStorage(
      playerId: 'p',
      languageCode: 'en',
      lastUpdated: DateTime.utc(2026, 5, 12),
      banners: const {'1': []},
    );
    final mergedA = older.mergeWith(newer);
    expect(mergedA.lastUpdated, DateTime.utc(2026, 5, 12));
    expect(mergedA.languageCode, 'en');
    final mergedB = newer.mergeWith(older);
    expect(mergedB.lastUpdated, DateTime.utc(2026, 5, 12));
    expect(mergedB.languageCode, 'en');
  });

  test('mergeWith: lastUpdated 相同 → languageCode 保留本機', () {
    final local = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: const {'1': []},
    );
    final incoming = BannerStorage(
      playerId: 'p',
      languageCode: 'ja',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: const {'1': []},
    );
    final merged = local.mergeWith(incoming);
    expect(merged.languageCode, 'zh-Hant'); // 時間相同 → 保留本機
    expect(merged.lastUpdated, DateTime.utc(2026, 1, 1));
  });

  test('mergeWith: 空本機 → 合併為 incoming 內容', () {
    final local = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 1, 1),
      banners: const {},
    );
    final incoming = BannerStorage(
      playerId: 'p',
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 5, 12),
      banners: {
        '1': [_rt(2, 20), _rt(1, 10)],
      },
    );
    final merged = local.mergeWith(incoming);
    expect(merged.banners['1']!.map((r) => r.name).toList(), [
      itemNameForId(2),
      itemNameForId(1),
    ]);
  });

  group('sameContentAs', () {
    BannerStorage make({
      String lang = 'zh-Hant',
      DateTime? updated,
      List<GachaRecord>? records,
    }) => BannerStorage(
      playerId: '701000000',
      languageCode: lang,
      lastUpdated: updated ?? DateTime.utc(2026, 5, 21),
      banners: {
        '1': records ?? [_r(1), _r(2)],
      },
    );

    test('不同物件但內容相同 → true', () {
      expect(make().sameContentAs(make()), isTrue);
    });

    test('語言、更新時間、筆數或任一紀錄欄位不同 → false', () {
      final base = make();
      expect(base.sameContentAs(make(lang: 'ja')), isFalse);
      expect(
        base.sameContentAs(make(updated: DateTime.utc(2026, 5, 22))),
        isFalse,
      );
      expect(base.sameContentAs(make(records: [_r(1)])), isFalse);
      expect(
        base.sameContentAs(
          make(
            records: [
              _r(1),
              _r(2).copyWith(name: '別名'),
            ],
          ),
        ),
        isFalse,
      );
      expect(base.sameContentAs(make(records: [_r(1), _rt(2, 4)])), isFalse);
      expect(
        base.sameContentAs(
          base.copyWith(serverUtcOffset: const Duration(hours: 8)),
        ),
        isFalse,
      );
    });
  });

  group('serverUtcOffset', () {
    BannerStorage make({DateTime? updated, Duration? offset}) => BannerStorage(
      playerId: '701000000',
      languageCode: 'zh-Hant',
      lastUpdated: updated ?? DateTime.utc(2026, 5, 21),
      banners: const {},
      serverUtcOffset: offset,
    );

    test('serverUtcOffset round-trips as seconds and is omitted when null', () {
      final json = make(offset: const Duration(hours: 8)).toJson();
      expect(json['server_utc_offset_seconds'], 28800);
      expect(
        BannerStorage.fromJson(json).serverUtcOffset,
        const Duration(hours: 8),
      );

      final noOffset = make().toJson();
      expect(noOffset.containsKey('server_utc_offset_seconds'), isFalse);
      expect(BannerStorage.fromJson(noOffset).serverUtcOffset, isNull);
    });

    test(
      'mergeWith takes the newer incoming offset, or any offset when local has none',
      () {
        const local = Duration(hours: 8);
        const other = Duration(hours: -5);
        final older = DateTime.utc(2026, 5, 1);
        final newer = DateTime.utc(2026, 6, 1);

        expect(
          make(
            updated: older,
            offset: local,
          ).mergeWith(make(updated: newer, offset: other)).serverUtcOffset,
          other,
        );
        expect(
          make(
            updated: older,
            offset: local,
          ).mergeWith(make(updated: newer)).serverUtcOffset,
          local,
        );
        expect(
          make(
            updated: newer,
            offset: local,
          ).mergeWith(make(updated: older, offset: other)).serverUtcOffset,
          local,
        );
        expect(
          make(
            updated: newer,
          ).mergeWith(make(updated: older, offset: other)).serverUtcOffset,
          other,
        );
      },
    );
  });
}
