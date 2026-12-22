import 'package:material_ui/material_ui.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/utils/uid_display.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/android_log_wait_body.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/capture_pool_checklist.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';

/// 顯示破幕資料更新進度的 dialog，包含 [LinearProgressIndicator] 與各狀態文字。
class UpdateProgressDialog extends ConsumerWidget {
  /// 建立 [UpdateProgressDialog]。
  const UpdateProgressDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void closeSelf() {
      final route = ModalRoute.of(context);
      // route 已離開 stack 時 popUntil 永遠比不到，會把所有頁面 pop 光。
      if (route == null || !route.isActive) return;
      // 上面可能疊著說明視窗，先收回到自己這層再關，避免多 pop 底下的頁面。
      final nav = Navigator.of(context);
      nav.popUntil((r) => r == route);
      if (nav.canPop()) nav.pop();
    }

    ref.listen<UpdateProgress?>(
      gachaRepositoryProvider.select((s) => s.progress),
      (prev, next) {
        if (next == null) closeSelf();
      },
    );
    final progress = ref.watch(
      gachaRepositoryProvider.select((s) => s.progress),
    );
    final notifier = ref.read(gachaRepositoryProvider.notifier);
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    final android = ref.watch(isAndroidProvider);
    final maskUid = ref.watch(settingsProvider.select((s) => s.maskUidInUi));
    final body = _Body(
      progress: progress,
      l: l,
      android: android,
      maskUid: maskUid,
    );

    return _CloseIfIdleOnOpen(
      close: closeSelf,
      child: PopScope(
        canPop: false,
        child: AppDialog(
          // size 預設 sm，符合短訊息 + LinearProgressIndicator 語意。
          // 手機橫向高度只剩約 390，內容可能放不下，要能捲動；Android 改由下方自帶捲軸的
          // 捲動區處理。
          scrollable: !android,
          // 進行中的更新只能用下方按鈕取消（會一併收掉擷取流程），不給 ✕ 直接關窗。
          showCloseButton: false,
          title: _Title(
            progress: progress,
            l: l,
            tokens: tokens,
            android: android,
          ),
          content: android
              // 長語系的內容可能超出畫面；捲軸常駐才看得出還能往下捲。
              ? Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(primary: true, child: body),
                )
              : body,
          actions: _actions(context, progress, notifier, l),
        ),
      ),
    );
  }

  /// 依 [p] 狀態回傳對應的操作按鈕列表。
  List<Widget> _actions(
    BuildContext ctx,
    UpdateProgress? p,
    GachaRepository r,
    AppLocalizations l,
  ) {
    return switch (p) {
      Preparing() => [
        TextButton.icon(
          onPressed: r.cancelPreparing,
          icon: const Icon(Icons.close, size: 18),
          label: Text(l.actionCancel),
        ),
      ],
      WaitingForCapture(
        :final restorePending,
        :final restoreRetrying,
        :final restoreRetryFailed,
      )
          when restorePending =>
        [
          // 重試失敗過才給「關閉」：無線偵錯或 root 已失效時玩家才不會卡在這裡。
          if (restoreRetryFailed)
            TextButton.icon(
              onPressed: restoreRetrying ? null : r.closeRestorePending,
              icon: const Icon(Icons.close, size: 18),
              label: Text(l.actionClose),
            ),
          FilledButton.icon(
            onPressed: restoreRetrying ? null : r.retryRestore,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(l.progressRestoreRetry),
          ),
        ],
      // 詢問遊戲內提示時擷取還沒開始：只給取消。
      WaitingForCapture(overlayPrompt: true) => [
        TextButton.icon(
          onPressed: r.cancelCapture,
          icon: const Icon(Icons.close, size: 18),
          label: Text(l.actionCancel),
        ),
      ],
      WaitingForCapture(
        :final obtainedPools,
        :final stopping,
        :final checkingLogAccess,
        :final logAccessUnavailable,
      ) =>
        [
          TextButton.icon(
            onPressed: stopping
                ? null
                : () async {
                    await r.cancelCapture();
                  },
            icon: const Icon(Icons.close, size: 18),
            label: Text(l.actionCancel),
          ),
          // 擷取還沒開始（準備中或無法自動擷取）時不給「完成」：先前存下的卡池連結會讓 obtainedPools 已經非空。
          if (!checkingLogAccess && logAccessUnavailable == null)
            FilledButton.icon(
              onPressed: stopping || obtainedPools.isEmpty
                  ? null
                  : r.finishCapture,
              icon: const Icon(Icons.check, size: 18),
              label: Text(l.progressCaptureFinish),
            ),
        ],
      FetchingBanner(:final stopping) => [
        TextButton.icon(
          onPressed: stopping ? null : r.cancelPreparing,
          icon: const Icon(Icons.close, size: 18),
          label: Text(l.actionCancel),
        ),
      ],
      FetchingItemImages() => const <Widget>[],
      UpdateCompleted() || UpdateFailed() => [
        TextButton.icon(
          onPressed: r.clearProgress,
          icon: const Icon(Icons.close, size: 18),
          label: Text(l.actionClose),
        ),
      ],
      null => const <Widget>[],
    };
  }
}

