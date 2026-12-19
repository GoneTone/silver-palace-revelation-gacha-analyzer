import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';

/// 更新紀錄的共用入口（Android 與電腦版同一條路）；[recapture] 為 true 時強制重新擷取。
Future<void> startGachaUpdate(
  BuildContext context,
  WidgetRef ref, {
  bool recapture = false,
}) {
  Logger('ui.update').info('update requested recapture=$recapture');
  final repo = ref.read(gachaRepositoryProvider.notifier);
  return recapture ? repo.forceRecaptureAndUpdate() : repo.update();
}
