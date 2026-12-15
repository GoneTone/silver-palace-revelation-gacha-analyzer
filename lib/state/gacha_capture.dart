import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';

/// 單次 MITM 捕獲會話，提供結果 future 與取消函式。
class CaptureSession {
  /// 建立 [CaptureSession]。
  CaptureSession({required this.result, required this.cancel});

  /// 解析為 [GachaCredential]，或 null 代表使用者取消 / MITM 在無命中下關閉。
  final Future<GachaCredential?> result;

  /// 觸發 stop_capture，等同使用者按取消
  final Future<void> Function() cancel;
}

/// 抽象喚取捕獲介面。
abstract class GachaCapture {
  /// 啟動一次捕獲會話並回傳 [CaptureSession]。
  CaptureSession start();
}

/// 電腦版擷取：改接系統代理＋MITM 之前暫時一律回報不支援，不啟動 Rust。
class RustGachaCapture implements GachaCapture {
  /// 本擷取的 logger。
  static final _log = Logger('gacha.capture');

  @override
  CaptureSession start() {
    // shortcut: 階段 4 改接系統代理＋MITM 前的暫時實作，屆時改回呼叫 Rust start_capture。
    _log.warning('desktop capture is not available yet');
    return CaptureSession(
      result: Future.error(
        UnsupportedError('desktop capture is not available yet'),
      ),
      cancel: () async {},
    );
  }
}
