import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/overlay_prompt_store.dart';

/// 記下每次存取所帶的選項，用來確認寫進獨立的 `overlay_prompt` 設定檔。
base class _RecordingPrefs extends InMemorySharedPreferencesAsync {
  /// 建立空的記錄用假平台。
  _RecordingPrefs() : super.empty();

  /// 所有存取收到的選項。
  final seen = <SharedPreferencesOptions>[];

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) {
    seen.add(options);
    return super.getBool(key, options);
  }

  @override
  Future<bool> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) {
    seen.add(options);
    return super.setBool(key, value, options);
  }
}

/// 一律丟例外的假平台，用來測讀寫失敗的容錯。
base class _ThrowingPrefs extends InMemorySharedPreferencesAsync {
  /// 建立空的假平台。
  _ThrowingPrefs() : super.empty();

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) =>
      throw StateError('read failed');

  @override
  Future<bool> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) => throw StateError('write failed');
}

void main() {
  test('asked defaults to false and markAsked flips it', () async {
    SharedPreferencesAsyncPlatform.instance = _RecordingPrefs();
    final store = OverlayPromptStore();
    expect(await store.asked(), isFalse);
    await store.markAsked();
    expect(await store.asked(), isTrue);
  });

  test('uses the dedicated overlay_prompt file on Android', () async {
    final fake = _RecordingPrefs();
    SharedPreferencesAsyncPlatform.instance = fake;
    final store = OverlayPromptStore();
    await store.markAsked();
    await store.asked();
    expect(fake.seen, isNotEmpty);
    for (final o in fake.seen) {
      final options = o as SharedPreferencesAsyncAndroidOptions;
      expect(
        options.originalSharedPreferencesOptions?.fileName,
        'overlay_prompt',
      );
    }
  });

  test(
    'read failure counts as not asked and write failure is swallowed',
    () async {
      SharedPreferencesAsyncPlatform.instance = _ThrowingPrefs();
      final store = OverlayPromptStore();
      expect(await store.asked(), isFalse);
      await store.markAsked();
    },
  );
}
