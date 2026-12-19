import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/pages/log_access_setup_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/adb_shell_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/android_capture_runner.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_proxy.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/root_shell.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';

/// 暫時頁面的記錄器。
final _log = Logger('capture.android');

/// 實機驗證 Android 擷取用的暫時頁面（階段 3 刪除；文字不進 ARB）。
class DebugCaptureCheckPage extends ConsumerStatefulWidget {
  /// 建立 [DebugCaptureCheckPage]。
  const DebugCaptureCheckPage({super.key});

  @override
  ConsumerState<DebugCaptureCheckPage> createState() =>
      _DebugCaptureCheckPageState();
}

/// [DebugCaptureCheckPage] 的狀態：持有 shell、擷取會話並在離開時全部收掉。
class _DebugCaptureCheckPageState extends ConsumerState<DebugCaptureCheckPage> {
  /// 目前使用的 shell 指令函式；沒連線時為 null。
  ShellExec? _exec;

  /// 目前 shell 的種類名稱。
  String _shellKind = 'none';

  /// 無線偵錯的 shell 用戶端。
  AdbShellClient? _adb;

  /// root shell。
  RootShell? _root;

  /// 連線前無線偵錯是否原本就開著。
  bool _wifiWasOn = true;

  /// 進行中的擷取會話。
  CaptureSession? _session;

  /// 監聽憑證串流的訂閱。
  StreamSubscription<Object>? _sub;

  /// 擷取用的 HTTP 用戶端，整個頁面共用。
  final _httpClient = http.Client();

  /// 整個頁面共用的擷取執行器，保留還原待處理的狀態；shell 透過 [_shellExec] 取目前連線。
  late final _runner = AndroidCaptureRunner(
    service: CaptureServicePlatform(),
    httpClient: _httpClient,
    startProxy: ({onGachaBlocked}) async =>
        _proxy = await CaptureProxy.start(onGachaBlocked: onGachaBlocked),
    onCancelRequested: () => _run('cancel from notification', _stopCapture),
  );

  /// 本機代理（由 runner 的 startProxy 啟動後留在這裡讀狀態）。
  CaptureProxy? _proxy;

  /// 定期刷新代理狀態的計時器。
  Timer? _timer;

  /// 已取得的憑證描述（只含 pool_id 與 token 長度）。
  final _credentials = <String>[];

  /// 最後一個錯誤種類。
  String _lastError = '-';

  /// `settings get global http_proxy` 的最近結果。
  String _proxySetting = '-';

  /// 目前進行中的動作名稱，null 表示閒置。
  String? _busy;

  /// 系統功能；先取好，dispose 之後的非同步收尾不能再用 ref。
  late final LogAccessPlatform _platform;

  @override
  void initState() {
    super.initState();
    _platform = ref.read(logAccessPlatformProvider);
  }

  @override
  void dispose() {
    _timer?.cancel();
    // 動作進行中離開時，由 [_run] 在動作結束後收尾，避免收掉還在用的 shell。
    if (_busy == null) unawaited(_teardown());
    super.dispose();
  }

  /// 停止擷取並關閉 shell，離開頁面時也走這裡，避免手機代理被留著。
  Future<void> _teardown() async {
    try {
      await _stopCapture();
    } catch (e, st) {
      _log.warning('debug teardown: stop capture failed', e, st);
    } finally {
      try {
        await _closeShell();
      } catch (e, st) {
        _log.warning('debug teardown: close shell failed', e, st);
      }
      _httpClient.close();
    }
  }

  /// 轉給目前的 shell 執行；沒連線時丟例外。
  Future<Uint8List> _shellExec(String command) async {
    final exec = _exec;
    if (exec == null) throw StateError('no shell connected');
    return exec(command);
  }

