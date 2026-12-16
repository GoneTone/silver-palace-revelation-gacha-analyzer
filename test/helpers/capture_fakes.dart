import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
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
