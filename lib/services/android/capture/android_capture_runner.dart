import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import '../../../data/gacha_types.dart';
import '../../../state/gacha_capture.dart';
import '../../gacha_credential.dart';
import '../log_access_resolver.dart';
import 'capture_proxy.dart';
import 'capture_service_platform.dart';
import 'error_page_reader.dart';
import 'proxy_residue.dart';
import 'reader_link.dart';
import 'redirect_redeemer.dart';
import '../shell_exec.dart';
import 'system_proxy.dart';

/// 擷取執行器的記錄器。
final _log = Logger('capture.android');

/// 監看迴圈的記錄器。
final _monitorLog = Logger('capture.monitor');

/// 常駐讀取程式的記錄器。
final _readerLog = Logger('capture.reader');

/// 同一 ticket 兌換失敗（網路層）時最多嘗試的次數，含第一次。
const _maxRedeemAttempts = 3;

/// 監看輸出連續無法解析幾輪記一次 warning。
const _unparsableWarnEvery = 5;

/// 前景服務通知的文字（由呼叫端提供在地化字串）。
class CaptureNotice {
  /// 建立通知文字。
  const CaptureNotice({
    required this.notificationChannelName,
    required this.title,
    required this.text,
    required this.cancelLabel,
    required this.poolRead,
    required this.poolReadingText,
    required this.restorePendingTitle,
    required this.restorePendingText,
  });

  /// 通知頻道名稱。
  final String notificationChannelName;

  /// 通知標題。
  final String title;

  /// 通知內文。
  final String text;

  /// 通知上取消按鈕的文字。
  final String cancelLabel;

  /// 讀到某卡池的新網址時，遊戲內提示的文字（參數為 `pool_id`）；「已取得全部」改由 [AndroidCaptureRunner.announceAllRead] 在兌換後送出。
  final String Function(String poolId) poolRead;

  /// 抽卡網域被擋、還在讀網址時，遊戲內提示的文字（請玩家先別切換卡池）。
  final String poolReadingText;

  /// 擷取停止後代理還原失敗時的通知標題。
  final String restorePendingTitle;

  /// 擷取停止後代理還原失敗時的通知內文。
  final String restorePendingText;
}

/// 監看一輪的結果。
enum _RoundOutcome {
  /// 指令失敗。
  shellFailed,

  /// 沒讀到新的 ticket。
  nothingNew,

  /// 讀到新的 ticket。
  newTicket,
}

/// 把代理、前景服務、錯誤頁監看與兌換串成一個 [CaptureSession]。
class AndroidCaptureRunner {
  /// 建立執行器；[startProxy]、[now] 供測試注入。
  AndroidCaptureRunner({
    required this.service,
    required this.httpClient,
    this.appPackage = appPackageName,
    this.pollInterval = const Duration(seconds: 1),
    this.blockedBurst = const Duration(seconds: 5),
    this.readingToastDelay = const Duration(milliseconds: 500),
    Future<CaptureProxy> Function({void Function()? onGachaBlocked})?
    startProxy,
    DateTime Function()? now,
    this.maxShellFailures = 3,
    this.shellTimeout = const Duration(seconds: 15),
    this.restoreTimeout = const Duration(seconds: 45),
    this.onCancelRequested,
    this.onRestoreSettled,
    Future<String?> Function()? apkPath,
    Future<ReaderLink> Function({
      required ShellExec exec,
      required String apkPath,
    })?
    openReader,
  }) : _startProxy = startProxy ?? CaptureProxy.start,
       _apkPath = apkPath ?? CaptureServicePlatform.apkPath,
       _openReader = openReader ?? ReaderLink.open,
       _now = now ?? (() => DateTime.now().toUtc());

  /// 前景服務。
  final CaptureServicePlatform service;

  /// 兌換 redirect 網址用的 HTTP 用戶端。
  final http.Client httpClient;

  /// 看門狗用的本 App 套件名。
  final String appPackage;

  /// 監看迴圈兩輪之間的間隔（從上一輪結束起算）。
  final Duration pollInterval;

  /// 抽卡網域被擋後連續讀畫面（不睡）的最長時間；錯誤頁要晚一點才畫出來。
  final Duration blockedBurst;

