import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';

/// 在手機上透過 shell 啟動擷取、送出各卡池憑證的抽象介面。
abstract class AndroidCapture {
  /// 透過 [exec] 開始擷取；回傳時擷取已啟動，之後與電腦版一樣從 `credentials` 收憑證、用 `stop` 結束。
  ///
  /// 即使 `credentials` 從沒被聽過（例如啟動途中就被取消），`stop` 也必須能完成。
  Future<CaptureSession> start(ShellExec exec);
}

/// 提供 [AndroidCapture]，測試可覆寫；實作尚未接上。
final androidCaptureProvider = Provider<AndroidCapture>(
  (ref) => throw UnimplementedError('android capture is not wired yet'),
);
