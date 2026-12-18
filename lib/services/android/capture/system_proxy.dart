import 'package:logging/logging.dart';

import 'shell_exec.dart';

/// 系統代理控制的記錄器。
final _log = Logger('capture.system_proxy');

/// 讀取全域代理設定的指令。
const getProxyCommand = 'settings get global http_proxy';

/// 清除全域代理的指令（先設 `:0` 讓 App 立刻放掉代理，再刪除設定）。
const _clearProxyCommand =
    'settings put global http_proxy :0 && settings delete global http_proxy';

/// 可安全嵌入 shell 指令的代理值格式。
final _safeProxyValue = RegExp(r'^[A-Za-z0-9.\-\[\]:]{1,255}$');

/// 解析 `settings get` 的輸出；空字串、`null`、`:0` 視為無代理而回傳 null。
String? parseProxyValue(String output) {
  final v = output.trim();
  return v.isEmpty || v == 'null' || v == ':0' ? null : v;
}

/// 代理值是否只含安全字元（玩家原值屬不可信輸入，嵌入指令前必須通過）。
bool isSafeProxyValue(String value) => _safeProxyValue.hasMatch(value);

/// 把全域代理指向本機 [port] 的指令。
String setProxyCommand(int port) =>
    'settings put global http_proxy 127.0.0.1:$port';

/// 還原代理的指令；[original] 為 null 或不安全時一律還原成無代理。
String restoreProxyCommand(String? original) =>
    original != null && isSafeProxyValue(original)
    ? 'settings put global http_proxy $original'
    : _clearProxyCommand;

/// 產生脫離本 App 存活的看門狗指令：App 行程消失時代理仍指向 [port] 就還原。
///
/// 開頭的 `trap '' HUP` 不可省：App 走 ADB 舊版 `shell:` 服務，指令結束時
/// adbd 會對背景行程送 SIGHUP，光靠 `setsid` 擋不住（2026-12-18 實機驗證）。
String watchdogCommand({
  required int port,
  required String appPackage,
  required String? original,
}) =>
    'trap \'\' HUP; setsid sh -c \'while :; do p=\$(settings get global http_proxy); '
    '[ "\$p" = "127.0.0.1:$port" ] || exit 0; '
    'pidof $appPackage >/dev/null || '
    '{ ${restoreProxyCommand(original)}; exit 0; }; '
    'sleep 2; done\' </dev/null >/dev/null 2>&1 &';

/// 系統代理操作失敗時丟出的例外。
class SystemProxyException implements Exception {
  /// 失敗原因。
  final String message;

  /// 以 [message] 建立例外。
  SystemProxyException(this.message);

  @override
  String toString() => 'SystemProxyException: $message';
}

/// 透過 shell 讀取、設定、還原系統全域代理，並啟動還原看門狗。
class SystemProxyController {
  /// 在手機上執行指令的函式。
  final ShellExec _exec;

  /// 以 [exec] 建立控制器。
  SystemProxyController(this._exec);

  /// 讀取目前的代理值，無代理時回傳 null。
  Future<String?> readCurrent() async {
    final value = parseProxyValue(shellText(await _exec(getProxyCommand)));
    _log.info('read current proxy hasCustomValue=${value != null}');
    return value;
  }

  /// 把系統代理指向本機 [port]，並確認設定已生效。
  Future<void> apply(int port) async {
    await _exec(setProxyCommand(port));
    final now = parseProxyValue(shellText(await _exec(getProxyCommand)));
    if (now != '127.0.0.1:$port') {
      _log.warning('apply not effective port=$port');
      throw SystemProxyException('apply not effective');
    }
    _log.info('proxy applied port=$port');
  }

  /// 還原成 [original]（null 表示無代理）。
  Future<void> restore(String? original) async {
    final safe = original == null || isSafeProxyValue(original);
    if (!safe) {
      _log.warning('original proxy value is unsafe, restoring to cleared');
    }
    await _exec(restoreProxyCommand(original));
    _log.info('proxy restored hasCustomValue=${original != null && safe}');
  }

  /// 啟動看門狗，App 意外消失時代理仍會被還原。
  Future<void> startWatchdog({
    required int port,
    required String appPackage,
    required String? original,
  }) async {
    await _exec(
      watchdogCommand(port: port, appPackage: appPackage, original: original),
    );
    _log.info('watchdog started port=$port hasCustomValue=${original != null}');
  }
}
