import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/adb_shell_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_method.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/root_shell.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';

export 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_method.dart';

/// 沒有自動讀取方式的原因。
enum LogAccessUnavailable {
  /// 無線偵錯尚未配對。
  notPaired,

  /// 沒有連上 Wi‑Fi（無線偵錯無法使用）。
  noWifi,

  /// 已配對但連不上無線偵錯（配對可能失效，或找不到連接埠）。
  adbConnectFailed,

  /// 無線偵錯是關的，App 也沒有權限打開（手動開關模式）。
  wirelessDebuggingOff,

  /// 目前的 Wi‑Fi 還沒允許無線偵錯：系統擋下開啟並跳出詢問視窗，要等玩家按「允許」。
  networkNotAllowed,

  /// 這台裝置無法自動讀取。
  unsupported,

  /// 裝置上找不到白銀之城。
  gameNotInstalled,
}

/// [LogAccessResolver.resolve] 的結果。
sealed class LogAccessOutcome {
  /// 建立結果。
  const LogAccessOutcome();
}

/// 已取得可以執行 shell 指令的方式。
final class LogAccessReady extends LogAccessOutcome {
  /// 建立結果。
  LogAccessReady({
    required this.exec,
    required this.method,
    required this.release,
    this.game,
    Stream<bool>? healthChanges,
  }) : healthChanges = healthChanges ?? const Stream.empty();

  /// 在裝置上執行 shell 指令的函式（root 或無線偵錯）。
  final ShellExec exec;

  /// 「開啟白銀之城」要開的套件名稱：裝了多個版本時取排序第一個；查詢失敗時為 null。
  final String? game;

  /// 使用的讀取方式。
  final LogAccessMethod method;

  /// 用完時呼叫：中斷連線並依規則關閉無線偵錯。
  ///
  /// 回傳 true 代表照規則應該關掉無線偵錯，但沒有權限關（手動開關模式），需要提示玩家自行關閉。
  final Future<bool> Function() release;

  /// 連線健康狀態變化（false＝中斷、true＝恢復）。
  final Stream<bool> healthChanges;
}

/// release [ready]，最多等 [timeout]；逾時或出錯只記 warning 並回 false（視為沒有留著開）。
///
/// 斷線中的無線偵錯可能永遠等不到中斷連線的回應，呼叫端不能因此卡住。
Future<bool> releaseBounded(
  LogAccessReady ready, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  try {
    return await ready.release().timeout(timeout);
  } catch (e, st) {
    LogAccessResolver._log.warning(
      'log access release failed method=${ready.method.name}',
      e,
      st,
    );
    return false;
  }
}

/// 沒有自動讀取方式。
final class LogAccessBlocked extends LogAccessOutcome {
  /// 建立結果。
  const LogAccessBlocked(
    this.reason, {
    this.rootDenied = false,
    this.enabledWireless = false,
    this.wirelessLeftOn = false,
  });

  /// 原因。
  final LogAccessUnavailable reason;

  /// 裝置有 `su` 但沒拿到 root 授權（被拒或沒按允許）；root 工具可能已記成永久拒絕而不再詢問。
  final bool rootDenied;

  /// 這次判斷曾由 App 打開無線偵錯（原本是關的），或照規則用完要關（剛配對完、玩家照引導打開）。
  /// 之後若由系統打開（例如玩家在詢問視窗按允許），重試時不能當成玩家原本就開著而在用完後留著。
  final bool enabledWireless;

  /// App 這次打開過無線偵錯，或要請玩家自己打開；之後重試看到它開著，是系統（玩家按了允許）或玩家照引導開的，用完要關回去。
  bool get asksWirelessOn =>
      enabledWireless || reason == LogAccessUnavailable.wirelessDebuggingOff;

  /// 照規則該關掉無線偵錯，但沒有權限關而留著開；更新完成時要提示玩家自行關閉。
  final bool wirelessLeftOn;
}

