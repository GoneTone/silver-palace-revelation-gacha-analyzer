import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';

void main() {
  test('GachaApiException carries code and desc', () {
    const e = GachaApiException(-1, 'invalid_ticket');
    expect(e.code, -1);
    expect(e.desc, 'invalid_ticket');
    expect(e, isA<Exception>());
    expect(e.toString(), contains('-1'));
    expect(e.toString(), contains('invalid_ticket'));
  });

  test('only network_busy keeps the token usable', () {
    expect(const GachaApiException(-1, 'network_busy').tokenRejected, isFalse);
    expect(const GachaApiException(-1, 'invalid_ticket').tokenRejected, isTrue);
  });
}
