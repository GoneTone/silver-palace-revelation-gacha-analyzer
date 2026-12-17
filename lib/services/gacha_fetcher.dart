import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';

/// 紀錄 API 回傳 `code != 0` 的失敗，[desc] 是伺服器給的錯誤碼。
class GachaApiException implements Exception {
  /// 建立 [GachaApiException]，需提供 API 的 [code] 與 [desc]。
  const GachaApiException(this.code, this.desc);

  /// API 回傳的 `code`（0 以外即失敗）。
  final int code;

  /// API 回傳的 `desc` 錯誤碼（如 `invalid_ticket`、`network_busy`）。
  final String desc;

  /// token 是否已不能用：除了 `network_busy` 以外的錯誤碼（含未知值）都算。
  bool get tokenRejected => desc != 'network_busy';

  @override
  String toString() => 'GachaApiException(code=$code, $desc)';
}

/// 紀錄 API 回傳非 200 的 HTTP 狀態碼。
class GachaHttpStatusException implements Exception {
  /// 建立 [GachaHttpStatusException]。
  const GachaHttpStatusException(this.statusCode);

  /// HTTP 狀態碼。
  final int statusCode;

  @override
  String toString() => 'GachaHttpStatusException($statusCode)';
}

/// 單一卡池這次抓到的紀錄。
class FetchedPoolResult {
  /// 建立 [FetchedPoolResult]，[records] 由新到舊。
  const FetchedPoolResult(this.records);

  /// 這次抓到的紀錄（API 回傳順序：由新到舊）；提早停止時只含較新的部分。
  final List<GachaRecord> records;
}

/// 已知會讓 token 失效的錯誤碼；其他未知值也照失效處理，但另記 warning。
const _knownTokenErrors = {
  'gacha_login_expired',
  'invalid_ticket',
  'invalid_sign',
  'invalid_params',
  'invalid_time',
  'query_failed',
  'invalid_lang',
};

/// 用單池 token 以 cursor 翻頁抓取破幕紀錄。
class GachaFetcher {
  /// 建立 [GachaFetcher]，可調整速率限制與逾時設定。
  GachaFetcher({
    this.rateLimit = const Duration(milliseconds: 600),
    this.timeout = const Duration(seconds: 15),
  });

  /// 兩次請求之間的最短間隔（頁與頁、池與池之間）；`network_busy` 的退避也由它推算。
  final Duration rateLimit;

  /// 單次 HTTP 請求超時。
  final Duration timeout;

  /// 遇到 `network_busy` 最多重試的次數。
  static const maxBusyRetries = 3;

  /// 單一卡池最多翻幾頁（每頁 5 筆，遠大於半年內可能的紀錄數）；超過視為回應異常，避免伺服器一直給新 cursor 時無限翻頁。
  static const maxPages = 2000;

  /// Logger 實例（gacha 抓取）。
  static final _log = Logger('gacha.fetcher');