/// dialog 第一次建構後若進度已經是 null 就呼叫 [close]。
///
/// 流程很快結束時（例如轉換資料語言沒東西要轉），進度可能在 dialog 建構前就被清掉，
/// [UpdateProgressDialog] 的 listen 收不到那次變化，dialog 會留著空白內容。
/// 只在開啟時檢查一次：之後的清空由 listen 處理，避免在別的頁面推上來後誤關。
class _CloseIfIdleOnOpen extends ConsumerStatefulWidget {
  /// 建立 [_CloseIfIdleOnOpen]。
  const _CloseIfIdleOnOpen({required this.close, required this.child});

  /// 關閉 dialog 的動作。
  final VoidCallback close;

  /// dialog 內容。
  final Widget child;

  @override
  ConsumerState<_CloseIfIdleOnOpen> createState() => _CloseIfIdleOnOpenState();
}

/// [_CloseIfIdleOnOpen] 的狀態：只在第一幀後檢查一次。
class _CloseIfIdleOnOpenState extends ConsumerState<_CloseIfIdleOnOpen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(gachaRepositoryProvider).progress == null) {
        widget.close();
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Dialog 標題列：依 [progress] 狀態切換圖示、顏色與文字。
class _Title extends StatelessWidget {
  /// 建立 [_Title]。
  const _Title({
    required this.progress,
    required this.l,
    required this.tokens,
    required this.android,
  });

  /// 是否為 Android（等待時標題會依讀取方式的判斷結果切換）。
  final bool android;

  /// 當前更新進度狀態。
  final UpdateProgress? progress;

  /// 國際化字串。
  final AppLocalizations l;

  /// 主題色彩 token。
  final GachaTokens tokens;

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = switch (progress) {
      Preparing() => (
        Icons.hourglass_empty,
        tokens.textPrimary,
        l.progressPreparing,
      ),
      WaitingForCapture(restorePending: true) => (
        Icons.warning_amber_rounded,
        tokens.stateDanger,
        l.progressRestorePendingTitle,
      ),
      WaitingForCapture(overlayPrompt: true) => (
        Icons.info_outline,
        tokens.textPrimary,
        l.overlayPromptTitle,
      ),
      WaitingForCapture(
        :final logAccessUnavailable,
        :final checkingLogAccess,
      ) =>
        (
          logAccessUnavailable == null
              ? Icons.hourglass_top
              : Icons.info_outline,
          tokens.textPrimary,
          !android
              ? l.progressWaiting
              : checkingLogAccess
              ? l.progressCheckingLogAccess
              : logAccessUnavailable == null
              ? l.progressWaiting
              : l.progressLogUnavailableTitle,
        ),
      FetchingBanner() => (
        Icons.cloud_download_outlined,
        tokens.textPrimary,
        l.progressFetching,
      ),
      FetchingItemImages() => (
        Icons.image_outlined,
        tokens.textPrimary,
        l.progressFetching,
      ),
      UpdateCompleted() => (
        Icons.check_circle,
        tokens.stateSuccess,
        l.progressDone,
      ),
      UpdateFailed() => (Icons.error, tokens.stateDanger, l.progressFailed),
      null => (Icons.info_outline, tokens.textMuted, ''),
    };
    return Row(
      children: [
        Icon(icon, color: color),
        const SizedBox(width: AppSpacing.s),
        Flexible(child: Text(text)),
      ],
    );
  }
}

/// Dialog 內容區：依 [progress] 狀態切換進度列、說明文字或結果摘要。
class _Body extends StatelessWidget {
  /// 建立 [_Body]。
  const _Body({
    required this.progress,
    required this.l,
    required this.android,
    required this.maskUid,
  });

  /// 是否為 Android（等待擷取時改用 [AndroidLogWaitBody]）。
  final bool android;

  /// 是否依介面隱私設定遮蔽 UID（`AppSettings.maskUidInUi`）。
  final bool maskUid;

  /// 當前更新進度狀態。
  final UpdateProgress? progress;

  /// 國際化字串。
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.gacha;

    String resolveBannerName(String key) {
      for (final t in gachaTypes) {
        if (t.nameKey == key) return t.resolveName(l);
      }
      return key;
    }

