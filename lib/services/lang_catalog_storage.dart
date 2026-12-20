import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';

/// 目錄裡的一個物品：名稱、類型聚合鍵（`kind:character`／`kind:weapon`）、
/// 該語言的類型字串（例如 `Character`、`動機`）與圖示網址。
typedef CatalogEntry = ({
  String name,
  String kind,
  String typeName,
  String iconUrl,
});

/// 名稱比對結果：網站物品 `id`、類型聚合鍵，以及是否靠角色稱號對到。
typedef CatalogMatch = ({int id, String kind, bool viaTitle});

/// 網站 `typeKey`（簡中）→ 類型聚合鍵；只收破幕會出現的角色與動機。
const _kindByTypeKey = {'角色': kItemKindCharacter, '动机': kItemKindWeapon};

/// 單一語言的物品目錄：網站 `id → CatalogEntry`、角色稱號 → `id`，用來把紀錄的
/// 名稱對到網站物品（規則見 [match]）。
class LangCatalog {
  /// 建立 [LangCatalog]；名稱索引由 [byId] 推導。
  LangCatalog({
    required this.lang,
    required this.fetchedAt,
    required this.byId,
    this.titleIds = const {},
  }) : _idsByName = _idsByNameFrom(byId),
       _weaponTypeNames = {
         for (final e in byId.values)
           // 網站缺類型的動機 typeName 是空字串，不能讓類型空白的紀錄因此全都不走稱號。
           if (e.kind == kItemKindWeapon && e.typeName.isNotEmpty) e.typeName,
       };

  /// App 語言碼。
  final String lang;

  /// 抓取時間（UTC）。
  final DateTime fetchedAt;

  /// 網站物品 `id` → 物品資料。
  final Map<int, CatalogEntry> byId;

  /// 角色稱號 → 網站物品 `id`（不是 4 位數角色編號）。
  final Map<String, int> titleIds;

  /// 名稱 → 所有同名的網站 `id`。
  final Map<String, List<int>> _idsByName;

  /// 目錄裡武器的類型名稱；紀錄的類型是其中之一時不走角色稱號。
  final Set<String> _weaponTypeNames;

  /// 由 [byId] 建立名稱 → 同名 `id` 清單。
  static Map<String, List<int>> _idsByNameFrom(Map<int, CatalogEntry> byId) {
    final out = <String, List<int>>{};
    byId.forEach((id, v) => (out[v.name] ??= []).add(id));
    return out;
  }

  /// 把紀錄的 [name] 對到網站物品：先比名稱，同名多個時再用 [resourceType] 等於
  /// `typeName` 篩一次；名稱對不到才用角色稱號。仍有多個或都對不到時回 null，不猜。
  ///
  /// 稱號只對得到角色，所以 [resourceType] 明確是武器（等於目錄裡某個武器的類型名稱）時不走稱號；
  /// 類型字串不一定與網站一致（空字串、寫法不同），對不到任何武器類型時照樣走稱號。
  CatalogMatch? match(String name, String resourceType) {
    final ids = _idsByName[name];
    if (ids != null) {
      final candidates = ids.length == 1
          ? ids
          : [
              for (final id in ids)
                if (byId[id]!.typeName == resourceType) id,
            ];
      if (candidates.length != 1) return null;
      final id = candidates.single;
      return (id: id, kind: byId[id]!.kind, viaTitle: false);
    }
    if (_weaponTypeNames.contains(resourceType)) return null;
    final titleId = titleIds[name];
    final entry = titleId == null ? null : byId[titleId];
    if (entry == null) return null;
    return (id: titleId!, kind: entry.kind, viaTitle: true);
  }

