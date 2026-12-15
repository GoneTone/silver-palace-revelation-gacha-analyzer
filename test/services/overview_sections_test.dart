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
    expect(sections.timeline, isEmpty);
    expect(sections.timelineNowPulls, 0);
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
}
