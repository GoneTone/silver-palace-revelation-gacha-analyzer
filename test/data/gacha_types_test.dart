import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';

void main() {
  group('gachaTypes registry', () {
    test('five Silver Palace pools in side-rail order', () {
      expect(gachaTypes.map((t) => t.cardPoolType), [
        2001,
        3001,
        1001,
        1002,
        4001,
      ]);
      expect(gachaTypes.map((t) => t.nameKey), [
        'gachaTypeLimitedRepertoire',
        'gachaTypeLimitedMonologue',
        'gachaTypeStandardRepertoire',
        'gachaTypeStandardMonologue',
        'gachaTypeDebutPerformance',
      ]);
    });

    test('key getter = cardPoolType.toString()', () {
      for (final t in gachaTypes) {
        expect(t.key, t.cardPoolType.toString());
      }
      expect(gachaTypes.first.key, '2001');
    });

    test('每個 type 都有 5★ 與 4★ 兩條 pity', () {
      for (final t in gachaTypes) {
        expect(t.pities, hasLength(2), reason: t.key);
        expect(t.primaryPity.rank, 5);
        expect(t.secondaryPity!.rank, 4);
      }
    });

    test('primaryPity 是 pities[0]、secondaryPity 是 pities[1]', () {
      for (final t in gachaTypes) {
        expect(t.primaryPity, same(t.pities.first));
        expect(t.secondaryPity, same(t.pities[1]));
      }
    });

    test('limited pools reset five-star pity only on rate-up', () {
      PityRule five(String key) => gachaTypeFor(key).primaryPity;
      expect([five('2001').threshold, five('2001').upOnly], [100, true]);
      expect([five('3001').threshold, five('3001').upOnly], [80, true]);
      expect([five('1001').threshold, five('1001').upOnly], [80, false]);
      expect([five('1002').threshold, five('1002').upOnly], [80, false]);
      expect([five('4001').threshold, five('4001').upOnly], [50, false]);
      for (final t in gachaTypes) {
        expect(t.secondaryPity!.threshold, 10);
        expect(t.secondaryPity!.upOnly, isFalse);
      }
    });

    test('only limited pools have the 20-pull rate-up four-star pity', () {
      for (final key in ['2001', '3001']) {
        final up = gachaTypeFor(key).secondaryUpPity!;
        expect([up.rank, up.threshold, up.upOnly], [4, 20, true], reason: key);
      }
      for (final key in ['1001', '1002', '4001', '999']) {
        expect(gachaTypeFor(key).secondaryUpPity, isNull, reason: key);
      }
    });
  });

  group('gachaTypeFor', () {
    test('已知 cardPoolType 回傳對應 GachaType', () {
      expect(gachaTypeFor('2001').cardPoolType, 2001);
      expect(gachaTypeFor('4001').nameKey, 'gachaTypeDebutPerformance');
    });

    test('未知 cardPoolType 回傳 fallback（5★80 / 4★10、不限 UP）', () {
      final t = gachaTypeFor('999');
      expect(t.cardPoolType, 999);
      expect(t.primaryPity.threshold, 80);
      expect(t.primaryPity.upOnly, isFalse);
      expect(t.secondaryPity!.threshold, 10);
    });

    test('非數字 cardPoolType 的 fallback cardPoolType = 0', () {
      expect(gachaTypeFor('abc').cardPoolType, 0);
    });
  });

  group('pityThresholdFor', () {
    test('限時劇目 5★ → 100', () {
      expect(pityThresholdFor('2001', 5), 100);
    });

    test('首演劇目 5★ → 50', () {
      expect(pityThresholdFor('4001', 5), 50);
    });

    test('任一池 4★ → 10', () {
      expect(pityThresholdFor('1001', 4), 10);
      expect(pityThresholdFor('4001', 4), 10);
    });

    test('未知池 5★ → fallback 80', () {
      expect(pityThresholdFor('999', 5), 80);
    });

    test('rank 無對應 pity（3★）回傳主保底門檻', () {
      expect(pityThresholdFor('1001', 3), 80);
      expect(pityThresholdFor('4001', 3), 50);
    });
  });
}
