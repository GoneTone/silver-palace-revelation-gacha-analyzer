import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/log_access_setup_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/wireless_blocker_vendor.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/app_link.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/capture_pool_checklist.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/warning_note.dart';

/// Android 等待擷取破幕紀錄時的對話框內容：可以自動擷取時顯示進度、卡池清單與「開啟白銀之城」，
/// 沒有自動擷取方式時顯示原因與對應操作，開始擷取前詢問遊戲內提示時顯示說明與「前往設定」「略過」。
class AndroidLogWaitBody extends ConsumerStatefulWidget {
  /// 建立 [AndroidLogWaitBody]。
  const AndroidLogWaitBody({super.key, required this.progress});

  /// 目前的等待狀態。
  final WaitingForCapture progress;

  @override
  ConsumerState<AndroidLogWaitBody> createState() => _AndroidLogWaitBodyState();
}

/// [AndroidLogWaitBody] 的狀態：切回前景時重新判斷讀取方式或結束遊戲內提示詢問。
class _AndroidLogWaitBodyState extends ConsumerState<AndroidLogWaitBody> {
  /// 切回前景時觸發重新判斷（玩家可能剛打開無線偵錯、授權、裝好遊戲或從遊戲內提示權限設定回來）。
  late final AppLifecycleListener _lifecycle;

  /// 本畫面的 logger（沿用讀取方式判斷的 logger 名稱）。
  static final _log = Logger('capture.android');

