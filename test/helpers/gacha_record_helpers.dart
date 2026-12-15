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
