import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/timeline_entries.dart';
import '../helpers/gacha_record_helpers.dart';

GachaRecord _r({
  required String cpt,
  required int rank,
  required DateTime time,
  String name = 'x',
}) => GachaRecord(
  level: levelForRank(rank),
  resourceType: '角色',
  cardPoolType: cpt,
  name: name,
  time: time,
);

void main() {
  group('buildTimelineEntries', () {
    test('empty records → empty list', () {
      expect(buildTimelineEntries(const []), isEmpty);
    });

    test('records without 5★ → empty list', () {
      final records = [
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 1)),
        _r(cpt: '1', rank: 4, time: DateTime(2025, 1, 2)),
      ];
      expect(buildTimelineEntries(records.reversed.toList()), isEmpty);
    });

    test('computes pullsSincePrev counting from start', () {
      final asc = [
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 1)),
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 2)),
        _r(cpt: '1', rank: 5, name: 'A', time: DateTime(2025, 1, 3)),
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 4)),
        _r(cpt: '1', rank: 5, name: 'B', time: DateTime(2025, 1, 5)),
      ];
      final desc = asc.reversed.toList();
      final result = buildTimelineEntries(desc);
      expect(result, hasLength(2));
      expect(result[0].name, 'B');
      expect(result[0].pullsSincePrev, 2);
      expect(result[1].name, 'A');
      expect(result[1].pullsSincePrev, 3);
    });

    test('entry.gachaType 持 cardPoolType 字串', () {
      final records = [_r(cpt: '8', rank: 5, time: DateTime(2025, 1, 1))];
      final result = buildTimelineEntries(records);
      expect(result.single.gachaType, '8');
    });
  });

  group('buildTimelineEntriesAcrossBanners', () {
    test('同一時間的多筆維持同池的抽取順序', () {
      final t = DateTime(2025, 1, 1);
      final entries = buildTimelineEntriesAcrossBanners({
        '1': [
          for (var i = 0; i < 50; i++)
            _r(cpt: '1', rank: 5, name: '$i', time: t),
        ],
      }, rankFor: (_) => 5);
      expect(entries.map((e) => e.name), [for (var i = 0; i < 50; i++) '$i']);
    });

    test('merges multiple banners and sorts by time desc', () {
      final banners = {
        '1': [
          _r(cpt: '1', rank: 5, name: 'CharB', time: DateTime(2025, 3, 1)),
          _r(cpt: '1', rank: 5, name: 'CharA', time: DateTime(2025, 1, 1)),
        ],
        '2': [_r(cpt: '2', rank: 5, name: 'WepA', time: DateTime(2025, 2, 1))],
      };
      final result = buildTimelineEntriesAcrossBanners(
        banners,
        rankFor: (_) => 5,
      );
      expect(result.map((e) => e.name).toList(), ['CharB', 'WepA', 'CharA']);
    });

    test('per-pool pullsSincePrev preserved (not recomputed across pools)', () {
      final banners = {
        '1': [_r(cpt: '1', rank: 5, time: DateTime(2025, 2, 1))],
        '2': [_r(cpt: '2', rank: 5, time: DateTime(2025, 1, 1))],
      };
      final result = buildTimelineEntriesAcrossBanners(
        banners,
        rankFor: (_) => 5,
      );
      expect(result.every((e) => e.pullsSincePrev == 1), isTrue);
    });
  });

  group('pullsSinceLastRanked', () {
    test('no matching rank → returns total records count', () {
      final records = [
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 2)),
        _r(cpt: '1', rank: 4, time: DateTime(2025, 1, 1)),
      ];
      expect(pullsSinceLastRanked(records, rank: 5), 2);
    });

    test('counts records newer than latest matching rank', () {
      final records = [
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 3)),
        _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 2)),
        _r(cpt: '1', rank: 5, time: DateTime(2025, 1, 1)),
      ];
      expect(pullsSinceLastRanked(records, rank: 5), 2);
    });

    test('empty records → 0', () {
      expect(pullsSinceLastRanked(const [], rank: 5), 0);
    });
  });

  group('pullsSinceLastRankedAcrossBanners', () {
    test('counts across all pools after cross-pool latest 5★', () {
      final banners = {
        '1': [
          _r(cpt: '1', rank: 3, time: DateTime(2025, 3, 1)),
          _r(cpt: '1', rank: 5, time: DateTime(2025, 2, 1)),
          _r(cpt: '1', rank: 3, time: DateTime(2025, 1, 1)),
        ],
        '2': [_r(cpt: '2', rank: 5, time: DateTime(2025, 2, 15))],
      };
      expect(pullsSinceLastRankedAcrossBanners(banners, rankFor: (_) => 5), 1);
    });

    test('no matching rank anywhere → total cross-pool record count', () {
      final banners = {
        '1': [_r(cpt: '1', rank: 3, time: DateTime(2025, 1, 1))],
        '2': [
          _r(cpt: '2', rank: 4, time: DateTime(2025, 1, 1)),
          _r(cpt: '2', rank: 3, time: DateTime(2025, 1, 2)),
        ],
      };
      expect(pullsSinceLastRankedAcrossBanners(banners, rankFor: (_) => 5), 3);
    });

    test('empty banners → 0', () {
      expect(pullsSinceLastRankedAcrossBanners(const {}, rankFor: (_) => 5), 0);
    });

    test('same-pool same-second: 用清單索引定位 5★，計其後（清單前段）抽數，無唯一 id 也正確', () {
      // 同一十連同秒：清單 desc 順序 r10..r1，5★ 是清單 index 5（第 6 筆）。
      // 其後（在清單前段、抽得較晚的）= index 0..4 共 5 筆。
      final sameSec = DateTime(2025, 4, 19, 14, 32, 0);
      final banners = {
        '1': [
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 4, time: sameSec),
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 5, time: sameSec, name: 'Five'),
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 3, time: sameSec),
          _r(cpt: '1', rank: 3, time: sameSec),
        ],
      };
      expect(pullsSinceLastRankedAcrossBanners(banners, rankFor: (_) => 5), 5);
    });

    test('跨池同秒穩定 tie-break：時間相同時取 cardPoolType 較大者為較新', () {
      // 兩池各一筆 5★ 同秒。tie-break：cardPoolType key 較大（'2' > '1'）視為較新。
      // 故定位到 '2' 池那筆；'2' 池其前 0 筆、'1' 池整段（time 不 isAfter）→ 0。
      final sameSec = DateTime(2025, 4, 19, 14, 32, 0);
      final banners = {
        '1': [_r(cpt: '1', rank: 5, time: sameSec)],
        '2': [_r(cpt: '2', rank: 5, time: sameSec)],
      };
      expect(pullsSinceLastRankedAcrossBanners(banners, rankFor: (_) => 5), 0);
    });
  });

  test(
    'limited pool timeline counts each five-star from the previous rate-up',
    () {
      final entries = buildTimelineEntries(wailThenUp(), upOnly: true);
      expect(entries.map((e) => e.pullsSincePrev), [52, 21]);
      expect(pullsSinceLastRanked(wailThenUp(), rank: 5, upOnly: true), 5);
    },
  );

  test('across banners each pool counts with its own upOnly rule', () {
    bool upOnlyFor(String key) => key == '2001';
    final older = recordsFromLevels(
      [0, 3, 0],
      pool: '1001',
      newest: DateTime(2026, 5, 1),
    );
    final entries = buildTimelineEntriesAcrossBanners(
      {'2001': wailThenUp(), '1001': older},
      rankFor: (_) => 5,
      upOnlyFor: upOnlyFor,
    );
    expect(
      entries.where((e) => e.gachaType == '2001').map((e) => e.pullsSincePrev),
      [52, 21],
    );
    expect(
      entries.where((e) => e.gachaType == '1001').map((e) => e.pullsSincePrev),
      [2],
    );

    // 跨卡池「從上次 5★ 至今」不是保底，2001 最新那筆歪的 5★ 也算。
    final wailOnTop = {
      '2001': recordsFromLevels([
        ...List.filled(10, 0),
        3,
        ...List.filled(20, 0),
      ]),
      '1001': older,
    };
    expect(pullsSinceLastRankedAcrossBanners(wailOnTop, rankFor: (_) => 5), 10);
  });
}
