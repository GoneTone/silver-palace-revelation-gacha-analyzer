import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:silver_palace_revelation_gacha_analyzer/app_info.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/log_access_setup_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/pages/settings_page.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_method.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/adb_pairing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/log_access_section.dart';

/// 空 [GachaCapture] 替身。
class _NullCapture implements GachaCapture {
  @override
  CaptureSession start() =>
      CaptureSession(credentials: const Stream.empty(), stop: () async {});
}

/// 背景收尾由測試決定何時做完的 [GachaRepository] 替身。
class _TeardownRepo extends GachaRepository {
  /// 非 null 時 [waitAndroidTeardown] 等它完成。
  static Completer<void>? gate;

  @override
  Future<void> waitAndroidTeardown() async => gate?.future;
}

/// 記錄「前往無線偵錯」被呼叫次數的 [LogAccessPlatform] 替身。
class _FakePlatform extends LogAccessPlatform {
  /// [openWirelessDebugging] 被呼叫的次數。
  int opens = 0;

  /// [overlayPermission] 回傳的狀態。
  OverlayPermission overlay = OverlayPermission.unsupported;

  /// [openOverlaySettings] 被呼叫的次數。
  int overlayOpens = 0;

  @override
  Future<void> openWirelessDebugging() async => opens++;

  /// [overlayPermission] 被呼叫的次數。
  int overlayQueries = 0;

  /// 非 null 時下一次 [overlayPermission] 等它完成才回應（回應的是呼叫當下的 [overlay]）。
  Completer<void>? nextOverlayGate;

  /// [openOverlaySettings] 是否找得到設定頁。
  bool overlayOpenOk = true;

  @override
  Future<OverlayPermission> overlayPermission() async {
    overlayQueries++;
    final value = overlay;
    final gate = nextOverlayGate;
    nextOverlayGate = null;
    await gate?.future;
    return value;
  }

  @override
  Future<bool> openOverlaySettings() async {
    overlayOpens++;
    return overlayOpenOk;
  }
}

