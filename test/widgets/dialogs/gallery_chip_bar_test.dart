import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/gallery_chip_bar.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/scroll/scroll_affordance.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: buildDarkTheme(),
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Center(child: SizedBox(width: 400, child: child)),
  ),
);

ScrollArrowButton _btn(WidgetTester tester, IconData icon) =>
    tester.widget<ScrollArrowButton>(
      find.ancestor(
        of: find.byIcon(icon),
        matching: find.byType(ScrollArrowButton),
      ),
    );

void main() {
  testWidgets('selectedIndex=0 → left arrow disabled, right enabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_btn(tester, Icons.arrow_left).onPressed, isNull);
    expect(_btn(tester, Icons.arrow_right).onPressed, isNotNull);
  });

  testWidgets('selectedIndex=last → right arrow disabled, left enabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 2,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_btn(tester, Icons.arrow_right).onPressed, isNull);
    expect(_btn(tester, Icons.arrow_left).onPressed, isNotNull);
  });

  testWidgets('selectedIndex=middle → both arrows enabled', (tester) async {
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 1,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_btn(tester, Icons.arrow_left).onPressed, isNotNull);
    expect(_btn(tester, Icons.arrow_right).onPressed, isNotNull);
  });

  testWidgets('tap right arrow → onSelected(selectedIndex + 1)', (
    tester,
  ) async {
    int? picked;
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 0,
          onSelected: (i) => picked = i,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_right));
    await tester.pump();
    expect(picked, 1);
  });

  testWidgets('tap left arrow → onSelected(selectedIndex - 1)', (tester) async {
    int? picked;
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 2,
          onSelected: (i) => picked = i,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_left));
    await tester.pump();
    expect(picked, 1);
  });

  testWidgets('tap a chip → onSelected(that index)', (tester) async {
    int? picked;
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 0,
          onSelected: (i) => picked = i,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('C'));
    await tester.pump();
    expect(picked, 2);
  });

  testWidgets('gallery chips scroll with a finger drag', (tester) async {
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: [for (var i = 0; i < 12; i++) 'Label number $i'],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    final scrollable = find
        .descendant(
          of: find.byType(GalleryChipBar),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.drag(scrollable, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone arrows get room for their 48dp targets', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 1,
          onSelected: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    for (final arrow in find.byType(ScrollArrowButton).evaluate()) {
      expect(tester.getSize(find.byWidget(arrow.widget)).width, 48);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop arrows have a hit area of at least 44x44', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _wrap(
        GalleryChipBar(
          labels: const ['A', 'B', 'C'],
          selectedIndex: 1,
          onSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final icon in [Icons.arrow_left, Icons.arrow_right]) {
      final size = tester.getSize(
        find.ancestor(
          of: find.byIcon(icon),
          matching: find.byType(ScrollArrowButton),
        ),
      );
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  group('secondary bar', () {
    /// 以子頁籤樣式渲染三個頁籤，選中第二個。
    Future<void> pumpSecondary(WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(
          GalleryChipBar(
            labels: const ['A', 'B', 'C'],
            selectedIndex: 1,
            onSelected: (_) {},
            secondary: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// 文字為 [label] 的頁籤。
    ChoiceChip chip(WidgetTester tester, String label) =>
        tester.widget<ChoiceChip>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(ChoiceChip),
          ),
        );

    testWidgets('selected chip has a pale accent fill, others no border', (
      tester,
    ) async {
      await pumpSecondary(tester);
      final accent = buildDarkTheme().colorScheme.primary;
      expect(chip(tester, 'B').selectedColor, accent.withValues(alpha: 0.18));
      expect(chip(tester, 'A').side, BorderSide.none);
      expect(chip(tester, 'A').labelStyle?.fontSize, 13);
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
      testWidgets('is shorter than the primary bar ($platform)', (
        tester,
      ) async {
        tester.view.physicalSize = platform == TargetPlatform.android
            ? const Size(360, 800)
            : const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpSecondary(tester);
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(GalleryChipBar)).height,
          lessThanOrEqualTo(32),
        );
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('grows with a large system font so chips are not clipped', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        _wrap(
          GalleryChipBar(
            labels: const ['A', 'B', 'C'],
            selectedIndex: 1,
            onSelected: (_) {},
            secondary: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.getRect(find.text('A'));
      final bar = tester.getRect(find.byType(GalleryChipBar));
      expect(text.top, greaterThanOrEqualTo(bar.top));
      expect(text.bottom, lessThanOrEqualTo(bar.bottom));
    });

    testWidgets('arrows still switch tabs', (tester) async {
      int? picked;
      await tester.pumpWidget(
        _wrap(
          GalleryChipBar(
            labels: const ['A', 'B', 'C'],
            selectedIndex: 1,
            onSelected: (i) => picked = i,
            secondary: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_right));
      expect(picked, 2);
    });
  });
}
