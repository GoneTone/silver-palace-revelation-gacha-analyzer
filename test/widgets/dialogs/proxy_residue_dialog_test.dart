import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/root_shell.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/proxy_residue_dialog.dart';

/// 待還原的假標記。
const _residue = ProxyResidue(port: 40123, original: null);

/// resolve 一律丟例外的 resolver 替身。
class _ThrowingResolver extends LogAccessResolver {
  /// 建立替身；父類別的依賴都不會被用到。
  _ThrowingResolver()
    : super(
        platform: LogAccessPlatform(),
        root: RootShell(),
        keyStore: AdbKeyStore(),
        makeConnector: (_) => throw UnimplementedError(),
      );

  @override
  Future<LogAccessOutcome> resolve({
    LogAccessMethod? preferred,
    bool forceDisableAfterUse = false,
    Future<void>? abort,
    bool requireGame = true,
  }) async => throw StateError('resolve failed');
}

/// 回傳固定 [LogAccessReady] 的 resolver 替身。
class _ReadyResolver extends _ThrowingResolver {
  /// 建立替身，每次 resolve 都回 [ready]。
  _ReadyResolver(this.ready);

  /// resolve 的結果。
  final LogAccessReady ready;

  @override
  Future<LogAccessOutcome> resolve({
    LogAccessMethod? preferred,
    bool forceDisableAfterUse = false,
    Future<void>? abort,
    bool requireGame = true,
  }) async => ready;
}

/// 用 [restorer] 取代 shell 還原，開啟對話框。
Future<void> _open(
  WidgetTester tester,
  Future<bool> Function(ProxyResidue)? restorer, {
  List<Override> overrides = const [],
  Size size = const Size(360, 640),
  Locale locale = const Locale('zh'),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (restorer != null)
          proxyResidueRestorerProvider.overrideWithValue(restorer),
        ...overrides,
      ],
      child: MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showProxyResidueDialog(context, _residue),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('restore uses a shell and closes on success', (tester) async {
    final gate = Completer<bool>();
    ProxyResidue? received;
    await _open(tester, (r) {
      received = r;
      return gate.future;
    });
    await tester.tap(find.text('還原'));
    await tester.pump();
    expect(received, _residue);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(AppDialogCloseButton), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('上次擷取沒有正常結束'), findsOneWidget);

    gate.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('上次擷取沒有正常結束'), findsNothing);
  });

  testWidgets('failed restore shows the hint with retry and close', (
    tester,
  ) async {
    var ok = false;
    await _open(tester, (_) async => ok);
    await tester.tap(find.text('還原'));
    await tester.pumpAndSettle();
    expect(find.textContaining('無法還原'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
    expect(find.text('關閉'), findsOneWidget);

    ok = true;
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.text('上次擷取沒有正常結束'), findsNothing);
  });

  testWidgets('a throwing restore ends in the failed state', (tester) async {
    await _open(
      tester,
      null,
      overrides: [
        logAccessResolverProvider.overrideWithValue(_ThrowingResolver()),
      ],
    );
    await tester.tap(find.text('還原'));
    await tester.pumpAndSettle();
    expect(find.textContaining('無法還原'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
    expect(find.text('關閉'), findsOneWidget);
  });

  testWidgets('a release that never completes still closes on success', (
    tester,
  ) async {
    var proxy = '127.0.0.1:${_residue.port}';
    final ready = LogAccessReady(
      exec: (command) async {
        if (command == getProxyCommand) return utf8.encode(proxy);
        proxy = 'null';
        return Uint8List(0);
      },
      method: LogAccessMethod.wirelessDebugging,
      // 斷線中的無線偵錯：中斷連線永遠等不到回應。
      release: () => Completer<bool>().future,
    );
    await _open(
      tester,
      null,
      overrides: [
        logAccessResolverProvider.overrideWithValue(_ReadyResolver(ready)),
      ],
    );
    await tester.tap(find.text('還原'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(proxy, 'null');
    expect(find.text('上次擷取沒有正常結束'), findsNothing);
  });

  testWidgets('later keeps the marker', (tester) async {
    await ProxyResidueStore.save(_residue);
    var called = false;
    // 還原成功會清標記（同真正的還原函式），所以標記還在才代表沒有還原。
    await _open(tester, (_) async {
      called = true;
      await ProxyResidueStore.clear();
      return true;
    });
    await tester.tap(find.text('稍後'));
    await tester.pumpAndSettle();
    expect(find.text('上次擷取沒有正常結束'), findsNothing);
    expect(called, isFalse);
    expect(await ProxyResidueStore.load(), isNotNull);
  });

  testWidgets('a double tap on restore runs one restore', (tester) async {
    var calls = 0;
    final gate = Completer<bool>();
    await _open(tester, (_) {
      calls++;
      return gate.future;
    });
    final restore = find.byType(FilledButton);
    await tester.tap(restore);
    await tester.tap(restore);
    await tester.pump();
    expect(calls, 1);
    gate.complete(true);
    await tester.pumpAndSettle();
  });

  for (final (name, size) in [
    ('portrait phone', const Size(360, 640)),
    ('landscape phone', const Size(873, 393)),
    ('desktop', const Size(1280, 800)),
  ]) {
    for (final locale in const [Locale('zh'), Locale('de')]) {
      testWidgets('$name $locale fits without overflow in every state', (
        tester,
      ) async {
        await _open(tester, (_) async => false, size: size, locale: locale);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final dialog = tester.getRect(find.byType(AlertDialog));
        expect(dialog.bottom, lessThanOrEqualTo(size.height));
        expect(dialog.right, lessThanOrEqualTo(size.width));
      });
    }
  }
}