  /// 抽卡網域被擋後，等多久仍沒讀到網址才提示「讀取中」。
  ///
  /// 讀得快時只會看到「已取得」，避免快顯訊息數量加倍而撞上 Android 對背景 App 的快顯訊息限流；讀得慢才補上「讀取中」。
  final Duration readingToastDelay;

  /// shell 連續失敗幾次就中止擷取。
  final int maxShellFailures;

  /// 單次 shell 指令的逾時；逾時視為一次 shell 失敗。
  final Duration shellTimeout;

  /// 停止時還原代理與讀回確認的 shell 逾時；比 [shellTimeout] 長，因為要排在卡住的監看指令後面。
  final Duration restoreTimeout;

  /// 玩家按下通知上的取消時呼叫。
  final void Function()? onCancelRequested;

  /// 擷取停止時沒還原成功的代理，之後由 [retryRestore] 還原成功（並已關本機代理、停服務）時呼叫。
  final void Function()? onRestoreSettled;

  /// 啟動本機代理的函式；參數是抽卡網域被擋下時的回呼。
  final Future<CaptureProxy> Function({void Function()? onGachaBlocked})
  _startProxy;

  /// 取得目前 UTC 時間的函式。
  final DateTime Function() _now;

  /// 取得本 App APK 路徑的函式；null 表示取不到。
  final Future<String?> Function() _apkPath;

  /// 啟動常駐讀取程式並等它就緒的函式。
  final Future<ReaderLink> Function({
    required ShellExec exec,
    required String apkPath,
  })
  _openReader;

  /// 最近一次 [start] 的擷取（含啟動失敗的）。
  _RunningCapture? _current;

  /// 最近一次擷取停止時代理是否還原失敗；為 true 時本機代理與前景服務仍在運作，等 [retryRestore]。
  bool get restorePending => _current?._restorePending ?? false;

  /// 重試還原最近一次擷取的代理；成功（或本來就不需要）時關本機代理、停服務並回 true。
  Future<bool> retryRestore() async => await _current?.retryRestore() ?? true;

  /// 送出「已取得全部卡池」的遊戲內提示（不震動、停留較久）；兌換後確定全部到齊時呼叫。
  ///
  /// 沒有進行中的擷取或已停止監看時不送。
  void announceAllRead(String text) => _current?._announceAllRead(text);

  /// 更新前景服務通知；[allObtained] 為 true 時拿掉取消按鈕，擷取結束後通知也留著提示玩家回到 App。
  Future<void> notify({
    required String title,
    required String text,
    bool allObtained = false,
  }) {
    if (allObtained) _current?._keepNotice = true;
    return service.update(title: title, text: text, showCancel: !allObtained);
  }

  /// 依序設好代理與服務並開始監看；任何一步失敗都撤銷已完成的步驟後丟出 [CaptureFailure]。
  ///
  /// 這次擷取的 shell 指令一律走 [exec]，待還原的重試也沿用它。
  /// 上一次還原仍待處理時先 [retryRestore]（用那次擷取的 shell），失敗再改用 [exec] 試一次；
  /// 都失敗就拒絕啟動：否則會把舊的本機代理位址當成玩家原值存下，之後還原回一個已關閉的埠。
  Future<CaptureSession> start(CaptureNotice notice, ShellExec exec) async {
    // 上一次的 stop 還沒跑完就讀原值，會讀到舊的本機代理。
    final previous = _current;
    await previous?._stopped;
    if (previous != null &&
        previous._restorePending &&
        !await previous.retryRestore() &&
        !await previous.retryRestore(exec)) {
      _log.warning('capture start refused: previous proxy restore pending');
      throw const CaptureFailure(CaptureFailureKind.startFailed);
    }
    final session = _current = _RunningCapture(this, exec);
    try {
      await session.begin(notice);
    } on CaptureFailure {
      await session.stop();
      rethrow;
    }
    return CaptureSession(credentials: session.out.stream, stop: session.stop);
  }
}

/// 讓 [exec] 的每條指令最多等 [timeout]。
ShellExec _withTimeout(ShellExec exec, Duration timeout) =>
    (command) => exec(command).timeout(timeout);

/// 退回 dump 前讓讀取程式先自己斷開讀畫面連線的時間；直接 pkill 的話，系統還沒收掉它的連線時第一次 dump 會失敗。
const _readerKillGrace = Duration(milliseconds: 200);

