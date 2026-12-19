import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

/// Logger 實例（item_image.fetcher 命名空間）。
final _log = Logger('item_image.fetcher');

/// sp.csxylic.com 網站根網址（物品清單、搜尋索引、詳情頁與圖片都在這個網域下）。
const kSpBaseUrl = 'https://sp.csxylic.com';

/// 把網站內容裡的圖片網址補成絕對網址：根路徑、相對路徑與 `//` 開頭都以網站首頁解析；
/// 空字串原樣回傳。
String spAbsoluteUrl(String url) =>
    url.isEmpty ? url : Uri.parse('$kSpBaseUrl/').resolve(url).toString();

/// App 語言碼 → 網站語言碼；只收網站有資料的 12 種語言。
const _spLangByApp = {
  'zh-Hans': 'zh',
  'zh-Hant': 'zhtw',
  'en': 'en',
  'ja': 'ja',
  'ko': 'ko',
  'de': 'de',
  'es': 'es',
  'fr': 'fr',
  'id': 'id',
  'pt': 'pt',
  'ru': 'ru',
  'th': 'th',
};

/// 網站物品清單裡破幕會出現的類型（簡中 `typeKey`）：角色與動機。
const _spRevelationTypeKeys = {'角色', '动机'};

/// 把 App 語言碼（紀錄的 `languageCode`）轉成網站語言碼；網站不支援回 null。
String? spLangOf(String languageCode) => _spLangByApp[languageCode];

/// 把網站語言碼轉回 App 語言碼（`zh` → `zh-Hans`、`zhtw` → `zh-Hant`，其餘同名）。
String appLangOfSp(String spLang) => switch (spLang) {
  'zh' => 'zh-Hans',
  'zhtw' => 'zh-Hant',
  _ => spLang,
};

/// 網站物品清單的一筆角色或動機；[iconUrl] 是絕對網址。
typedef SpItem = ({
  int id,
  String name,
  String typeKey,
  String typeName,
  int rarity,
  String iconUrl,
});

/// 組物品在網站上的詳情頁網址：角色用 4 位數角色編號（`id % 10000`），動機用完整 id。
String spItemPageUrl({required int sourceId, required String kind}) =>
    kind == kItemKindCharacter
    ? '$kSpBaseUrl/characters/${sourceId % 10000}/'
    : '$kSpBaseUrl/motives/$sourceId/';

/// 探索到的網站資料檔路徑：語言碼（網站）→ 物品清單／搜尋索引的路徑。
typedef _SpDataPaths = ({
  Map<String, String> items,
  Map<String, String> search,
});

/// 從一段 JS 裡擷取所有物品清單與搜尋索引的路徑（只認檔名樣式，不解析 JS 結構，
/// 網站把資料表搬到別的腳本時仍找得到）。
_SpDataPaths _scanDataPaths(String js) {
  Map<String, String> scan(RegExp re) => {
    for (final m in re.allMatches(js)) m.group(1)!: m.group(0)!,
  };
  return (
    items: scan(RegExp(r'/data/items-([a-z]+)\.[A-Za-z0-9_-]+\.json')),
    search: scan(RegExp(r'/search/index-([a-z]+)\.[A-Za-z0-9_-]+\.json')),
  );
}

/// sp.csxylic.com 用戶端：探索資料檔、抓物品清單、角色稱號與詳情頁，外加通用圖檔下載。
class ItemImageFetcher {
  /// 建立 [ItemImageFetcher]，可調整下載並行度與逾時。
  ItemImageFetcher({
    this.downloadConcurrency = 8,
    this.timeout = const Duration(seconds: 10),
  });

  /// download 階段 worker-pool 同時 in-flight 上限。
  final int downloadConcurrency;

  /// 單次 HTTP 請求超時。
  final Duration timeout;

  /// 探索成功的網站資料檔路徑；資料檔回 404 時清掉，下次重新探索。
  _SpDataPaths? _spPaths;

