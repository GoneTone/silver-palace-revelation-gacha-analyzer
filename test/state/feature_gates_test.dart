import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/feature_gates.dart';

void main() {
  test('Android log access is disabled by default', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(androidLogAccessEnabledProvider), isFalse);
  });
}
