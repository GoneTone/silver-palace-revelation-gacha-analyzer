import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/up_tag.dart';

void main() {
  /// 呈現 [UpTag]，回傳「UP」文字的顏色與主題 token。
  Future<(Color?, GachaTokens)> pumpTag(WidgetTester tester, int rank) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(body: UpTag(rank: rank)),
      ),
    );
    final text = tester.widget<Text>(find.text('UP'));
    final tokens = Theme.of(tester.element(find.byType(UpTag))).gacha;
    return (text.style?.color, tokens);
  }

  testWidgets('five-star UP tag uses the five-star colour', (tester) async {
    final (color, tokens) = await pumpTag(tester, 5);
    expect(color, tokens.fiveStar);
  });

  testWidgets('four-star UP tag uses the four-star colour', (tester) async {
    final (color, tokens) = await pumpTag(tester, 4);
    expect(color, tokens.fourStar);
  });

  testWidgets('UP tag shows a custom label in the rank colour', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(body: UpTag(rank: 5, label: '5★ UP')),
      ),
    );
    final text = tester.widget<Text>(find.text('5★ UP'));
    final tokens = Theme.of(tester.element(find.byType(UpTag))).gacha;
    expect(text.style?.color, tokens.fiveStar);
  });
}