/// 本 App 的套件名稱（授權 `WRITE_SECURE_SETTINGS` 與擷取看門狗用）。
const appPackageName = 'tw.reh.silverpalace.gacha';

/// 授權自己開關無線偵錯的指令。
const grantWriteSecureSettingsCommand =
    'pm grant $appPackageName android.permission.WRITE_SECURE_SETTINGS';

/// 把 `pm grant` 的輸出壓成一行並截短，寫進 log 用；被系統拒絕時通常是一段 `SecurityException`。
String pmOutputForLog(List<int> out) {
  final text = utf8
      .decode(out, allowMalformed: true)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length <= 300 ? text : '${text.substring(0, 300)}...';
}

/// 收回 [grantWriteSecureSettingsCommand] 的指令。
const revokeWriteSecureSettingsCommand =
    'pm revoke $appPackageName android.permission.WRITE_SECURE_SETTINGS';

/// 透過 shell 關閉無線偵錯（解除配對收回權限後，App 自己已經不能關，交給 shell 做；會中斷目前連線）。
const disableAdbWifiCommand = 'settings put global adb_wifi_enabled 0';

/// 能擷取的最低 Android 版本（8.0）：前景服務與震動用的 API 從這版才有，再舊的即使 root 也不支援。
const _minCaptureSdk = 26;

/// [LogAccessResolver.connectWithRetry] 預設的取消檢查：永不取消。
bool _never() => false;

/// NSD 連續幾次找不到連接埠就重開無線偵錯；正常情況第一次就找得到。
const _restartAfterAttempts = 2;

/// 依 root → 無線偵錯（Android 11 以上）的順序決定怎麼取得 shell（用來讀瀏覽器錯誤頁）。
class LogAccessResolver {
  /// 建立 resolver；[makeConnector] 讀出配對金鑰並回傳連線函式（傳入的檢查為 true 後不再試下一個位址）。
  LogAccessResolver({
    required this.platform,
    required this.root,
    required this.keyStore,
    required this.makeConnector,
    this.discoverAttempts = 5,
    this.discoverRetryDelay = const Duration(seconds: 1),
    this.enableSettleDelay = const Duration(milliseconds: 500),
    this.connectRetryDelay = const Duration(milliseconds: 1500),
    this.connectRetryAttempts = 3,
  });

  /// 系統功能。
  final LogAccessPlatform platform;

  /// root shell。
  final RootShell root;

  /// 配對金鑰保存。
  final AdbKeyStore keyStore;

  /// 讀出金鑰後產生無線偵錯連線函式。
  final Future<AdbConnector> Function(bool Function() isAborted) makeConnector;

  /// NSD 找不到連接埠時最多嘗試幾次（剛打開無線偵錯時服務要一點時間才會出現）。
  final int discoverAttempts;

  /// NSD 重試間隔。
  final Duration discoverRetryDelay;

  /// 打開無線偵錯後等多久再讀回開關（系統擋下時會立刻改回關閉）。
  final Duration enableSettleDelay;

  /// 連不上時等多久再重新找連接埠（無線偵錯剛關又開時，NSD 會先回報上一輪的連接埠）。
  final Duration connectRetryDelay;

  /// 連不上時保持無線偵錯開著、重新找連接埠再連的最多次數。
  final int connectRetryAttempts;

  /// 本 resolver 的 logger。
  static final _log = Logger('capture.android');

