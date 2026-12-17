import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';

/// 目錄超過這個時間才在「有對不到的紀錄」時重抓（見 [LangCatalogService.refreshIfStale]）。
const kCatalogRefreshAge = Duration(hours: 24);

/// 解析某語言的物品目錄：先讀本地快取，缺則抓 sp.csxylic.com 的物品清單與稱號、建檔、回傳。
/// 同一實例以記憶體 memo 避免單次轉換內重複讀檔／抓取。
class LangCatalogService {
  /// 建立 [LangCatalogService]。
  LangCatalogService({
    required this.storage,
    required this.fetcher,
    required this.clientFactory,
  });

  /// Logger 實例。
  static final _log = Logger('gacha.langconvert.catalog');

  /// 目錄持久化。
  final LangCatalogStorage storage;

  /// sp.csxylic.com 抓取器。
  final ItemImageFetcher fetcher;

  /// 建立 http client 的工廠（每次抓取用後即關）。
  final http.Client Function() clientFactory;

  /// 單次執行的記憶體快取；刻意不設過期／刷新路徑（disk 為真相，spec 非目標），
  /// 來回切換資料語言會重用已抓的目錄而不重抓。
  final Map<String, LangCatalog> _memo = {};

  /// 取得 [lang] 目錄：memo → 本地 → 抓取並落地。網路失敗時拋出（呼叫端決定如何處理）。
  ///
  /// [forceRefresh] 為 true 時略過 memo／本地快取，強制重抓並覆寫（供「目錄過期、
  /// 出現新物品」時刷新；見 `GachaLanguageConverter` 的未命中自動刷新）。
  Future<LangCatalog> ensure(String lang, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final memo = _memo[lang];
      if (memo != null) return memo;

      final cached = await storage.load(lang);
      if (cached != null) {
        _memo[lang] = cached;
        _log.fine('lang catalog from disk lang=$lang');
        return cached;
      }
    }

    final client = clientFactory();
    try {
      final items = await fetcher.fetchItems(lang: lang, client: client);
      if (items == null) throw StateError('catalog unavailable lang=$lang');
      final titles = await fetcher.fetchCharacterTitles(
        lang: lang,
        client: client,
      );
      if (titles == null) {
        _log.warning('lang catalog without titles lang=$lang, marked stale');
      }
      final lc = LangCatalog.fromSp(
        lang: lang,
        // 稱號沒抓到時記成很久以前抓的，下次有對不到的紀錄就會重抓。
        fetchedAt: titles == null ? DateTime.utc(1970) : DateTime.now().toUtc(),
        items: items,
        titleNumbers: titles ?? const {},
      );
      await storage.save(lc);
      _memo[lang] = lc;
      _log.info(
        'lang catalog fetched lang=$lang items=${lc.byId.length} '
        'titles=${lc.titleIds.length}',
      );
      return lc;
    } finally {
      client.close();
    }
  }

  /// 取得 [lang] 目錄；目錄抓取時間早於 [kCatalogRefreshAge] 才強制重抓。供「有對不到
  /// 的紀錄」時使用，網站補上新物品後能對到，又不會每次更新都重抓。
  Future<LangCatalog> refreshIfStale(String lang) async {
    final current = await ensure(lang);
    final age = DateTime.now().toUtc().difference(current.fetchedAt);
    if (age < kCatalogRefreshAge) return current;
    _log.info('lang catalog stale lang=$lang age=${age.inHours}h, refreshing');
    return ensure(lang, forceRefresh: true);
  }
}