  /// 抓 [lang]（App 語言碼）的網站物品清單，只留角色與動機；任何一步失敗回 null。
  Future<List<SpItem>?> fetchItems({
    required String lang,
    required http.Client client,
  }) async {
    final spLang = spLangOf(lang);
    if (spLang == null) {
      _log.warning('sp items unsupported lang=$lang');
      return null;
    }
    final json = await _fetchDataJson(spLang, search: false, client: client);
    if (json == null) return null;
    try {
      final raw = (json as Map<String, dynamic>)['items'] as List<dynamic>;
      final items = <SpItem>[];
      for (final e in raw.whereType<Map<String, dynamic>>()) {
        final typeKey = e['typeKey'];
        if (!_spRevelationTypeKeys.contains(typeKey)) continue;
        final id = e['id'];
        final name = e['name'];
        if (id is! int || name is! String || name.isEmpty) continue;
        final icon = e['icon'] as String? ?? '';
        items.add((
          id: id,
          name: name,
          typeKey: typeKey as String,
          typeName: e['typeName'] as String? ?? '',
          rarity: e['rarity'] as int? ?? 0,
          iconUrl: spAbsoluteUrl(icon),
        ));
      }
      if (items.isEmpty) {
        _log.warning(
          'sp items step=filter no character/motive entries lang=$spLang '
          'raw=${raw.length}',
        );
        return null;
      }
      _log.info('sp items lang=$spLang count=${items.length}');
      return items;
    } catch (e, st) {
      _log.warning('sp items parse failed lang=$spLang', e, st);
      return null;
    }
  }

  /// 抓 [lang]（App 語言碼）搜尋索引裡的角色稱號 → 4 位數角色編號。摘要每一段都當候選
  /// （稱號不一定在固定位置）；同一段對到多個角色時剔除（男女主角共用的稱號，以及元素、
  /// 定位、星等這類通用字）。任何一步失敗回 null。
  Future<Map<String, int>?> fetchCharacterTitles({
    required String lang,
    required http.Client client,
  }) async {
    final spLang = spLangOf(lang);
    if (spLang == null) {
      _log.warning('sp titles unsupported lang=$lang');
      return null;
    }
    final json = await _fetchDataJson(spLang, search: true, client: client);
    if (json == null) return null;
    try {
      final map = json as Map<String, dynamic>;
      final categories = (map['m'] as List<dynamic>).cast<String>();
      final charIdx = categories.indexOf('characters');
      if (charIdx < 0) {
        _log.warning('sp titles no characters category lang=$spLang');
        return null;
      }
      final ids = <String, Set<int>>{};
      for (final row
          in (map['r'] as List<dynamic>).whereType<List<dynamic>>()) {
        if (row.length < 4 || row[0] != charIdx) continue;
        final id = row[1];
        final summary = row[3];
        if (id is! int || summary is! String) continue;
        for (final segment in summary.split(' · ')) {
          final key = segment.trim();
          if (key.isNotEmpty) (ids[key] ??= {}).add(id);
        }
      }
      final titles = {
        for (final e in ids.entries)
          if (e.value.length == 1) e.key: e.value.single,
      };
      _log.info(
        'sp titles lang=$spLang v=${map['v']} count=${titles.length} '
        'ambiguous=${ids.length - titles.length}',
      );
      return titles;
    } catch (e, st) {
      _log.warning('sp titles parse failed lang=$spLang', e, st);
      return null;
    }
  }

  /// 抓物品的網站詳情頁 HTML（網址見 [spItemPageUrl]）；失敗回 null。
  Future<String?> fetchItemPage({
    required int sourceId,
    required String kind,
    required http.Client client,
  }) async {
    final res = await _getText(
      spItemPageUrl(sourceId: sourceId, kind: kind),
      client,
      step: 'page id=$sourceId',
    );
    return res.body;
  }

  /// 抓網站資料檔（[search] 為 true 時是搜尋索引，否則是物品清單）並解成 JSON。
  /// 資料檔回 404 代表網站已改版換檔名，清掉探索結果重新探索一次。
  Future<Object?> _fetchDataJson(
    String spLang, {
    required bool search,
    required http.Client client,
  }) async {
    final kind = search ? 'search' : 'items';
    for (var attempt = 0; attempt < 2; attempt++) {
      final paths = await _discoverSpPaths(client);
      if (paths == null) return null;
      final path = (search ? paths.search : paths.items)[spLang];
      if (path == null) {
        _log.warning('sp discover no $kind file lang=$spLang');
        return null;
      }
      final res = await _getText(
        '$kSpBaseUrl$path',
        client,
        step: '$kind lang=$spLang',
      );
      if (res.status == 404 && attempt == 0) {
        _log.info('sp $kind file gone path=$path, rediscovering');
        _spPaths = null;
        continue;
      }
      final body = res.body;
      if (body == null) return null;
      try {
        return jsonDecode(body);
      } catch (e, st) {
        _log.warning('sp $kind json invalid lang=$spLang', e, st);
        return null;
      }
    }
    return null;
  }