  /// 翻頁抓 [cred] 所屬卡池的紀錄。
  ///
  /// [stopBefore] 為本機該卡池最新紀錄的時間：翻到某一頁有更早的紀錄就停（整頁保留）；
  /// 否則翻到 `next_cursor` 為空或已是最後一頁。[onPage] 在送出每一頁請求前，以頁碼（1 起算）
  /// 與之前各頁中比 [stopBefore] 晚的紀錄數（沒有 [stopBefore] 時為全部）呼叫，供進度畫面顯示。
  /// token 被拒或 `network_busy` 重試用完丟 [GachaApiException]；HTTP 非 200 丟
  /// [GachaHttpStatusException]；回應格式不符丟 [FormatException]。
  Future<FetchedPoolResult> fetchPool({
    required GachaCredential cred,
    required http.Client client,
    DateTime? stopBefore,
    void Function(int page, int fetched)? onPage,
  }) async {
    final records = <GachaRecord>[];
    var fetched = 0;
    var cursor = '';
    var earlyStop = false;
    var pages = 0;
    // 第 2 頁起伺服器回的 total_page 固定是 1，只採信第 1 頁的值（官方前端同樣只讀第 1 頁）。
    int? total;
    for (var page = 1; ; page++) {
      if (page > 1) await Future<void>.delayed(rateLimit);
      onPage?.call(page, fetched);
      final data = await _getPage(cred, client, page, cursor);

      final List<GachaRecord> pageRecords;
      final String next;
      final int? current;
      try {
        pageRecords = [
          for (final log in data['log_data'] as List<dynamic>)
            GachaRecord.fromApiJson(
              log as Map<String, dynamic>,
              cardPoolType: cred.poolId,
              languageCode: cred.languageCode,
            ),
        ];
        next = '${data['next_cursor'] ?? ''}';
        current = int.tryParse('${data['current_page']}');
        if (page == 1) total = int.tryParse('${data['total_page']}');
      } on TypeError catch (e) {
        throw FormatException('unexpected record list shape: $e');
      }
      records.addAll(pageRecords);
      fetched += stopBefore == null
          ? pageRecords.length
          : pageRecords.where((r) => r.time.isAfter(stopBefore)).length;
      pages = page;
      _log.fine(
        'page fetched pool_id=${cred.poolId} page=$page '
        'records=${pageRecords.length}',
      );

      if (stopBefore != null &&
          pageRecords.any((r) => r.time.isBefore(stopBefore))) {
        earlyStop = true;
        break;
      }
      if (next.isEmpty ||
          (current != null && total != null && current >= total)) {
        break;
      }
      if (page >= maxPages) {
        _log.warning('too many pages pool_id=${cred.poolId} page=$page');
        throw const FormatException('record list exceeded maxPages');
      }
      if (next == cursor) {
        _log.warning(
          'cursor did not advance pool_id=${cred.poolId} page=$page',
        );
        throw const FormatException('next_cursor did not advance');
      }
      cursor = next;
    }
    _log.info(
      'pool fetched pool_id=${cred.poolId} pages=$pages '
      'records=${records.length} '
      'early_stop=$earlyStop',
    );
    return FetchedPoolResult(records);
  }

  /// 抓第 [page] 頁並回傳 `data`；`network_busy` 時以 [rateLimit] 的 2、4、8 倍退避重試。
  Future<Map<String, dynamic>> _getPage(
    GachaCredential cred,
    http.Client client,
    int page,
    String cursor,
  ) async {
    for (var attempt = 0; ; attempt++) {
      final uri = Uri.parse('${cred.origin}${cred.listPath}').replace(
        queryParameters: {
          'page': '$page',
          'cursor': cursor,
          't': '${DateTime.now().millisecondsSinceEpoch}',
        },
      );
      final response = await client
          .get(uri, headers: {'Authorization': 'Bearer ${cred.accessToken}'})
          .timeout(timeout);
      if (response.statusCode != 200) {
        _log.warning(
          'record list http error pool_id=${cred.poolId} page=$page '
          'status=${response.statusCode}',
        );
        throw GachaHttpStatusException(response.statusCode);
      }

      final int code;
      final String desc;
      final Map<String, dynamic>? data;
      try {
        final body =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        code = body['code'] as int;
        desc = '${body['desc'] ?? ''}';
        data = body['data'] as Map<String, dynamic>?;
      } on TypeError catch (e) {
        throw FormatException('unexpected response shape: $e');
      }
      if (code == 0) {
        if (data == null) throw const FormatException('missing data');
        return data;
      }

      final error = GachaApiException(code, desc);
      if (!error.tokenRejected && attempt < maxBusyRetries) {
        _log.warning(
          'network_busy pool_id=${cred.poolId} page=$page '
          'retry=${attempt + 1}',
        );
        await Future<void>.delayed(rateLimit * (2 << attempt));
        continue;
      }
      _log.warning(
        'record list api error pool_id=${cred.poolId} page=$page '
        'code=$code desc=$desc'
        '${_knownTokenErrors.contains(desc) || !error.tokenRejected ? '' : ' (unknown desc)'}',
      );
      throw error;
    }
  }
}
