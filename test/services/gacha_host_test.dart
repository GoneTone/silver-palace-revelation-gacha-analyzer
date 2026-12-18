import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_host.dart';

void main() {
  test('gacha host matches region subdomains', () {
    for (final h in [
      'pd-release-asia-gacha.silverpalacegame.com',
      'PD-Release-Asia-Gacha.SilverPalaceGame.com',
    ]) {
      expect(isGachaHost(h), isTrue, reason: h);
    }
  });

  test('gacha host rejects spoofs', () {
    for (final h in [
      'evil-gacha.silverpalacegame.com.attacker',
      'x-gacha.silverpalacegame.comevil.com',
      'gacha.silverpalacegame.com',
      '-gacha.silverpalacegame.com',
      'a.b-gacha.silverpalacegame.com',
      'silverpalacegame.com',
      'www.google.com',
    ]) {
      expect(isGachaHost(h), isFalse, reason: h);
    }
  });

  test('redirect uri requires https, gacha host and exact path', () {
    expect(
      isGachaRedirectUri(
        Uri.parse(
          'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?pool_id=1001',
        ),
      ),
      isTrue,
    );
    expect(
      isGachaRedirectUri(
        Uri.parse(
          'http://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect',
        ),
      ),
      isFalse,
    );
    expect(
      isGachaRedirectUri(
        Uri.parse(
          'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirectx',
        ),
      ),
      isFalse,
    );
    expect(
      isGachaRedirectUri(Uri.parse('https://evil.example/gacha/redirect')),
      isFalse,
    );
  });
}
