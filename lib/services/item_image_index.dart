import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

/// 詳情視窗圖庫裡的一張圖：原尺寸圖片網址與標題（例如「灰姑娘 · 立繪」）。
class ItemGalleryImage {
  /// 建立 [ItemGalleryImage]。
  const ItemGalleryImage({
    required this.url,
    required this.label,
    this.group = '',
  });

  /// 圖片網址（網站的原尺寸檔，沒有時是一般尺寸）。
  final String url;

  /// 圖片名稱（例如「胸像」），已去掉物品名稱與分組那幾段。
  final String label;

  /// 所屬分組：角色為時裝名稱，動機為「初始」「心謎揭示」；空字串表示未分組。
  final String group;

  /// 由 storage JSON 還原。
  factory ItemGalleryImage.fromJson(Map<String, dynamic> j) => ItemGalleryImage(
    url: j['url'] as String? ?? '',
    label: j['label'] as String? ?? '',
    group: j['group'] as String? ?? '',
  );

  /// 寫入 storage JSON。
  Map<String, dynamic> toJson() => {'url': url, 'label': label, 'group': group};
}

/// 單一語言的詳情視窗內容（持久化於 index）。
class ItemDetailL10n {
  /// 建立 [ItemDetailL10n]。
  const ItemDetailL10n({
    required this.title,
    required this.tags,
    required this.intro,
    required this.gallery,
    this.groupDescriptions = const {},
  });

  /// 角色稱號（例如「灰姑娘」）；動機為空字串。
  final String title;

  /// 標籤：角色為屬性、身份、定位；動機為身份與「主屬性 · 數值」。
  final List<String> tags;

  /// 介紹（角色簡介；動機為兩段故事以 `<br><br>` 串起，可能含 HTML）。
  final String intro;

  /// 圖庫圖片，依網站頁面上的順序；同一分組的圖片相鄰。
  final List<ItemGalleryImage> gallery;

  /// 分組名稱 → 說明（角色為服裝介紹，可能含 HTML）；沒有說明的分組不在裡面。
  final Map<String, String> groupDescriptions;