  /// 由網站物品清單 [items] 與稱號表 [titleNumbers]（稱號 → 4 位數角色編號）建立；
  /// 稱號換成 `id % 10000` 等於該編號的角色 `id`，對不到或對到多個的稱號丟掉。
  factory LangCatalog.fromSp({
    required String lang,
    required DateTime fetchedAt,
    required List<SpItem> items,
    required Map<String, int> titleNumbers,
  }) {
    final byId = <int, CatalogEntry>{};
    for (final item in items) {
      final kind = _kindByTypeKey[item.typeKey];
      if (kind == null) continue;
      byId[item.id] = (
        name: item.name,
        kind: kind,
        typeName: item.typeName,
        iconUrl: item.iconUrl,
      );
    }
    final titleIds = <String, int>{};
    titleNumbers.forEach((title, number) {
      final ids = [
        for (final e in byId.entries)
          if (e.value.kind == kItemKindCharacter && e.key % 10000 == number)
            e.key,
      ];
      if (ids.length == 1) titleIds[title] = ids.single;
    });
    return LangCatalog(
      lang: lang,
      fetchedAt: fetchedAt,
      byId: byId,
      titleIds: titleIds,
    );
  }

  /// 由 storage JSON 還原。
  factory LangCatalog.fromJson(Map<String, dynamic> json) {
    final items = (json['items'] as Map<String, dynamic>?) ?? const {};
    final byId = <int, CatalogEntry>{};
    items.forEach((k, v) {
      final id = int.tryParse(k);
      if (id == null || v is! Map<String, dynamic>) return;
      final name = v['name'] as String?;
      final kind = v['kind'] as String?;
      if (name == null || kind == null) return;
      byId[id] = (
        name: name,
        kind: kind,
        typeName: v['type_name'] as String? ?? '',
        iconUrl: v['icon_url'] as String? ?? '',
      );
    });
    final titles = (json['titles'] as Map<String, dynamic>?) ?? const {};
    return LangCatalog(
      lang: json['lang'] as String,
      fetchedAt: DateTime.parse(json['fetched_at'] as String),
      byId: byId,
      titleIds: {
        for (final e in titles.entries)
          if (e.value is int) e.key: e.value as int,
      },
    );
  }

  /// 序列化為 storage JSON。
  Map<String, dynamic> toJson() => {
    'lang': lang,
    'fetched_at': fetchedAt.toUtc().toIso8601String(),
    'items': byId.map(
      (id, v) => MapEntry('$id', {
        'name': v.name,
        'kind': v.kind,
        'type_name': v.typeName,
        'icon_url': v.iconUrl,
      }),
    ),
    'titles': titleIds,
  };
}

/// 負責 `lang_catalog/<lang>.json` 的讀寫（atomic write）。
class LangCatalogStorage {
  /// 建立 [LangCatalogStorage]，需指定資料根目錄 [baseDir]。
  LangCatalogStorage(this.baseDir);

  /// Logger 實例。
  static final _log = Logger('gacha.langconvert.catalog');

  /// 資料根目錄（語言目錄寫入其下的 `lang_catalog/` 子目錄）。
  final Directory baseDir;

  /// 回傳 [lang] 對應的目錄檔案路徑。
  File _file(String lang) => File('${baseDir.path}/lang_catalog/$lang.json');

  /// 讀取 [lang] 的目錄；不存在或解析失敗回 null。
  Future<LangCatalog?> load(String lang) async {
    final f = _file(lang);
    if (!await f.exists()) return null;
    try {
      return await _loadInBackground(f.path);
    } catch (e, st) {
      _log.warning(
        'lang catalog load failed lang=$lang, treat as missing',
        e,
        st,
      );
      return null;
    }
  }

  /// 將 [catalog] 原子寫入（`.tmp` + rename）。
  Future<void> save(LangCatalog catalog) async {
    final f = _file(catalog.lang);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(catalog.toJson()));
    await tmp.rename(f.path);
    _log.fine(
      'lang catalog saved lang=${catalog.lang} items=${catalog.byId.length}',
    );
  }
}

/// 在背景 isolate 讀取並解析 [path] 的目錄檔（整份 JSON 解析在主 isolate 上約 10 ms 以上）；錯誤原樣拋回呼叫端。
Future<LangCatalog> _loadInBackground(String path) => Isolate.run(
  () async => LangCatalog.fromJson(
    jsonDecode(await File(path).readAsString()) as Map<String, dynamic>,
  ),
);
