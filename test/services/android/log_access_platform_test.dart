import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(LogAccessPlatform.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  /// 讓 Kotlin 端以 [handler] 回應。
  void respond(Object? Function(MethodCall call) handler) {
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return handler(call);
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('discoverAdbConnectPorts maps the port list', () async {
    respond((_) => [37155, 44091]);
    expect(await LogAccessPlatform().discoverAdbConnectPorts(), [37155, 44091]);
    expect(calls.single.method, 'discoverAdbConnectPorts');
  });

  test('discoverAdbConnectPorts tolerates platform errors', () async {
    respond((_) => throw PlatformException(code: 'nsd'));
    expect(await LogAccessPlatform().discoverAdbConnectPorts(), isEmpty);
  });

  test('setAdbWifiEnabled passes the flag and maps the result', () async {
    respond((_) => true);
    expect(await LogAccessPlatform().setAdbWifiEnabled(true), isTrue);
    expect(calls.single.arguments, {'enabled': true});
  });

  test('setAdbWifiEnabled is false on platform error', () async {
    respond((_) => throw PlatformException(code: 'security'));
    expect(await LogAccessPlatform().setAdbWifiEnabled(true), isFalse);
  });

  test('installedGamePackages filters, sorts and sends the prefix', () async {
    respond(
      (_) => [
        'com.elementagames.silverpalace.zz',
        'com.elementagames.other',
        'com.elementagames.silverpalace.google',
      ],
    );
    expect(await LogAccessPlatform().installedGamePackages(), [
      'com.elementagames.silverpalace.google',
      'com.elementagames.silverpalace.zz',
    ]);
    expect(calls.single.method, 'installedGames');
    expect(calls.single.arguments, {
      'prefix': 'com.elementagames.silverpalace',
      'known': ['com.elementagames.silverpalace.google'],
    });
  });

  test('installedGamePackages drops entries that are not strings', () async {
    respond((_) => ['com.elementagames.silverpalace.google', 42, null]);
    expect(await LogAccessPlatform().installedGamePackages(), [
      'com.elementagames.silverpalace.google',
    ]);
  });

  test('installedGamePackages is null on error, not empty', () async {
    // 空清單代表「沒裝」，查詢失敗不能被當成沒裝。
    respond((_) => throw PlatformException(code: 'pm'));
    expect(await LogAccessPlatform().installedGamePackages(), isNull);
  });

  test('launchGame passes the package', () async {
    respond((_) => true);
    expect(
      await LogAccessPlatform().launchGame(
        'com.elementagames.silverpalace.google',
      ),
      isTrue,
    );
    expect(calls.single.arguments, {
      'package': 'com.elementagames.silverpalace.google',
    });
  });

  test('manufacturer maps the platform value', () async {
    respond((_) => 'samsung');
    expect(await LogAccessPlatform().manufacturer(), 'samsung');
    expect(calls.single.method, 'manufacturer');
  });

  test('overlayPermission maps channel values', () async {
    for (final (raw, expected) in [
      ('granted', OverlayPermission.granted),
      ('denied', OverlayPermission.denied),
      ('unsupported', OverlayPermission.unsupported),
    ]) {
      respond((_) => raw);
      expect(await LogAccessPlatform().overlayPermission(), expected);
      expect(calls.single.method, 'overlayPermission');
    }
  });

  test(
    'overlayPermission is unsupported on errors and unknown values',
    () async {
      final p = LogAccessPlatform();
      respond((_) => throw PlatformException(code: 'boom'));
      expect(await p.overlayPermission(), OverlayPermission.unsupported);
      respond((_) => 'weird');
      expect(await p.overlayPermission(), OverlayPermission.unsupported);
      respond((_) => throw MissingPluginException());
      expect(await p.overlayPermission(), OverlayPermission.unsupported);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await p.overlayPermission(), OverlayPermission.unsupported);
    },
  );

  test('openOverlaySettings calls the channel', () async {
    respond((_) => null);
    await LogAccessPlatform().openOverlaySettings();
    expect(calls.single.method, 'openOverlaySettings');
  });

  test('missing plugin returns conservative defaults', () async {
    final p = LogAccessPlatform();
    expect(await p.isWifiConnected(), isFalse);
    expect(await p.hasWriteSecureSettings(), isFalse);
    expect(await p.sdkInt(), 0);
    expect(await p.manufacturer(), '');
    expect(await p.discoverAdbConnectPorts(), isEmpty);
    await p.openWirelessDebugging();
    expect(await p.isDevelopmentSettingsEnabled(), isFalse);
  });

  test('development settings follow AOSP: any non-zero value is on', () async {
    final p = LogAccessPlatform();
    for (final (raw, on) in [
      ('1', true),
      ('2', true),
      ('0', false),
      (null, false),
    ]) {
      respond((_) => raw);
      expect(await p.isDevelopmentSettingsEnabled(), on, reason: '$raw');
      expect(calls.single.method, 'developmentSettingsEnabledRaw');
    }
  });
}
