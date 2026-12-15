import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';

/// 把測試裡慣用的星級（5／4／3）換成 [GachaRecord.level]（非 UP：3／1／0）。
int levelForRank(int rank) => switch (rank) {
  5 => 3,
  4 => 1,
  _ => 0,
};

/// 以測試慣用的物品編號產生名稱；紀錄的 `resourceId` 由名稱算出，用同一個名稱
/// 建索引才對得上。
String itemNameForId(int id) => 'item$id';

/// [itemNameForId] 對應的 [GachaRecord.resourceId]。
int resourceIdForItem(int id) => syntheticResourceIdForName(itemNameForId(id));

/// 從 [itemNameForId] 產生的名稱取回物品編號。
int itemIdOf(GachaRecord r) => int.parse(r.name.substring('item'.length));

/// 依 [levels]（由新到舊）造一串卡池 [pool] 的紀錄，時間由 [newest]（預設
/// 2026-06-01 12:00）起每筆早一分鐘。
List<GachaRecord> recordsFromLevels(
  List<int> levels, {
  String pool = '2001',
  DateTime? newest,
}) {
  final top = newest ?? DateTime(2026, 6, 1, 12);
  return [
    for (var i = 0; i < levels.length; i++)
      GachaRecord(
        level: levels[i],
        resourceType: '角色',
        cardPoolType: pool,
        name: 'pull$i',
        time: top.subtract(Duration(minutes: i)),
      ),
  ];
}

/// 限時池「先歪再出 UP」（由新到舊）。由舊到新為：20 抽一般 → 歪（level 3）→
/// 30 抽一般 → UP（level 4）→ 5 抽一般。
List<GachaRecord> wailThenUp({String pool = '2001'}) => recordsFromLevels([
  ...List.filled(5, 0),
  4,
  ...List.filled(30, 0),
  3,
  ...List.filled(20, 0),
], pool: pool);
