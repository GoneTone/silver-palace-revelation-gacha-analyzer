import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/log_access_setup_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/wireless_blocker_vendor.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/android_log_wait_body.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/capture_pool_checklist.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/update_progress_dialog.dart';

/// 固定進度、記錄呼叫的 repository 替身。
class _Repo extends GachaRepository {
  /// 建立替身，進度固定為 [_progress]。
  _Repo(this._progress);

  /// 替身回報的固定進度。
  final UpdateProgress _progress;

  /// retryLogAccess 被呼叫的次數。
  int retries = 0;

  /// cancelCapture 被呼叫的次數。
  int cancels = 0;

  /// cancelCapture 之後的進度（第一輪抓過資料時會是 [UpdateCompleted]）。
  UpdateProgress? progressAfterCancel;

  /// retryRestore 被呼叫的次數。
  int restoreRetries = 0;

  /// finishCapture 被呼叫的次數。
  int finishes = 0;

  /// closeRestorePending 被呼叫的次數。
  int restoreCloses = 0;

  /// 遊戲內提示詢問上被呼叫過的方法。
  final overlayCalls = <String>[];

  @override
  GachaState build() => GachaState(progress: _progress, isBootstrapping: false);

  @override
  Future<void> retryLogAccess() async => retries++;

  @override
  Future<void> retryRestore() async => restoreRetries++;

  @override
  void finishCapture() => finishes++;

  @override
  void closeRestorePending() => restoreCloses++;

  @override
  Future<void> overlayPromptOpenSettings() async =>
      overlayCalls.add('openSettings');

  @override
  Future<void> overlayPromptReturned() async => overlayCalls.add('returned');

  @override
  Future<void> overlayPromptSkip() async => overlayCalls.add('skip');

  @override
  Future<void> cancelCapture() async {
    cancels++;
    state = GachaState(progress: progressAfterCancel, isBootstrapping: false);
  }
}

/// 記錄呼叫的平台替身。
class _Platform extends LogAccessPlatform {
  /// 被呼叫過的方法。
  final calls = <String>[];

  /// 無線偵錯開關目前的狀態。
  bool adbWifiOn = false;

  /// 是否連著 Wi‑Fi。
  bool wifi = false;

  @override
  Future<bool> isWifiConnected() async => wifi;

  @override
  Future<bool> isAdbWifiEnabled() async => adbWifiOn;

  @override
  Future<bool> launchGame(String package) async {
    calls.add('launchGame $package');
    return true;
  }

  @override
  Future<void> openWirelessDebugging() async =>
      calls.add('openWirelessDebugging');
}

/// 直向手機（360×640）。
const _portrait = Size(360, 640);

/// 橫向手機（873×393，實機 2400×1080、dpr 2.75）。
const _landscape = Size(873, 393);

/// 電腦視窗（1280×800）。
const _desktop = Size(1280, 800);

/// 等待畫面會列出的卡池。
const _pools = ['2001', '1001', '3001', '4001'];

