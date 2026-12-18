import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/utils/stat_format.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('zh'));

  group('formatRateWithAvg', () {
    test('without an UP average keeps the single-line format', () {
      expect(formatRateWithAvg(l, 0.023, 40.5), '佔總抽 2.30% · 平均 40.50 抽出');
    });

    test('with an UP average puts the UP line above the overall line', () {
      expect(
        formatRateWithAvg(l, 0.023, 40.5, upAvg: 76.5),
        '佔總抽 2.30%\nUP 平均 76.50 抽出\n全部平均 40.50 抽出',
      );
    });

    test('without any average shows only the share', () {
      expect(formatRateWithAvg(l, 0.023, null), '佔總抽 2.30%');
    });
  });
}
