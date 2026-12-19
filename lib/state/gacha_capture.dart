import 'dart:async';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/src/rust/api/capture.dart';

/// 擷取失敗的原因。
enum CaptureFailureKind {
  /// 根憑證安裝失敗（多半是使用者在 Windows 確認視窗按了「否」）。
  certInstall,

  /// 系統代理設定失敗。
  proxyApply,

  /// 其他啟動失敗。
  startFailed,

  /// 擷取途中意外中止（使用者沒按完成或取消）。
  interrupted,
}

/// 擷取失敗，以 [CaptureSession.credentials] 的錯誤事件送出。
class CaptureFailure implements Exception {
  /// 建立 [CaptureFailure]。
  const CaptureFailure(this.kind);

  /// 失敗原因。
  final CaptureFailureKind kind;

  @override
  String toString() => 'CaptureFailure(${kind.name})';
}

/// 依 Rust 錯誤訊息開頭的原因代碼判斷失敗種類；認不得的一律當成 [CaptureFailureKind.startFailed]。
CaptureFailureKind captureFailureKindOf(Object error) {
  if (error is AnyhowException) {
    final message = error.message.trim();
    if (message.startsWith('cert_install_failed:')) {
      return CaptureFailureKind.certInstall;
    }
    if (message.startsWith('proxy_apply_failed:')) {
      return CaptureFailureKind.proxyApply;
    }
  }
  return CaptureFailureKind.startFailed;
}

/// 單次擷取會話：持續送出各卡池憑證，直到 [stop]。
class CaptureSession {
  /// 建立 [CaptureSession]。
  CaptureSession({
    required this.credentials,
    required this.stop,
    this.restorePending,
    this.retryRestore,
  });

  /// 每個有效的破幕紀錄入口頁送一個憑證；失敗以 [CaptureFailure] 錯誤事件送出。
  final Stream<GachaCredential> credentials;

  /// 停止擷取，回傳時系統代理已還原。
  final Future<void> Function() stop;

  /// [stop] 之後代理是否還沒還原；電腦版為 null。
  final bool Function()? restorePending;

  /// 重試還原代理，成功回 true；電腦版為 null。
  final Future<bool> Function()? retryRestore;
}

/// 本模組的 logger。
final _log = Logger('gacha.capture');

/// 把 Rust 送來的入口頁轉成憑證 stream；[stopRust] 停止 Rust 擷取。
///
/// 最多送出一個 [CaptureFailure]：Rust 啟動失敗時會先送錯誤再結束 stream，
/// 結束時不再另報 [CaptureFailureKind.interrupted]。
CaptureSession captureSessionFromRedirects(
  Stream<CapturedRedirect> redirects,
  Future<void> Function() stopRust,
) {
  final out = StreamController<GachaCredential>();
  var stopping = false;
  var failed = false;

  /// 送出失敗（只送第一個）。
  void fail(CaptureFailureKind kind) {
    if (failed || out.isClosed) return;
    failed = true;
    out.addError(CaptureFailure(kind));
  }

  final sub = redirects.listen(
    (r) {
      final cred = GachaCredential.fromRedirect(
        url: r.url,
        html: r.html,
        capturedAt: DateTime.fromMillisecondsSinceEpoch(
          r.timestampMs.toInt(),
          isUtc: true,
        ),
      );
      if (cred != null && !out.isClosed) out.add(cred);
    },
    onError: (Object e, StackTrace st) {
      _log.warning('capture stream error', e, st);
      fail(captureFailureKindOf(e));
    },
    onDone: () {
      if (!stopping) {
        _log.warning('capture stream ended unexpectedly');
        fail(CaptureFailureKind.interrupted);
      }
      if (!out.isClosed) unawaited(out.close());
    },
  );

  return CaptureSession(
    credentials: out.stream,
    stop: () async {
      stopping = true;
      try {
        await stopRust();
      } catch (e, st) {
        _log.warning('stop capture failed', e, st);
      }
      await sub.cancel();
      if (!out.isClosed) await out.close();
    },
  );
}

/// 抽象擷取介面。
abstract class GachaCapture {
  /// 啟動一次擷取會話。
  CaptureSession start();
}

/// 電腦版擷取：系統代理＋MITM（Rust）。
class RustGachaCapture implements GachaCapture {
  @override
  CaptureSession start() =>
      captureSessionFromRedirects(startCapture(), _stopWithGrace);

  /// 先等剛命中的回應送回遊戲再停；停止逾時就盡力還原代理，不讓等待畫面卡住。
  static Future<void> _stopWithGrace() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    try {
      await stopCapture().timeout(const Duration(seconds: 5));
    } on TimeoutException catch (e, st) {
      _log.severe('stop capture timed out, cleaning up proxy', e, st);
      unawaited(
        cleanupStaleProxy().then(
          (_) {},
          onError: (Object e, StackTrace st) =>
              _log.warning('cleanup_stale_proxy failed', e, st),
        ),
      );
    }
  }
}
