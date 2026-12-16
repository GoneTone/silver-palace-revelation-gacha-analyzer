import 'dart:convert';

import 'package:logging/logging.dart';

/// Logger 實例（破幕紀錄解析）。
final _log = Logger('gacha.record');

/// 把 API/存檔的 `YYYY-MM-DD HH:mm:ss` 字串解析為本地語意 [DateTime]。
DateTime parseGachaTime(String raw) =>
    DateTime.parse(raw.replaceFirst(' ', 'T'));

/// 把伺服器牆上時間 [wall]（不帶時區）依伺服器相對 UTC 的 [offset] 換成真正的 UTC 時間點。
DateTime serverWallTimeToUtc(DateTime wall, Duration offset) => DateTime.utc(
  wall.year,
  wall.month,
  wall.day,
  wall.hour,
  wall.minute,
  wall.second,
).subtract(offset);

/// 把 [DateTime] 格式化為 `YYYY-MM-DD HH:mm:ss`（各欄位補零），供 API/存檔對齊。
String formatGachaTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// 單筆破幕紀錄，支援 API 與本地存檔兩種來源。
///
/// 官方紀錄沒有唯一 id、物品 id 與數量（身分在 [BannerStorage] 的 playerId）。
/// 同一十連的多筆 [time] 完全相同，故任何單筆比對都不可作唯一鍵，
/// 增量合併改用 `record_merge.dart` 的有序清單對齊。
class GachaRecord {
  /// 建立 [GachaRecord]。
  const GachaRecord({
    required this.level,
    required this.resourceType,
    required this.cardPoolType,
    required this.name,
    required this.time,
    this.languageCode = '',
  });

  /// 伺服器給的稀有度等級，原樣保存：0 三星、1 四星、2 四星 UP、3 五星、4 五星 UP。
  final int level;

  /// 物品類型字串（官方 `item_type_name`，例如 `角色`，隨 [languageCode] 變化）。
  final String resourceType;

  /// 所屬卡池（`pool_id` 字串，如 `'2001'`），對應 [GachaType.key]。
  final String cardPoolType;

  /// 物品名稱（官方 `item_name`，隨 [languageCode] 變化）。
  final String name;

  /// 抽取時間（伺服器時區的牆上時間）。
  final DateTime time;

  /// 該筆紀錄的擷取語言碼（如 `zh-Hant`）。決定 `name`／`resourceType` 字串語言，
  /// 並供 encore 詳情查詢挑 `detailByLang`。存檔缺此欄位時由
  /// [GachaRecord.fromStorageJson] 的 fallback 回填（見 `BannerStorage.fromJson`）。
  final String languageCode;

  /// 由 [level] 推算的星級：0 → 3、1／2 → 4、3／4 → 5；未知值視為 3。
  int get qualityLevel => switch (level) {
    1 || 2 => 4,
    3 || 4 => 5,
    _ => 3,
  };

  /// 是否為 UP（四星 UP 或當期限定五星）。
  bool get isUp => level == 2 || level == 4;

  /// 由名稱算出的物品 id（官方紀錄沒有物品 id；同名同值，換遊戲語言後會不同）。
  int get resourceId => syntheticResourceIdForName(name);

  /// 從紀錄頁 API 回應 `log_data` 的單筆解析。
  ///
  /// 卡池一律以呼叫端迭代用的 [cardPoolType] 為準（不讀 `pool_type_name`），確保
  /// 存檔 map key 與查詢一致。[languageCode] 由呼叫端傳入擷取語言。
  factory GachaRecord.fromApiJson(
    Map<String, dynamic> json, {
    required String cardPoolType,
    required String languageCode,
  }) {
    final level = json['level'] as int;
    if (level < 0 || level > 4) {
      // 照 qualityLevel 的對照會被當成非 UP 的 3★，記下來方便發現官方新增的稀有度。
      _log.warning(
        'unknown level=$level in pool $cardPoolType, treated as 3-star',
      );
    }
    return GachaRecord(
      level: level,
      resourceType: json['item_type_name'] as String,
      cardPoolType: cardPoolType,
      name: json['item_name'] as String,
      time: parseGachaTime(json['date'] as String),
      languageCode: languageCode,
    );
  }

  /// 從本地存檔的 JSON 還原；缺 `level` 時丟例外（`GachaStorage.load` 依此跳過不相容的檔）。
  ///
  /// 每筆缺 `language_code` 或為空字串時，由 [fallbackLanguageCode]（呼叫端帶帳號級
  /// `BannerStorage.languageCode`）回填。
  factory GachaRecord.fromStorageJson(
    Map<String, dynamic> json, {
    String fallbackLanguageCode = '',
  }) {
    final lang = json['language_code'] as String?;
    return GachaRecord(
      level: json['level'] as int,
      resourceType: json['resource_type'] as String,
      cardPoolType: json['card_pool_type'] as String,
      name: json['name'] as String,
      time: parseGachaTime(json['time'] as String),
      languageCode: (lang == null || lang.isEmpty)
          ? fallbackLanguageCode
          : lang,
    );
  }

  /// 寫入本地存檔（snake_case schema）。
  Map<String, dynamic> toStorageJson() => {
    'level': level,
    'resource_type': resourceType,
    'card_pool_type': cardPoolType,
    'name': name,
    'time': formatGachaTime(time),
    'language_code': languageCode,
  };

  /// 複製並選擇性覆蓋欄位（資料語言轉換用：改 name／languageCode）。
  GachaRecord copyWith({
    int? level,
    String? resourceType,
    String? cardPoolType,
    String? name,
    DateTime? time,
    String? languageCode,
  }) => GachaRecord(
    level: level ?? this.level,
    resourceType: resourceType ?? this.resourceType,
    cardPoolType: cardPoolType ?? this.cardPoolType,
    name: name ?? this.name,
    time: time ?? this.time,
    languageCode: languageCode ?? this.languageCode,
  );
}

/// 官方紀錄沒有物品 id，依物品名稱決定性產生的資源 id（[GachaRecord.resourceId]）。
///
/// 一律為負（之後接上的真實 id 皆正），確保不與真實 id 碰撞；同 name 必得同 id
/// （跨次執行穩定）。**不可改用 Dart `String.hashCode`** —— 其每次程式執行 seed
/// 隨機，會破壞跨次匯入穩定性。採 FNV-1a 32-bit（over UTF-8）後映射到負數空間。
int syntheticResourceIdForName(String name) {
  var hash = 0x811c9dc5; // FNV-1a 32-bit offset basis
  for (final byte in utf8.encode(name)) {
    hash = (hash ^ byte) & 0xffffffff;
    hash = (hash * 0x01000193) & 0xffffffff; // FNV prime
  }
  return -(hash & 0x7fffffff) - 1; // [-2^31, -1]，恆負、永不為 0
}
