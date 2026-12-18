import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/app_foreground.dart';

void main() {
  test('untilForeground completes at once in the foreground', () async {
    // 還沒有 binding（純 Dart 測試）時視為前景。
    await AppForeground().untilForeground().timeout(const Duration(seconds: 1));
  });
}
