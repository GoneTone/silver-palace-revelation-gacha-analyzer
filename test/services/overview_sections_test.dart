import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/overview_sections.dart';
import '../helpers/gacha_record_helpers.dart';

GachaRecord _r(String cpt, int rank, String name, DateTime t) => GachaRecord(
  level: levelForRank(rank),
  resourceType: rank == 5 ? '角色' : '武器',
  cardPoolType: cpt,
  name: name,
  time: t,
);

ItemImageIndex _idx(Map<int, String> kinds) => ItemImageIndex(
  items: {
    for (final e in kinds.entries)
      e.key: ItemImageEntry(
        iconUrl: 'u',
        noImage: false,
        permanentNoImage: false,
        kind: e.value,
      ),
  },
);

void main() {
  test('buildOverviewSections 聚合全部卡池於單段、統計正確', () {
    final t = DateTime(2026, 5, 1, 10);
    final activeBanners = <String, List<GachaRecord>>{
      '2001': [_r('2001', 5, '達妮婭', t), _r('2001', 3, '冷刃', t)],
      '1001': [_r('1001', 5, '首演角色', t.add(const Duration(hours: 1)))],
    };

    // 為各 record 的 resourceId 建立 index（hashCode & 0xffff）。
    final idx = _idx({
      '達妮婭'.hashCode & 0xffff: kItemKindCharacter,
      '冷刃'.hashCode & 0xffff: kItemKindWeapon,
      '首演角色'.hashCode & 0xffff: kItemKindCharacter,
    });

    final sections = buildOverviewSections(activeBanners, idx);

    expect(sections.stats.total, 3);
    expect(sections.stats.fiveStarCount, 2);
    expect(sections.timeline.length, 2);
    expect(sections.timelineRank, 5);
  });

  test('buildOverviewSections 空輸入不拋例外、各欄位回傳零值', () {
    final sections = buildOverviewSections(
      const <String, List<GachaRecord>>{},
      const ItemImageIndex.empty(),
    );

    expect(sections.stats.total, 0);
    expect(sections.fiveStarAvg, isNull);
    expect(sections.fourStarAvg, isNull);
    expect(sections.fiveStarUpAvg, isNull);
    expect(sections.fourStarUpAvg, isNull);
    expect(sections.timeline, isEmpty);
    expect(sections.timelineNowPulls, 0);
  });

  test('UP averages only count rate-ups in limited pools', () {
    final sections = buildOverviewSections({
      // 由新到舊：一般、UP 4★、一般、非 UP 4★、UP 5★、一般、歪 5★、一般。
      '2001': recordsFromLevels([0, 2, 0, 1, 4, 0, 3, 0]),
      // 固定池的 4★、5★ 不算進 UP 平均，只算進全部平均。
      '1001': recordsFromLevels([0, 1, 3], pool: '1001'),
    }, const ItemImageIndex.empty());
    // 全部 5★：2001 分子 4／2 次、1001 分子 1／1 次 → 5 / 3。
    expect(sections.fiveStarAvg, closeTo(5 / 3, 1e-9));
    // UP 5★：只有 2001 的 UP，分子 4／1 次。
    expect(sections.fiveStarUpAvg, 4.0);
    // 4★ 以上：2001 分子 7／4 次、1001 分子 2／2 次 → 9 / 6。
    expect(sections.fourStarAvg, 1.5);
    // UP 4★：只有 2001 的 level 2，分子 7／1 次。
    expect(sections.fourStarUpAvg, 7.0);
  });

  test('types 含全部 5 個卡池', () {
    final sections = buildOverviewSections(
      const <String, List<GachaRecord>>{},
      const ItemImageIndex.empty(),
    );
    expect(sections.types.map((t) => t.cardPoolType).toList(), [
      2001,
      3001,
      1001,
      1002,
      4001,
    ]);
  });

  test(
    'overview timeline counts limited-pool five-stars from the last rate-up',
    () {
      final sections = buildOverviewSections({
        '2001': wailThenUp(),
      }, const ItemImageIndex.empty());
      expect(sections.timeline.map((e) => e.pullsSincePrev), [52, 21]);
      expect(sections.timelineNowPulls, 5);
    },
  );

  test('overview now row counts from the latest five-star of any kind', () {
    // 跨卡池「從上次 5★ 至今」不是某一池的保底，歪的 5★ 也算。
    final sections = buildOverviewSections({
      '2001': recordsFromLevels([
        ...List.filled(10, 0),
        3,
        ...List.filled(20, 0),
      ]),
    }, const ItemImageIndex.empty());
    expect(sections.timelineNowPulls, 10);
  });

  test('upStats counts limited banners only', () {
    final s = buildOverviewSections({
      '2001': recordsFromLevels([4, 2, 0, 0], pool: '2001'),
      '3001': recordsFromLevels([3, 1], pool: '3001'),
      // 固定池出現 level 4／2 也不算 UP。
      '1001': recordsFromLevels([4, 2, 3, 0], pool: '1001'),
    }, const ItemImageIndex.empty());
    expect(s.upStats!.pulls, 6);
    expect(s.upStats!.fiveStar.upCount, 1);
    expect(s.upStats!.fiveStar.rankCount, 2);
    expect(s.upStats!.fourStar.upCount, 1);
    expect(s.upStats!.fourStar.rankCount, 2);
    expect(s.stats.fiveStarCount, 4);
  });

  test('upStats is null without limited-banner records', () {
    final s = buildOverviewSections({
      '1001': recordsFromLevels([4, 2, 0], pool: '1001'),
    }, const ItemImageIndex.empty());
    expect(s.upStats, isNull);
  });
}
