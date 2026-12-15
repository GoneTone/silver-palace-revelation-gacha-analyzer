import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/capture_collector.dart';

import '../helpers/fake_gacha_fetcher.dart';

/// 帶指定 token 的測試憑證。
GachaCredential _withToken(String poolId, String token) {
  final c = testCredential(poolId: poolId);
  return GachaCredential(
    poolId: c.poolId,
    roleId: c.roleId,
    region: c.region,
    worldId: c.worldId,
    lang: c.lang,
    timeOffset: c.timeOffset,
    origin: c.origin,
    listPath: c.listPath,
    accessToken: token,
    capturedAt: c.capturedAt,
  );
}

void main() {
  test('latest token for the same pool wins', () {
    final c = CaptureCollector(['2001']);
    expect(c.add(_withToken('2001', 'old')), isTrue);
    expect(c.add(_withToken('2001', 'new')), isTrue);
    expect(c.obtained['2001']!.accessToken, 'new');
  });

  test('ignores tokens from a second role_id', () {
    final c = CaptureCollector(['2001', '3001']);
    expect(c.add(testCredential(poolId: '2001')), isTrue);
    expect(c.add(testCredential(poolId: '3001', roleId: '987654321')), isFalse);
    expect(c.obtained.containsKey('3001'), isFalse);
    expect(c.roleId, '123456789');
  });

  test('keeps tokens for pools outside the checklist', () {
    final c = CaptureCollector(['2001']);
    expect(c.add(testCredential(poolId: '4001')), isTrue);
    expect(c.obtained.containsKey('4001'), isTrue);
    expect(c.isComplete, isFalse);
  });

  test('is complete once every needed pool arrived', () {
    final c = CaptureCollector(['2001', '3001']);
    c.add(testCredential(poolId: '2001'));
    expect(c.isComplete, isFalse);
    c.add(testCredential(poolId: '3001'));
    expect(c.isComplete, isTrue);
  });
}
