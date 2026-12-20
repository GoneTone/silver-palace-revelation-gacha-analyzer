import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';

/// 啟動時提示上次擷取留下代理、讓玩家選擇用 shell 還原的對話框；按「稍後」或關閉時標記保留。
///
/// 還原成功回 true。
Future<bool> showProxyResidueDialog(
  BuildContext context,
  ProxyResidue r,
) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProxyResidueDialog(residue: r),
    ) ??
    false;

/// 還原對話框的畫面狀態。
enum _Phase {
  /// 等玩家決定。
  asking,

  /// 還原進行中，不能關閉。
  restoring,

  /// 還原失敗，可重試。
  failed,
}

/// [showProxyResidueDialog] 的內容。
class _ProxyResidueDialog extends ConsumerStatefulWidget {
  /// 建立對話框，[residue] 是待還原的標記。
  const _ProxyResidueDialog({required this.residue});

  /// 待還原的標記。
  final ProxyResidue residue;

  @override
  ConsumerState<_ProxyResidueDialog> createState() =>
      _ProxyResidueDialogState();
}

/// [_ProxyResidueDialog] 的狀態。
class _ProxyResidueDialogState extends ConsumerState<_ProxyResidueDialog> {
  /// 目前的畫面狀態。
  var _phase = _Phase.asking;

  /// 用 shell 還原；成功就關閉，失敗改顯示提示與重試。還原中再次呼叫（同一幀內連點兩下，按鈕還沒停用）時忽略。
  Future<void> _restore() async {
    if (_phase == _Phase.restoring) return;
    setState(() => _phase = _Phase.restoring);
    final ok = await ref.read(proxyResidueRestorerProvider)(widget.residue);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _phase = _Phase.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final restoring = _phase == _Phase.restoring;
    return PopScope(
      canPop: !restoring,
      child: AppDialog(
        size: AppDialogSize.sm,
        showCloseButton: !restoring,
        scrollable: true,
        title: Text(l.proxyResidueTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.proxyResidueBody),
            if (restoring) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            if (_phase == _Phase.failed) ...[
              const SizedBox(height: 12),
              Text(
                l.proxyResidueFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: restoring ? null : () => Navigator.of(context).pop(),
            child: Text(
              _phase == _Phase.failed ? l.actionClose : l.proxyResidueLater,
            ),
          ),
          FilledButton(
            onPressed: restoring ? null : _restore,
            child: Text(
              _phase == _Phase.failed ? l.actionRetry : l.proxyResidueRestore,
            ),
          ),
        ],
      ),
    );
  }
}
