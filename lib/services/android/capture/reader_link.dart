import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';

import '../shell_exec.dart';
import '../silver_palace_game_package.dart';

/// 常駐讀取程式連線的記錄器。
final _log = Logger('capture.reader');

/// 常駐讀取程式的 Java 類別全名；啟動指令與 `pkill -f` 都用這個字串。
const screenReaderClass = 'tw.reh.silverpalace.gacha.reader.ScreenReader';

/// 結束殘留讀取程式的指令。
///
/// 開頭字元包成 `[t]`：無線偵錯下 adbd 以 `sh -c "<指令>"` 執行，該 shell 的
/// 命令列含完整類別名，不加括號 `pkill -f` 會連自己的 shell 一起殺掉。
const readerKillCommand =
    "pkill -f '[t]w.reh.silverpalace.gacha.reader.ScreenReader'";

/// 產生脫離本 App 存活的讀取程式啟動指令（由 shell 以 `app_process` 載入 App 自己的 APK）。
///
/// `trap '' HUP` 與結尾的 `</dev/null >/dev/null 2>&1` 都不可省：前者擋 adbd 結束時的
/// SIGHUP，後者避免背景行程握著 adb 的 stdout 使一次性 exec 串流無法結束。
///
/// 讀取程式連上後先送 `hello <token>`，收到 App 回的 `ack <appToken>` 才送 `ready` 與畫面文字。
///
/// [apkPath] 含單引號或換行時丟 [ArgumentError]（真實的 `/data/app/~~xx==/pkg-yy==/base.apk`
/// 的 `~`、`=`、`-` 在單引號內皆安全）。
String readerLaunchCommand({
  required String apkPath,
  required int port,
  required String token,
  required String appToken,
  required String gamePackagePrefix,
}) {
  if (apkPath.contains("'") || apkPath.contains('\n')) {
    throw ArgumentError.value(apkPath, 'apkPath', 'unsafe apk path');
  }
  return "trap '' HUP; CLASSPATH='$apkPath' setsid app_process /system/bin "
      '$screenReaderClass $port $token $appToken $gamePackagePrefix '
      '</dev/null >/dev/null 2>&1 &';
}

/// 常駐讀取程式無法使用時丟出的例外。
sealed class ReaderUnavailable implements Exception {
  /// 建立例外。
  const ReaderUnavailable();

  /// 失敗原因：`timeout`、`launchFailed`、`closedBeforeReady` 或 `error:<code>`。
  String get reason;

  @override
  String toString() => 'ReaderUnavailable: $reason';
}

/// 讀取程式在等待時間內沒有回報 `ready`。
class ReaderTimeout extends ReaderUnavailable {
  /// 建立例外。
  const ReaderTimeout();

  @override
  String get reason => 'timeout';
}

/// 啟動指令執行失敗。
class ReaderLaunchFailed extends ReaderUnavailable {
  /// 建立例外。
  const ReaderLaunchFailed();

  @override
  String get reason => 'launchFailed';
}

/// 讀取程式通過驗證後、回報 `ready` 前就斷線。
class ReaderClosedEarly extends ReaderUnavailable {
  /// 建立例外。
  const ReaderClosedEarly();

  @override
  String get reason => 'closedBeforeReady';
}

/// 讀取程式自己回報 `error <code>`。
class ReaderReportedError extends ReaderUnavailable {
  /// 讀取程式回報的錯誤碼。
  final String code;

  /// 以 [code] 建立例外。
  const ReaderReportedError(this.code);

  @override
  String get reason => 'error:$code';
}

/// 與常駐讀取程式的 loopback 連線：App 開 [ServerSocket]，讀取程式連回來並串流畫面文字。
class ReaderLink {
  /// 監聽 loopback 的伺服器。
  final ServerSocket _server;

  /// 已通過 token 驗證的讀取程式連線。
  Socket? _socket;

  /// 還沒通過驗證的連線；讀取程式通過驗證或 [stop] 時全部關掉。
  final _pending = <Socket>{};

  /// 解碼後的 `text` 行。
  final _texts = StreamController<String>();

  /// 連線結束時完成。
  final _closed = Completer<void>();

  /// 建立連結；只供 [open] 使用。
  ReaderLink._(this._server);

  /// 解碼後的畫面文字（僅含 `text` 行）。
  Stream<String> get texts => _texts.stream;

  /// 讀取程式連線因任何原因結束時完成。
  Future<void> get closed => _closed.future;