void main() {
  late Directory tempDir;
  late _FakePlatform platform;
  late int unpairs;
  late bool unpairReachable;
  Completer<void>? unpairGate;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('settings_log_access_');
    unpairs = 0;
    unpairReachable = true;
    unpairGate = null;
    _TeardownRepo.gate = null;
    platform = _FakePlatform();
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<(ProviderContainer, AppLocalizations)> pump(
    WidgetTester tester, {
    bool android = true,
    LogAccessMethod? method,
    bool paired = true,
    bool canToggle = true,
    Locale locale = const Locale('zh'),
    Size size = const Size(1000, 4000),
  }) async {
    late ProviderContainer container;
    await tester.runAsync(() async {
      container = ProviderContainer(
        overrides: [
          gachaRepositoryProvider.overrideWith(_TeardownRepo.new),
          isAndroidProvider.overrideWithValue(android),
          logAccessPlatformProvider.overrideWithValue(platform),
          wirelessPairingStatusProvider.overrideWith(
            (ref) async => (paired: paired, canToggle: canToggle),
          ),
          unpairWirelessDebuggingProvider.overrideWithValue(() async {
            unpairs++;
            await unpairGate?.future;
            await container
                .read(settingsProvider.notifier)
                .setLogAccessMethod(null);
            return unpairReachable;
          }),
          gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
          gachaCaptureProvider.overrideWithValue(_NullCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
          itemImageIndexStorageProvider.overrideWithValue(
            ItemImageIndexStorage(tempDir),
          ),
          itemImageCacheDirProvider.overrideWithValue(tempDir),
          appVersionProvider.overrideWithValue('0.0.0-test'),
        ],
      );
      await container.read(settingsProvider.notifier).waitForLoad();
      await container
          .read(settingsProvider.notifier)
          .setLogAccessMethod(method);
      await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();
    });
    addTearDown(container.dispose);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          theme: buildDarkTheme(),
          home: const Scaffold(body: SettingsPage()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return (
      container,
      AppLocalizations.of(tester.element(find.byType(SettingsPage)))!,
    );
  }

  testWidgets('android shows log access section', (tester) async {
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
    );
    expect(find.text(l.settingsLogAccess), findsOneWidget);
    expect(find.text(l.logAccessMethodWireless), findsOneWidget);
    expect(find.text(l.settingsPaired), findsOneWidget);
  });

  testWidgets('values are aligned to the end of the row', (tester) async {
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
    );
    final sectionRight = tester.getTopRight(find.byType(LogAccessSection)).dx;
    for (final value in [l.logAccessMethodWireless, l.settingsPaired]) {
      expect(
        tester.getTopRight(find.text(value)).dx,
        moreOrLessEquals(sectionRight, epsilon: 1),
      );
    }
  });

  testWidgets('windows hides log access section', (tester) async {
    final (_, l) = await pump(tester, android: false);
    expect(find.text(l.settingsLogAccess), findsNothing);
  });

  testWidgets('android shows the capture section without a feature gate', (
    tester,
  ) async {
    final (_, l) = await pump(tester, paired: false);
    expect(find.byType(LogAccessSection), findsOneWidget);
    expect(find.text(l.settingsLogAccess), findsOneWidget);
  });

  testWidgets('section title and method row use the capture wording', (
    tester,
  ) async {
    final (_, l) = await pump(tester, paired: false);
    expect(l.settingsLogAccess, '自動擷取');
    expect(l.settingsLogAccessMethod, '擷取方式');
    expect(find.text('自動擷取'), findsOneWidget);
    expect(find.text('擷取方式'), findsOneWidget);
  });

  testWidgets('not set up offers setup', (tester) async {
    final (_, l) = await pump(tester, paired: false);
    expect(find.text(l.logAccessMethodNone), findsOneWidget);
    await tester.tap(
      find.widgetWithText(OutlinedButton, l.settingsSetupLogAccess),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LogAccessSetupPage), findsOneWidget);
  });

  testWidgets('wireless method without a key counts as not set up', (
    tester,
  ) async {
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
      paired: false,
    );
    expect(find.text(l.logAccessMethodNone), findsOneWidget);
  });

  testWidgets('root shows the method without pairing rows', (tester) async {
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.root,
      paired: false,
    );
    expect(find.text(l.logAccessMethodRoot), findsOneWidget);
    expect(find.text(l.settingsPairingStatus), findsNothing);
  });

  testWidgets('manual-toggle mode shows the badge and retry grant', (
    tester,
  ) async {
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
      canToggle: false,
    );
    expect(find.text(l.settingsPairedManual), findsOneWidget);
    await tester.tap(find.text(l.settingsRetryGrant));
    await tester.pumpAndSettle();
    expect(find.byType(LogAccessSetupPage), findsOneWidget);
  });

  testWidgets('unpair asks first, then removes and clears the method', (
    tester,
  ) async {
    final (container, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
    );
    await tester.tap(find.text(l.settingsUnpair));
    await tester.pumpAndSettle();
    expect(find.text(l.settingsUnpairConfirmTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, l.settingsUnpair));
    await tester.pumpAndSettle();
    expect(unpairs, 1);
    expect(container.read(settingsProvider).logAccessMethod, isNull);
    expect(find.text(l.settingsUnpairDone), findsOneWidget);
    expect(
      find.text(
        '${l.settingsUnpairDoneBody}\n\n'
        '${l.settingsUnpairLeftover(AdbKeyStore.keyName)}',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(FilledButton, l.actionOpenWirelessDebugging),
    );
    await tester.pumpAndSettle();
    expect(platform.opens, 1);
    expect(find.text(l.settingsUnpairDone), findsNothing);
  });

  testWidgets('unpair when unreachable shows the system settings hint', (
    tester,
  ) async {
    unpairReachable = false;
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
    );
    await tester.tap(find.text(l.settingsUnpair));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l.settingsUnpair));
    await tester.pumpAndSettle();
    expect(find.text(l.settingsUnpairUnreachableTitle), findsOneWidget);
    expect(
      find.textContaining(l.settingsUnpairUnreachableRevokeHint),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, l.actionClose));
    await tester.pumpAndSettle();
    expect(platform.opens, 0);
    expect(find.text(l.settingsUnpairUnreachableTitle), findsNothing);
  });

  testWidgets('unpair waits for a pending android teardown', (tester) async {
    // 取消後背景的 release 還沒做完時解除配對，release 可能關掉解除配對要用的無線偵錯。
    final gate = _TeardownRepo.gate = Completer<void>();
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
    );
    await tester.tap(find.text(l.settingsUnpair));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l.settingsUnpair));
    await tester.pump();
    await tester.pump();
    expect(unpairs, 0);
    expect(
      find.descendant(
        of: find.byType(LogAccessSection),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    gate.complete();
    await tester.pumpAndSettle();
    expect(unpairs, 1);
  });

  testWidgets('setup waits for a pending android teardown', (tester) async {
    final gate = _TeardownRepo.gate = Completer<void>();
    final (_, l) = await pump(tester, paired: false);
    final setup = find.widgetWithText(OutlinedButton, l.settingsSetupLogAccess);
    await tester.tap(setup);
    await tester.pump();
    // 等待期間重複點擊不能疊開好幾個設定頁。
    await tester.tap(setup);
    await tester.pump();
    expect(find.byType(LogAccessSetupPage), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(
      find.byType(LogAccessSetupPage, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('unpair shows progress and cannot be started twice', (
    tester,
  ) async {
    unpairGate = Completer<void>();
    final (_, l) = await pump(
      tester,
      method: LogAccessMethod.wirelessDebugging,
    );
    await tester.tap(find.text(l.settingsUnpair));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l.settingsUnpair));
    await tester.pump();
    await tester.pump();
    final section = find.byType(LogAccessSection);
    expect(
      find.descendant(
        of: section,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, l.settingsUnpair),
    );
    expect(button.onPressed, isNull);
    unpairGate!.complete();
    await tester.pumpAndSettle();
    expect(unpairs, 1);
  });

  group('overlay row', () {
    Finder overlayButton(AppLocalizations l) =>
        find.widgetWithText(OutlinedButton, l.overlayPromptTitle);

    testWidgets('overlay row shows on in success color', (tester) async {
      platform.overlay = OverlayPermission.granted;
      final (_, l) = await pump(tester, paired: false);
      final text = tester.widget<Text>(find.text(l.settingsOverlayOn));
      expect(find.text(l.settingsOverlay), findsOneWidget);
      expect(
        text.style?.color,
        Theme.of(
          tester.element(find.byType(LogAccessSection)),
        ).gacha.stateSuccess,
      );
      expect(overlayButton(l), findsNothing);
    });

    for (final (name, paired, button) in [
      ('unpair', true, (AppLocalizations l) => l.settingsUnpair),
      ('setup', false, (AppLocalizations l) => l.settingsSetupLogAccess),
    ]) {
      testWidgets('$name button has equal space above and below', (
        tester,
      ) async {
        platform.overlay = OverlayPermission.granted;
        final (_, l) = await pump(tester, paired: paired);
        final rect = tester.getRect(
          find.widgetWithText(OutlinedButton, button(l)),
        );
        final above = paired ? l.settingsPaired : l.logAccessMethodNone;
        final gapAbove = rect.top - tester.getBottomLeft(find.text(above)).dy;
        final gapBelow =
            tester.getTopLeft(find.text(l.settingsOverlay)).dy - rect.bottom;
        expect(gapBelow, moreOrLessEquals(gapAbove, epsilon: 0.5));
      });
    }

    testWidgets('overlay row shows off with an open button', (tester) async {
      platform.overlay = OverlayPermission.denied;
      final (_, l) = await pump(tester, method: LogAccessMethod.root);
      final text = tester.widget<Text>(find.text(l.settingsOverlayOff));
      expect(
        text.style?.color,
        Theme.of(
          tester.element(find.byType(LogAccessSection)),
        ).gacha.stateWarning,
      );
      await tester.tap(overlayButton(l));
      await tester.pump();
      expect(platform.overlayOpens, 1);
    });

    testWidgets('overlay row refreshes on resume', (tester) async {
      platform.overlay = OverlayPermission.denied;
      final (_, l) = await pump(tester);
      await tester.tap(overlayButton(l));
      await tester.pump();
      platform.overlay = OverlayPermission.granted;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
      expect(find.text(l.settingsOverlayOn), findsOneWidget);
      expect(overlayButton(l), findsNothing);
    });

    /// 模擬從系統設定回到本 App。
    Future<void> resume(WidgetTester tester) async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a double tap opens the settings once', (tester) async {
      platform.overlay = OverlayPermission.denied;
      final (_, l) = await pump(tester);
      await tester.tap(overlayButton(l));
      await tester.pump();
      await tester.tap(overlayButton(l));
      await tester.pump();
      expect(platform.overlayOpens, 1);
    });

    testWidgets('a failed open logs no result and can be tried again', (
      tester,
    ) async {
      final lines = <String>[];
      final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
      addTearDown(sub.cancel);
      platform
        ..overlay = OverlayPermission.denied
        ..overlayOpenOk = false;
      final (_, l) = await pump(tester);
      await tester.tap(overlayButton(l));
      await tester.pump();
      await resume(tester);
      expect(lines.where((m) => m.contains('source=settings')), isEmpty);
      await tester.tap(overlayButton(l));
      await tester.pump();
      expect(platform.overlayOpens, 2);
    });

    testWidgets('a stale query answer does not overwrite a newer one', (
      tester,
    ) async {
      platform
        ..overlay = OverlayPermission.denied
        ..nextOverlayGate = Completer<void>();
      final gate = platform.nextOverlayGate!;
      final (_, l) = await pump(tester);
      platform.overlay = OverlayPermission.granted;
      await resume(tester);
      expect(find.text(l.settingsOverlayOn), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text(l.settingsOverlayOn), findsOneWidget);
    });

    testWidgets('logs the permission once after returning from settings', (
      tester,
    ) async {
      final lines = <String>[];
      final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
      addTearDown(sub.cancel);
      bool isResult(String m) => m.contains('source=settings');

      platform.overlay = OverlayPermission.denied;
      final (_, l) = await pump(tester);
      await resume(tester);
      expect(lines.where(isResult), isEmpty);
      await tester.tap(overlayButton(l));
      await tester.pump();
      platform.overlay = OverlayPermission.granted;
      await resume(tester);
      expect(lines.where(isResult), [
        'overlay permission after settings granted=true source=settings',
      ]);
      await resume(tester);
      expect(lines.where(isResult), hasLength(1));
    });

    testWidgets('overlay row is hidden when unsupported', (tester) async {
      final (_, l) = await pump(tester);
      expect(platform.overlayQueries, greaterThan(0));
      expect(find.text(l.settingsOverlay), findsNothing);
      expect(overlayButton(l), findsNothing);
    });

    for (final size in [const Size(360, 640), const Size(873, 393)]) {
      testWidgets('overlay row fits $size', (tester) async {
        platform.overlay = OverlayPermission.denied;
        final (_, l) = await pump(
          tester,
          locale: const Locale('de'),
          size: size,
        );
        await tester.scrollUntilVisible(overlayButton(l), 200);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
