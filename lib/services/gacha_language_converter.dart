import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

/// 轉換結果計數（可相加聚合多帳號）。
class LangConvertResult {
  /// 建立 [LangConvertResult]。
  const LangConvertResult({
    this.total = 0,
    this.converted = 0,
    this.fromTitle = 0,
    this.unresolved = 0,
    this.accounts = 0,
    this.failedAccounts = 0,
  });

  /// 處理總筆數。
  final int total;

  /// 成功轉換筆數（含用稱號改回本名者）。
  final int converted;

  /// 其中用角色稱號對到、改回本名的筆數。
  final int fromTitle;

  /// 無法轉換、保持原狀的筆數。
  final int unresolved;

  /// 處理過的帳號數（含失敗的）。
  final int accounts;

  /// 轉換失敗、資料保持原狀的帳號數。
  final int failedAccounts;

  /// 是否每個帳號都轉換失敗。
  bool get allFailed => accounts > 0 && failedAccounts == accounts;

  /// 逐項相加。
  LangConvertResult operator +(LangConvertResult o) => LangConvertResult(
    total: total + o.total,
    converted: converted + o.converted,
    fromTitle: fromTitle + o.fromTitle,
    unresolved: unresolved + o.unresolved,
    accounts: accounts + o.accounts,
    failedAccounts: failedAccounts + o.failedAccounts,
  );
}

/// 把一份 [BannerStorage] 的紀錄名稱與類型統一成目標語言。
///
/// 每筆紀錄先在紀錄語言的目錄裡對到網站物品，再用目標語言目錄改寫 `name`、
/// `resourceType`、`languageCode`（`resourceId` 由名稱算出，會跟著新名稱變）。
/// 用稱號對到的紀錄即使已是目標語言也改成本名；對不到的紀錄完全保持原狀。
class GachaLanguageConverter {
  /// 建立 [GachaLanguageConverter]；[ensureCatalog] 取得某語言目錄，
  /// [refreshCatalog] 在有紀錄對不到時重抓過期目錄（生產環境接
  /// `LangCatalogService.ensure`／`refreshIfStale`，測試注入 fake）。
  GachaLanguageConverter({required this.ensureCatalog, this.refreshCatalog});

  /// Logger 實例。
  static final _log = Logger('gacha.langconvert');

  /// 取得某語言目錄。
  final Future<LangCatalog> Function(String lang) ensureCatalog;

  /// 重抓某語言的過期目錄；null 時對不到也不刷新。
  final Future<LangCatalog> Function(String lang)? refreshCatalog;

  /// 轉換 [data] 為 [targetLang]，回傳新的存檔與計數摘要。
  Future<({BannerStorage data, LangConvertResult result})> convert(
    BannerStorage data,
    String targetLang,
  ) async {
    final langs = {
      targetLang,
      for (final list in data.banners.values)
        for (final r in list)
          if (r.languageCode.isNotEmpty) r.languageCode,
    };
    final cats = <String, LangCatalog>{
      for (final lang in langs) lang: await ensureCatalog(lang),
    };
    var out = _convertWith(data, targetLang, cats);

    // 有紀錄對不到時視為目錄可能過期（遊戲新版新增物品），刷新用到的語言後重跑一次；
    // 單次刷新有界，網站真的還沒收錄時下次轉換再試。
    final refresh = refreshCatalog;
    if (out.misses > 0 && refresh != null) {
      _log.info(
        'unmatched records, refreshing catalogs target=$targetLang '
        'misses=${out.misses} langs=${langs.join(',')}',
      );
      for (final lang in langs) {
        try {
          cats[lang] = await refresh(lang);
        } catch (e, st) {
          // 網站連不上時沿用快取目錄，不讓已能轉換的紀錄跟著放棄。
          _log.warning(
            'catalog refresh failed, keeping cached lang=$lang',
            e,
            st,
          );
        }
      }
      out = _convertWith(data, targetLang, cats);
    }

    final result = out.result;
    _log.info(
      'converted playerId=${sanitizeUid(data.playerId)} target=$targetLang '
      'total=${result.total} converted=${result.converted} '
      'fromTitle=${result.fromTitle} unresolved=${result.unresolved}',
    );
    return (data: out.data, result: result);
  }

  /// 用已備妥的目錄 [cats] 轉換一次；`misses` 是對不到的筆數（含已是目標語言者，
  /// 供判斷是否刷新目錄）。
  ({BannerStorage data, LangConvertResult result, int misses}) _convertWith(
    BannerStorage data,
    String targetLang,
    Map<String, LangCatalog> cats,
  ) {
    final targetCat = cats[targetLang]!;
    var result = const LangConvertResult();
    var misses = 0;
    final newBanners = <String, List<GachaRecord>>{};
    data.banners.forEach((key, list) {
      final out = <GachaRecord>[];
      for (final r in list) {
        result = result + const LangConvertResult(total: 1);
        final sameLang = r.languageCode == targetLang;
        final match = cats[r.languageCode]?.match(r.name, r.resourceType);
        final entry = match == null ? null : targetCat.byId[match.id];

        // 對不到：完全保持原狀；已是目標語言者不計入「無法轉換」（同語言不記錄）。
        if (match == null || entry == null) {
          misses++;
          out.add(r);
          if (!sameLang) {
            result = result + const LangConvertResult(unresolved: 1);
          }
          continue;
        }

        // 已是目標語言且用本名對到：免轉、原樣保留、不計入「已轉換」。
        if (sameLang && !match.viaTitle) {
          out.add(r);
          continue;
        }

        out.add(
          r.copyWith(
            name: entry.name,
            resourceType: entry.typeName,
            languageCode: targetLang,
          ),
        );
        result =
            result +
            LangConvertResult(converted: 1, fromTitle: match.viaTitle ? 1 : 0);
      }
      newBanners[key] = out;
    });
    return (
      data: data.copyWith(banners: newBanners),
      result: result,
      misses: misses,
    );
  }
}