  /// 若頁面還在就更新畫面。
  void _refresh(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  /// 以 [name] 標記忙碌狀態執行 [body]，例外只記型別與寫進畫面。
  Future<void> _run(String name, Future<void> Function() body) async {
    _refresh(() => _busy = name);
    try {
      await body();
    } catch (e, st) {
      _log.warning('debug page action failed action=$name', e, st);
      _refresh(() => _lastError = '$name: ${e.runtimeType}');
    } finally {
      _busy = null;
      if (mounted) {
        setState(() {});
      } else {
        await _teardown();
      }
    }
  }

  /// 連上無線偵錯並確保本 App 有 `WRITE_SECURE_SETTINGS`。
  Future<void> _connectWireless() => _run('connect wireless', () async {
    await _closeShell();
    final platform = _platform;
    final resolver = ref.read(logAccessResolverProvider);
    final ops = ref.read(adbPairingOpsProvider);
    _wifiWasOn = await platform.isAdbWifiEnabled();
    if (!_wifiWasOn && !await platform.setAdbWifiEnabled(true)) {
      throw StateError('cannot enable wireless debugging');
    }
    final client = AdbShellClient(connect: ops.connect);
    var ok = false;
    try {
      if (!await resolver.connectWithRetry(client)) {
        throw StateError('adb connect failed');
      }
      if (!await platform.hasWriteSecureSettings()) {
        final out = await client.exec(grantWriteSecureSettingsCommand);
        _log.info('debug grant output="${pmOutputForLog(out)}"');
      }
      ok = true;
    } finally {
      if (!ok) {
        await client.close();
        if (!_wifiWasOn) await platform.setAdbWifiEnabled(false);
      }
    }
    _adb = client;
    _exec = client.exec;
    _refresh(() => _shellKind = 'wireless');
    _log.info('debug shell connected kind=wireless wasOn=$_wifiWasOn');
  });

  /// 以 root 開 shell。
  Future<void> _connectRoot() => _run('connect root', () async {
    await _closeShell();
    final root = RootShell();
    if (!await root.verify()) throw StateError('root verify failed');
    _root = root;
    _exec = root.exec;
    _refresh(() => _shellKind = 'root');
    _log.info('debug shell connected kind=root');
  });

  /// 關閉目前的 shell（先停擷取）；無線偵錯原本關著就關回去。
  Future<void> _closeShell() async {
    await _stopCapture();
    final adb = _adb;
    final root = _root;
    final wasOn = _wifiWasOn;
    _adb = null;
    _root = null;
    _exec = null;
    if (adb != null) {
      await adb.close();
      if (!wasOn) {
        await _platform.setAdbWifiEnabled(false);
      }
    }
    await root?.close();
    if (adb != null || root != null) _log.info('debug shell closed');
    _refresh(() => _shellKind = 'none');
  }

  /// 啟動擷取。
  Future<void> _startCapture() => _run('start capture', () async {
    if (_exec == null || _session != null) return;
    _credentials.clear();
    _lastError = '-';
    try {
      final session = await _runner.start(
        CaptureNotice(
          notificationChannelName: 'Capture check',
          title: 'C1 capture check',
          text: 'Capturing',
          cancelLabel: 'Cancel',
          poolReadText: (poolId) => 'Read pool $poolId',
        ),
        _shellExec,
      );
      _session = session;
      _sub = session.credentials.listen(
        (c) => _refresh(
          () => _credentials.add(
            'pool_id=${c.poolId} token_len=${c.accessToken.length}',
          ),
        ),
        onError: (Object e) => _refresh(
          () => _lastError = e is CaptureFailure
              ? e.kind.name
              : '${e.runtimeType}',
        ),
      );
      _timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _refresh(() {}),
      );
      _log.info('debug capture started');
    } catch (e) {
      _lastError = e is CaptureFailure ? e.kind.name : '${e.runtimeType}';
      _proxy = null;
      if (e is! CaptureFailure) rethrow;
    }
  });

  /// 停止擷取並清掉相關資源；可重複呼叫。
  Future<void> _stopCapture() async {
    final session = _session;
    _timer?.cancel();
    _timer = null;
    if (session == null) return;
    _session = null;
    await _sub?.cancel();
    _sub = null;
    await session.stop();
    // 還原待處理時本機代理仍在運作，留著顯示它的狀態。
    if (!_runner.restorePending) _proxy = null;
    _log.info('debug capture stopped');
    _refresh(() {});
  }

  /// 重試還原代理（還原待處理時）。
  Future<void> _retryRestore() => _run('retry restore', () async {
    final ok = await _runner.retryRestore();
    _log.info('debug retry restore ok=$ok');
    _refresh(() {
      _lastError = ok ? '-' : 'restore still pending';
      if (ok) _proxy = null;
    });
  });

  /// 讀取 `settings get global http_proxy`。
  Future<void> _readProxySetting() => _run('refresh', () async {
    final exec = _exec;
    if (exec == null) return;
    final value = shellText(await exec(getProxyCommand)).trim();
    _refresh(() => _proxySetting = value.isEmpty ? '(empty)' : value);
  });

  /// 一行「標籤：值」。
  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 130, child: Text(label)),
        Expanded(child: Text(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hasShell = _exec != null;
    final capturing = _session != null;
    final idle = _busy == null;
    return PopScope(
      canPop: idle,
      child: Scaffold(
        appBar: AppBar(title: const Text('C1 capture check')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.s,
                  runSpacing: AppSpacing.s,
                  children: [
                    OutlinedButton(
                      onPressed: () => openLogAccessSetup(context),
                      child: const Text('Pair (setup page)'),
                    ),
                    OutlinedButton(
                      onPressed: idle && !capturing ? _connectWireless : null,
                      child: const Text('Connect wireless'),
                    ),
                    OutlinedButton(
                      onPressed: idle && !capturing ? _connectRoot : null,
                      child: const Text('Connect root'),
                    ),
                    FilledButton(
                      onPressed: idle && hasShell && !capturing
                          ? _startCapture
                          : null,
                      child: const Text('Start capture'),
                    ),
                    FilledButton(
                      onPressed: idle && capturing
                          ? () => _run('stop capture', _stopCapture)
                          : null,
                      child: const Text('Stop capture'),
                    ),
                    OutlinedButton(
                      onPressed: idle && hasShell
                          ? () => _run('disconnect', _closeShell)
                          : null,
                      child: const Text('Disconnect shell'),
                    ),
                    OutlinedButton(
                      onPressed: idle && hasShell ? _readProxySetting : null,
                      child: const Text('Refresh'),
                    ),
                    OutlinedButton(
                      onPressed: idle && hasShell && _runner.restorePending
                          ? _retryRestore
                          : null,
                      child: const Text('Retry restore'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.m),
                _row('Busy', _busy ?? '-'),
                _row('Shell', _shellKind),
                _row('Proxy port', _proxy == null ? '-' : '${_proxy!.port}'),
                _row(
                  'Blocked count',
                  _proxy == null ? '-' : '${_proxy!.blockedCount}',
                ),
                _row('http_proxy', _proxySetting),
                _row('Restore pending', '${_runner.restorePending}'),
                _row('Last error', _lastError),
                _row(
                  'Credentials',
                  _credentials.isEmpty ? '-' : _credentials.join('\n'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