  /// 由 storage JSON 還原；舊格式的欄位會被忽略。
  factory ItemDetailL10n.fromJson(Map<String, dynamic> j) => ItemDetailL10n(
    title: j['title'] as String? ?? '',
    tags: (j['tags'] as List?)?.whereType<String>().toList() ?? const [],
    intro: j['intro'] as String? ?? '',
    gallery:
        (j['gallery'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(ItemGalleryImage.fromJson)
            .toList() ??
        const [],
    groupDescriptions:
        (j['group_descriptions'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, v as String? ?? ''),
        ) ??
        const {},
  );

  /// 寫入 storage JSON。
  Map<String, dynamic> toJson() => {
    'title': title,
    'tags': tags,
    'intro': intro,
    'gallery': gallery.map((g) => g.toJson()).toList(),
    'group_descriptions': groupDescriptions,
  };
}

/// 單一 resourceId 的圖片索引條目（正取 / 負取 / 永久負取）。
///
/// - 正取：[iconUrl] 非空、[noImage] = false → [hasIcon] 為 true。
/// - 負取（非永久）：[noImage] = true、[permanentNoImage] = false，每次更新重試。
/// - 永久負取：[permanentNoImage] = true（確認非角色），不再重試。
class ItemImageEntry {
  /// 建立 [ItemImageEntry]。
  const ItemImageEntry({
    required this.iconUrl,
    required this.noImage,
    required this.permanentNoImage,
    this.detailByLang = const {},
    this.kind,
    this.sourceId,
  });

  /// 角色 icon 小圖 CDN URL；負取時為 null。
  final String? iconUrl;

  /// 負取標記：本物經 API 確認無圖（非角色／圖未上架）。
  final bool noImage;

  /// 永久負取標記：確認非角色、不再重試（D11 最佳化）。
  ///
  /// OPEN ITEM（R17）：判定條件待 §九 API 樣本確認前一律寫 false（每次重試），
  /// 永久負取分支尚未啟用；schema 先就位，待樣本到位再補判定。
  final bool permanentNoImage;

  /// 各語言 dialog 詳情；key 為擷取 languageCode。某 lang 不在 map = 尚未抓。
  final Map<String, ItemDetailL10n> detailByLang;

  /// 該物品的語言無關類型聚合鍵（`kItemKindCharacter`／`kItemKindWeapon`），
  /// 由網站物品清單的歸屬判定；null 代表尚未分類，
  /// `itemTypeKeyOf` 此時 fallback 回該筆的原始 `resourceType` 字串。
  final String? kind;

  /// 對到的 sp.csxylic.com 物品 `id`；null 代表尚未對到。同一物品的不同語言名稱
  /// 有不同的合成 `resourceId`，但會記下相同的 [sourceId]。
  final int? sourceId;

  /// 是否有可顯示的成功 icon（D7：是否有圖的權威判定基礎）。
  bool get hasIcon => !noImage && iconUrl != null && iconUrl!.isNotEmpty;
}

/// 跨帳號共用的物品圖片 lookup index（單表）。
class ItemImageIndex {
  /// 建立 [ItemImageIndex]。
  const ItemImageIndex({required this.items});

  /// 建立空 index。
  const ItemImageIndex.empty() : items = const {};

  /// `resourceId` → [ItemImageEntry]（含正取 / 負取 / 永久負取）。
  final Map<int, ItemImageEntry> items;

  /// 以 [resourceId] 查 entry；查無回 null。
  ItemImageEntry? lookupImage(int resourceId) => items[resourceId];
}

/// [head]（檔案開頭至少 12 bytes）是否為 PNG／JPEG／WebP／GIF 的檔頭。
bool looksLikeImageBytes(List<int> head) {
  bool startsWith(List<int> sig, [int offset = 0]) {
    if (head.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (head[offset + i] != sig[i]) return false;
    }
    return true;
  }

  return startsWith(const [0x89, 0x50, 0x4E, 0x47]) ||
      startsWith(const [0xFF, 0xD8, 0xFF]) ||
      (startsWith('RIFF'.codeUnits) && startsWith('WEBP'.codeUnits, 8)) ||
      startsWith('GIF8'.codeUnits);
}

/// 負責 `item_image_index.json` 的讀寫（atomic write，跨帳號共用）。
class ItemImageIndexStorage {
  /// 建立 [ItemImageIndexStorage]，需指定圖檔快取根目錄 [baseDir]。
  ItemImageIndexStorage(this.baseDir);

  /// Logger 實例。
  static final _log = Logger('item_image.storage');

  /// 資料根目錄。
  final Directory baseDir;

  /// index 檔路徑。
  File get _file => File('${baseDir.path}/item_image_index.json');

  /// 讀取 index；檔案不存在或解析失敗回空 index。
  Future<ItemImageIndex> load() async {
    final f = _file;
    if (!await f.exists()) return const ItemImageIndex.empty();
    try {
      final text = await f.readAsString();
      final json = jsonDecode(text) as Map<String, dynamic>;
      final itemsJson = (json['items'] as Map<String, dynamic>?) ?? const {};
      final items = <int, ItemImageEntry>{};
      itemsJson.forEach((k, v) {
        final id = int.tryParse(k);
        if (id == null || v is! Map<String, dynamic>) return;
        items[id] = ItemImageEntry(
          iconUrl: v['icon_url'] as String?,
          noImage: (v['no_image'] as bool?) ?? false,
          permanentNoImage: (v['permanent_no_image'] as bool?) ?? false,
          detailByLang: _detailByLangFromJson(v['detail_by_lang']),
          kind: v['kind'] as String?,
          sourceId: v['source_id'] as int?,
        );
      });
      return ItemImageIndex(items: items);
    } catch (e, st) {
      _log.warning('load failed, return empty index', e, st);
      return const ItemImageIndex.empty();
    }
  }

  /// 將 [index] 寫回磁碟（atomic rename）。
  Future<void> save(ItemImageIndex index) async {
    final json = {
      'version': 2,
      'items': index.items.map(
        (k, v) => MapEntry('$k', {
          'icon_url': v.iconUrl,
          'no_image': v.noImage,
          'permanent_no_image': v.permanentNoImage,
          'detail_by_lang': v.detailByLang.map(
            (l, d) => MapEntry(l, d.toJson()),
          ),
          'kind': v.kind,
          'source_id': v.sourceId,
        }),
      ),
    };
    await baseDir.create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json));
    await tmp.rename(_file.path);
    _log.fine('saved items=${index.items.length}');
  }

