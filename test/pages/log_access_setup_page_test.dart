import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/log_access_setup_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/wireless_blocker_vendor.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/adb_pairing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';

/// 固定階段、記錄呼叫的控制器替身。
class _Ctl extends AdbPairingController {
  _Ctl(this.initial);

  final AdbPairingState initial;
  final calls = <String>[];

  @override
  AdbPairingState build() => initial;
  @override
  Future<void> startSetup() async => calls.add('startSetup');
  @override
  Future<void> refresh() async => calls.add('refresh');
  @override
  Future<void> openWirelessDebugging() async => calls.add('openWireless');
  @override
  Future<void> requestNotifications() async =>
      calls.add('requestNotifications');
  @override
  Future<void> retryGrant() async => calls.add('retryGrant');
  @override
  Future<void> openOverlaySettings() async => calls.add('openOverlay');

  @override
  Future<void> skipOverlay() async => calls.add('skipOverlay');
  @override
  void skipGrant() => state = state.copyWith(phase: PairingPhase.doneManual);

  /// 測試直接切換階段。
  void go(PairingPhase p) => state = state.copyWith(phase: p);
}

/// 記錄 update 呼叫的 repository 替身。
class _Repo extends GachaRepository {
  /// 每次 [update] 帶入的 `afterPairing`。
  final updates = <bool>[];

  @override
  GachaState build() => const GachaState(isBootstrapping: false);
  @override
  Future<void> update({bool afterPairing = false}) async =>
      updates.add(afterPairing);
}

/// 記錄跳轉的平台替身。
class _Platform extends LogAccessPlatform {
  final calls = <String>[];

  @override
  Future<void> openDeviceInfoSettings() async => calls.add('about');
  @override
  Future<void> openAppNotificationSettings() async => calls.add('notif');
  @override
  Future<void> openDeveloperOptions() async => calls.add('dev');
  @override
  Future<void> openWirelessDebugging() async => calls.add('wireless');
}

