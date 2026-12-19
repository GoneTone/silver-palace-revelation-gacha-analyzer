import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/log_access_setup_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_method.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/adb_pairing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';

/// 設定頁「自動擷取」區塊（只在 Android 顯示）：讀取方式、配對狀態、重試授權與解除配對。
class LogAccessSection extends ConsumerStatefulWidget {
  /// 建立 [LogAccessSection]。
  const LogAccessSection({super.key});

  @override
  ConsumerState<LogAccessSection> createState() => _LogAccessSectionState();
}

/// [LogAccessSection] 的狀態：解除配對進行中時停用按鈕。
class _LogAccessSectionState extends ConsumerState<LogAccessSection> {
  /// 是否正在解除配對（要連上無線偵錯收回權限，可能要好幾秒）。
  bool _unpairing = false;

  /// 是否正在開啟設定頁（等背景收尾時重複點擊只開一次）。
  bool _openingSetup = false;

  /// 遊戲內提示（懸浮視窗）權限狀態；null 為查詢中，查詢失敗視為不支援。
  OverlayPermission? _overlay;

  /// 記錄權限查詢結果的 logger。
  static final _log = Logger('capture.pairing');

  /// 是否按過「開啟遊戲內提示」，下次回到 App 時記一筆結果 log。
  bool _overlaySettingsOpened = false;

