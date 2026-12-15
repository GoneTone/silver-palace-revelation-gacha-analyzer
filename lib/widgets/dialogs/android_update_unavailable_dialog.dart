import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';

/// 說明 Android 版目前無法自動取得紀錄的對話框。
Future<void> showAndroidUpdateUnavailableDialog(BuildContext context) {
  final l = AppLocalizations.of(context)!;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AppDialog(
      size: AppDialogSize.sm,
      title: Text(l.androidUpdateUnavailableTitle),
      content: Text(l.androidUpdateUnavailableBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
        ),
      ],
    ),
  );
}