void main() {
  late _Ctl ctl;
  late _Repo repo;
  late _Platform platform;

  Future<AppLocalizations> pump(
    WidgetTester tester,
    AdbPairingState initial, {
    WirelessBlockerVendor? vendor,
    Locale locale = const Locale('zh'),
  }) async {
    ctl = _Ctl(initial);
    repo = _Repo();
    platform = _Platform();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adbPairingProvider.overrideWith(() => ctl),
          gachaRepositoryProvider.overrideWith(() => repo),
          logAccessPlatformProvider.overrideWithValue(platform),
          wirelessBlockerVendorProvider.overrideWith((ref) async => vendor),
        ],
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => openLogAccessSetup(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(
      tester.element(find.byType(LogAccessSetupPage)),
    )!;
  }

  testWidgets('disclosure shows what the app does and starts setup', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.disclosure),
    );
    expect(find.text(l.setupWhatBody), findsOneWidget);
    await tester.tap(find.text(l.setupStart));
    expect(ctl.calls, contains('startSetup'));
  });

  testWidgets('dev options step opens the about page', (tester) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.needDevOptions),
    );
    expect(find.text(l.setupStepDevOptionsBody), findsOneWidget);
    expect(find.text(l.setupStepPairBody), findsNothing);
    await tester.tap(find.text(l.setupOpenAbout));
    expect(platform.calls, ['about']);
  });

  testWidgets('dev options switch hint shows only when still undetected', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.needDevOptions),
    );
    expect(find.text(l.setupDevOptionsUndetected), findsNothing);
    expect(find.text(l.setupOpenDeveloperOptions), findsNothing);

    ctl.state = const AdbPairingState(
      PairingPhase.needDevOptions,
      devOptionsUndetected: true,
    );
    await tester.pump();
    expect(find.text(l.setupDevOptionsUndetected), findsOneWidget);
    await tester.tap(find.text(l.setupOpenDeveloperOptions));
    expect(platform.calls, ['dev']);
  });

  testWidgets('notifications step asks, then offers settings when denied', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.needNotifications),
    );
    expect(find.text(l.setupStepDevOptionsDone), findsOneWidget);
    await tester.tap(find.text(l.setupAllowNotifications));
    expect(ctl.calls, contains('requestNotifications'));

    ctl.state = const AdbPairingState(
      PairingPhase.needNotifications,
      notificationsDenied: true,
    );
    await tester.pump();
    await tester.tap(find.text(l.setupOpenNotificationSettings));
    expect(platform.calls, ['notif']);
  });

  group('overlay step', () {
    testWidgets('overlay step shows body and both buttons', (tester) async {
      final l = await pump(
        tester,
        const AdbPairingState(
          PairingPhase.needOverlay,
          overlay: OverlayPermission.denied,
        ),
      );
      expect(find.text(l.setupStepOverlay), findsOneWidget);
      expect(find.text(l.overlayPromptBody), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, l.overlayPromptOpenSettings),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, l.overlayPromptSkip),
        findsOneWidget,
      );
      expect(find.text(l.setupStepPair(4)), findsOneWidget);
      expect(find.text(l.setupStepPairBody), findsNothing);
      await tester.tap(find.text(l.overlayPromptOpenSettings));
      await tester.tap(find.text(l.overlayPromptSkip));
      expect(ctl.calls, ['openOverlay', 'skipOverlay']);
    });

    testWidgets('asked but still off shows the neutral off title', (
      tester,
    ) async {
      final l = await pump(
        tester,
        const AdbPairingState(
          PairingPhase.ready,
          overlay: OverlayPermission.denied,
        ),
      );
      expect(find.text(l.setupStepOverlayOff), findsOneWidget);
      expect(find.text(l.overlayPromptBody), findsNothing);
      expect(find.text(l.setupStepPair(4)), findsOneWidget);
    });

    testWidgets('granted overlay step shows the done title', (tester) async {
      final l = await pump(
        tester,
        const AdbPairingState(
          PairingPhase.ready,
          overlay: OverlayPermission.granted,
        ),
      );
      expect(find.text(l.setupStepOverlayDone), findsOneWidget);
    });

    testWidgets('unsupported hides the overlay step', (tester) async {
      final l = await pump(
        tester,
        const AdbPairingState(
          PairingPhase.ready,
          overlay: OverlayPermission.unsupported,
        ),
      );
      expect(find.text(l.setupStepOverlay), findsNothing);
      expect(find.text(l.setupStepOverlayDone), findsNothing);
      expect(find.text(l.setupStepOverlayOff), findsNothing);
      expect(find.text(l.setupStepPair(3)), findsOneWidget);
    });

    for (final (name, size) in [
      ('360x640', const Size(360, 640)),
      ('873x393', const Size(873, 393)),
    ]) {
      testWidgets('overlay step fits $name in de', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final l = await pump(
          tester,
          const AdbPairingState(
            PairingPhase.needOverlay,
            overlay: OverlayPermission.denied,
          ),
          locale: const Locale('de'),
        );
        expect(tester.takeException(), isNull);
        final skip = find.text(l.overlayPromptSkip);
        await tester.scrollUntilVisible(skip, 100);
        expect(tester.getRect(skip).right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('ready step opens wireless debugging', (tester) async {
    final l = await pump(tester, const AdbPairingState(PairingPhase.ready));
    await tester.tap(find.text(l.actionOpenWirelessDebugging));
    expect(ctl.calls, contains('openWireless'));
  });

  testWidgets('no wifi explains why and disables the pair button', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.ready, noWifi: true),
      vendor: WirelessBlockerVendor.samsung,
    );
    expect(find.text(l.setupNoWifi), findsOneWidget);
    expect(find.text(l.setupSamsungAutoBlockerHint), findsNothing);
    final button = find.widgetWithText(
      FilledButton,
      l.actionOpenWirelessDebugging,
    );
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(button);
    expect(ctl.calls, isNot(contains('openWireless')));

    ctl.state = const AdbPairingState(PairingPhase.ready);
    await tester.pump();
    expect(find.text(l.setupNoWifi), findsNothing);
    expect(find.text(l.setupSamsungAutoBlockerHint), findsOneWidget);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  for (final (name, size) in [
    ('portrait', const Size(412, 915)),
    ('landscape', const Size(915, 412)),
  ]) {
    testWidgets('no wifi hint and disabled button fit a $name phone', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final l = await pump(
        tester,
        const AdbPairingState(PairingPhase.ready, noWifi: true),
      );
      expect(tester.takeException(), isNull);
      final button = find.widgetWithText(
        FilledButton,
        l.actionOpenWirelessDebugging,
      );
      await tester.scrollUntilVisible(button, 100);
      expect(find.text(l.setupNoWifi), findsOneWidget);
      expect(tester.getRect(button).right, lessThanOrEqualTo(size.width));
    });
  }

  testWidgets('waiting step explains the notification input', (tester) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.waitingCode),
    );
    expect(find.text(l.setupWaitingCode), findsOneWidget);
    expect(find.text(l.setupOpenWirelessAgain), findsOneWidget);
  });

  testWidgets('samsung sees the auto blocker hint while ready and waiting', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.ready),
      vendor: WirelessBlockerVendor.samsung,
    );
    expect(find.text(l.setupSamsungAutoBlockerHint), findsOneWidget);
    ctl.go(PairingPhase.waitingCode);
    await tester.pump();
    expect(find.text(l.setupSamsungAutoBlockerHint), findsOneWidget);
  });

  testWidgets('other vendors do not see the auto blocker hint', (tester) async {
    final l = await pump(tester, const AdbPairingState(PairingPhase.ready));
    expect(find.text(l.setupSamsungAutoBlockerHint), findsNothing);
  });

  testWidgets('auto blocker hint is hidden while pairing', (tester) async {
    // 配對中的進度條會一直動，pumpAndSettle 等不到；先停在等待配對碼再切過去。
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.waitingCode),
      vendor: WirelessBlockerVendor.samsung,
    );
    ctl.go(PairingPhase.pairing);
    await tester.pump();
    expect(find.text(l.setupSamsungAutoBlockerHint), findsNothing);
  });

  testWidgets('grant failed offers retry and skip', (tester) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.grantFailed),
    );
    expect(find.text(l.setupGrantHowBody), findsOneWidget);
    await tester.tap(find.text(l.setupRetry));
    expect(ctl.calls, contains('retryGrant'));
    await tester.tap(find.text(l.setupOpenDeveloperOptions));
    expect(platform.calls, ['dev']);
  });

  testWidgets('connect failed offers wireless debugging and retry', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.connectFailed),
    );
    expect(find.text(l.setupConnectFailedTitle), findsOneWidget);
    expect(find.text(l.setupConnectFailedHowBody), findsOneWidget);
    expect(find.text(l.setupSkipGrant), findsNothing);
    await tester.tap(find.text(l.actionOpenWirelessDebugging));
    expect(platform.calls, ['wireless']);
    await tester.tap(find.text(l.setupRetry));
    expect(ctl.calls, contains('retryGrant'));
  });

  testWidgets('done pops and starts an update after pairing', (tester) async {
    final l = await pump(tester, const AdbPairingState(PairingPhase.ready));
    ctl.go(PairingPhase.done);
    await tester.pump();
    expect(find.text(l.setupDoneTitle), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.byType(LogAccessSetupPage), findsNothing);
    expect(repo.updates, [true]);
  });

  testWidgets('going back before the delay still updates once', (tester) async {
    await pump(tester, const AdbPairingState(PairingPhase.ready));
    ctl.go(PairingPhase.done);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('open'), findsOneWidget);
    expect(repo.updates, [true]);
  });

  testWidgets('keeps wireless debugging on when it was on before setup', (
    tester,
  ) async {
    await pump(tester, const AdbPairingState(PairingPhase.ready));
    ctl
      ..wirelessWasOnAtStart = true
      ..go(PairingPhase.done);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(repo.updates, [false]);
  });

  testWidgets('skipping the grant also returns and updates', (tester) async {
    final l = await pump(
      tester,
      const AdbPairingState(PairingPhase.grantFailed),
    );
    await tester.tap(find.text(l.setupSkipGrant));
    await tester.pump();
    expect(find.text(l.setupDoneManualBody), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.byType(LogAccessSetupPage), findsNothing);
    expect(repo.updates, [true]);
  });

  testWidgets('resuming the app refreshes the steps', (tester) async {
    await pump(tester, const AdbPairingState(PairingPhase.waitingCode));
    ctl.calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(ctl.calls, contains('refresh'));
  });
}