  /// 從首頁找出 Base 腳本，再從 Base（或它匯入的資產清單）找出各語言資料檔路徑；
  /// 成功的結果快取在實例上。任何一步失敗回 null。
  Future<_SpDataPaths?> _discoverSpPaths(http.Client client) async {
    final cached = _spPaths;
    if (cached != null) return cached;
    final home = (await _getText('$kSpBaseUrl/', client, step: 'home')).body;
    if (home == null) return null;
    final basePath = RegExp(
      r'/_astro/Base\.astro[^"]*\.js',
    ).firstMatch(home)?.group(0);
    if (basePath == null) {
      _log.warning('sp discover step=base script not found in home');
      return null;
    }
    final baseJs = (await _getText(
      '$kSpBaseUrl$basePath',
      client,
      step: 'base',
    )).body;
    if (baseJs == null) return null;
    var paths = _scanDataPaths(baseJs);
    var source = basePath;
    if (paths.items.isEmpty) {
      final manifest = RegExp(
        r'\./(asset-manifest\.[A-Za-z0-9_-]+\.js)',
      ).firstMatch(baseJs)?.group(1);
      if (manifest == null) {
        _log.warning('sp discover step=manifest import not found in $basePath');
        return null;
      }
      source =
          '${basePath.substring(0, basePath.lastIndexOf('/') + 1)}$manifest';
      final manifestJs = (await _getText(
        '$kSpBaseUrl$source',
        client,
        step: 'manifest',
      )).body;
      if (manifestJs == null) return null;
      paths = _scanDataPaths(manifestJs);
      if (paths.items.isEmpty) {
        _log.warning('sp discover step=data paths not found in $source');
        return null;
      }
    }
    _log.info(
      'sp discover source=$source items=${paths.items.keys.join(',')} '
      'search=${paths.search.keys.join(',')}',
    );
    return _spPaths = paths;
  }

  /// GET [url]；2xx 時回 UTF-8 文字，其餘 body 為 null 並以 [step] 記下狀態碼
  /// （連線失敗時 status 也是 null）。
  Future<({int? status, String? body})> _getText(
    String url,
    http.Client client, {
    required String step,
  }) async {
    try {
      final res = await client.get(Uri.parse(url)).timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _log.warning('sp $step non-2xx status=${res.statusCode}');
        return (status: res.statusCode, body: null);
      }
      return (status: res.statusCode, body: utf8.decode(res.bodyBytes));
    } catch (e, st) {
      _log.warning('sp $step request failed', e, st);
      return (status: null, body: null);
    }
  }

  /// GET [url] 的圖檔 bytes；任何失敗（非 2xx／例外／內容不是圖片）回 null，caller 不寫檔
  /// 並於下次更新重試。
  Future<Uint8List?> downloadImage(String url, http.Client client) async {
    final res = await _downloadImageOnce(url, client);
    if (res.notImage) {
      _log.warning(
        'download not an image type=${res.contentType} bytes=${res.length} '
        'url=${sanitizeUrl(url)}',
      );
    }
    return res.bytes;
  }

  /// 對 [url] 發一次 GET；2xx 且內容是圖片（[looksLikeImageBytes]）才回傳 bytes。
  /// `notImage` 為 true 表示 2xx 但內容不是圖片。
  Future<({Uint8List? bytes, bool notImage, String? contentType, int length})>
  _downloadImageOnce(String url, http.Client client) async {
    const failed = (bytes: null, notImage: false, contentType: null, length: 0);
    try {
      final res = await client.get(Uri.parse(url)).timeout(timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final bytes = res.bodyBytes;
        final isImage = looksLikeImageBytes(bytes);
        return (
          bytes: isImage ? bytes : null,
          notImage: !isImage,
          contentType: res.headers['content-type'],
          length: bytes.length,
        );
      }
      _log.warning(
        'download non-2xx status=${res.statusCode} url=${sanitizeUrl(url)}',
      );
      return failed;
    } catch (e, st) {
      _log.warning('download failed url=${sanitizeUrl(url)}', e, st);
      return failed;
    }
  }
}
