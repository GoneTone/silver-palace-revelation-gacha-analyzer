import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/data_language.dart';

void main() {
  test('offers the 12 capture languages', () {
    expect(kDataLanguageOptions.map((o) => o.code).toList(), [
      'zh-Hant',
      'zh-Hans',
      'en',
      'ja',
      'ko',
      'fr',
      'de',
      'es',
      'th',
      'id',
      'pt',
      'ru',
    ]);
    expect(kDataLanguageOptions.first.label, '繁體中文');
    expect(isSupportedDataLanguage('pt'), isTrue);
  });

  test('isSupportedDataLanguage', () {
    expect(isSupportedDataLanguage('ja'), isTrue);
    expect(isSupportedDataLanguage('zh-Hant'), isTrue);
    expect(isSupportedDataLanguage('it'), isFalse);
    expect(isSupportedDataLanguage(''), isFalse);
  });
}
