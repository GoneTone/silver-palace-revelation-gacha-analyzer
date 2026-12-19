import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

/// 記住「已問過玩家開啟遊戲內提示權限」，存在獨立的 `overlay_prompt` 設定檔。
///
/// 獨立成檔是為了在備份規則中排除：權限本身不會隨備份或換機還原，旗標若被還原，
/// 新手機上就不會再詢問，首次設定也會誤顯示「已略過」。
class OverlayPromptStore {
  /// 與備份規則（`backup_rules.xml`、`data_extraction_rules.xml`）約定的設定檔名。
  static const fileName = 'overlay_prompt';

  /// 旗標的鍵。
  static const _key = 'asked';

  /// 本類別的 logger。
  static final _log = Logger('capture.android');

  /// 指向獨立設定檔的非同步偏好設定。
  final _prefs = SharedPreferencesAsync(
    options: const SharedPreferencesAsyncAndroidOptions(
      backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
      originalSharedPreferencesOptions: AndroidSharedPreferencesStoreOptions(
        fileName: fileName,
      ),
    ),
  );

  /// 是否已問過；讀取失敗時視為沒問過。
  Future<bool> asked() async {
    try {
      return await _prefs.getBool(_key) ?? false;
    } catch (e, st) {
      _log.warning('failed to read overlay prompt flag', e, st);
      return false;
    }
  }

  /// 記下已問過；寫入失敗只記 warning，不往外丟。
  Future<void> markAsked() async {
    try {
      await _prefs.setBool(_key, true);
      _log.info('overlay prompt asked flag set');
    } catch (e, st) {
      _log.warning('failed to write overlay prompt flag', e, st);
    }
  }
}

/// 提供 [OverlayPromptStore]，測試可 override。
final overlayPromptStoreProvider = Provider<OverlayPromptStore>(
  (ref) => OverlayPromptStore(),
);