void main() {
  late _Repo repo;
  late _Platform platform;

  /// 以 [progress] 開啟更新對話框；[size] 有值時改用該視窗大小（dpr 1），回傳目前語言的字串。
  Future<AppLocalizations> pump(
    WidgetTester tester,
    UpdateProgress progress, {
    bool android = true,
    Locale locale = const Locale('zh', 'Hant'),
    WirelessBlockerVendor? vendor,
    Size? size,
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    repo = _Repo(progress);
    platform = _Platform();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          isAndroidProvider.overrideWithValue(android),
          logAccessPlatformProvider.overrideWithValue(platform),
          gachaRepositoryProvider.overrideWith(() => repo),
          wirelessBlockerVendorProvider.overrideWith((ref) async => vendor),
        ],
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const Scaffold(body: Center(child: UpdateProgressDialog())),
        ),
      ),
    );
    // LinearProgressIndicator 是無限動畫，不能 pumpAndSettle。
    await tester.pump(const Duration(milliseconds: 100));
    return AppLocalizations.of(
      tester.element(find.byType(UpdateProgressDialog)),
    )!;
  }

  /// 動作列的完成按鈕（`progressCaptureFinish`）。
  Finder finishButton(AppLocalizations l) => find.ancestor(
    of: find.text(l.progressCaptureFinish),
    matching: find.bySubtype<ButtonStyleButton>(),
  );

  testWidgets('android wait shows the pool checklist, hints and open game', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        obtainedPools: {'2001'},
        gamePackage: silverPalaceGooglePlayPackage,
        logConnectionLost: true,
      ),
    );
    expect(find.text(l.progressWaiting), findsOneWidget);
    expect(find.text(l.progressOpenGameHintAndroid), findsOneWidget);
    expect(find.text(l.progressCaptureNormalPageNote), findsOneWidget);
    expect(find.text(l.progressOpenGameHint), findsNothing);
    for (final id in _pools) {
      expect(find.text(gachaTypeFor(id).resolveName(l)), findsOneWidget);
    }
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text(l.actionCancel), findsOneWidget);
    expect(finishButton(l), findsOneWidget);
    final bar = tester.getTopLeft(find.byType(LinearProgressIndicator)).dy;
    final hint = tester.getTopLeft(find.text(l.progressOpenGameHintAndroid)).dy;
    final note = tester
        .getTopLeft(find.text(l.progressCaptureNormalPageNote))
        .dy;
    final pool = tester
        .getTopLeft(find.text(gachaTypeFor('2001').resolveName(l)))
        .dy;
    final lost = tester.getTopLeft(find.text(l.progressLogConnectionLost)).dy;
    final open = tester.getTopLeft(find.text(l.actionOpenGame)).dy;
    expect(
      bar < hint && hint < note && note < pool && pool < lost && lost < open,
      isTrue,
    );
    await tester.tap(find.text(l.actionOpenGame));
    expect(platform.calls, ['launchGame $silverPalaceGooglePlayPackage']);
  });

  testWidgets('android finish is enabled once a pool is obtained', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, obtainedPools: {'2001'}),
    );
    await tester.tap(find.text(l.progressCaptureFinish));
    expect(repo.finishes, 1);
  });

  testWidgets('checking log access offers only cancel', (tester) async {
    // 判斷完成前給「開啟白銀之城」，玩家進遊戲後才看到「無法自動擷取」，要來回切換兩次。
    // 先前存下的卡池連結會讓 obtainedPools 一開始就非空；擷取還沒開始，不該能按「完成」。
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        obtainedPools: {'2001'},
        checkingLogAccess: true,
      ),
    );
    expect(find.text(l.progressCheckingLogAccess), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text(l.actionOpenGame), findsNothing);
    expect(find.text(l.actionCancel), findsOneWidget);
    expect(finishButton(l), findsNothing);
  });

  testWidgets('open game hidden until the game is known', (tester) async {
    final l = await pump(tester, const WaitingForCapture(neededPools: _pools));
    expect(find.text(l.actionOpenGame), findsNothing);
  });

  testWidgets('game not installed offers check again and the store', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.gameNotInstalled,
      ),
    );
    expect(find.text(l.logUnavailableGameNotInstalled), findsOneWidget);
    expect(find.text(l.updateOpenPlayStore), findsOneWidget);
    await tester.tap(find.text(l.actionRedetectGame));
    expect(repo.retries, 1);
  });

  testWidgets('unsupported explains the requirement', (tester) async {
    await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.unsupported,
      ),
    );
    expect(
      find.text(
        '這台裝置無法自動擷取破幕紀錄（需要 Android 11 以上，或 Android 8 以上且已 root）。請在電腦版擷取後，透過雲端同步在手機上查看。',
      ),
      findsOneWidget,
    );
  });

  /// [text] 所在的「圖示加提醒色文字」提示列的文字樣式與圖示。
  void expectWarningNote(WidgetTester tester, String text) {
    final warn = Theme.of(
      tester.element(find.text(text)),
    ).extension<GachaTokens>()!.stateWarning;
    expect(tester.widget<Text>(find.text(text)).style?.color, warn);
    final row = find.ancestor(of: find.text(text), matching: find.byType(Row));
    expect(
      find.descendant(of: row.first, matching: find.byIcon(Icons.info_outline)),
      findsOneWidget,
    );
  }

  /// 打勾清單的 Wrap 對齊方式。
  WrapAlignment checklistAlignment(WidgetTester tester) => tester
      .widget<Wrap>(
        find.descendant(
          of: find.byType(CapturePoolChecklist),
          matching: find.byType(Wrap),
        ),
      )
      .alignment;

  testWidgets('android wait is centered and its notes use the warning style', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, obtainedPools: {'2001'}),
    );
    expect(checklistAlignment(tester), WrapAlignment.center);
    expectWarningNote(tester, l.progressCaptureNormalPageNote);
    final premiere = l.progressCapturePremiereNote(
      gachaTypeFor('4001').resolveName(l),
      gachaTypeFor('4001').primaryPity.threshold,
    );
    expectWarningNote(tester, premiere);
    expect(
      tester.widget<Text>(find.text(premiere)).textAlign,
      TextAlign.center,
    );
  });

  testWidgets('desktop wait stays left aligned with a warning premiere note', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, obtainedPools: {'2001'}),
      android: false,
    );
    expect(checklistAlignment(tester), WrapAlignment.start);
    final premiere = l.progressCapturePremiereNote(
      gachaTypeFor('4001').resolveName(l),
      gachaTypeFor('4001').primaryPity.threshold,
    );
    expectWarningNote(tester, premiere);
    expect(
      tester.widget<Text>(find.text(premiere)).textAlign,
      isNot(TextAlign.center),
    );
  });

  for (final (viewName, size) in [
    ('a portrait phone', _portrait),
    ('a landscape phone', _landscape),
    ('a desktop window', _desktop),
  ]) {
    testWidgets('desktop wait with the premiere note fits $viewName', (
      tester,
    ) async {
      await pump(
        tester,
        const WaitingForCapture(neededPools: _pools),
        android: false,
        size: size,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('desktop wait is unchanged', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, obtainedPools: {'2001'}),
      android: false,
    );
    expect(find.text(l.progressWaiting), findsOneWidget);
    expect(find.text(l.progressOpenGameHint), findsOneWidget);
    expect(find.text(l.progressOpenGameHintAndroid), findsNothing);
    expect(find.text(l.progressCaptureNormalPageNote), findsNothing);
    expect(find.text(l.actionOpenGame), findsNothing);
    expect(find.byType(Scrollbar), findsNothing);
    for (final id in _pools) {
      expect(find.text(gachaTypeFor(id).resolveName(l)), findsOneWidget);
    }
  });

  testWidgets('credential ready asks to return to the app', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, credentialReady: true),
    );
    expect(find.text(l.progressCredentialReady), findsOneWidget);
    expect(find.text(l.progressOpenGameHintAndroid), findsNothing);
    expect(find.text(l.actionOpenGame), findsNothing);
  });

  testWidgets('root denial explains how to allow it', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.notPaired,
        rootDenied: true,
      ),
    );
    expect(find.text(l.logRootDeniedHint), findsOneWidget);
  });

  testWidgets('no root denial hint otherwise', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.notPaired,
      ),
    );
    expect(find.text(l.logRootDeniedHint), findsNothing);
  });

  testWidgets('connection lost shows the warning', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, logConnectionLost: true),
    );
    expect(find.text(l.progressLogConnectionLost), findsOneWidget);
  });

  for (final reason in LogAccessUnavailable.values) {
    testWidgets(
      'unavailable ${reason.name} shows reason without progress bar',
      (tester) async {
        final l = await pump(
          tester,
          WaitingForCapture(
            neededPools: _pools,
            obtainedPools: const {'2001'},
            logAccessUnavailable: reason,
          ),
        );
        expect(find.text(l.progressLogUnavailableTitle), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(finishButton(l), findsNothing);
        final text = switch (reason) {
          LogAccessUnavailable.notPaired => l.logUnavailableNotPaired,
          LogAccessUnavailable.noWifi => l.logUnavailableNoWifi,
          LogAccessUnavailable.adbConnectFailed => l.logUnavailableAdbFailed,
          LogAccessUnavailable.wirelessDebuggingOff =>
            l.logUnavailableWirelessOff,
          LogAccessUnavailable.unsupported => l.logUnavailableUnsupported,
          LogAccessUnavailable.networkNotAllowed =>
            l.logUnavailableNetworkNotAllowed,
          LogAccessUnavailable.gameNotInstalled =>
            l.logUnavailableGameNotInstalled,
        };
        expect(find.text(text), findsOneWidget);
      },
    );
  }

  for (final (reason, label) in [
    (LogAccessUnavailable.notPaired, 'setup'),
    (LogAccessUnavailable.adbConnectFailed, 'repair'),
  ]) {
    testWidgets('${reason.name} ends the update and opens the setup page', (
      tester,
    ) async {
      final l = await pump(
        tester,
        WaitingForCapture(neededPools: _pools, logAccessUnavailable: reason),
      );
      await tester.tap(
        find.text(label == 'setup' ? l.actionSetupLogAccess : l.actionRepair),
      );
      await tester.pumpAndSettle();
      expect(repo.cancels, 1);
      expect(find.byType(LogAccessSetupPage), findsOneWidget);
    });
  }

  testWidgets('opens the setup page even if the cancelled update completed', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.notPaired,
      ),
    );
    repo.progressAfterCancel = UpdateCompleted(
      totalNewRecords: 3,
      failedBanners: const [],
      updatedAt: DateTime(2026),
      itemImagesDownloaded: 0,
    );
    await tester.tap(find.text(l.actionSetupLogAccess));
    await tester.pumpAndSettle();
    expect(find.byType(LogAccessSetupPage), findsOneWidget);
    expect(find.text(l.progressDoneSummary(3)), findsNothing);
  });

  testWidgets('keeps the progress when the cancelled update is still busy', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.notPaired,
      ),
    );
    repo.progressAfterCancel = const Preparing();
    await tester.tap(find.text(l.actionSetupLogAccess));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LogAccessSetupPage), findsOneWidget);
    expect(repo.state.progress, isA<Preparing>());
  });

  testWidgets('wireless debugging off offers to open it', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.wirelessDebuggingOff,
      ),
    );
    await tester.tap(find.text(l.actionOpenWirelessDebugging));
    expect(platform.calls, ['openWirelessDebugging']);
  });

  testWidgets('network not allowed: resume retries only once allowed', (
    tester,
  ) async {
    // 玩家在系統視窗按「取消」也會回到本 App；這時重試會再跳一次詢問，變成關不掉的迴圈。
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.networkNotAllowed,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 3));
    expect(repo.retries, 0);

    platform.adbWifiOn = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 3));
    expect(repo.retries, 1);

    await tester.tap(find.text(l.actionRetry));
    await tester.pump();
    expect(repo.retries, 2, reason: 'the button asks again');
  });

  testWidgets('no wifi retries as soon as wifi connects without a resume', (
    tester,
  ) async {
    // 從通知欄開 Wi‑Fi 時，收起通知欄（回到前景）那一刻通常還沒連上，要在畫面上持續偵測。
    await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.noWifi,
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(repo.retries, 0);

    platform.wifi = true;
    await tester.pump(const Duration(seconds: 1));
    expect(repo.retries, 1);
  });

  testWidgets('overlay prompt shows body and both buttons', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        obtainedPools: {'2001'},
        gamePackage: silverPalaceGooglePlayPackage,
        overlayPrompt: true,
      ),
    );
    expect(find.text(l.overlayPromptBody), findsOneWidget);
    expect(find.text(l.actionOpenGame), findsNothing);
    expect(find.text(l.progressOpenGameHintAndroid), findsNothing);
    await tester.tap(
      find.widgetWithText(FilledButton, l.overlayPromptOpenSettings),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, l.overlayPromptSkip));
    expect(repo.overlayCalls, ['openSettings', 'skip']);
  });

  testWidgets('overlay prompt resume calls overlayPromptReturned', (
    tester,
  ) async {
    await pump(
      tester,
      const WaitingForCapture(neededPools: _pools, overlayPrompt: true),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(repo.overlayCalls, ['returned']);
    expect(repo.retries, 0);
  });

  for (final (viewName, size) in [
    ('a portrait phone', _portrait),
    ('a landscape phone', _landscape),
  ]) {
    testWidgets('overlay prompt fits $viewName in de', (tester) async {
      final l = await pump(
        tester,
        const WaitingForCapture(
          neededPools: _pools,
          gamePackage: silverPalaceGooglePlayPackage,
          overlayPrompt: true,
        ),
        locale: const Locale('de'),
        size: size,
      );
      expect(tester.takeException(), isNull);
      expect(find.text(l.actionCancel).hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text(l.overlayPromptSkip));
      await tester.pump();
      expect(find.text(l.overlayPromptSkip).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('resuming the app retries when unavailable', (tester) async {
    await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.wirelessDebuggingOff,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(repo.retries, 1);
  });

  // 每個畫面在三種視窗都不溢出，且最後一個元素捲得到、點得到。
  const waits =
      <(String, WaitingForCapture, Finder Function(AppLocalizations))>[
        (
          'checking',
          WaitingForCapture(neededPools: _pools, checkingLogAccess: true),
          _checkingLast,
        ),
        (
          'waiting',
          WaitingForCapture(
            neededPools: _pools,
            gamePackage: silverPalaceGooglePlayPackage,
            logConnectionLost: true,
          ),
          _openGameLast,
        ),
        (
          'game not installed',
          WaitingForCapture(
            neededPools: _pools,
            logAccessUnavailable: LogAccessUnavailable.gameNotInstalled,
          ),
          _storeLast,
        ),
        (
          'connection lost',
          WaitingForCapture(neededPools: _pools, logConnectionLost: true),
          _connectionLostLast,
        ),
        (
          'not paired',
          WaitingForCapture(
            neededPools: _pools,
            logAccessUnavailable: LogAccessUnavailable.notPaired,
          ),
          _setupLast,
        ),
        (
          'wireless off',
          WaitingForCapture(
            neededPools: _pools,
            logAccessUnavailable: LogAccessUnavailable.wirelessDebuggingOff,
          ),
          _wirelessLast,
        ),
        (
          'overlay prompt',
          WaitingForCapture(
            neededPools: _pools,
            gamePackage: silverPalaceGooglePlayPackage,
            overlayPrompt: true,
          ),
          _overlaySkipLast,
        ),
      ];

  for (final (label, progress, last) in waits) {
    for (final (viewName, size) in [
      ('a portrait phone', _portrait),
      ('a landscape phone', _landscape),
      ('a desktop window', _desktop),
    ]) {
      testWidgets('$label fits $viewName without overflow', (tester) async {
        final l = await pump(tester, progress, size: size);
        expect(tester.takeException(), isNull);
        final target = last(l);
        await tester.ensureVisible(target);
        await tester.pump();
        expect(target.hitTestable(), findsOneWidget, reason: label);
      });
    }
  }

  for (final reason in [
    LogAccessUnavailable.notPaired,
    LogAccessUnavailable.gameNotInstalled,
    LogAccessUnavailable.networkNotAllowed,
  ]) {
    testWidgets('long english ${reason.name} wraps on a narrow phone', (
      tester,
    ) async {
      // 實機直向 1080 寬、dpr 2.625 → 約 411 邏輯像素。
      await pump(
        tester,
        WaitingForCapture(neededPools: _pools, logAccessUnavailable: reason),
        locale: const Locale('en'),
        size: const Size(411, 800),
      );
      expect(tester.takeException(), isNull);
    });
  }

  const samsungHintReasons = [
    LogAccessUnavailable.wirelessDebuggingOff,
    LogAccessUnavailable.networkNotAllowed,
    LogAccessUnavailable.adbConnectFailed,
  ];

  for (final reason in samsungHintReasons) {
    testWidgets('samsung sees the auto blocker hint on ${reason.name}', (
      tester,
    ) async {
      final l = await pump(
        tester,
        WaitingForCapture(neededPools: _pools, logAccessUnavailable: reason),
        vendor: WirelessBlockerVendor.samsung,
      );
      expect(find.text(l.logSamsungAutoBlockerHint), findsOneWidget);
    });

    testWidgets(
      'samsung ${reason.name} fits a landscape phone without overflow',
      (tester) async {
        final l = await pump(
          tester,
          WaitingForCapture(neededPools: _pools, logAccessUnavailable: reason),
          vendor: WirelessBlockerVendor.samsung,
          size: _landscape,
        );
        expect(tester.takeException(), isNull);
        // 內文的主要按鈕要捲得到、點得到（動作列的取消固定在下方，不必驗）。
        final primary = find.widgetWithText(FilledButton, switch (reason) {
          LogAccessUnavailable.wirelessDebuggingOff =>
            l.actionOpenWirelessDebugging,
          LogAccessUnavailable.networkNotAllowed => l.actionRetry,
          _ => l.actionRepair,
        });
        await tester.ensureVisible(primary);
        await tester.pump();
        expect(primary.hitTestable(), findsOneWidget);
      },
    );
  }

  for (final (reason, text) in [
    (LogAccessUnavailable.noWifi, _noWifiText),
    (LogAccessUnavailable.unsupported, _unsupportedText),
  ]) {
    testWidgets('${reason.name} has no gap below its text', (tester) async {
      final l = await pump(
        tester,
        WaitingForCapture(neededPools: _pools, logAccessUnavailable: reason),
      );
      expect(
        tester.getRect(find.byType(AndroidLogWaitBody)).bottom,
        tester.getRect(find.text(text(l))).bottom,
      );
    });
  }

  for (final locale in [const Locale('en'), const Locale('de')]) {
    testWidgets(
      'samsung networkNotAllowed in ${locale.languageCode} shows a scrollbar in landscape',
      (tester) async {
        final l = await pump(
          tester,
          const WaitingForCapture(
            neededPools: _pools,
            logAccessUnavailable: LogAccessUnavailable.networkNotAllowed,
          ),
          locale: locale,
          vendor: WirelessBlockerVendor.samsung,
          size: _landscape,
        );
        expect(tester.takeException(), isNull);
        // 長語系加上三星提示時，橫向放不下重試按鈕；捲軸要常駐，看得出還能往下捲。
        final position = tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byType(Scrollbar),
                matching: find.byType(Scrollable),
              ),
            )
            .position;
        expect(position.maxScrollExtent, greaterThan(0));
        expect(find.text(l.actionRetry).hitTestable(), findsNothing);
        expect(
          tester.widget<Scrollbar>(find.byType(Scrollbar)).thumbVisibility,
          isTrue,
        );
        await tester.dragUntilVisible(
          find.text(l.actionRetry),
          find.byType(SingleChildScrollView),
          const Offset(0, -100),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.actionRetry).hitTestable(), findsOneWidget);
      },
    );
  }

  // 測試字型的拉丁字母比實際寬很多，德文在這裡會誤判成要捲；以 Roboto 實測各長語系直向都放得下。
  for (final locale in [const Locale('zh'), const Locale('en')]) {
    testWidgets(
      'portrait phone in ${locale.languageCode} fits without scrolling, so no scrollbar thumb',
      (tester) async {
        // 實機直向 1080×2400、dpr 2.625 → 約 411×914 邏輯像素。
        await pump(
          tester,
          const WaitingForCapture(
            neededPools: _pools,
            logAccessUnavailable: LogAccessUnavailable.networkNotAllowed,
          ),
          locale: locale,
          vendor: WirelessBlockerVendor.samsung,
          size: const Size(411, 914),
        );
        // 捲軸常駐只在放不下時畫 thumb；能捲的距離為 0 就不會出現。
        final position = tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byType(Scrollbar),
                matching: find.byType(Scrollable),
              ),
            )
            .position;
        expect(position.maxScrollExtent, 0);
      },
    );
  }

  for (final reason in [
    LogAccessUnavailable.noWifi,
    LogAccessUnavailable.notPaired,
  ]) {
    testWidgets(
      'samsung does not see the auto blocker hint on ${reason.name}',
      (tester) async {
        final l = await pump(
          tester,
          WaitingForCapture(neededPools: _pools, logAccessUnavailable: reason),
          vendor: WirelessBlockerVendor.samsung,
        );
        expect(find.text(l.logSamsungAutoBlockerHint), findsNothing);
      },
    );
  }

  testWidgets('other vendors do not see the auto blocker hint', (tester) async {
    final l = await pump(
      tester,
      const WaitingForCapture(
        neededPools: _pools,
        logAccessUnavailable: LogAccessUnavailable.networkNotAllowed,
      ),
    );
    expect(find.text(l.logSamsungAutoBlockerHint), findsNothing);
  });

  testWidgets('completed shows wireless left on hint', (tester) async {
    final l = await pump(
      tester,
      UpdateCompleted(
        totalNewRecords: 0,
        failedBanners: const [],
        updatedAt: DateTime.utc(2026),
        itemImagesDownloaded: 0,
        wirelessDebuggingLeftOn: true,
      ),
    );
    expect(find.text(l.progressWirelessLeftOnHint), findsOneWidget);
  });

  group('restore pending', () {
    const pending = WaitingForCapture(
      neededPools: _pools,
      obtainedPools: {'2001'},
      stopping: true,
      restorePending: true,
    );

    testWidgets('restore pending shows only the retry action', (tester) async {
      final l = await pump(tester, pending);
      expect(find.text(l.progressRestorePendingTitle), findsOneWidget);
      expect(find.text(l.progressRestorePendingBody), findsOneWidget);
      expect(find.text(l.progressRestoreRetryFailed), findsNothing);
      expect(find.text(l.actionClose), findsNothing);
      expect(find.text(l.actionCancel), findsNothing);
      expect(find.text(l.progressCaptureFinish), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
      );
      expect(icon.color, buildDarkTheme().gacha.stateDanger);
      await tester.tap(find.text(l.progressRestoreRetry));
      expect(repo.restoreRetries, 1);
    });

    testWidgets('retrying disables the retry action', (tester) async {
      final l = await pump(
        tester,
        const WaitingForCapture(
          neededPools: _pools,
          stopping: true,
          restorePending: true,
          restoreRetrying: true,
        ),
      );
      final button = find.ancestor(
        of: find.text(l.progressRestoreRetry),
        matching: find.bySubtype<ButtonStyleButton>(),
      );
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
    });

    /// 動作列上文字為 [text] 的按鈕。
    Finder button(String text) => find.ancestor(
      of: find.text(text),
      matching: find.bySubtype<ButtonStyleButton>(),
    );

    testWidgets('failed retry shows the hint with close and retry', (
      tester,
    ) async {
      final l = await pump(
        tester,
        const WaitingForCapture(
          neededPools: _pools,
          stopping: true,
          restorePending: true,
          restoreRetryFailed: true,
        ),
      );
      expect(find.text(l.progressRestoreRetryFailed), findsOneWidget);
      final retry = button(l.progressRestoreRetry);
      final close = button(l.actionClose);
      expect(tester.widget<ButtonStyleButton>(retry).onPressed, isNotNull);
      expect(tester.widget<ButtonStyleButton>(close).onPressed, isNotNull);
      expect(
        tester.getTopLeft(close).dx,
        lessThan(tester.getTopLeft(retry).dx),
      );
      await tester.tap(close);
      expect(repo.restoreCloses, 1);
    });

    testWidgets('retrying after a failure disables close and retry', (
      tester,
    ) async {
      final l = await pump(
        tester,
        const WaitingForCapture(
          neededPools: _pools,
          stopping: true,
          restorePending: true,
          restoreRetrying: true,
          restoreRetryFailed: true,
        ),
      );
      final retry = button(l.progressRestoreRetry);
      final close = button(l.actionClose);
      expect(tester.widget<ButtonStyleButton>(retry).onPressed, isNull);
      expect(tester.widget<ButtonStyleButton>(close).onPressed, isNull);
      expect(find.text(l.progressRestoreRetryFailed), findsNothing);
    });

    for (final (viewName, size) in [
      ('a portrait phone', _portrait),
      ('a landscape phone', _landscape),
      ('a desktop window', _desktop),
    ]) {
      for (final locale in const [Locale('zh', 'Hant'), Locale('de')]) {
        testWidgets(
          'restore pending fits $viewName in $locale without overflow',
          (tester) async {
            final l = await pump(
              tester,
              const WaitingForCapture(
                neededPools: _pools,
                stopping: true,
                restorePending: true,
                restoreRetryFailed: true,
              ),
              size: size,
              locale: locale,
            );
            expect(tester.takeException(), isNull);
            expect(
              find.text(l.progressRestoreRetry).hitTestable(),
              findsOneWidget,
            );
            expect(find.text(l.actionClose).hitTestable(), findsOneWidget);
            await tester.ensureVisible(find.text(l.progressRestoreRetryFailed));
            await tester.pump();
            expect(
              find.text(l.progressRestoreRetryFailed).hitTestable(),
              findsOneWidget,
            );
          },
        );
      }
    }
  });
}

