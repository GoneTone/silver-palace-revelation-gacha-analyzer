import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/five_star_collection.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import '../helpers/gacha_record_helpers.dart';

GachaRecord _r({
  required int resourceId,
  required int rank,
  required DateTime time,
  String cardPoolType = '1',
  String name = 'x',
  String resourceType = '角色',
}) => GachaRecord(
  level: levelForRank(rank),
  resourceType: resourceType,
  cardPoolType: cardPoolType,
  name: name,
  time: time,
);

void main() {
  group('buildFiveStarCollection', () {
    test('empty records → empty list', () {
      expect(buildFiveStarCollection(const []), isEmpty);
    });

    test('只取 5★，排除 4★／3★', () {
      final records = [
        _r(resourceId: 1, rank: 5, name: 'A', time: DateTime(2025, 1, 1)),
        _r(resourceId: 2, rank: 4, name: 'B', time: DateTime(2025, 1, 2)),
        _r(resourceId: 3, rank: 3, name: 'C', time: DateTime(2025, 1, 3)),
      ];
      final result = buildFiveStarCollection(records);
      expect(result, hasLength(1));
      expect(result.single.representative.name, 'A');
      expect(result.single.count, 1);
    });

    test('同 resourceId 去重計數，代表 record 取最近一次', () {
      final records = [
        _r(resourceId: 1211, rank: 5, name: 'A', time: DateTime(2025, 1, 1)),
        _r(resourceId: 1211, rank: 5, name: 'A', time: DateTime(2025, 3, 1)),
        _r(resourceId: 1211, rank: 5, name: 'A', time: DateTime(2025, 2, 1)),
      ];
      final result = buildFiveStarCollection(records);
      expect(result, hasLength(1));
      expect(result.single.count, 3);
      expect(result.single.representative.time, DateTime(2025, 3, 1));
    });

    test('次數與時間都相同的物品超過 32 種時仍依抽取順序排列', () {
      final t = DateTime(2025, 1, 1);
      final result = buildFiveStarCollection([
        for (var i = 0; i < 50; i++)
          _r(resourceId: i + 1, rank: 5, name: '$i', time: t),
      ]);
      expect(result.map((e) => e.representative.name), [
        for (var i = 0; i < 50; i++) '$i',
      ]);
    });

    test('排序：次數降冪，同次數以最近時間降冪', () {
      final records = [
        _r(resourceId: 10, rank: 5, name: 'A', time: DateTime(2025, 1, 1)),
        _r(resourceId: 10, rank: 5, name: 'A', time: DateTime(2025, 1, 2)),
        _r(resourceId: 20, rank: 5, name: 'B', time: DateTime(2025, 5, 1)),
        _r(resourceId: 30, rank: 5, name: 'C', time: DateTime(2025, 4, 1)),
      ];
      final result = buildFiveStarCollection(records);
      expect(result.map((e) => e.representative.name).toList(), [
        'A',
        'B',
        'C',
      ]);
    });

    // 物品 id 由名稱算出：沒有網站 id 可對時，換過遊戲語言的同一角色會分成兩格。
    test('跨語系：沒有網站 id 時名稱不同的同一角色分成兩格', () {
      final records = [
        _r(resourceId: 1211, rank: 5, name: '達妮婭', time: DateTime(2025, 1, 1)),
        _r(
          resourceId: 1211,
          rank: 5,
          name: 'Dania',
          time: DateTime(2025, 2, 1),
        ),
      ];
      final result = buildFiveStarCollection(records);
      expect(result.map((e) => e.representative.name), ['Dania', '達妮婭']);
    });

    test('不同 resourceId 不誤併', () {
      final records = [
        _r(resourceId: 1, rank: 5, name: 'A', time: DateTime(2025, 1, 1)),
        _r(resourceId: 2, rank: 5, name: 'B', time: DateTime(2025, 2, 1)),
      ];
      expect(buildFiveStarCollection(records), hasLength(2));
    });

    test('不排除任何卡池（所有卡池的 5★ 都納入）', () {
      final records = [
        _r(
          resourceId: 1,
          rank: 5,
          name: '活動角色',
          cardPoolType: '1',
          time: DateTime(2025, 1, 1),
        ),
        _r(
          resourceId: 2,
          rank: 5,
          name: '首演角色',
          cardPoolType: '8',
          time: DateTime(2025, 1, 2),
        ),
      ];
      expect(buildFiveStarCollection(records), hasLength(2));
    });
  });

  group('merge by site id', () {
    /// 英文稱號 Cinderella 與繁中本名厄什栗各一筆 5★。
    final records = [
      _r(
        resourceId: 0,
        rank: 5,
        name: 'Cinderella',
        time: DateTime(2025, 1, 1),
      ),
      _r(resourceId: 0, rank: 5, name: '厄什栗', time: DateTime(2025, 1, 2)),
    ];

    /// 兩個名稱的合成 id 都指向網站 id 11051501。
    ItemImageIndex index() => ItemImageIndex(
      items: {
        for (final r in records)
          r.resourceId: const ItemImageEntry(
            iconUrl: null,
            noImage: false,
            sourceId: 11051501,
          ),
      },
    );

    test('merges the same character recorded under different names', () {
      final items = buildFiveStarCollection(records, index: index());
      expect(items, hasLength(1));
      expect(items.single.count, 2);
      expect(items.single.representative.name, '厄什栗');
    });

    test('keeps the old resourceId key without an index', () {
      expect(buildFiveStarCollection(records), hasLength(2));
    });

    test('merges across banners with an index', () {
      final items = buildFiveStarCollectionAcrossBanners({
        '1': [records[0]],
        '2': [records[1]],
      }, index: index());
      expect(items.single.count, 2);
    });
  });

  group('buildFiveStarCollectionAcrossBanners', () {
    test('同 resourceId 跨卡池合併、次數相加', () {
      final banners = {
        '1': [
          _r(resourceId: 1301, rank: 5, name: '某角', time: DateTime(2025, 1, 1)),
        ],
        '3': [
          _r(
            resourceId: 1301,
            rank: 5,
            name: '某角',
            cardPoolType: '3',
            time: DateTime(2025, 3, 1),
          ),
          _r(
            resourceId: 1301,
            rank: 5,
            name: '某角',
            cardPoolType: '3',
            time: DateTime(2025, 2, 1),
          ),
        ],
      };
      final result = buildFiveStarCollectionAcrossBanners(banners);
      expect(result, hasLength(1));
      expect(result.single.count, 3);
      expect(result.single.representative.time, DateTime(2025, 3, 1));
    });

    test('empty banners → empty list', () {
      expect(buildFiveStarCollectionAcrossBanners(const {}), isEmpty);
    });
  });
}
