import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/io_client.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/android_capture_runner.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';

/// Android 擷取的記錄器。
final _log = Logger('capture.android');

/// 在手機上透過 shell 啟動擷取、送出各卡池憑證的抽象介面。
abstract class AndroidCapture {
  /// 透過 [exec] 開始擷取；回傳時擷取已啟動，之後與電腦版一樣從 `credentials` 收憑證、用 `stop` 結束。
  ///
  /// [neededPools] 是等待畫面要等的卡池，通知上的進度依它計算。
  /// 即使 `credentials` 從沒被聽過（例如啟動途中就被取消），`stop` 也必須能完成。
  Future<CaptureSession> start(
    ShellExec exec, {
    required Set<String> neededPools,
  });

  /// 上一次擷取停止後代理是否還沒還原；為 true 時下一次 [start] 會先用 shell 重試還原。
  bool get restorePending;
}

/// 整個 App 共用的擷取執行器：[CaptureServicePlatform] 只能有一個 channel 回呼。
final androidCaptureRunnerProvider = Provider<AndroidCaptureRunner>(
  (ref) => AndroidCaptureRunner(
    service: CaptureServicePlatform(),
    // 不跟隨系統代理，否則兌換會被自己的代理擋下。
    httpClient: IOClient(HttpClient()..findProxy = (_) => 'DIRECT'),
    onCancelRequested: () =>
        ref.read(gachaRepositoryProvider.notifier).cancelCapture(),
  ),
);

/// 提供 [AndroidCapture]，測試可覆寫。
final androidCaptureProvider = Provider<AndroidCapture>(
  (ref) => RunnerAndroidCapture(ref),
);

/// 以 [AndroidCaptureRunner] 實作的 [AndroidCapture]，並在通知上顯示已取得的卡池數。
class RunnerAndroidCapture implements AndroidCapture {
  /// 建立實作。
  RunnerAndroidCapture(this._ref);

  /// 取得執行器、設定與平台元件。
  final Ref _ref;

  @override
  bool get restorePending =>
      _ref.read(androidCaptureRunnerProvider).restorePending;

  @override
  Future<CaptureSession> start(
    ShellExec exec, {
    required Set<String> neededPools,
  }) async {
    final l = _localizations();
    await _askNotificationPermission();
    await _logOverlayPermission();
    final runner = _ref.read(androidCaptureRunnerProvider);
    // 提示在兌換之前就送出，所以依「已提示過的卡池」判斷是不是最後一個。
    final announced = <String>{};
    final session = await runner.start(
      CaptureNotice(
        notificationChannelName: l.captureNotifyChannel,
        title: l.captureNotifyProgress(0, neededPools.length),
        text: l.captureNotifyHint,
        cancelLabel: l.actionCancel,
        poolRead: (poolId) {
          announced.add(poolId);
          final last = neededPools.every(announced.contains);
          return (
            text: last
                ? l.capturePoolReadAll
                : l.capturePoolRead(gachaTypeFor(poolId).resolveName(l)),
            last: last,
          );
        },
        poolReadingText: l.capturePoolReading,
        restorePendingTitle: l.progressRestorePendingTitle,
        restorePendingText: l.captureNotifyAllBody,
      ),
      exec,
    );
    final obtained = <String>{};
    return CaptureSession(
      // map 只在有人聽時才執行，不影響 stop 完成。
      credentials: session.credentials.map((cred) {
        if (neededPools.contains(cred.poolId) && obtained.add(cred.poolId)) {
          _notifyProgress(runner, l, obtained.length, neededPools.length);
        }
        return cred;
      }),
      stop: session.stop,
      restorePending: () => runner.restorePending,
      retryRestore: runner.retryRestore,
    );
  }

  /// 通知權限沒開時請玩家允許一次；被拒絕仍照常擷取，只是看不到通知。
  Future<void> _askNotificationPermission() async {
    final platform = _ref.read(logAccessPlatformProvider);
    if (await platform.areNotificationsEnabled()) return;
    final granted = await platform.requestNotificationPermission();
    _log.info('capture notification permission granted=$granted');
  }

  /// 記下懸浮提示權限狀態，方便從 log 判斷提示走懸浮還是快顯訊息。
  Future<void> _logOverlayPermission() async {
    final permission = await _ref
        .read(logAccessPlatformProvider)
        .overlayPermission();
    _log.info(
      'overlay permission granted=${permission == OverlayPermission.granted} '
      'supported=${permission != OverlayPermission.unsupported}',
    );
  }

  /// 把通知更新成已取得 [obtained]／[needed] 個卡池。
  void _notifyProgress(
    AndroidCaptureRunner runner,
    AppLocalizations l,
    int obtained,
    int needed,
  ) {
    final all = obtained >= needed;
    runner.notify(
      title: all
          ? l.captureNotifyAllTitle
          : l.captureNotifyProgress(obtained, needed),
      text: all ? l.captureNotifyAllBody : l.captureNotifyHint,
      allObtained: all,
    );
  }

  /// 依 App 目前的語言設定取字串；跟隨系統時依系統語言清單解析。
  AppLocalizations _localizations() {
    final locale =
        _ref.read(localeProvider) ??
        resolveSystemLocale(
          PlatformDispatcher.instance.locales,
          AppLocalizations.supportedLocales,
        );
    return lookupAppLocalizations(locale);
  }
}