  /// 決定讀取方式；[preferred] 先試，[forceDisableAfterUse] 為 true 時用完一律關閉無線偵錯（剛配對完時）。
  ///
  /// [abort] 完成時（玩家取消或按完成）結束 root 授權等待，之後的方式都不再嘗試。
  /// Android 8 以下一律不支援。讀取方式之前先找白銀之城：沒裝就不跳 root 授權或打開無線偵錯；查詢失敗不能當成沒裝，照常判斷。
  /// 還原代理殘留不需要遊戲，[requireGame] 傳 false 就不會因為沒裝而停下。
  Future<LogAccessOutcome> resolve({
    LogAccessMethod? preferred,
    bool forceDisableAfterUse = false,
    Future<void>? abort,
    bool requireGame = true,
  }) async {
    final sdk = await platform.sdkInt();
    if (sdk < _minCaptureSdk) {
      _log.info('log access blocked reason=unsupported sdk=$sdk');
      return const LogAccessBlocked(LogAccessUnavailable.unsupported);
    }
    final sw = Stopwatch()..start();
    var finished = false;
    var aborted = false;
    unawaited(
      abort?.then((_) async {
        if (finished) return;
        aborted = true;
        _log.info('log access resolve aborted ms=${sw.elapsedMilliseconds}');
        // 關掉 su 會讓還在等授權的 verify 立刻失敗，root 工具的詢問視窗也跟著結束。
        await root.close();
      }),
    );
    try {
      final games = await platform.installedGamePackages();
      if (games == null) {
        _log.warning('game detection failed, resolving without a game');
      } else {
        _log.info('games installed=${games.join(',')}');
        if (games.isEmpty && requireGame) {
          return const LogAccessBlocked(LogAccessUnavailable.gameNotInstalled);
        }
      }
      return await _resolve(
        game: games == null
            ? null
            : sortSilverPalacePackages(games).firstOrNull,
        preferred: preferred,
        forceDisableAfterUse: forceDisableAfterUse,
        isAborted: () => aborted,
        sw: sw,
      );
    } finally {
      finished = true;
    }
  }

  /// [resolve] 的實際流程；[isAborted] 為 true 後不再嘗試下一種方式。
  Future<LogAccessOutcome> _resolve({
    required String? game,
    required LogAccessMethod? preferred,
    required bool forceDisableAfterUse,
    required bool Function() isAborted,
    required Stopwatch sw,
  }) async {
    final order = {
      ?preferred,
      LogAccessMethod.root,
      LogAccessMethod.wirelessDebugging,
    };
    LogAccessBlocked? blocked;
    var rootDenied = false;
    for (final method in order) {
      if (isAborted()) break;
      final outcome = switch (method) {
        LogAccessMethod.root => await _tryRoot(
          game,
          onDenied: () => rootDenied = true,
        ),
        LogAccessMethod.wirelessDebugging => await _tryWireless(
          game,
          forceDisableAfterUse,
          isAborted,
        ),
      };
      if (outcome is LogAccessReady) {
        _log.info(
          'log access ready method=${method.name} game=$game '
          'ms=${sw.elapsedMilliseconds}',
        );
        return outcome;
      }
      if (outcome is LogAccessBlocked) blocked ??= outcome;
    }
    final result = LogAccessBlocked(
      blocked?.reason ?? LogAccessUnavailable.unsupported,
      rootDenied: rootDenied,
      enabledWireless: blocked?.enabledWireless ?? false,
      wirelessLeftOn: blocked?.wirelessLeftOn ?? false,
    );
    _log.info(
      'log access blocked reason=${result.reason.name} rootDenied=$rootDenied '
      'ms=${sw.elapsedMilliseconds}',
    );
    return result;
  }

  /// root：有 `su` 且授權成功才可用；否則回 null 讓下一種方式接手。有 `su` 卻沒拿到授權時呼叫 [onDenied]。
  Future<LogAccessOutcome?> _tryRoot(
    String? game, {
    required void Function() onDenied,
  }) async {
    if (!await root.isSuPresent()) return null;
    if (!await root.verify()) {
      onDenied();
      return null;
    }
    return LogAccessReady(
      exec: root.exec,
      method: LogAccessMethod.root,
      game: game,
      healthChanges: root.healthChanges,
      release: () async {
        await root.close();
        return false;
      },
    );
  }