  /// 從系統設定回到本 App 時重新查詢權限。
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshOverlay);
    _refreshOverlay();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// 最近一次權限查詢的序號；回來的結果不是最新一次查詢就丟掉。
  int _overlayQuery = 0;

  /// 前往懸浮視窗權限設定，並記下回來後要記一筆結果 log；已在前往途中（連按兩次）時忽略，設定頁打不開時不記錄。
  Future<void> _openOverlaySettings() async {
    if (_overlaySettingsOpened) return;
    _overlaySettingsOpened = true;
    _overlaySettingsOpened = await ref
        .read(logAccessPlatformProvider)
        .openOverlaySettings();
  }

  /// 重新查詢懸浮視窗權限。
  Future<void> _refreshOverlay() async {
    final query = ++_overlayQuery;
    final state = await ref.read(logAccessPlatformProvider).overlayPermission();
    if (query != _overlayQuery) return;
    if (_overlaySettingsOpened) {
      _overlaySettingsOpened = false;
      _log.info(
        'overlay permission after settings '
        'granted=${state == OverlayPermission.granted} source=settings',
      );
    }
    if (mounted) setState(() => _overlay = state);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    final method = ref.watch(settingsProvider.select((s) => s.logAccessMethod));
    final status = ref.watch(wirelessPairingStatusProvider).value;
    final paired = status?.paired ?? false;
    // 記得是無線偵錯但金鑰不見了（解除配對、重裝）就視為尚未設定。
    final effective = method == LogAccessMethod.wirelessDebugging && !paired
        ? null
        : method;
    final wireless =
        effective == LogAccessMethod.wirelessDebugging ||
        (effective == null && paired);
    final overlayOn = _overlay == OverlayPermission.granted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Row(
          label: l.settingsLogAccessMethod,
          value: switch (effective) {
            LogAccessMethod.root => l.logAccessMethodRoot,
            LogAccessMethod.wirelessDebugging => l.logAccessMethodWireless,
            null when paired => l.logAccessMethodWireless,
            null => l.logAccessMethodNone,
          },
        ),
        if (wireless) ...[
          _Row(
            label: l.settingsPairingStatus,
            value: status!.canToggle
                ? l.settingsPaired
                : l.settingsPairedManual,
            color: status.canToggle ? tokens.stateSuccess : tokens.stateWarning,
          ),
          const SizedBox(height: AppSpacing.s),
          Wrap(
            spacing: AppSpacing.s,
            runSpacing: AppSpacing.s,
            children: [
              if (!status.canToggle)
                OutlinedButton(
                  onPressed: _unpairing
                      ? null
                      : () => _openSetup(context, retryGrant: true),
                  child: Text(l.settingsRetryGrant),
                ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.stateDanger,
                ),
                onPressed: _unpairing ? null : () => _unpair(context),
                child: Text(l.settingsUnpair),
              ),
              if (_unpairing)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.s),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
        ] else if (effective == null) ...[
          const SizedBox(height: AppSpacing.s),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => _openSetup(context),
              child: Text(l.settingsSetupLogAccess),
            ),
          ),
        ],
        if (_overlay case final overlay?
            when overlay != OverlayPermission.unsupported) ...[
          // 上方是按鈕時補上與按鈕上方相同的間距，讓按鈕上下對稱。
          if (wireless || effective == null)
            const SizedBox(height: AppSpacing.s),
          _Row(
            label: l.settingsOverlay,
            value: overlayOn ? l.settingsOverlayOn : l.settingsOverlayOff,
            color: overlayOn ? tokens.stateSuccess : tokens.stateWarning,
          ),
          if (overlay == OverlayPermission.denied) ...[
            const SizedBox(height: AppSpacing.s),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: _openOverlaySettings,
                child: Text(l.overlayPromptTitle),
              ),
            ),
          ],
        ],
      ],
    );
  }

  /// 開啟設定頁（先等背景收尾做完），回來後重新讀取配對狀態。
  Future<void> _openSetup(
    BuildContext context, {
    bool retryGrant = false,
  }) async {
    if (_openingSetup) return;
    _openingSetup = true;
    try {
      await ref.read(gachaRepositoryProvider.notifier).waitAndroidTeardown();
      if (!context.mounted) return;
      await openLogAccessSetup(context, retryGrant: retryGrant);
    } finally {
      _openingSetup = false;
    }
    if (mounted) ref.invalidate(wirelessPairingStatusProvider);
  }

  /// 確認後解除配對，依是否收回權限顯示不同說明（系統清單會留下殘留配對，附前往無線偵錯）。
  Future<void> _unpair(BuildContext context) async {
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text(l.settingsUnpairConfirmTitle),
        content: Text(l.settingsUnpairConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.settingsUnpair),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _unpairing = true);
    final bool revoked;
    try {
      await ref.read(gachaRepositoryProvider.notifier).waitAndroidTeardown();
      revoked = await ref.read(unpairWirelessDebuggingProvider)();
    } finally {
      if (mounted) setState(() => _unpairing = false);
    }
    if (!mounted) return;
    ref.invalidate(wirelessPairingStatusProvider);
    // 系統沒有公開的方法能移除「已配對的裝置」裡的這一筆，只能說明並帶玩家過去。
    const name = AdbKeyStore.keyName;
    final paragraphs = revoked
        ? [l.settingsUnpairDoneBody, l.settingsUnpairLeftover(name)]
        : [
            l.settingsUnpairUnreachableBody,
            l.settingsUnpairUnreachableRevokeHint,
            l.settingsUnpairLeftoverAlso(name),
          ];
    await showDialog<void>(
      context: this.context,
      builder: (ctx) => AppDialog(
        title: Text(
          revoked ? l.settingsUnpairDone : l.settingsUnpairUnreachableTitle,
        ),
        scrollable: true,
        content: Text(paragraphs.join('\n\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.actionClose),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ref.read(logAccessPlatformProvider).openWirelessDebugging();
            },
            child: Text(l.actionOpenWirelessDebugging),
          ),
        ],
      ),
    );
  }
}

/// 標籤＋值的一列。
class _Row extends StatelessWidget {
  /// 建立一列；[color] 為值的文字顏色。
  const _Row({required this.label, required this.value, this.color});

  /// 左側標籤。
  final String label;

  /// 右側值。
  final String value;

  /// 值的顏色；null 時用預設。
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: color == null ? null : TextStyle(color: color),
          ),
        ),
      ],
    ),
  );
}