/// 一次進行中的擷取：持有要撤銷的資源與監看迴圈狀態。
class _RunningCapture {
  /// 建立並綁定 [_r] 的設定與這次擷取用的 [exec]。
  _RunningCapture(this._r, ShellExec exec)
    : _exec = _withTimeout(exec, _r.shellTimeout),
      _systemProxy = SystemProxyController(_withTimeout(exec, _r.shellTimeout)),
      _restoreProxy = SystemProxyController(
        _withTimeout(exec, _r.restoreTimeout),
      );

  /// 套上 [AndroidCaptureRunner.shellTimeout] 的 shell 執行函式。
  final ShellExec _exec;

  /// 所屬執行器。
  final AndroidCaptureRunner _r;

  /// 系統代理控制器。
  final SystemProxyController _systemProxy;

  /// 還原用的系統代理控制器，逾時用 [AndroidCaptureRunner.restoreTimeout]。
  final SystemProxyController _restoreProxy;

  /// 本會話設給前景服務的停止回呼，[stop] 時只清掉自己設的。
  void Function()? _onServiceStopped;

  /// 本會話設給前景服務的取消回呼，[stop] 時只清掉自己設的。
  void Function()? _onCancelRequested;

  /// 停止時代理是否還原失敗（本機代理與服務因此保留）。
  bool _restorePending = false;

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

  /// 各 ticket 已嘗試兌換的次數。
  final _attempts = <String, int>{};

  /// 已警告過的無 ticket 網址。
  final _warnedEmpty = <String>{};

  /// 連續 shell 失敗次數。
  int _shellFailures = 0;

  /// 連續無法解析的監看輸出輪數。
  int _unparsableRounds = 0;

  /// 監看迴圈的完成 future。
  Future<void>? _loop;

  /// 監看停止時完成，讓等待讀取程式的流程提前結束。
  final _haltSignal = Completer<void>();

  /// 讀取程式文字的處理佇列；兌換重試與新文字都排在這裡，確保同時只兌換一個。
  Future<void> _readerChain = Future<void>.value();

  /// 讀取程式是否仍在服務中；結束（斷線、停止）後不再排程或執行兌換重試。
  bool _readerActive = false;

  /// 等待重新兌換的計時器，key 為 ticket；監看停止或退回 dump 時取消。
  final _retryTimers = <String, Timer>{};

  /// 喚醒迴圈睡眠的計時器與 completer。
  Timer? _sleepTimer;

  /// 迴圈睡眠的 completer。
  Completer<void>? _sleeping;

  /// 睡眠之外（讀畫面中）收到喚醒要求；下一次 [_sleep] 立刻結束。
  bool _wakePending = false;

  /// 連續讀畫面的截止時間；null 表示不在連讀中。
  DateTime? _burstUntil;

  /// 這次擷取的通知文字，[_announce] 取提示文字用。
  late CaptureNotice _notice;

  /// 等待顯示「讀取中」提示的計時器；null 表示沒有在等。
  Timer? _readingTimer;

  /// 上一次顯示「讀取中」的時間，用來避免同一個卡住的頁面重複提示。
  DateTime? _readingShownAt;

  /// 上一次顯示「讀取中」時 [_announced] 的數量。
  int _readingShownCount = 0;

  /// 已提示過卡池的 ticket。
  final _announced = <String>{};

  /// [stop] 的結果，重複呼叫共用。
  Future<void>? _stopped;

  /// 是否已嘗試啟動看門狗。
  bool _watchdogAttempted = false;

  /// 進行中的 [retryRestore]，同時呼叫共用。
  Future<bool>? _retrying;

  /// 停止時是否保留「已取得全部卡池」的通知（玩家還在遊戲裡，要提示回到 App）。
  bool _keepNotice = false;

