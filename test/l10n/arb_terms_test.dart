import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 所有語言都不能出現的鳴潮用語。
const _common = [
  '鳴潮',
  '鸣潮',
  '喚取',
  '唤取',
  'Wuthering',
  'WuWa',
  'Convene',
  'Resonator',
  '共鳴者',
  '共鸣者',
  '集音',
];

/// 各語言的鳴潮特有譯法（取自改用白銀之城用語前的 ARB），以及繁中名詞「記錄」、日文舊標題。
const _perLocale = {
  'zh': ['記錄'],
  'ja': ['撃幕記録'],
  'ko': ['튜닝', '공명자'],
  'de': ['Zusammenrufen'],
  'es': ['Invocaci', 'Resonador'],
  'pt': ['Invocaç', 'Ressonante'],
  'pt_BR': ['Invocaç', 'Ressonante'],
  'fr': ['Convier'],
  'th': ['อัญเชิญ', 'เรโซเนเตอร์'],
  'ar': ['استدعاء'],
  'ca': ['convocaci'],
  'cs': ['přivolání'],
  'he': ['זימון'],
  'hu': ['Idézés', 'idézési'],
  'it': ['convocazion'],
  'pl': ['przywoła'],
  'ro': ['convocări'],
  'ru': ['созыв'],
  'sr': ['сазив'],
  'tr': ['Çağrı'],
  'uk': ['скликан'],
  'vi': ['triệu hồi'],
};

/// 允許出現鳴潮用語的鍵：姊妹作名稱。
const _allowed = {
  'gameNameWuwa', // 姊妹作清單裡的鳴潮版名稱。
};

void main() {
  final files =
      Directory('lib/l10n')
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'app_\w+\.arb$').hasMatch(f.path))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  /// 檔名（例如 `app_pt_BR.arb`）。
  String nameOf(File f) => f.uri.pathSegments.last;

  /// 語言代碼（例如 `pt_BR`）。
  String localeOf(File f) =>
      nameOf(f).replaceFirst('app_', '').replaceFirst('.arb', '');

  /// 讀入 ARB 的 JSON 內容。
  Map<String, dynamic> read(File f) =>
      jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;

  test('finds every locale file', () {
    expect(files, hasLength(31));
  });

  for (final file in files) {
    test('${nameOf(file)} has no Wuthering Waves terms', () {
      final banned = [..._common, ...?_perLocale[localeOf(file)]];
      final hits = <String>[];
      read(file).forEach((key, value) {
        if (key.startsWith('@@')) return;
        final base = key.startsWith('@') ? key.substring(1) : key;
        if (_allowed.contains(base)) return;
        final text = key.startsWith('@')
            ? '${(value as Map<String, dynamic>)['description'] ?? ''}'
            : '$value';
        for (final word in banned) {
          if (text.toLowerCase().contains(word.toLowerCase())) {
            hits.add('${nameOf(file)} / $key / $word');
          }
        }
      });
      expect(hits, isEmpty);
    });
  }

  final template = read(File('lib/l10n/app_zh.arb'));

  /// [arb] 的字串鍵（不含 `@@locale` 與 `@` 註解）。
  Set<String> keysOf(Map<String, dynamic> arb) => {
    for (final key in arb.keys)
      if (!key.startsWith('@')) key,
  };
  for (final file in files) {
    test('${nameOf(file)} has exactly the template keys', () {
      final keys = keysOf(read(file));
      final expected = keysOf(template);
      expect(expected.difference(keys), isEmpty, reason: 'missing');
      expect(keys.difference(expected), isEmpty, reason: 'unknown');
    });
  }

  test('only app_zh.arb and app_en.arb carry @key annotations', () {
    final annotated = [
      for (final file in files)
        if (read(
          file,
        ).keys.any((key) => key.startsWith('@') && !key.startsWith('@@')))
          nameOf(file),
    ];
    expect(annotated, ['app_en.arb', 'app_zh.arb']);
  });

  for (final file in files) {
    test('${nameOf(file)} keeps every placeholder', () {
      final missing = <String>[];
      read(file).forEach((key, value) {
        if (key.startsWith('@') || value is! String) return;
        final meta = template['@$key'] as Map<String, dynamic>?;
        final names = (meta?['placeholders'] as Map<String, dynamic>?)?.keys;
        for (final name in names ?? const <String>[]) {
          if (!RegExp('\\{$name\\s*[,}]').hasMatch(value)) {
            missing.add('${nameOf(file)} / $key / $name');
          }
        }
      });
      expect(missing, isEmpty);
    });
  }

  test('English-fallback locales name the time column Revelation Time', () {
    final wrong = <String>[];
    for (final file in files) {
      final arb = read(file);
      if (arb['navSectionGacha'] == 'Revelation' &&
          arb['tableTime'] != 'Revelation Time') {
        wrong.add('${nameOf(file)}: ${arb['tableTime']}');
      }
    }
    expect(wrong, isEmpty);
  });

  test('ja names the type column タイプ', () {
    expect(read(File('lib/l10n/app_ja.arb'))['tableKind'], 'タイプ');
  });
}
