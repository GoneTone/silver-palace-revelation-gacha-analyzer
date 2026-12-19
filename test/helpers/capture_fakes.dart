import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';

import 'wait_until.dart';

/// 由測試推送憑證的擷取替身：每次 [start] 建新的 [controller]。
class ScriptedCapture implements GachaCapture {
  /// 最近一次 [start] 的憑證來源。
  late StreamController<GachaCredential> controller;

  /// [start] 被呼叫的次數。
  int starts = 0;

  /// 會話 `stop` 被呼叫的次數。
  int stops = 0;

  /// 設定時，會話 `stop` 等它完成才返回，用來模擬停止需要時間。
  Completer<void>? stopGate;

  /// 等到 [start] 累計被呼叫 [count] 次；更新流程開擷取前會先讀憑證檔（真正的檔案 I/O）。
  Future<void> waitForStarts(int count) => waitUntil(() => starts >= count);

  @override
  CaptureSession start() {
    starts++;
    controller = StreamController<GachaCredential>();
    return CaptureSession(
      credentials: controller.stream,
      stop: () async {
        stops++;
        await stopGate?.future;
        if (!controller.isClosed) await controller.close();
      },
    );
  }
}

/// Android 版的 [ScriptedCapture]：記下每次 [start] 拿到的 shell，stop 時在共用的 [events] 記 `'stop'`。
class ScriptedAndroidCapture implements AndroidCapture {
  /// 建立替身；[events] 與讀取方式替身共用，用來驗證先停擷取再 release。
  ScriptedAndroidCapture([this.events]);

  /// 與讀取方式替身共用的事件順序紀錄。
  final List<String>? events;

  /// 每次 [start] 收到的 shell 執行函式。
  final execs = <ShellExec>[];

  /// 每次 [start] 收到的需要卡池。
  final neededPools = <Set<String>>[];

  /// 每次 [start] 收到的已取得卡池。
  final obtainedPools = <Set<String>>[];

  /// 最近一次 [start] 的憑證來源。
  late StreamController<GachaCredential> controller;

  /// 會話 `stop` 被呼叫的次數。
  int stops = 0;

  /// 設定時 [start] 丟出它，模擬擷取啟動失敗。
  Object? startError;

  /// 設定時會話 `stop` 停完後丟出它，模擬停止出錯。
  Object? stopError;

  /// 設定時 [start] 等它完成才回傳會話，模擬擷取還在啟動。
  Completer<void>? startGate;

  /// 會話與 [AndroidCapture.restorePending] 回報的值；設為 true 模擬 stop 後代理還原失敗。
  @override
  bool restorePending = false;

  /// 每次 `retryRestore` 的結果，依序取用；用完後視為成功。成功時 [restorePending] 轉為 false。
  final retryResults = <bool>[];

  /// 設定時 `retryRestore` 等它完成才回結果，模擬還原進行中。
  Completer<void>? retryGate;

  /// `retryRestore` 被呼叫的次數。
  int retries = 0;

  /// [start] 被呼叫的次數。
  int get starts => execs.length;

  /// 第一次 `stop` 時已收到幾次 [updateProgress]；用來確認進度在停止之前送出。
  int? progressAtStop;

  /// 每次 [updateProgress] 收到的進度。
  final progress = <({Set<String> needed, Set<String> obtained})>[];

  @override
  void updateProgress({
    required Set<String> needed,
    required Set<String> obtained,
  }) => progress.add((needed: needed, obtained: obtained));

  @override
  Future<CaptureSession> start(
    ShellExec exec, {
    required Set<String> neededPools,
    Set<String> obtainedPools = const {},
  }) async {
    execs.add(exec);
    this.neededPools.add(neededPools);
    this.obtainedPools.add(obtainedPools);
    final gate = startGate;
    if (gate != null) await gate.future;
    final error = startError;
    if (error != null) throw error;
    final session = controller = StreamController<GachaCredential>();
    return CaptureSession(
      credentials: session.stream,
      restorePending: () => restorePending,
      retryRestore: () async {
        retries++;
        events?.add('retryRestore');
        await retryGate?.future;
        final ok = retryResults.isEmpty || retryResults.removeAt(0);
        if (ok) restorePending = false;
        return ok;
      },
      stop: () async {
        stops++;
        progressAtStop ??= progress.length;
        events?.add('stop');
        // 擷取還在啟動時就被取消的會話沒有人聽，等 close 會永遠等不到。
        if (!session.isClosed) unawaited(session.close());
        final error = stopError;
        if (error != null) throw error;
      },
    );
  }
}

/// 依序送出 [creds]，每送一個就讓事件跑完，最後按「完成」。
///
/// 用法：`final run = repo.update(); await capture.waitForStarts(1); await captureAndFinish(repo, capture, [...]); await run;`
Future<void> captureAndFinish(
  GachaRepository repo,
  ScriptedCapture capture,
  List<GachaCredential> creds,
) async {
  for (final cred in creds) {
    capture.controller.add(cred);
    await pumpEventQueue();
  }
  repo.finishCapture();
}

/// 跑一次更新：擷取開始後依序送出 [creds] 再按「完成」，等更新結束。
Future<void> updateWithCapture(
  GachaRepository repo,
  ScriptedCapture capture,
  List<GachaCredential> creds,
) async {
  final startsBefore = capture.starts;
  final run = repo.update();
  await capture.waitForStarts(startsBefore + 1);
  await captureAndFinish(repo, capture, creds);
  await run;
}
