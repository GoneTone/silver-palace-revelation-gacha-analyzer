import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/adb_shell_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';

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

/// [AdbConnection.connectWithRetry] 預設的取消檢查：永不取消。
bool _never() => false;

/// 找本機無線偵錯的連接埠並連上（配對、解除配對共用）。
class AdbConnection {
  /// 建立連線工具；[makeConnector] 讀出配對金鑰並回傳連線函式（傳入的檢查為 true 後不再試下一個位址）。
  AdbConnection({
    required this.platform,
    required this.makeConnector,
    this.discoverAttempts = 5,
    this.discoverRetryDelay = const Duration(seconds: 1),
    this.connectRetryDelay = const Duration(milliseconds: 1500),
    this.connectRetryAttempts = 3,
  });

  /// 系統功能。
  final LogAccessPlatform platform;

  /// 讀出金鑰後產生無線偵錯連線函式。
  final Future<AdbConnector> Function(bool Function() isAborted) makeConnector;

  /// NSD 找不到連接埠時最多嘗試幾次（剛打開無線偵錯時服務要一點時間才會出現）。
  final int discoverAttempts;

  /// NSD 重試間隔。
  final Duration discoverRetryDelay;

  /// 連不上時等多久再重新找連接埠（無線偵錯剛關又開時，NSD 會先回報上一輪的連接埠）。
  final Duration connectRetryDelay;

  /// 連不上時保持無線偵錯開著、重新找連接埠再連的最多次數。
  final int connectRetryAttempts;

  /// 本工具的 logger。
  static final _log = Logger('capture.android');

  /// 收集本機無線偵錯的連接埠；剛打開無線偵錯時 NSD 還找不到，所以重試幾次。
  Future<List<int>> discoverConnectPorts() async {
    for (var i = 0; i < discoverAttempts; i++) {
      final ports = await platform.discoverAdbConnectPorts();
      if (ports.isNotEmpty) return ports;
      await Future<void>.delayed(discoverRetryDelay);
    }
    return const [];
  }

  /// 找連接埠並讓 [client] 連上；連不上時保持無線偵錯開著，等 NSD 回報新的連接埠再試。
  ///
  /// [isAborted] 為 true 後不再重試。
  Future<bool> connectWithRetry(
    AdbShellClient client, {
    bool Function() isAborted = _never,
  }) async {
    final tried = {...await discoverConnectPorts()};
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
      final ports = await discoverConnectPorts();
      _log.info('adb connect retry attempt=$attempt ports=$ports tried=$tried');
      final fresh = ports.where((p) => !tried.contains(p)).toList();
      if (fresh.isEmpty) continue;
      tried.addAll(fresh);
      connected = await client.connectAny(fresh);
    }
    return connected;
  }
}

/// 提供 [AdbConnection]，測試可 override。
final adbConnectionProvider = Provider<AdbConnection>((ref) {
  final keyStore = ref.watch(adbKeyStoreProvider);
  return AdbConnection(
    platform: ref.watch(logAccessPlatformProvider),
    makeConnector: (isAborted) async {
      final crypto = await keyStore.load();
      return (port) async => crypto == null
          ? null
          : connectFlutterAdb(crypto, port, isAborted: isAborted);
    },
  );
});