/// 判斷讀取方式時內文唯一的元素：進度條（標題與動作列不在捲動區內，不算）。
Finder _checkingLast(AppLocalizations l) => find.descendant(
  of: find.byType(AndroidLogWaitBody),
  matching: find.byType(LinearProgressIndicator),
);

/// 連線中斷（沒有遊戲套件）時最後一個元素：連線中斷警告。
Finder _connectionLostLast(AppLocalizations l) =>
    find.text(l.progressLogConnectionLost);

/// 等待畫面最後一個元素：「開啟白銀之城」。
Finder _openGameLast(AppLocalizations l) => find.text(l.actionOpenGame);

/// 找不到遊戲時最後一個元素：「前往 Google Play」。
Finder _storeLast(AppLocalizations l) => find.text(l.updateOpenPlayStore);

/// 尚未配對時最後一個元素：「設定自動擷取」。
Finder _setupLast(AppLocalizations l) => find.text(l.actionSetupLogAccess);

/// 無線偵錯關閉時最後一個元素：「前往無線偵錯」。
Finder _wirelessLast(AppLocalizations l) =>
    find.text(l.actionOpenWirelessDebugging);

/// 遊戲內提示詢問時最後一個元素：「略過」。
Finder _overlaySkipLast(AppLocalizations l) => find.text(l.overlayPromptSkip);

/// 沒有 Wi‑Fi 時的說明文字。
String _noWifiText(AppLocalizations l) => l.logUnavailableNoWifi;

/// 不支援時的說明文字。
String _unsupportedText(AppLocalizations l) => l.logUnavailableUnsupported;