  /// 因為沒連 Wi‑Fi 而停下時定期檢查，連上就重新判斷。
  ///
  /// 從通知欄開 Wi‑Fi 時，收起通知欄（回到前景）那一刻通常還沒連上，只靠回到前景會漏掉。
  Timer? _wifiPoll;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    _syncWifiPoll();
  }

  @override
  void didUpdateWidget(AndroidLogWaitBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncWifiPoll();
  }

  @override
  void dispose() {
    _wifiPoll?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// 只有停在「沒連 Wi‑Fi」時才持續檢查。
  void _syncWifiPoll() {
    final noWifi =
        widget.progress.logAccessUnavailable == LogAccessUnavailable.noWifi;
    if (!noWifi) {
      _wifiPoll?.cancel();
      _wifiPoll = null;
    } else {
      _wifiPoll ??= Timer.periodic(wifiPollInterval, (_) => _pollWifi());
    }
  }

  /// 連上 Wi‑Fi 就請 repository 重新判斷。
  Future<void> _pollWifi() async {
    if (!await ref.read(logAccessPlatformProvider).isWifiConnected()) return;
    if (!mounted) return;
    _log.info('wifi connected while blocked, retrying log access');
    await ref.read(gachaRepositoryProvider.notifier).retryLogAccess();
  }

  /// 結束這次更新（等待對話框關閉）後開啟「自動擷取」設定頁；配對完成後設定頁會重新開始更新。
  Future<void> _openSetup() async {
    final nav = Navigator.of(context, rootNavigator: true);
    final container = ProviderScope.containerOf(context);
    final repo = ref.read(gachaRepositoryProvider.notifier);
    await repo.cancelCapture();
    await _untilIdle(container);
    // 第一輪已抓過資料時，取消後會停在結果畫面；玩家要的是設定頁，直接收掉。
    // 等到逾時還在存檔或補圖時不能清，否則下一次進度會再開一個視窗蓋住設定頁。
    if (_isIdle(container.read(gachaRepositoryProvider).progress)) {
      repo.clearProgress();
    }
    // 等待對話框是在 progress 變成 null 時由它自己的 listener 關閉，晚一個事件迴圈再推頁面，
    // 以免被它的 popUntil 一起關掉。
    await Future<void>.delayed(Duration.zero);
    if (nav.mounted) unawaited(openLogAccessSetup(nav.context));
  }

  /// 更新是否已結束（沒有進度，或停在完成／失敗的結果）。
  static bool _isIdle(UpdateProgress? p) =>
      p == null || p is UpdateCompleted || p is UpdateFailed;

  /// 等到沒有進行中的更新（最多 5 秒）。
  static Future<void> _untilIdle(ProviderContainer container) async {
    if (_isIdle(container.read(gachaRepositoryProvider).progress)) return;
    final idle = Completer<void>();
    final sub = container.listen(
      gachaRepositoryProvider.select((s) => s.progress),
      (_, next) {
        if (_isIdle(next) && !idle.isCompleted) idle.complete();
      },
    );
    try {
      await idle.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    } finally {
      sub.close();
    }
  }

  /// 回到前景時：詢問遊戲內提示中就請 repository 看玩家是不是從設定回來，否則沒有自動擷取方式時重新判斷。
  void _onResume() {
    final repo = ref.read(gachaRepositoryProvider.notifier);
    if (widget.progress.overlayPrompt) {
      unawaited(repo.overlayPromptReturned());
    } else {
      unawaited(_retryIfBlocked());
    }
  }

  /// 沒有自動擷取方式時請 repository 重新判斷。
  ///
  /// Wi‑Fi 還沒允許無線偵錯時，玩家在系統視窗按「取消」也會回到本 App；這時重試會再跳一次詢問，
  /// 變成關不掉的迴圈，所以只有系統已經打開無線偵錯（玩家按了允許）才重試。
  Future<void> _retryIfBlocked() async {
    final reason = widget.progress.logAccessUnavailable;
    if (reason == null) return;
    if (reason == LogAccessUnavailable.networkNotAllowed &&
        !await _wirelessTurnedOn()) {
      return;
    }
    if (!mounted) return;
    await ref.read(gachaRepositoryProvider.notifier).retryLogAccess();
  }

  /// 等系統打開無線偵錯（按「允許」後開關會晚一點才變），最多約 2 秒。
  Future<bool> _wirelessTurnedOn() async {
    final platform = ref.read(logAccessPlatformProvider);
    for (var i = 0; i < 5; i++) {
      if (await platform.isAdbWifiEnabled()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final warning = theme.textTheme.bodySmall?.copyWith(
      color: theme.gacha.stateWarning,
    );
    final p = widget.progress;
    final reason = p.logAccessUnavailable;
    final platform = ref.read(logAccessPlatformProvider);

    if (p.overlayPrompt) {
      final repo = ref.read(gachaRepositoryProvider.notifier);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.overlayPromptBody, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.s),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.s,
            runSpacing: AppSpacing.s,
            children: [
              FilledButton(
                onPressed: repo.overlayPromptOpenSettings,
                child: Text(l.overlayPromptOpenSettings),
              ),
              OutlinedButton(
                onPressed: repo.overlayPromptSkip,
                child: Text(l.overlayPromptSkip),
              ),
            ],
          ),
        ],
      );
    }

    if (reason != null) {
      final action = switch (reason) {
        LogAccessUnavailable.notPaired => FilledButton(
          onPressed: _openSetup,
          child: Text(l.actionSetupLogAccess),
        ),
        LogAccessUnavailable.adbConnectFailed => FilledButton(
          onPressed: _openSetup,
          child: Text(l.actionRepair),
        ),
        LogAccessUnavailable.wirelessDebuggingOff => FilledButton(
          onPressed: platform.openWirelessDebugging,
          child: Text(l.actionOpenWirelessDebugging),
        ),
        LogAccessUnavailable.networkNotAllowed => FilledButton(
          onPressed: ref.read(gachaRepositoryProvider.notifier).retryLogAccess,
          child: Text(l.actionRetry),
        ),
        // 兩顆並排，橫向時才不會被擠出可見範圍；太窄時自動換行。
        LogAccessUnavailable.gameNotInstalled => Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            FilledButton(
              onPressed: ref
                  .read(gachaRepositoryProvider.notifier)
                  .retryLogAccess,
              child: Text(l.actionRedetectGame),
            ),
            OutlinedButton(
              onPressed: () => openExternalUrl(_playStoreGameUri),
              child: Text(l.updateOpenPlayStore, textAlign: TextAlign.center),
            ),
          ],
        ),
        _ => null,
      };
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_reasonText(reason, l), textAlign: TextAlign.center),
          if (_wirelessBlockedReasons.contains(reason) &&
              ref.watch(showSamsungAutoBlockerHintProvider)) ...[
            const SizedBox(height: AppSpacing.s),
            Text(
              l.logSamsungAutoBlockerHint,
              textAlign: TextAlign.center,
              style: warning,
            ),
          ],
          if (p.rootDenied) ...[
            const SizedBox(height: AppSpacing.s),
            Text(
              l.logRootDeniedHint,
              textAlign: TextAlign.center,
              style: warning,
            ),
          ],
          if (action != null) ...[const SizedBox(height: AppSpacing.s), action],
        ],
      );
    }

    // 還不知道能不能自動擷取：不給「開啟白銀之城」，判斷完會換成其中一種畫面。
    if (p.checkingLogAccess) return const LinearProgressIndicator();

    if (p.credentialReady) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.l),
          Text(l.progressCredentialReady, textAlign: TextAlign.center),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const LinearProgressIndicator(),
        const SizedBox(height: AppSpacing.l),
        Text(l.progressOpenGameHintAndroid, textAlign: TextAlign.center),
        const SizedBox(height: AppSpacing.s),
        WarningNote(l.progressCaptureNormalPageNote, centered: true),
        const SizedBox(height: AppSpacing.m),
        CapturePoolChecklist(
          neededPools: p.neededPools,
          obtainedPools: p.obtainedPools,
          centered: true,
        ),
        if (p.logConnectionLost) ...[
          const SizedBox(height: AppSpacing.s),
          Text(
            l.progressLogConnectionLost,
            textAlign: TextAlign.center,
            style: warning,
          ),
        ],
        if (p.gamePackage case final game?)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s),
            child: FilledButton.icon(
              onPressed: () => platform.launchGame(game),
              icon: const Icon(Icons.play_arrow, size: 18),
              label: Text(l.actionOpenGame),
            ),
          ),
      ],
    );
  }

  /// 可能是廠牌安全功能擋住無線偵錯的原因。
  static const _wirelessBlockedReasons = {
    LogAccessUnavailable.wirelessDebuggingOff,
    LogAccessUnavailable.networkNotAllowed,
    LogAccessUnavailable.adbConnectFailed,
  };

  /// 各原因對應的說明文字。
  static String _reasonText(
    LogAccessUnavailable reason,
    AppLocalizations l,
  ) => switch (reason) {
    LogAccessUnavailable.notPaired => l.logUnavailableNotPaired,
    LogAccessUnavailable.noWifi => l.logUnavailableNoWifi,
    LogAccessUnavailable.adbConnectFailed => l.logUnavailableAdbFailed,
    LogAccessUnavailable.wirelessDebuggingOff => l.logUnavailableWirelessOff,
    LogAccessUnavailable.unsupported => l.logUnavailableUnsupported,
    LogAccessUnavailable.networkNotAllowed => l.logUnavailableNetworkNotAllowed,
    LogAccessUnavailable.gameNotInstalled => l.logUnavailableGameNotInstalled,
  };
}

/// 白銀之城在 Google Play 的頁面（找不到遊戲時的「前往 Google Play」）。
final _playStoreGameUri = Uri.parse(
  'https://play.google.com/store/apps/details?id=$silverPalaceGooglePlayPackage',
);