    return switch (progress) {
      Preparing() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.l),
          Text(l.progressPreparingHint),
        ],
      ),
      WaitingForCapture(
        :final restorePending,
        :final restoreRetrying,
        :final restoreRetryFailed,
      )
          when restorePending =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.progressRestorePendingBody),
            if (restoreRetryFailed && !restoreRetrying) ...[
              const SizedBox(height: AppSpacing.s),
              Text(
                l.progressRestoreRetryFailed,
                style: TextStyle(color: tokens.stateDanger),
              ),
            ],
          ],
        ),
      final WaitingForCapture p when android => AndroidLogWaitBody(progress: p),
      WaitingForCapture(:final neededPools, :final obtainedPools) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.l),
          Text(l.progressOpenGameHint),
          const SizedBox(height: AppSpacing.m),
          CapturePoolChecklist(
            neededPools: neededPools,
            obtainedPools: obtainedPools,
          ),
        ],
      ),
      FetchingBanner(
        :final displayName,
        :final poolIndex,
        :final poolCount,
        :final newRecordsSoFar,
        :final page,
      ) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LinearProgressIndicator(),
            const SizedBox(height: AppSpacing.l),
            Text(l.progressFetchingBanner(resolveBannerName(displayName))),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l.progressPoolStatus(poolIndex, poolCount, page, newRecordsSoFar),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      FetchingItemImages(:final phase, :final doneCount, :final totalCount) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: totalCount == 0 ? null : doneCount / totalCount,
            ),
            const SizedBox(height: AppSpacing.l),
            Text(switch (phase) {
              ItemImagePhase.checking => l.updateProgressItemFetchingData(
                doneCount,
                totalCount,
              ),
              ItemImagePhase.downloading => l.updateProgressItemDownloading(
                doneCount,
                totalCount,
              ),
            }),
          ],
        ),
      UpdateCompleted(
        :final totalNewRecords,
        :final failedBanners,
        :final itemImagesDownloaded,
        :final importSummary,
        :final itemDetailsRefreshed,
        :final staleItemsPruned,
        :final wirelessDebuggingLeftOn,
        :final retentionGapBanners,
      ) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (itemDetailsRefreshed != null) ...[
              Text(l.progressDoneItemDataSummary(itemDetailsRefreshed)),
              if (itemImagesDownloaded > 0) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(l.progressDoneItemDataImagesSummary(itemImagesDownloaded)),
              ],
              if (staleItemsPruned > 0) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(l.progressDoneItemDataPrunedSummary(staleItemsPruned)),
              ],
            ] else ...[
              if (importSummary != null)
                Text(
                  l.progressDoneImportSummary(
                    importSummary.successAccounts,
                    importSummary.addedRecords,
                    importSummary.duplicateRecords,
                  ),
                )
              else
                Text(l.progressDoneSummary(totalNewRecords)),
              const SizedBox(height: AppSpacing.xs),
              Text(l.progressDoneImagesSummary(itemImagesDownloaded)),
            ],
            if (failedBanners.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.s),
              Text(
                l.progressPartialFailed(
                  failedBanners.map(resolveBannerName).join(_listSeparator(l)),
                ),
                style: TextStyle(color: tokens.stateDanger),
              ),
            ],
            if (retentionGapBanners.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.s),
              Text(
                l.progressRetentionGapHint(
                  retentionGapBanners
                      .map(resolveBannerName)
                      .join(_listSeparator(l)),
                ),
                style: TextStyle(color: tokens.stateWarning),
              ),
            ],
            if (wirelessDebuggingLeftOn) ...[
              const SizedBox(height: AppSpacing.s),
              Text(
                l.progressWirelessLeftOnHint,
                style: TextStyle(color: tokens.stateWarning),
              ),
            ],
            if (importSummary != null &&
                importSummary.failedUids.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.s),
              Text(
                l.progressPartialImportFailed(
                  importSummary.failedUids
                      .map((u) => displayUid(u, mask: maskUid))
                      .join(', '),
                ),
                style: TextStyle(color: tokens.stateDanger),
              ),
            ],
          ],
        ),
      UpdateFailed(:final error) => Text(_resolveError(error, l)),
      null => const SizedBox.shrink(),
    };
  }

  /// 列舉多個卡池名稱時的分隔符號。
  static String _listSeparator(AppLocalizations l) =>
      switch (l.localeName.split('_').first) {
        'zh' || 'ja' => '、',
        'ar' => '، ',
        _ => ', ',
      };

  /// 將 [UpdateError] 轉為對應的本地化錯誤訊息。
  String _resolveError(UpdateError error, AppLocalizations l) =>
      switch (error) {
        UpdateErrorGachaFailed() => l.errorGachaFailed,
        UpdateErrorNoRecords() => l.errorNoRecords,
        UpdateErrorNetwork() => l.errorNetwork,
        UpdateErrorUnexpected() => l.errorUnexpected,
        UpdateErrorCapture(:final kind) => switch (kind) {
          CaptureFailureKind.certInstall => l.errorCaptureCertInstall,
          CaptureFailureKind.proxyApply => l.errorCaptureProxy,
          CaptureFailureKind.startFailed => l.errorCaptureStart,
          CaptureFailureKind.interrupted => l.errorCaptureInterrupted,
        },
        UpdateErrorWipeItemImageCache(:final detail) =>
          l.updateErrorWipeItemImageCache(detail),
      };
}