  /// 開伺服器、執行啟動指令並等 `ready`；失敗時關閉伺服器並丟 [ReaderUnavailable]。
  static Future<ReaderLink> open({
    required ShellExec exec,
    required String apkPath,
    String gamePackagePrefix = silverPalacePackagePrefix,
    Duration readyTimeout = const Duration(seconds: 3),
    Random? random,
  }) async {
    final rng = random ?? Random.secure();
    final token = _newToken(rng);
    final appToken = _newToken(rng);
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final link = ReaderLink._(server);
    final ready = Completer<void>();
    final started = Stopwatch()..start();
    server.listen(
      (s) => link._accept(s, token, appToken, ready, started),
      onError: (Object e, StackTrace st) {
        _log.warning('reader server error', e, st);
      },
    );
    try {
      final command = readerLaunchCommand(
        apkPath: apkPath,
        port: server.port,
        token: token,
        appToken: appToken,
        gamePackagePrefix: gamePackagePrefix,
      );
      exec(command).then<void>(
        (_) {},
        onError: (Object e, StackTrace st) {
          _log.warning('reader launch failed port=${server.port}', e, st);
          if (!ready.isCompleted) {
            ready.completeError(const ReaderLaunchFailed());
          }
        },
      );
      await ready.future.timeout(
        readyTimeout,
        onTimeout: () => throw const ReaderTimeout(),
      );
      return link;
    } catch (e) {
      if (e is ReaderUnavailable) {
        _log.warning('reader unavailable reason=${e.reason}');
      }
      await link.stop();
      rethrow;
    }
  }

  /// 產生 32 個小寫十六進位字元的一次性 token。
  static String _newToken(Random rng) => List.generate(
    16,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  /// 處理一條進來的連線：第一行不是 `hello <token>` 就關掉並忽略；是的話回 `ack <appToken>`。
  ///
  /// 讀取程式收到 `ack` 才送畫面文字，所以 App 關掉連接埠後別的 App 搶到同一個埠也拿不到網址。
  /// 通過驗證後不再接受新連線，其餘還沒驗證的連線一併關掉。
  void _accept(
    Socket socket,
    String token,
    String appToken,
    Completer<void> ready,
    Stopwatch started,
  ) {
    if (_socket != null || _closed.isCompleted) {
      socket.destroy();
      return;
    }
    _pending.add(socket);
    var authed = false;
    utf8.decoder
        .bind(socket)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (!authed) {
              _pending.remove(socket);
              if (_socket == null && line == 'hello $token') {
                authed = true;
                _socket = socket;
                socket.write('ack $appToken\n');
                _closePending();
                unawaited(_server.close());
              } else {
                _log.warning('rejected a connection with a bad first line');
                socket.destroy();
              }
              return;
            }
            if (line == 'ready') {
              if (!ready.isCompleted) {
                _log.info('reader connected ms=${started.elapsedMilliseconds}');
                ready.complete();
              }
            } else if (line.startsWith('error ')) {
              if (!ready.isCompleted) {
                ready.completeError(ReaderReportedError(line.substring(6)));
              }
            } else if (line.startsWith('text ')) {
              _onText(line.substring(5));
            }
          },
          onError: (Object e, StackTrace st) {
            _log.warning('reader socket error', e, st);
          },
          onDone: () {
            _pending.remove(socket);
            if (!authed) return;
            if (!ready.isCompleted) {
              ready.completeError(const ReaderClosedEarly());
            }
            _finish();
          },
          cancelOnError: false,
        );
  }

  /// 解碼一行 `text` 的 JSON 字串並送進 [texts]；格式不符就略過。
  void _onText(String json) {
    try {
      final v = jsonDecode(json);
      if (v is String && !_texts.isClosed) _texts.add(v);
    } on FormatException catch (e) {
      // FormatException 的 toString 會帶出原始輸入（畫面文字），只記 offset。
      _log.warning('ignored a malformed text line offset=${e.offset}');
    }
  }

  /// 標記連線結束：關閉 [texts] 並完成 [closed]。
  void _finish() {
    if (!_texts.isClosed) unawaited(_texts.close());
    if (!_closed.isCompleted) _closed.complete();
  }

  /// 關掉所有還沒通過驗證的連線。
  void _closePending() {
    // destroy 會同步觸發 onDone 把連線移出集合，所以先複製。
    final pending = [..._pending];
    _pending.clear();
    for (final s in pending) {
      s.destroy();
    }
  }

  /// 通知讀取程式 `stop` 並關閉連線與伺服器；可重複呼叫。
  Future<void> stop() async {
    _closePending();
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        socket.write('stop\n');
        await socket.flush();
      } on Object catch (e, st) {
        _log.warning('failed to send stop', e, st);
      }
      socket.destroy();
    }
    await _server.close();
    _finish();
  }
}