  /// 收集本機無線偵錯的連接埠；剛打開無線偵錯時 NSD 還找不到，所以重試幾次。
  ///
  /// 找了 [_restartAfterAttempts] 次都沒有時，把無線偵錯關掉再打開一次。[isAborted] 為 true 後不再找。
  Future<List<int>> discoverConnectPorts({
    bool Function() isAborted = _never,
  }) async {
    for (var attempt = 1; attempt <= discoverAttempts; attempt++) {
      final ports = await platform.discoverAdbConnectPorts();
      if (ports.isNotEmpty) return ports;
      if (isAborted()) break;
      if (attempt == _restartAfterAttempts) await _restartWireless();
      await Future<void>.delayed(discoverRetryDelay);
    }
    return const [];
  }

  /// 把開著的無線偵錯關掉再打開，讓系統重新公布連接埠；本來就關著或沒有權限時不做。
  ///
  /// 打開無線偵錯時系統的 mDNS 服務可能還沒啟動，adbd 登記失敗後不會自己重試，再等也找不到。
  Future<void> _restartWireless() async {
    if (!await platform.isAdbWifiEnabled()) return;
    final off = await platform.setAdbWifiEnabled(false);
    if (!off) {
      _log.info('no adb port found, no permission to restart wireless');
      return;
    }
    await Future<void>.delayed(enableSettleDelay);
    final on = await platform.setAdbWifiEnabled(true);
    _log.info('no adb port found, wireless debugging restarted on=$on');
  }

  /// 找連接埠並讓 [client] 連上；連不上時保持無線偵錯開著，等 NSD 回報新的連接埠再試。
  ///
  /// [isAborted] 為 true 後不再重試。
  Future<bool> connectWithRetry(
    AdbShellClient client, {
    bool Function() isAborted = _never,
  }) async => _connect(
    client,
    await discoverConnectPorts(isAborted: isAborted),
    isAborted,
  );

  /// 讓 [client] 連上已找到的 [ports]；連不上時重新找連接埠再試，[isAborted] 為 true 後不再重試。
  Future<bool> _connect(
    AdbShellClient client,
    List<int> ports,
    bool Function() isAborted,
  ) async {
    final tried = {...ports};
    var connected = await client.connectAny(tried.toList());
    // 剛關又開時 adbd 換了連接埠但 NSD 還回報舊的；再切一次開關只會讓 NSD 一直落後一輪，所以保持開著等它跟上。
    // 完全找不到連接埠不是這種情況，重試只會讓「連不上」更晚出現。
    for (
      var attempt = 1;
      !connected &&
          tried.isNotEmpty &&
          !isAborted() &&
          attempt <= connectRetryAttempts;
      attempt++
    ) {
      await Future<void>.delayed(connectRetryDelay);
      if (isAborted()) break;
      final fresh = await discoverConnectPorts(isAborted: isAborted);
      _log.info('adb connect retry attempt=$attempt ports=$fresh tried=$tried');
      final unseen = fresh.where((p) => !tried.contains(p)).toList();
      if (unseen.isEmpty) continue;
      tried.addAll(unseen);
      connected = await client.connectAny(unseen);
    }
    return connected;
  }

  /// 連線失敗收尾：由 App 打開的（或照規則用完要關的）無線偵錯關回去，沒權限關時標成留著開。
  Future<LogAccessBlocked> _blockedAfterConnectFailure(
    LogAccessUnavailable reason, {
    required bool wasOn,
    required bool forceDisableAfterUse,
  }) async {
    final turnOff = !wasOn || forceDisableAfterUse;
    final leftOn = turnOff && !await platform.setAdbWifiEnabled(false);
    if (leftOn) {
      _log.info(
        'wireless debugging left on after connect failure: '
        'no permission to turn it off',
      );
    }
    return LogAccessBlocked(
      reason,
      enabledWireless: turnOff,
      wirelessLeftOn: leftOn,
    );
  }

