import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rank_palette.dart';

void main() {
  group('accentForRank', () {
    const tokens = GachaTokens.dark;

    test('rank 5 maps to fiveStar', () {
      expect(accentForRank(5, tokens), tokens.fiveStar);
    });

    test('rank 4 maps to fourStar', () {
      expect(accentForRank(4, tokens), tokens.fourStar);
    });

    test('rank 3 maps to threeStar', () {
      expect(accentForRank(3, tokens), tokens.threeStar);
    });

    test('rank 2 falls back to textMuted', () {
      expect(accentForRank(2, tokens), tokens.textMuted);
    });

    test('rank 1 falls back to textMuted', () {
      expect(accentForRank(1, tokens), tokens.textMuted);
    });

    test('rank 0 falls back to textMuted', () {
      expect(accentForRank(0, tokens), tokens.textMuted);
    });

    test('out-of-range rank 99 falls back to textMuted', () {
      expect(accentForRank(99, tokens), tokens.textMuted);
    });
  });

  group('nonUpColor', () {
    test('mixes each theme rank colour 35% towards white', () {
      expect(nonUpColor(GachaTokens.dark.fiveStar).toARGB32(), 0xFFE4C39D);
      expect(nonUpColor(GachaTokens.dark.fourStar).toARGB32(), 0xFFCFB9D9);
      expect(nonUpColor(GachaTokens.light.fiveStar).toARGB32(), 0xFFCAA177);
      expect(nonUpColor(GachaTokens.light.fourStar).toARGB32(), 0xFFAB92BD);
    });

    test('stays opaque', () {
      expect(nonUpColor(GachaTokens.dark.fiveStar).a, 1);
    });
  });
}
