import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import '../../gacha_credential.dart';
import '../../log_sanitize.dart';

/// 兌換流程的記錄器。
final _log = Logger('capture.redeem');

/// 兌換請求的逾時時間。
const _redeemTimeout = Duration(seconds: 15);

/// 兌換 redirect 網址的結果。
sealed class RedeemResult {
  /// 建立結果。
  const RedeemResult();
}

/// 兌換成功，取得憑證。
final class Redeemed extends RedeemResult {
  /// 建立成功結果。
  const Redeemed(this.credential);

  /// 取得的憑證。
  final GachaCredential credential;
}

/// 伺服器回應了但沒給 token（網址失效、過期等）。
final class RedeemRejected extends RedeemResult {
  /// 建立被拒結果。
  const RedeemRejected({required this.status, this.resultCode});

  /// HTTP 狀態碼。
  final int status;

  /// 3xx 轉址網址上的 `result` 參數；沒有時為 null。
  final String? resultCode;
}

/// 連不上或逾時等網路層失敗。
final class RedeemFailed extends RedeemResult {
  /// 建立失敗結果。
  const RedeemFailed(this.error);

  /// 原始錯誤。
  final Object error;
}

/// 原樣 GET [url]（不改網址、不跟轉址）並解析入口頁取得憑證；送出到讀完 body 合計限時 [timeout]。
Future<RedeemResult> redeemRedirect(
  http.Client client,
  String url, {
  required DateTime capturedAt,
  Duration timeout = _redeemTimeout,
}) async {
  try {
    final request = http.Request('GET', Uri.parse(url))
      ..followRedirects = false;
    final response = await _send(client, request).timeout(timeout);
    final status = response.statusCode;
    if (status == 200) {
      final cred = GachaCredential.fromRedirect(
        url: url,
        html: response.body,
        capturedAt: capturedAt,
      );
      if (cred != null) {
        _log.info('redeemed status=200 pool_id=${cred.poolId}');
        return Redeemed(cred);
      }
      _log.warning(
        'redeem rejected status=200 pool_id=${request.url.queryParameters['pool_id'] ?? '-'} url=${sanitizeUrl(url)}',
      );
      return const RedeemRejected(status: 200);
    }
    final resultCode = status >= 300 && status < 400
        ? _resultCodeOf(request.url, response.headers['location'])
        : null;
    _log.warning('redeem rejected status=$status result=${resultCode ?? '-'}');
    return RedeemRejected(status: status, resultCode: resultCode);
  } on Exception catch (e, st) {
    // FormatException 的 toString 會帶截斷的原始網址，脫敏抓不到，所以只記型別。
    if (e is FormatException) {
      _log.warning(
        'redeem failed type=${e.runtimeType} url=${sanitizeUrl(url)}',
      );
    } else {
      _log.warning('redeem failed url=${sanitizeUrl(url)}', e, st);
    }
    return RedeemFailed(e);
  }
}

/// 送出 [request] 並讀完整個回應 body。
Future<http.Response> _send(
  http.Client client,
  http.BaseRequest request,
) async => http.Response.fromStream(await client.send(request));

/// 從 3xx 的 [location]（相對 [base] 解析）取 `result` 參數；沒有或格式壞掉回 null。
String? _resultCodeOf(Uri base, String? location) {
  if (location == null) return null;
  try {
    return base.resolve(location).queryParameters['result'];
  } on FormatException {
    return null;
  }
}
