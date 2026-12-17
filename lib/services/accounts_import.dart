import 'dart:convert';
import 'dart:isolate';

import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/models/accounts_bundle.dart';

/// Logger 實例（帳號匯入/匯出）。
final _log = Logger('accounts.io');

/// 匯入檔不是由本軟體匯出（`app` 識別碼缺少或不符）時拋出。
class ForeignBundleException implements Exception {
  /// 建立 [ForeignBundleException]。
  const ForeignBundleException();

  @override
  String toString() => 'ForeignBundleException';
}

/// 在背景 isolate 跑 [importAccounts]：數 MB 的 JSON 解析在主 isolate 會卡住畫面。
///
/// 例外（[FormatException]、[ForeignBundleException]、[UnsupportedSchemaVersionException]）
/// 原樣傳回呼叫端；背景 isolate 內的 log 不會寫進 App 的紀錄，由呼叫端依例外記錄。
Future<AccountsBundle> importAccountsInBackground(String text) =>
    Isolate.run(() => importAccounts(text));

/// 把 JSON 文字解析回 [AccountsBundle]。
/// schema 版本過新時拋出 [UnsupportedSchemaVersionException]；
/// 非本軟體產生的備份時拋出 [ForeignBundleException]；
/// 其餘結構或型別不符統一拋出 [FormatException]，皆供 UI 挑在地化文案顯示。
AccountsBundle importAccounts(String text) {
  Object? raw;
  try {
    raw = jsonDecode(text);
  } catch (e, st) {
    _log.warning('import failed: invalid JSON', e, st);
    throw const FormatException('Invalid JSON');
  }
  if (raw is! Map<String, dynamic>) {
    _log.warning('import failed: top-level not an object');
    throw const FormatException('Top-level value must be an object');
  }
  // 本軟體匯出的檔一定帶 app；沒有 app 欄位或 app 不符的檔案都不是本軟體匯出的。
  final app = raw['app'];
  if (app != accountsBundleAppId) {
    _log.warning('import failed: foreign bundle (app=$app)');
    throw const ForeignBundleException();
  }
  try {
    return AccountsBundle.fromJson(raw);
  } on UnsupportedSchemaVersionException catch (e) {
    _log.warning('import failed: unsupported schema version ${e.version}');
    rethrow;
  } on FormatException catch (e) {
    _log.warning('import failed: ${e.message}');
    rethrow;
  } catch (e, st) {
    _log.warning('import failed: parse error', e, st);
    throw FormatException('Failed to parse: $e');
  }
}