  /// 將 index 重設為空，用於「強制重抓所有物品圖片」操作。
  Future<void> clearAll() async {
    await save(const ItemImageIndex.empty());
    _log.info('clearAll: index reset to empty');
  }

  /// 已執行過 [purgeNonImageFiles] 的標記檔名（放在 [baseDir]）。
  static const _purgedMarker = '.non_image_purged_v1';

  /// 刪除 [baseDir] 內「內容不是圖片」的圖片快取檔（例如網站改版期間存下的 HTML 錯誤頁），回傳刪除數。
  /// 刪掉後 [needsItemImageFetch] 會因檔案不存在而重新下載。
  ///
  /// 只檢查 icon／立繪的檔名（`.tmp` 暫存檔、其他檔案與子目錄不碰），且只執行一次：
  /// 完成後留下標記檔，之後直接回 0（下載端已會擋掉非圖片，不會再產生壞檔）。
  Future<int> purgeNonImageFiles() async {
    final marker = File('${baseDir.path}/$_purgedMarker');
    if (!await baseDir.exists() || await marker.exists()) return 0;
    var deleted = 0;
    await for (final entity in baseDir.list()) {
      if (entity is! File) continue;
      final path = entity.path;
      final isImageCache =
          path.contains('_icon.') || path.contains('_illustration');
      if (!isImageCache || path.endsWith('.tmp')) continue;
      try {
        final raf = await entity.open();
        final head = await raf.read(12);
        await raf.close();
        if (looksLikeImageBytes(head)) continue;
        await entity.delete();
        deleted++;
      } catch (e, st) {
        _log.warning('purgeNonImageFiles skip ${sanitizeFsPath(path)}', e, st);
      }
    }
    await marker.writeAsString('');
    if (deleted > 0) {
      _log.warning(
        'purgeNonImageFiles: removed $deleted non-image cache files',
      );
    }
    return deleted;
  }

  /// 刪除 [baseDir] 內所有圖檔並重建空目錄。
  /// 目錄不存在時直接建立；失敗（權限被鎖等）直接拋給呼叫方處理。
  Future<void> wipeCacheDirectory() async {
    if (await baseDir.exists()) {
      await baseDir.delete(recursive: true);
    }
    await baseDir.create(recursive: true);
    _log.info(
      'wipeCacheDirectory: cache cleared at ${sanitizeFsPath(baseDir.path)}',
    );
  }

  /// 刪除 [baseDir] 內所有圖庫大圖檔（檔名含 `_illustration`），
  /// 保留 icon 小圖；回傳刪除的檔案數。index 不動 —— 下次打開角色詳情會 lazy
  /// 重新下載造型圖。
  Future<int> deleteIllustrationCacheFiles() async {
    if (!await baseDir.exists()) return 0;
    var deleted = 0;
    await for (final entity in baseDir.list()) {
      if (entity is! File) continue;
      if (entity.path.contains('_illustration')) {
        await entity.delete();
        deleted++;
      }
    }
    _log.info(
      'deleteIllustrationCacheFiles: removed $deleted files'
      ' from ${sanitizeFsPath(baseDir.path)}',
    );
    return deleted;
  }
}

/// 推導 icon 的 cache 路徑：`<resourceId>_icon.<ext>`。
File itemIconCacheFile({
  required Directory baseDir,
  required int resourceId,
  required String url,
}) {
  return File('${baseDir.path}/${resourceId}_icon.${_extFromUrl(url)}');
}

