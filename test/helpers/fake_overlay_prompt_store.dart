import 'package:silver_palace_revelation_gacha_analyzer/services/android/overlay_prompt_store.dart';

/// 記憶體版「已問過遊戲內提示」旗標，測試用，不碰平台偏好設定。
class FakeOverlayPromptStore implements OverlayPromptStore {
  /// 目前是否已問過。
  bool value = false;

  @override
  Future<bool> asked() async => value;

  @override
  Future<void> markAsked() async => value = true;
}
