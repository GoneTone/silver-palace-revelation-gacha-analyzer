import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// App 是否在前景。
///
/// 新版 Android 會擋背景 App 的網路（`APP_BACKGROUND`），背景時發出的請求會立刻 DNS 失敗。
class AppForeground {
  /// App 目前是否在前景；還沒有 binding（純 Dart 測試）時視為前景。
  bool get isForeground {
    try {
      final state = WidgetsBinding.instance.lifecycleState;
      return state == null || state == AppLifecycleState.resumed;
    } catch (_) {
      return true;
    }
  }
}

/// 提供 [AppForeground]，測試可 override。
final appForegroundProvider = Provider<AppForeground>((ref) => AppForeground());
