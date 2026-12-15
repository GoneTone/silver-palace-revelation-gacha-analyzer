import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';

/// 喚取記錄 API 回傳 `code != 0` 的失敗（已知 `-1`，語意待累積樣本）。
/// 取代前身版本的 [AuthExpiredException] / [RateLimitedException] / [ApiErrorException]。
class GachaApiException implements Exception {
  /// 建立 [GachaApiException]，需提供 API 的 [code] 與 [message]。
  const GachaApiException(this.code, this.message);

  /// API 回傳的 `code`（0 以外即失敗）。
  final int code;

  /// API 回傳的 `message` 字串（簡體中文，不可用於語言判斷）。
  final String message;

  @override
  String toString() => 'GachaApiException(code=$code, $message)';
}

/// 單一 cardPoolType 的整池回應（一次回傳整池，但只含約 6 個月內的紀錄）。
class FetchedPoolResult {
  /// 建立 [FetchedPoolResult]，[records] 為該池由新到舊、約 6 個月內的紀錄。
  const FetchedPoolResult(this.records);

  /// 該池約 6 個月內的紀錄（依 API 回傳順序：由新到舊）。
  final List<GachaRecord> records;
}

/// 負責呼叫抓取紀錄的 API，逐卡池各一次。
///
/// 單筆紀錄的格式見 [GachaRecord.fromApiJson]；實際抓取在階段 5 實作。
class GachaFetcher {
  /// 建立 [GachaFetcher]，可調整速率限制與逾時設定。
  GachaFetcher({
    this.rateLimit = const Duration(milliseconds: 600),
    this.timeout = const Duration(seconds: 15),
  });

  /// 兩次 API 呼叫之間的最短間隔（夾在各卡池之間，避免被擋）。
  final Duration rateLimit;

  /// 單次 HTTP 請求超時。
  final Duration timeout;

  /// Logger 實例（gacha 抓取）。
  static final _log = Logger('gacha.fetcher');

  /// 抓 [cred] 所屬卡池的紀錄。
  // shortcut: 階段 4 只接上介面，階段 5 改成 GET 翻頁抓取。
  Future<FetchedPoolResult> fetchPool({
    required GachaCredential cred,
    required http.Client client,
  }) async {
    _log.warning('fetch not implemented until phase 5 pool_id=${cred.poolId}');
    throw UnimplementedError('Silver Palace fetching lands in phase 5');
  }
}