  /// 無線偵錯：檢查配對與 Wi‑Fi、必要時打開無線偵錯、連線、補授權；Android 10 以下沒有此功能。
  ///
  /// 連不上時保持開著重新找連接埠再試；[isAborted] 為 true 後不再重試。
  Future<LogAccessOutcome?> _tryWireless(
    String? game,
    bool forceDisableAfterUse,
    bool Function() isAborted,
  ) async {
    if (await platform.sdkInt() < 30) return null;
    if (!await keyStore.hasKey()) {
      return const LogAccessBlocked(LogAccessUnavailable.notPaired);
    }
    if (!await platform.isWifiConnected()) {
      return const LogAccessBlocked(LogAccessUnavailable.noWifi);
    }
    final wasOn = await platform.isAdbWifiEnabled();
    if (!wasOn && !await platform.setAdbWifiEnabled(true)) {
      return const LogAccessBlocked(LogAccessUnavailable.wirelessDebuggingOff);
    }
    if (!wasOn) {
      await Future<void>.delayed(enableSettleDelay);
      if (!await platform.isAdbWifiEnabled()) {
        _log.info('wireless debugging not allowed on this network yet');
        return const LogAccessBlocked(
          LogAccessUnavailable.networkNotAllowed,
          enabledWireless: true,
        );
      }
    }
    final ports = await discoverConnectPorts(isAborted: isAborted);
    if (ports.isEmpty) {
      return _blockedAfterConnectFailure(
        LogAccessUnavailable.adbConnectFailed,
        wasOn: wasOn,
        forceDisableAfterUse: forceDisableAfterUse,
      );
    }
    // 用到一半無線偵錯被關掉時 App 會自己重開來連回去，這種情況用完也要關回去。
    var reEnabled = false;
    final client = AdbShellClient(
      connect: await makeConnector(isAborted),
      rediscover: () async {
        if (!await platform.isAdbWifiEnabled()) {
          final ok = await platform.setAdbWifiEnabled(true);
          _log.info('wireless debugging turned off during use, re-enabled=$ok');
          if (ok) reEnabled = true;
        }
        return discoverConnectPorts();
      },
    );
    final connected = await _connect(client, ports, isAborted);
    if (!connected) {
      await client.close();
      return _blockedAfterConnectFailure(
        LogAccessUnavailable.adbConnectFailed,
        wasOn: wasOn,
        forceDisableAfterUse: forceDisableAfterUse,
      );
    }
    if (!await platform.hasWriteSecureSettings()) {
      try {
        final out = await client.exec(grantWriteSecureSettingsCommand);
        _log.info(
          'write secure settings granted=${await platform.hasWriteSecureSettings()} '
          'output="${pmOutputForLog(out)}"',
        );
      } on AdbShellException catch (e) {
        _log.warning('write secure settings grant failed: ${e.message}');
      }
    }
    return LogAccessReady(
      exec: client.exec,
      method: LogAccessMethod.wirelessDebugging,
      game: game,
      healthChanges: client.healthChanges,
      release: () async {
        await client.close();
        if (wasOn && !forceDisableAfterUse && !reEnabled) return false;
        if (await platform.setAdbWifiEnabled(false)) return false;
        _log.info('wireless debugging left on: no permission to turn it off');
        return true;
      },
    );
  }
}

/// 提供 [LogAccessResolver]，測試可 override。
final logAccessResolverProvider = Provider<LogAccessResolver>((ref) {
  final keyStore = ref.watch(adbKeyStoreProvider);
  return LogAccessResolver(
    platform: ref.watch(logAccessPlatformProvider),
    root: RootShell(),
    keyStore: keyStore,
    makeConnector: (isAborted) async {
      final crypto = await keyStore.load();
      return (port) async => crypto == null
          ? null
          : connectFlutterAdb(crypto, port, isAborted: isAborted);
    },
  );
});
