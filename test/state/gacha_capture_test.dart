import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';

import '../helpers/fake_gacha_fetcher.dart';

void main() {
  test('CaptureSession.result resolves to a GachaCredential', () async {
    final cred = testCredential();
    final session = CaptureSession(
      result: Future.value(cred),
      cancel: () async {},
    );
    final got = await session.result;
    expect(got, isNotNull);
    expect(got!.playerId, '123456789');
    expect(got.languageCode, 'zh-Hant');
  });

  test('RustGachaCapture reports unsupported without starting Rust', () {
    expect(RustGachaCapture().start().result, throwsA(isA<UnsupportedError>()));
  });
}
