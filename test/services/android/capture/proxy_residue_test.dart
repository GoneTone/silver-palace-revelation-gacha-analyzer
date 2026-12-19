import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/proxy_residue.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('save then load round trips', () async {
    await ProxyResidueStore.save(
      const ProxyResidue(port: 40123, original: '1.2.3.4:8080'),
    );
    final r = await ProxyResidueStore.load();
    expect(r?.port, 40123);
    expect(r?.original, '1.2.3.4:8080');

    await ProxyResidueStore.save(const ProxyResidue(port: 1, original: null));
    expect((await ProxyResidueStore.load())?.original, isNull);
  });

  test('clear removes the marker', () async {
    await ProxyResidueStore.save(const ProxyResidue(port: 1, original: null));
    await ProxyResidueStore.clear();
    expect(await ProxyResidueStore.load(), isNull);
  });

  test('corrupt json loads as null', () async {
    SharedPreferences.setMockInitialValues({
      'pref.captureProxyResidue': '{not json',
    });
    expect(await ProxyResidueStore.load(), isNull);
  });
}
