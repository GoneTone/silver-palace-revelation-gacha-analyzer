import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/android_update_unavailable_dialog.dart';

/// 更新紀錄的共用入口：Android 改顯示 [showAndroidUpdateUnavailableDialog]；[recapture] 為 true 時強制重新擷取。
Future<void> startGachaUpdate(
  BuildContext context,
  WidgetRef ref, {
  bool recapture = false,
}) {
  if (ref.read(isAndroidProvider)) {
    Logger(
      'ui.update',
    ).info('update requested on Android: showing unavailable dialog');
    return showAndroidUpdateUnavailableDialog(context);
  }
  final repo = ref.read(gachaRepositoryProvider.notifier);
  return recapture ? repo.forceRecaptureAndUpdate() : repo.update();
}