/// 原子寫入圖檔：先寫 `<target>.tmp` 再 rename 覆蓋目標。
///
/// 避免讀取端（[FileImage]）在寫入過程中讀到 0-byte／半寫檔——空檔載入失敗會被
/// Flutter ImageCache 以路徑為 key 快取住，需換頁 evict 或重啟才恢復。rename 在
/// 同磁碟上為原子操作，讀取端只會看到「檔案不存在」或「完整檔案」兩種狀態。
Future<void> writeImageFileAtomic(File target, List<int> bytes) async {
  // 確保父目錄存在：使用者可能手動刪掉整個 cache 資料夾，此時直接寫會丟例外。
  await target.parent.create(recursive: true);
  final tmp = File('${target.path}.tmp');
  await tmp.writeAsBytes(bytes, flush: true);
  await tmp.rename(target.path);
}

/// 判斷某 [resourceId] 是否需要（重新）抓圖。
///
/// 回傳 true 的情形：(1) index 無此紀錄；(2) 負取且非永久（每次更新重試）；
/// (3) index 標記正取（[ItemImageEntry.hasIcon]）但對應 icon cache 檔已不存在——
/// 例如使用者手動刪除快取資料夾，使記憶體 index 與磁碟不同步。少了 (3) 的話，
/// 檔案被刪後 worklist 仍視為「已抓」而永不補圖，需重啟讓 index 從磁碟重載才恢復。
bool needsItemImageFetch({
  required ItemImageEntry? existing,
  required Directory cacheDir,
  required int resourceId,
}) {
  if (existing == null) return true;
  if (existing.noImage) return !existing.permanentNoImage;
  if (existing.hasIcon) {
    return !itemIconCacheFile(
      baseDir: cacheDir,
      resourceId: resourceId,
      url: existing.iconUrl!,
    ).existsSync();
  }
  return false;
}

/// 推導造型 formation 大圖的 cache 路徑：
/// `<resourceId>_illustration_<urlToken>.<ext>`。
///
/// 保留 `_illustration` token 讓快取用量／清除沿用既有比對；urlToken 取自 URL 末段
/// 檔名，讓同角色多造型各有獨立檔、不互相覆蓋。
File itemIllustrationCacheFile({
  required Directory baseDir,
  required int resourceId,
  required String url,
}) {
  return File(
    '${baseDir.path}/${resourceId}_illustration_'
    '${_urlToken(url)}.${_extFromUrl(url)}',
  );
}

/// 由 [url] 末段檔名取安全 token（去 query／副檔名、非 `[A-Za-z0-9_]` 換成 `_`）。
String _urlToken(String url) {
  final qIdx = url.indexOf('?');
  final clean = qIdx >= 0 ? url.substring(0, qIdx) : url;
  var base = clean.substring(clean.lastIndexOf('/') + 1);
  final dot = base.lastIndexOf('.');
  if (dot > 0) base = base.substring(0, dot);
  final token = base.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
  return token.isEmpty ? 'x' : token;
}

/// 從 storage JSON 還原 `detail_by_lang`；缺/型別不符回空 map。
Map<String, ItemDetailL10n> _detailByLangFromJson(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, ItemDetailL10n>{};
  raw.forEach((k, v) {
    if (k is String && v is Map<String, dynamic>) {
      out[k] = ItemDetailL10n.fromJson(v);
    }
  });
  return out;
}

/// 從 [url] 推導副檔名（無則回 `png`）。
String _extFromUrl(String url) {
  if (url.isEmpty) return 'png';
  final qIdx = url.indexOf('?');
  final clean = qIdx >= 0 ? url.substring(0, qIdx) : url;
  final dotIdx = clean.lastIndexOf('.');
  final slashIdx = clean.lastIndexOf('/');
  if (dotIdx <= slashIdx || dotIdx == clean.length - 1) return 'png';
  final ext = clean.substring(dotIdx + 1).toLowerCase();
  const allowed = {'png', 'jpg', 'jpeg', 'webp', 'gif'};
  return allowed.contains(ext) ? ext : 'png';
}