  /// 依序執行啟動步驟，失敗丟 [CaptureFailure]（呼叫端負責撤銷）。
  Future<void> begin(CaptureNotice notice) async {
    _notice = notice;
    try {
      _original = await _carryOverOriginal(await _systemProxy.readCurrent());
      _proxy = await _r._startProxy(onGachaBlocked: _onBlocked);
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
    _r.service.onServiceStopped = _onServiceStopped = () =>
        _fail(CaptureFailureKind.interrupted);
    _r.service.onCancelRequested = _onCancelRequested = () =>
        _r.onCancelRequested?.call();
    await _saveResidue(port);
    _applyAttempted = true;
    try {
      await _systemProxy.apply(port);
    } catch (e, st) {
      _log.warning('capture start failed at apply port=$port', e, st);
      throw const CaptureFailure(CaptureFailureKind.proxyApply);
    }
    await _startWatchdog();
    _log.info('capture started port=$port');
    _loop = _watch();
  }

  /// 上次的殘留標記仍指向現在的系統代理時，沿用標記裡的原值：現值是上次留下的本機代理，不是玩家的原值。
  Future<String?> _carryOverOriginal(String? current) async {
    try {
      final old = await ProxyResidueStore.load();
      if (old != null && current == '127.0.0.1:${old.port}') {
        _log.info('carrying over the original proxy of a leftover marker');
        return old.original;
      }
    } catch (e, st) {
      _log.warning('read proxy residue failed', e, st);
    }
    return current;
  }

  /// 改代理之前先存殘留標記，設定到一半被殺也有標記；存不下來只記 log，擷取照常進行。
  ///
  /// 存不下來時清掉舊標記：它的連接埠與原值不屬於這次擷取，留著會讓啟動檢查誤判。
  Future<void> _saveResidue(int port) async {
    try {
      await ProxyResidueStore.save(
        ProxyResidue(port: port, original: _original),
      );
    } catch (e, st) {
      _log.warning(
        'save proxy residue failed port=$port, clearing the older marker',
        e,
        st,
      );
      await _clearResidue();
    }
  }

  /// 確認代理已還原後清掉殘留標記；清不掉只記 log。
  Future<void> _clearResidue() async {
    try {
      await ProxyResidueStore.clear();
    } catch (e, st) {
      _log.warning('clear proxy residue failed', e, st);
    }
  }

  /// 啟動看門狗；失敗只記 log，不影響呼叫端。
  Future<void> _startWatchdog() async {
    _watchdogAttempted = true;
    final port = _proxy!.port;
    try {
      await _systemProxy.startWatchdog(
        port: port,
        appPackage: _r.appPackage,
        original: _original,
      );
    } catch (e, st) {
      _log.warning('watchdog start failed port=$port', e, st);
    }
  }

  /// 停止監看並依序還原代理、關代理、停服務、關 stream；可重複呼叫。
  ///
  /// 還原失敗時保留本機代理與前景服務（手機仍可上網，只擋抽卡網域），標記 [_restorePending]
  /// 等 [retryRestore]；App 結束後由看門狗還原。
  Future<void> stop() => _stopped ??= _stop();

  /// [stop] 的實際內容，每步各自 try／catch。
  Future<void> _stop() async {
    _halt();
    final service = _r.service;
    // 較新的會話已接手服務時不動它的回呼。
    final ownsService =
        _serviceStarted &&
        identical(service.onServiceStopped, _onServiceStopped);
    if (identical(service.onServiceStopped, _onServiceStopped)) {
      service.onServiceStopped = null;
    }
    if (identical(service.onCancelRequested, _onCancelRequested)) {
      service.onCancelRequested = null;
    }
    // 還原最多要等 restoreTimeout；這段期間服務被系統或玩家停掉時先記下，還原失敗就立刻補還原。
    var serviceStoppedDuringRestore = false;
    if (ownsService) {
      service.onServiceStopped = _onServiceStopped = () =>
          serviceStoppedDuringRestore = true;
    }
    // 不等進行中的兌換：它可能卡在網路上，代理要先還原。
    if (await _restore()) {
      if (identical(service.onServiceStopped, _onServiceStopped)) {
        service.onServiceStopped = null;
      }
      await _release(keepNotice: _keepNotice);
    } else {
      _restorePending = true;
      _log.severe(
        'proxy restore failed, keeping local proxy and service running port=${_proxy?.port}',
      );
      // 擷取已結束、取消也不會有作用：通知改成待還原並拿掉取消按鈕；服務已停掉就不必。
      if (_serviceStarted && !serviceStoppedDuringRestore) {
        await service.update(
          title: _notice.restorePendingTitle,
          text: _notice.restorePendingText,
          showCancel: false,
        );
      }
      // 服務之後被系統或玩家停掉時，補還原並收尾。
      service.onServiceStopped = _onServiceStopped = () =>
          unawaited(retryRestore());
      // apply 失敗時還沒有看門狗；代理已不是本機代理的話看門狗會立刻結束，補啟動無害。
      if (!_watchdogAttempted) await _startWatchdog();
    }
    try {
      await _loop;
    } catch (e) {
      _log.warning('monitor loop ended with error type=${e.runtimeType}');
    }
    // 最後才刪：排在還原之後，迴圈也已結束不會再產生新檔。
    if (_loop != null) {
      try {
        await _exec(removeDumpCommand);
      } catch (e, st) {
        _log.warning('remove dump file failed', e, st);
      }
    }
    // 沒人監聽時 close() 的 future 不會完成，所以不等它。
    if (!out.isClosed) unawaited(out.close());
    _log.info('capture stopped restorePending=$_restorePending');
    // 排在刪暫存檔之後：shell 依序執行，先補還原的話停止要多等一次還原。
    if (_restorePending && serviceStoppedDuringRestore) {
      _log.info('service stopped during the restore, retrying it');
      unawaited(retryRestore());
    }
  }

  /// 重試還原代理；成功（或不需要）時關本機代理、停服務並回 true。同時呼叫共用同一次嘗試。
  ///
  /// 給 [exec] 時改用它還原（這次擷取的 shell 可能已經 release 而失效）。
  Future<bool> retryRestore([ShellExec? exec]) =>
      _retrying ??= _retryRestore(exec).whenComplete(() => _retrying = null);

  /// [retryRestore] 的實際內容。
  Future<bool> _retryRestore(ShellExec? exec) async {
    if (!_restorePending) return true;
    final via = exec == null
        ? _restoreProxy
        : SystemProxyController(_withTimeout(exec, _r.restoreTimeout));
    if (!await _restore(via)) {
      _log.severe(
        'proxy restore retry failed port=${_proxy?.port} '
        'shell=${exec == null ? 'capture' : 'new'}',
      );
      return false;
    }
    _restorePending = false;
    if (identical(_r.service.onServiceStopped, _onServiceStopped)) {
      _r.service.onServiceStopped = null;
    }
    _log.info('proxy restore retry succeeded port=${_proxy?.port}');
    await _release();
    try {
      _r.onRestoreSettled?.call();
    } catch (e, st) {
      _log.warning('restore settled callback failed', e, st);
    }
    return true;
  }

  /// 代理仍指向本機代理就用 [via]（預設這次擷取的 shell）還原並確認；沒改過代理或已不是本機代理都算成功（並清殘留標記），失敗回 false。
  Future<bool> _restore([SystemProxyController? via]) async {
    if (!_applyAttempted) return true;
    try {
      final restored = await (via ?? _restoreProxy).restoreIfOurs(
        _proxy!.port,
        _original,
      );
      if (restored) await _clearResidue();
      return restored;
    } catch (e, st) {
      _log.warning('restore proxy failed port=${_proxy?.port}', e, st);
      return false;
    }
  }

  /// 關閉本機代理並停止前景服務（[keepNotice] 時保留最後的通知）；一步失敗不影響下一步。
  Future<void> _release({bool keepNotice = false}) async {
    try {
      await _proxy?.close();
    } catch (e, st) {
      _log.warning('close proxy failed', e, st);
    }
    if (_serviceStarted) {
      try {
        await _r.service.stop(keepNotification: keepNotice);
      } catch (e, st) {
        _log.warning('stop service failed', e, st);
      }
    }
  }

  /// 停止監看迴圈並喚醒睡眠中的迴圈。
  void _halt() {
    _halted = true;
    if (!_haltSignal.isCompleted) _haltSignal.complete();
    _cancelRetries();
    _readingTimer?.cancel();
    _readingTimer = null;
    _wake();
  }

  /// 喚醒睡眠中的迴圈，不停止監看；迴圈正在讀畫面時改記下來，下一次睡眠立刻結束。
  void _wake() {
    _sleepTimer?.cancel();
    final sleeping = _sleeping;
    if (sleeping != null && !sleeping.isCompleted) {
      sleeping.complete();
    } else {
      _wakePending = true;
    }
  }

  /// 抽卡網域被擋：喚醒迴圈並（重新）開始連續讀畫面，直到讀到網址或逾 [AndroidCaptureRunner.blockedBurst]。
  void _onBlocked() {
    _armReadingToast();
    _burstUntil = _r._now().add(_r.blockedBurst);
    _wake();
  }

  /// 排程「讀取中」提示：等待中、或上次提示後還沒有新 ticket 且未逾 [AndroidCaptureRunner.blockedBurst] 時不重複排。
  void _armReadingToast() {
    if (_halted || _readingTimer != null) return;
    final shownAt = _readingShownAt;
    if (shownAt != null &&
        _announced.length == _readingShownCount &&
        _r._now().isBefore(shownAt.add(_r.blockedBurst))) {
      return;
    }
    final armedCount = _announced.length;
    _readingTimer = Timer(_r.readingToastDelay, () {
      _readingTimer = null;
      if (_halted || _announced.length != armedCount) return;
      _readingShownAt = _r._now();
      _readingShownCount = _announced.length;
      unawaited(_sendAnnounce(_notice.poolReadingText, reading: true));
    });
  }

  /// 送出錯誤（每個會話最多一個）並停止監看；代理仍待 [stop] 還原。
  void _fail(CaptureFailureKind kind) {
    _halt();
    if (_failed || out.isClosed) return;
    _failed = true;
    _log.warning('capture failed kind=${kind.name}');
    out.addError(CaptureFailure(kind));
  }

  /// 睡 [AndroidCaptureRunner.pollInterval]，被 [_halt] 或 [_wake] 喚醒時提前結束。
  Future<void> _sleep() {
    final c = _sleeping = Completer<void>();
    if (_wakePending) {
      _wakePending = false;
      c.complete();
      return c.future;
    }
    _sleepTimer = Timer(_r.pollInterval, () {
      if (!c.isCompleted) c.complete();
    });
    return c.future;
  }

  /// 先用常駐讀取程式監看；它不可用或中途斷線就單向退回 [_monitor]（每次擷取最多一次）。
  Future<void> _watch() async {
    await _killReader();
    if (_halted) return;
    final reason = await _readFromReader();
    if (reason == null || _halted) return;
    _readerLog.info('reader fallback reason=$reason');
    await _monitor();
  }

  /// 結束殘留的讀取程式；沒有行程可殺時 pkill 會失敗，所以一律忽略失敗也不計入 shell 失敗。
  Future<void> _killReader() async {
    try {
      await _exec(readerKillCommand);
    } catch (_) {}
  }

  /// 啟動讀取程式並處理它送來的文字，直到斷線或停止；回傳退回 dump 的原因，監看已停止時回 null。
  ///
  /// 讀取程式握著 UiAutomation 連線時 `uiautomator dump` 會失敗，所以離開前一定先關連線並 [_killReader]。
  /// 停止時讀取程式還在啟動也不等它（最多要等就緒逾時）；之後連上的話在背景關掉。
  Future<String?> _readFromReader() async {
    final String? apkPath;
    try {
      apkPath = await _r._apkPath();
    } catch (e, st) {
      _readerLog.warning('apk path failed', e, st);
      return 'noApkPath';
    }
    if (apkPath == null) return 'noApkPath';
    if (_halted) return null;
    ReaderLink? link;
    try {
      final opening = _r._openReader(exec: _exec, apkPath: apkPath);
      link = await Future.any<ReaderLink?>([
        opening,
        _haltSignal.future.then((_) => null),
      ]);
      if (link == null) {
        unawaited(opening.then((l) => l.stop(), onError: (Object _) {}));
        return null;
      }
      if (_halted) return null;
      return await _consume(link);
    } on ReaderUnavailable catch (e) {
      return e.reason;
    } catch (e, st) {
      // 任何啟動例外（含 bind 失敗、路徑不安全）都不能讓擷取失敗。
      _readerLog.warning('reader launch failed', e, st);
      return 'launchFailed';
    } finally {
      await link?.stop();
      if (!_halted) {
        await Future.any([
          Future<void>.delayed(_readerKillGrace),
          _haltSignal.future,
        ]);
      }
      await _killReader();
    }
  }

  /// 依序處理 [link] 送來的文字（同時只處理一段），直到連線結束或監看停止。
  Future<String> _consume(ReaderLink link) async {
    final sub = link.texts.listen((text) => _enqueue(() => _handleText(text)));
    _readerActive = true;
    await Future.any([link.closed, _haltSignal.future]);
    // 先於等待佇列清空：清空期間才失敗的兌換不能再排程重試，否則會與 dump 同時兌換。
    _readerActive = false;
    await sub.cancel();
    // 退回 dump 後由它重讀頁面（嘗試次數共用，上限不變），不再重試。
    _cancelRetries();
    // 斷線前已收到的文字先處理完，免得之後的 dump 與它同時兌換同一個 ticket。
    if (!_halted) await _readerChain;
    return 'disconnected';
  }

  /// 把 [task] 排到 [_readerChain] 尾端。
  void _enqueue(Future<void> Function() task) => _readerChain = _readerChain
      .then((_) => task())
      // 佇列一旦失敗，後面的文字全被跳過；例外可能帶網址，只記型別。
      .catchError((Object e) {
        _readerLog.warning('reader text handling failed type=${e.runtimeType}');
      });

  /// 取消所有等待中的兌換重試。
  void _cancelRetries() {
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
  }

  /// 處理讀取程式的一段畫面文字；例外只記型別，不能中斷後續文字。
  Future<void> _handleText(String text) =>
      _handleReaderUrls(redirectUrlsFromText(text));

  /// 兌換 [urls]；讀取程式每段文字只送一次，所以兌換失敗且未達上限的網址要自己排程重試（等同 dump 每輪重讀）。
  ///
  /// 已排了重試的 ticket 交給重試處理：同一個 ticket 出現在兩段文字（例如 text 與 contentDescription）時，不能連著兌換兩次。
  Future<void> _handleReaderUrls(List<String> urls) async {
    urls = [
      for (final url in urls)
        if (!_retryTimers.containsKey(ticketOf(url))) url,
    ];
    try {
      await _handleUrls(urls);
    } catch (e) {
      _readerLog.warning('reader text handling failed type=${e.runtimeType}');
    }
    if (_halted || !_readerActive) return;
    for (final url in urls) {
      final ticket = ticketOf(url);
      if (ticket == null || ticket.isEmpty || _redeemed.contains(ticket)) {
        continue;
      }
      if ((_attempts[ticket] ?? 0) == 0 || _retryTimers.containsKey(ticket)) {
        continue;
      }
      _retryTimers[ticket] = Timer(_r.pollInterval, () {
        _retryTimers.remove(ticket);
        if (!_halted && _readerActive) {
          _enqueue(() => _handleReaderUrls([url]));
        }
      });
    }
  }

  /// 監看迴圈：一輪結束後才睡下一輪，因此不會重疊。
  Future<void> _monitor() async {
    try {
      while (!_halted) {
        final deadline = _burstUntil;
        final outcome = await _round();
        if (_halted) break;
        // 讀到新 ticket 才結束連讀；連讀期間又被擋（deadline 變了）則保留新的。
        if (outcome == _RoundOutcome.newTicket && _burstUntil == deadline) {
          _burstUntil = null;
        }
        // shell 失敗要照一般間隔重試，避免連續失敗瞬間累積到上限。
        final until = outcome == _RoundOutcome.shellFailed ? null : _burstUntil;
        if (until != null && _r._now().isBefore(until)) {
          _wakePending = false;
          continue;
        }
        _burstUntil = null;
        await _sleep();
      }
    } catch (e) {
      // 例外文字可能含帶 ticket 的網址，只記型別。
      _monitorLog.warning('monitor loop crashed type=${e.runtimeType}');
      _fail(CaptureFailureKind.interrupted);
    }
  }

  /// 在遊戲內提示讀到了 [poolId] 的網址；不在 [gachaTypes] 的卡池不提示。
  void _announce(String poolId) {
    if (!gachaTypes.any((t) => t.key == poolId)) return;
    unawaited(_sendAnnounce(_notice.poolRead(poolId), poolId: poolId));
  }

  /// [AndroidCaptureRunner.announceAllRead] 的實際內容；已停止監看時不送。
  void _announceAllRead(String text) {
    if (_halted) return;
    unawaited(_sendAnnounce(text, last: true));
  }

  /// 送出遊戲內提示並記下原生端走的路徑；失敗只記型別，不影響擷取。
  ///
  /// 有 [poolId] 是讀到卡池（震動）；[reading] 是不震動、有轉圈的「讀取中」；兩者皆無是兌換後的「已取得全部」（不震動）。
  /// log 格式：`announce via=<overlay|toast> [reason=<r>] pool_id=<id>`、`announce reading via=...` 或 `announce all via=...`。
  Future<void> _sendAnnounce(
    String text, {
    String? poolId,
    bool reading = false,
    bool last = false,
  }) async {
    try {
      final route = await _r.service.announce(
        text,
        vibrate: poolId != null,
        spinner: reading,
        last: last,
      );
      // 原生端回 `overlay` 或 `toast:<原因>`。
      final via = route.replaceFirst(':', ' reason=');
      _monitorLog.info(
        poolId != null
            ? 'announce via=$via pool_id=$poolId'
            : reading
            ? 'announce reading via=$via'
            : 'announce all via=$via',
      );
    } catch (e) {
      _monitorLog.warning('announce failed type=${e.runtimeType}');
    }
  }

  /// 一輪：執行監看指令、讀出網址、兌換新的 ticket；回傳這輪的結果。
  Future<_RoundOutcome> _round() async {
    final String dump;
    try {
      dump = shellText(await _exec(monitorCommand));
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
      return _RoundOutcome.shellFailed;
    }
    final urls = redirectUrlsFromDump(dump);
    if (urls == null) {
      _unparsableRounds++;
      if (_unparsableRounds % _unparsableWarnEvery == 0) {
        // 只記長度：輸出可能含畫面文字或網址。
        _monitorLog.warning(
          'monitor output unparsable count=$_unparsableRounds length=${dump.length}',
        );
      }
      return _RoundOutcome.nothingNew;
    }
    _unparsableRounds = 0;
    return _handleUrls(urls);
  }

  /// 依序兌換 [urls] 中尚未兌換的 ticket，並在遊戲內提示卡池；回傳這批的結果。
  Future<_RoundOutcome> _handleUrls(List<String> urls) async {
    var outcome = _RoundOutcome.nothingNew;
    for (final url in urls) {
      if (_halted) return outcome;
      final ticket = ticketOf(url);
      final poolId = Uri.parse(url).queryParameters['pool_id'] ?? '-';
      if (ticket == null || ticket.isEmpty) {
        if (_warnedEmpty.add(url)) {
          _monitorLog.warning('redirect without ticket pool_id=$poolId');
        }
        continue;
      }
      if (_redeemed.contains(ticket)) continue;
      if (_announced.add(ticket)) {
        outcome = _RoundOutcome.newTicket;
        _announce(poolId);
      }
      final attempt = _attempts[ticket] = (_attempts[ticket] ?? 0) + 1;
      if (attempt == 1) _monitorLog.info('redirect found pool_id=$poolId');
      if (attempt >= _maxRedeemAttempts) _redeemed.add(ticket);
      final result = await redeemRedirect(
        _r.httpClient,
        url,
        capturedAt: _r._now(),
      );
      switch (result) {
        case Redeemed(:final credential):
          _redeemed.add(ticket);
          // 停止時不等進行中的兌換，晚到的結果不再交出去。
          if (out.isClosed || _halted) {
            _monitorLog.info('credential discarded after stop pool_id=$poolId');
          } else {
            _monitorLog.info('credential captured pool_id=$poolId');
            out.add(credential);
          }
        case RedeemRejected(:final status, :final resultCode):
          _redeemed.add(ticket);
          _monitorLog.warning(
            'redeem rejected pool_id=$poolId status=$status result=${resultCode ?? '-'}',
          );
        case RedeemFailed(:final error):
          // 錯誤文字可能含帶 ticket 的網址，只記型別。
          _monitorLog.warning(
            attempt >= _maxRedeemAttempts
                ? 'redeem gave up pool_id=$poolId type=${error.runtimeType} attempts=$attempt'
                : 'redeem failed pool_id=$poolId type=${error.runtimeType} attempt=$attempt/$_maxRedeemAttempts',
          );
      }
    }
    return outcome;
  }
}
