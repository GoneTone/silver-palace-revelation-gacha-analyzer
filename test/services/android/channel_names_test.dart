import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 從 [files] 的原始碼收集形如 `tw.reh.<app>/<name>` 的平台 channel 名稱。
Set<String> _channelsIn(Iterable<File> files) {
  final pattern = RegExp(
    r'"(tw\.reh\.[a-z.]+/[a-z_]+)"|'
    r"'(tw\.reh\.[a-z.]+/[a-z_]+)'",
  );
  return {
    for (final f in files)
      for (final m in pattern.allMatches(f.readAsStringSync()))
        (m.group(1) ?? m.group(2))!,
  };
}

void main() {
  test('Dart and Kotlin platform channel names match', () {
    final kotlin = _channelsIn(
      Directory(
        'android/app/src/main/kotlin/tw/reh/silverpalace/gacha',
      ).listSync().whereType<File>().where((f) => f.path.endsWith('.kt')),
    );
    final dart = _channelsIn([
      File('lib/services/android/app_prefs_platform.dart'),
      File('lib/services/android/log_access_platform.dart'),
      File('lib/services/android/capture/capture_service_platform.dart'),
      File('lib/services/play_update.dart'),
      File('lib/services/sister_apps.dart'),
    ]);

    expect(dart, kotlin);
    expect(
      kotlin.every((c) => c.startsWith('tw.reh.silverpalace.gacha/')),
      isTrue,
    );
    expect(kotlin, hasLength(5));
  });
}
