import 'package:logging/logging.dart';

import '../shell_exec.dart';

/// 系統代理控制的記錄器。
final _log = Logger('capture.system_proxy');

/// 讀取全域代理設定的指令。
const getProxyCommand = 'settings get global http_proxy';

/// 清除全域代理的指令：只寫 `:0`，不刪除。
///
/// 系統監看 `http_proxy` 後非同步讀當下的值，非空才更新 `global_http_proxy_host`／`port`；
/// 緊接著刪除會讓它讀到空值而跳過，真正生效的全域代理就殘留在本機代理上。
const _clearProxyCommand = 'settings put global http_proxy :0';

/// 可安全嵌入 shell 指令的代理值格式。
final _safeProxyValue = RegExp(r'^[A-Za-z0-9._\-\[\]:]{1,255}$');

/// 可安全嵌入 shell 指令的套件名格式。
final _safePackageName = RegExp(r'^[A-Za-z0-9._]+$');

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

/// [original] 是否為可原樣寫回的代理值（非 null 且通過 [isSafeProxyValue]）。
bool _restorable(String? original) =>
    original != null && isSafeProxyValue(original);

/// 還原代理的指令；[original] 為 null 或不安全時一律還原成無代理。
///
/// 值包在雙引號裡，避免 IPv6 的 `[`、`]` 被 shell 當成萬用字元；
/// 安全值不含引號，嵌進看門狗的單引號腳本也不會斷開。
String restoreProxyCommand(String? original) => _restorable(original)
    ? 'settings put global http_proxy "$original"'
    : _clearProxyCommand;

/// 產生脫離本 App 存活的看門狗指令：App 行程消失時代理仍指向 [port] 就還原。
///
/// 讀不到值（空輸出）不代表代理已被改掉，連續讀不到超過 5 次才結束。
///
/// 開頭的 `trap '' HUP` 不可省：App 走 ADB 舊版 `shell:` 服務，指令結束時
/// adbd 會對背景行程送 SIGHUP，光靠 `setsid` 擋不住（2026-12-18 實機驗證）。
/// root 路徑下這個 `trap` 也會留在常駐的 `su` shell 裡，無害。
///
/// [appPackage] 會直接嵌進指令，含 `[A-Za-z0-9._]` 以外的字元時丟 [ArgumentError]。
///
/// 不安全的原值在這裡（與其他 shell 路徑）一律改成清除代理；Kotlin 端則透過
/// Settings API 原樣寫回，不經 shell，兩者都安全。
String watchdogCommand({
  required int port,
  required String appPackage,
  required String? original,
}) {
  if (!_safePackageName.hasMatch(appPackage)) {
    throw ArgumentError.value(appPackage, 'appPackage', 'unsafe package name');
  }
  return 'trap \'\' HUP; setsid sh -c \'n=0; while :; do p=\$(settings get global http_proxy); '
      'if [ "\$p" = "127.0.0.1:$port" ]; then n=0; '
      'pidof $appPackage >/dev/null || '
      '{ ${restoreProxyCommand(original)}; exit 0; }; '
      'elif [ -n "\$p" ] || [ \$n -ge 5 ]; then exit 0; else n=\$((n+1)); fi; '
      'sleep 2; done\' </dev/null >/dev/null 2>&1 &';
}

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
    if (original != null && !_restorable(original)) {
      _log.warning('original proxy value is unsafe, restoring to cleared');
    }
    await _exec(restoreProxyCommand(original));
    _log.info('proxy restored hasCustomValue=${_restorable(original)}');
  }

  /// 代理仍指向本機 [port] 時還原成 [original] 並讀回確認；回傳代理是否已不再指向本機代理。
  ///
  /// 已不是本機代理（玩家自己改過或早已還原）就不寫入，直接當成已還原；shell 失敗照常丟出。
  Future<bool> restoreIfOurs(int port, String? original) async {
    final ours = '127.0.0.1:$port';
    if (await _readStrict() != ours) {
      _log.info(
        'proxy no longer points at the local proxy, skip restore port=$port',
      );
      return true;
    }
    await restore(original);
    if (await _readStrict() == ours) {
      _log.warning('restore not effective port=$port');
      return false;
    }
    return true;
  }

  /// 讀取代理值供還原判斷；空輸出或不安全的值（多半是 shell 錯誤文字）丟 [SystemProxyException]。
  ///
  /// 正常無代理時 `settings get` 會印 `null`；root shell 丟掉 stderr、舊版 `shell:` 把錯誤當輸出，
  /// 都不能被誤判成「已不是本機代理」而關掉本機代理。
  Future<String?> _readStrict() async {
    final raw = shellText(await _exec(getProxyCommand));
    final value = parseProxyValue(raw);
    if (raw.trim().isEmpty || (value != null && !isSafeProxyValue(value))) {
      _log.warning('proxy unreadable outputLength=${raw.length}');
      throw SystemProxyException('proxy unreadable');
    }
    return value;
  }

  /// 啟動看門狗，App 意外消失時代理仍會被還原；只能在 [apply] 成功後呼叫。
  Future<void> startWatchdog({
    required int port,
    required String appPackage,
    required String? original,
  }) async {
    await _exec(
      watchdogCommand(port: port, appPackage: appPackage, original: original),
    );
    _log.info(
      'watchdog started port=$port hasCustomValue=${_restorable(original)}',
    );
  }
}
