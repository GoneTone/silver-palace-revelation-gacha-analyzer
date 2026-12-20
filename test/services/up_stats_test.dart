import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/up_stats.dart';

import '../helpers/gacha_record_helpers.dart';

void main() {
  test('counts UP per rarity with both denominators', () {
    final up = computeUpStats(
      recordsFromLevels([4, 3, 4, 2, 1, 1, 0, 0, 0, 0]),
    )!;
    expect(up.pulls, 10);
    expect(up.fiveStar.upCount, 2);
    expect(up.fiveStar.rankCount, 3);
    expect(up.fiveStar.shareOfRank, closeTo(2 / 3, 1e-9));
    expect(up.fiveStar.shareOfPulls, closeTo(0.2, 1e-9));
    expect(up.fourStar.upCount, 1);
    expect(up.fourStar.rankCount, 3);
    expect(up.fourStar.shareOfPulls, closeTo(0.1, 1e-9));
  });

  test('returns null without records', () {
    expect(computeUpStats(const []), isNull);
  });

  test('a rarity with no records has null shares, not 0 or NaN', () {
    final up = computeUpStats(recordsFromLevels([0, 0, 0]))!;
    for (final r in [up.fiveStar, up.fourStar]) {
      expect(r.upCount, 0);
      expect(r.rankCount, 0);
      expect(r.shareOfRank, isNull);
      expect(r.shareOfPulls, isNull);
    }
  });
}
