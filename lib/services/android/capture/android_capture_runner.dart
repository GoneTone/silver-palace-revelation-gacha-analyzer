import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import '../../../state/gacha_capture.dart';
import '../../gacha_credential.dart';
import '../adb_connection.dart';
import 'capture_proxy.dart';
import 'capture_service_platform.dart';
import 'error_page_reader.dart';
import 'redirect_redeemer.dart';
import 'shell_exec.dart';
import 'system_proxy.dart';

/// 擷取執行器的記錄器。
final _log = Logger('capture.android');

/// 監看迴圈的記錄器。
final _monitorLog = Logger('capture.monitor');

/// 前景服務通知的文字（由呼叫端提供在地化字串）。
class CaptureNotice {
  /// 建立通知文字。
  const CaptureNotice({
    required this.notificationChannelName,
    required this.title,
    required this.text,
    required this.cancelLabel,
  });

  /// 通知頻道名稱。
  final String notificationChannelName;

  /// 通知標題。
  final String title;

  /// 通知內文。
  final String text;

  /// 通知上取消按鈕的文字。
  final String cancelLabel;
}

/// 把代理、前景服務、錯誤頁監看與兌換串成一個 [CaptureSession]。
class AndroidCaptureRunner {
  /// 建立執行器；[startProxy]、[now] 供測試注入。
  AndroidCaptureRunner({
    required this.exec,
    required this.service,
    required this.httpClient,
    this.appPackage = appPackageName,
    this.pollInterval = const Duration(seconds: 1),
    Future<CaptureProxy> Function()? startProxy,
    DateTime Function()? now,
    this.maxShellFailures = 3,
    this.onCancelRequested,
  }) : _startProxy = startProxy ?? CaptureProxy.start,
       _now = now ?? (() => DateTime.now().toUtc());

  /// 在手機上執行 shell 指令。
  final ShellExec exec;

  /// 前景服務。
  final CaptureServicePlatform service;

  /// 兌換 redirect 網址用的 HTTP 用戶端。
  final http.Client httpClient;

  /// 看門狗用的本 App 套件名。
  final String appPackage;

  /// 監看迴圈兩輪之間的間隔（從上一輪結束起算）。
  final Duration pollInterval;

  /// shell 連續失敗幾次就中止擷取。
  final int maxShellFailures;

  /// 玩家按下通知上的取消時呼叫。
  final void Function()? onCancelRequested;

  /// 啟動本機代理的函式。
  final Future<CaptureProxy> Function() _startProxy;

  /// 取得目前 UTC 時間的函式。
  final DateTime Function() _now;

  /// 更新前景服務通知。
  Future<void> notify({required String title, required String text}) =>
      service.update(title: title, text: text);

  /// 依序設好代理與服務並開始監看；任何一步失敗都撤銷已完成的步驟後丟出 [CaptureFailure]。
  Future<CaptureSession> start(CaptureNotice notice) async {
    final session = _RunningCapture(this);
    try {
      await session.begin(notice);
    } on CaptureFailure {
      await session.stop();
      rethrow;
    }
    return CaptureSession(credentials: session.out.stream, stop: session.stop);
  }
}

/// 一次進行中的擷取：持有要撤銷的資源與監看迴圈狀態。
class _RunningCapture {
  /// 建立並綁定 [_r] 的設定。
  _RunningCapture(this._r) : _systemProxy = SystemProxyController(_r.exec);

  /// 所屬執行器。
  final AndroidCaptureRunner _r;

  /// 系統代理控制器。
  final SystemProxyController _systemProxy;

  /// 憑證與錯誤的輸出。
  final out = StreamController<GachaCredential>();

  /// 擷取前的系統代理值。
  String? _original;

  /// 本機代理。
  CaptureProxy? _proxy;

  /// 是否已嘗試改系統代理（需要還原）。
  bool _applyAttempted = false;

  /// 前景服務是否已啟動。
  bool _serviceStarted = false;

  /// 是否已送出錯誤。
  bool _failed = false;

  /// 監看是否已停止（出錯、被停止或 [stop]）。
  bool _halted = false;

  /// 已兌換過的 ticket。
  final _redeemed = <String>{};

  /// 已警告過的無 ticket 網址。
  final _warnedEmpty = <String>{};

  /// 連續 shell 失敗次數。
  int _shellFailures = 0;

  /// 監看迴圈的完成 future。
  Future<void>? _loop;

  /// 喚醒迴圈睡眠的計時器與 completer。
  Timer? _sleepTimer;

  /// 迴圈睡眠的 completer。
  Completer<void>? _sleeping;

  /// [stop] 的結果，重複呼叫共用。
  Future<void>? _stopped;

