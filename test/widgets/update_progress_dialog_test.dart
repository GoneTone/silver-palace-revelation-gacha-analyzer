import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/update_progress_dialog.dart';

/// [GachaRepository] 測試替身：覆寫 [build] 傳回固定 [GachaState]，
/// 不執行任何真實 bootstrap 或 I/O。
class _FakeGachaRepository extends GachaRepository {
  _FakeGachaRepository(this._progress);

  final UpdateProgress? _progress;

  @override
  GachaState build() => GachaState(progress: _progress, isBootstrapping: false);

  /// [cancelPreparing] 被呼叫的次數。
  int cancelPreparingCalls = 0;

  @override
  void cancelPreparing() => cancelPreparingCalls++;

  /// [finishCapture] 被呼叫的次數。
  int finishCalls = 0;

  @override
  Future<void> cancelCapture() async {}

  @override
  void finishCapture() => finishCalls++;

  @override
  void clearProgress() {}
}

/// 以指定進度狀態 pump [UpdateProgressDialog]，並用 locale zh-Hant 顯示。
Future<void> _pumpDialog(
  WidgetTester tester, {
  required UpdateProgress progress,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        gachaRepositoryProvider.overrideWith(
          () => _FakeGachaRepository(progress),
        ),
      ],
      child: MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh', 'Hant'),
        home: const Scaffold(body: Center(child: UpdateProgressDialog())),
      ),
    ),
  );
  // pump(duration) 代替 pumpAndSettle：LinearProgressIndicator 是無限動畫，
  // pumpAndSettle 會 timeout；固定幀推進足以讓 i18n 載入完成。
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  for (final progress in const <UpdateProgress>[
    Preparing(),
    WaitingForCapture(neededPools: ['2001']),
  ]) {
    testWidgets('no close button while running (${progress.runtimeType})', (
      tester,
    ) async {
      await _pumpDialog(tester, progress: progress);
      expect(find.byType(AppDialogCloseButton), findsNothing);
    });
  }

  /// 取得 dialog 所在位置的 [AppLocalizations]。
  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(UpdateProgressDialog)))!;

  /// 由卡池 id 取在地化名稱。
  String poolName(WidgetTester tester, String id) =>
      gachaTypeFor(id).resolveName(l10nOf(tester));

  testWidgets('waiting screen lists only the needed pools in rail order', (
    tester,
  ) async {
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(
        neededPools: ['1001', '2001'],
        obtainedPools: {'1001'},
      ),
    );
    final limited = find.text(poolName(tester, '2001'));
    final standard = find.text(poolName(tester, '1001'));
    expect(limited, findsOneWidget);
    expect(standard, findsOneWidget);
    for (final id in ['3001', '1002', '4001']) {
      expect(find.text(poolName(tester, id)), findsNothing, reason: id);
    }
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    final a = tester.getTopLeft(limited);
    final b = tester.getTopLeft(standard);
    expect(a.dy < b.dy || (a.dy == b.dy && a.dx < b.dx), isTrue);
  });

  testWidgets('waiting screen shows the capture hint', (tester) async {
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(neededPools: ['2001']),
    );
    expect(find.text(l10nOf(tester).progressOpenGameHint), findsOneWidget);
  });

  testWidgets('debut note appears only while the debut pool is needed', (
    tester,
  ) async {
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(neededPools: ['2001', '4001']),
    );
    final note = l10nOf(tester).progressCapturePremiereNote(
      poolName(tester, '4001'),
      gachaTypeFor('4001').primaryPity.threshold,
    );
    expect(find.text(note), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(neededPools: ['2001']),
    );
    expect(find.text(note), findsNothing);
  });

  testWidgets('finish is disabled until a pool arrives', (tester) async {
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(neededPools: ['2001', '3001']),
    );
    final finish = find.widgetWithText(
      FilledButton,
      l10nOf(tester).progressCaptureFinish,
    );
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(
        neededPools: ['2001', '3001'],
        obtainedPools: {'3001'},
      ),
    );
    await tester.tap(finish);
    final repo =
        ProviderScope.containerOf(
              tester.element(find.byType(UpdateProgressDialog)),
            ).read(gachaRepositoryProvider.notifier)
            as _FakeGachaRepository;
    expect(repo.finishCalls, 1);
  });

  testWidgets('overlay prompt header and actions', (tester) async {
    // 先前存下的卡池連結會讓 obtainedPools 非空；詢問時擷取還沒開始，不該能按「完成」。
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(
        neededPools: ['2001', '3001'],
        obtainedPools: {'3001'},
        overlayPrompt: true,
      ),
    );
    final l = l10nOf(tester);
    expect(find.text(l.overlayPromptTitle), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(find.text(l.progressWaiting), findsNothing);
    expect(find.text(l.actionCancel), findsOneWidget);
    expect(find.text(l.progressCaptureFinish), findsNothing);
  });

  testWidgets('both buttons are disabled while the capture stops', (
    tester,
  ) async {
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(
        neededPools: ['2001'],
        obtainedPools: {'2001'},
        stopping: true,
      ),
    );
    final l = l10nOf(tester);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, l.progressCaptureFinish),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, l.actionCancel))
          .onPressed,
      isNull,
    );
  });

  for (final size in const [Size(360, 640), Size(1280, 800)]) {
    testWidgets('waiting screen does not overflow at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpDialog(
        tester,
        progress: WaitingForCapture(
          neededPools: [for (final t in gachaTypes) t.key],
          obtainedPools: const {'2001'},
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  /// 抓取進度：限時劇目、第 1 / 5 個卡池、第 12 頁、已新增 3 筆。
  final fetching = FetchingBanner(
    displayName: gachaTypeFor('2001').nameKey,
    poolIndex: 1,
    poolCount: 5,
    newRecordsSoFar: 3,
    page: 12,
  );

  testWidgets('fetching shows the page and a cancel button', (tester) async {
    await _pumpDialog(tester, progress: fetching);
    final l = l10nOf(tester);

    expect(find.text(l.progressPoolStatus(1, 5, 12, 3)), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, l.actionCancel));
    final repo =
        ProviderScope.containerOf(
              tester.element(find.byType(UpdateProgressDialog)),
            ).read(gachaRepositoryProvider.notifier)
            as _FakeGachaRepository;
    expect(repo.cancelPreparingCalls, 1);
  });

  testWidgets('fetching disables cancel while stopping', (tester) async {
    await _pumpDialog(
      tester,
      progress: FetchingBanner(
        displayName: gachaTypeFor('2001').nameKey,
        poolIndex: 1,
        poolCount: 5,
        newRecordsSoFar: 3,
        page: 12,
        stopping: true,
      ),
    );
    final l = l10nOf(tester);

    expect(find.text(l.progressPoolStatus(1, 5, 12, 3)), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, l.actionCancel))
          .onPressed,
      isNull,
    );
  });

  for (final size in const [Size(360, 640), Size(1280, 800)]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('fetching dialog does not overflow at $size x$scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpDialog(tester, progress: fetching);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('shows the specific capture error for each failure kind', (
    tester,
  ) async {
    for (final kind in CaptureFailureKind.values) {
      // 換掉整棵樹，讓新的 ProviderScope 帶入這次的 progress。
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpDialog(
        tester,
        progress: UpdateFailed(UpdateErrorCapture(kind)),
      );
      final l = AppLocalizations.of(
        tester.element(find.byType(UpdateProgressDialog)),
      )!;
      final expected = switch (kind) {
        CaptureFailureKind.certInstall => l.errorCaptureCertInstall,
        CaptureFailureKind.proxyApply => l.errorCaptureProxy,
        CaptureFailureKind.startFailed => l.errorCaptureStart,
        CaptureFailureKind.interrupted => l.errorCaptureInterrupted,
      };
      expect(find.text(expected), findsOneWidget, reason: kind.name);
    }
  });

  group('UpdateProgressDialog — FetchingBanner 卡池本地化', () {
    testWidgets('gachaTypeLimitedRepertoire 顯示本地化名稱，不顯示原始 key', (tester) async {
      await _pumpDialog(
        tester,
        progress: const FetchingBanner(
          displayName: 'gachaTypeLimitedRepertoire',
          poolIndex: 1,
          poolCount: 5,
          newRecordsSoFar: 0,
          page: 1,
        ),
      );

      // progressFetchingBanner ARB = "正在抓取：{name}"，故用 textContaining
      expect(find.textContaining('限時劇目'), findsOneWidget);
      expect(find.textContaining('gachaTypeLimitedRepertoire'), findsNothing);
    });

    testWidgets('gachaTypeDebutPerformance 顯示本地化名稱，不顯示原始 key', (tester) async {
      await _pumpDialog(
        tester,
        progress: const FetchingBanner(
          displayName: 'gachaTypeDebutPerformance',
          poolIndex: 5,
          poolCount: 5,
          newRecordsSoFar: 0,
          page: 1,
        ),
      );

      // progressFetchingBanner ARB = "正在抓取：{name}"，故用 textContaining
      expect(find.textContaining('首演劇目'), findsOneWidget);
      expect(find.textContaining('gachaTypeDebutPerformance'), findsNothing);
    });
  });

  group('UpdateProgressDialog — 物品資料完成摘要', () {
    testWidgets('itemDetailsRefreshed 非 null → 三行皆顯示，不顯示「新增筆數」', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        progress: UpdateCompleted(
          totalNewRecords: 0,
          failedBanners: const [],
          updatedAt: DateTime.utc(2026),
          itemImagesDownloaded: 3,
          itemDetailsRefreshed: 5,
          staleItemsPruned: 2,
        ),
      );
      expect(find.textContaining('已更新 5 個物品的資料'), findsOneWidget);
      expect(find.textContaining('補下載 3 張物品圖片'), findsOneWidget);
      expect(find.textContaining('已清理 2 個物品的殘留語言資料'), findsOneWidget);
      expect(find.textContaining('新增'), findsNothing);
    });

    testWidgets('補圖=0、清理=0 → 只顯示主行', (tester) async {
      await _pumpDialog(
        tester,
        progress: UpdateCompleted(
          totalNewRecords: 0,
          failedBanners: const [],
          updatedAt: DateTime.utc(2026),
          itemImagesDownloaded: 0,
          itemDetailsRefreshed: 4,
          staleItemsPruned: 0,
        ),
      );
      expect(find.textContaining('已更新 4 個物品的資料'), findsOneWidget);
      expect(find.textContaining('補下載'), findsNothing);
      expect(find.textContaining('殘留語言'), findsNothing);
    });
  });

  group('UpdateProgressDialog — 保留期缺口提示', () {
    testWidgets('retentionGapBanners 非空 → 顯示缺口提示並列出卡池名稱', (tester) async {
      await _pumpDialog(
        tester,
        progress: UpdateCompleted(
          totalNewRecords: 3,
          failedBanners: const [],
          updatedAt: DateTime.utc(2026),
          itemImagesDownloaded: 0,
          retentionGapBanners: const [
            'gachaTypeLimitedRepertoire',
            'gachaTypeStandardMonologue',
          ],
        ),
      );
      final l = AppLocalizations.of(
        tester.element(find.byType(UpdateProgressDialog)),
      )!;
      expect(
        find.text(
          l.progressRetentionGapHint(
            '${l.gachaTypeLimitedRepertoire}、${l.gachaTypeStandardMonologue}',
          ),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('限時劇目、固定獨白超過 6 個月沒有抓取破幕紀錄'), findsOneWidget);
    });

    testWidgets('retentionGapBanners 為空 → 不顯示缺口提示', (tester) async {
      await _pumpDialog(
        tester,
        progress: UpdateCompleted(
          totalNewRecords: 3,
          failedBanners: const [],
          updatedAt: DateTime.utc(2026),
          itemImagesDownloaded: 0,
        ),
      );
      expect(find.textContaining('6 個月'), findsNothing);
    });
  });

  testWidgets('進度在 dialog 建構前就已清空 → dialog 自己關掉，不留空白框', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gachaRepositoryProvider.overrideWith(
            () => _FakeGachaRepository(null),
          ),
        ],
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh', 'Hant'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => const UpdateProgressDialog(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(UpdateProgressDialog), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