  /// 依序執行啟動步驟，失敗丟 [CaptureFailure]（呼叫端負責撤銷）。
  Future<void> begin(CaptureNotice notice) async {
    try {
      _original = await _systemProxy.readCurrent();
      _proxy = await _r._startProxy();
    } catch (e, st) {
      _log.warning('capture start failed at prepare', e, st);
      throw const CaptureFailure(CaptureFailureKind.startFailed);
    }
    final port = _proxy!.port;
    final started = await _r.service.start(
      notificationChannelName: notice.notificationChannelName,
      title: notice.title,
      text: notice.text,
      cancelLabel: notice.cancelLabel,
      proxyPort: port,
      originalProxy: _original,
    );
    if (!started) {
      _log.warning('capture start failed at service port=$port');
      throw const CaptureFailure(CaptureFailureKind.startFailed);
    }
    _serviceStarted = true;
    _r.service.onServiceStopped = () => _fail(CaptureFailureKind.interrupted);
    _r.service.onCancelRequested = () => _r.onCancelRequested?.call();
    _applyAttempted = true;
    try {
      await _systemProxy.apply(port);
    } catch (e, st) {
      _log.warning('capture start failed at apply port=$port', e, st);
      throw const CaptureFailure(CaptureFailureKind.proxyApply);
    }
    try {
      await _systemProxy.startWatchdog(
        port: port,
        appPackage: _r.appPackage,
        original: _original,
      );
    } catch (e, st) {
      _log.warning('watchdog start failed port=$port', e, st);
    }
    _log.info('capture started port=$port');
    _loop = _monitor();
  }

  /// 停止監看並依序還原代理、關代理、停服務、關 stream；可重複呼叫。
  Future<void> stop() => _stopped ??= _stop();

  /// [stop] 的實際內容，每步各自 try／catch。
  Future<void> _stop() async {
    _halt();
    _r.service.onServiceStopped = null;
    _r.service.onCancelRequested = null;
    try {
      await _loop;
    } catch (e, st) {
      _log.warning('monitor loop ended with error', e, st);
    }
    if (_applyAttempted) {
      try {
        await _systemProxy.restore(_original);
      } catch (e, st) {
        _log.warning('restore proxy failed', e, st);
      }
    }
    try {
      await _proxy?.close();
    } catch (e, st) {
      _log.warning('close proxy failed', e, st);
    }
    if (_serviceStarted) {
      try {
        await _r.service.stop();
      } catch (e, st) {
        _log.warning('stop service failed', e, st);
      }
    }
    // 沒人監聽時 close() 的 future 不會完成，所以不等它。
    if (!out.isClosed) unawaited(out.close());
    _log.info('capture stopped');
  }

  /// 停止監看迴圈並喚醒睡眠中的迴圈。
  void _halt() {
    _halted = true;
    _sleepTimer?.cancel();
    final sleeping = _sleeping;
    if (sleeping != null && !sleeping.isCompleted) sleeping.complete();
  }

  /// 送出錯誤（每個會話最多一個）並停止監看；代理仍待 [stop] 還原。
  void _fail(CaptureFailureKind kind) {
    _halt();
    if (_failed || out.isClosed) return;
    _failed = true;
    _log.warning('capture failed kind=${kind.name}');
    out.addError(CaptureFailure(kind));
  }

  /// 睡 [AndroidCaptureRunner.pollInterval]，被 [_halt] 喚醒時提前結束。
  Future<void> _sleep() {
    final c = _sleeping = Completer<void>();
    _sleepTimer = Timer(_r.pollInterval, () {
      if (!c.isCompleted) c.complete();
    });
    return c.future;
  }

  /// 監看迴圈：一輪結束後才睡下一輪，因此不會重疊。
  Future<void> _monitor() async {
    while (!_halted) {
      await _round();
      if (_halted) break;
      await _sleep();
    }
  }

  /// 一輪：執行監看指令、讀出網址、兌換新的 ticket。
  Future<void> _round() async {
    final String dump;
    try {
      dump = shellText(await _r.exec(monitorCommand));
      _shellFailures = 0;
    } catch (e, st) {
      _shellFailures++;
      _monitorLog.warning(
        'monitor shell failed count=$_shellFailures/${_r.maxShellFailures}',
        e,
        st,
      );
      if (_shellFailures >= _r.maxShellFailures) {
        _fail(CaptureFailureKind.interrupted);
      }
      return;
    }
    for (final url in redirectUrlsFromDump(dump)) {
      if (_halted) return;
      final ticket = ticketOf(url);
      final poolId = Uri.parse(url).queryParameters['pool_id'] ?? '-';
      if (ticket == null || ticket.isEmpty) {
        if (_warnedEmpty.add(url)) {
          _monitorLog.warning('redirect without ticket pool_id=$poolId');
        }
        continue;
      }
      if (!_redeemed.add(ticket)) continue;
      final result = await redeemRedirect(
        _r.httpClient,
        url,
        capturedAt: _r._now(),
      );
      switch (result) {
        case Redeemed(:final credential):
          _monitorLog.info('credential captured pool_id=$poolId');
          if (!out.isClosed && !_halted) out.add(credential);
        case RedeemRejected(:final status, :final resultCode):
          _monitorLog.warning(
            'redeem rejected pool_id=$poolId status=$status result=${resultCode ?? '-'}',
          );
        case RedeemFailed(:final error):
          // 錯誤文字可能含帶 ticket 的網址，只記型別。
          _monitorLog.warning(
            'redeem failed pool_id=$poolId type=${error.runtimeType}',
          );
      }
    }
  }
}
