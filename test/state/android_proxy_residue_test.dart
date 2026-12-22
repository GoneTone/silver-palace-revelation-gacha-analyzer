import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/root_shell.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_teardown.dart';

/// 回傳預先排好結果的 resolver 替身。
class _FakeResolver extends LogAccessResolver {
  /// 建立替身；父類別的依賴都不會被用到。
  _FakeResolver(this.outcome)
    : super(
        platform: LogAccessPlatform(),
        root: RootShell(),
        keyStore: AdbKeyStore(),
        makeConnector: (_) => throw UnimplementedError(),
      );

  /// 每次 resolve 的結果；測試中途可換。
  LogAccessOutcome outcome;

  /// 每次 resolve 收到的 forceDisableAfterUse。
  final forceDisables = <bool>[];

  /// 每次 resolve 收到的 requireGame。
  final requireGames = <bool>[];

  @override
  Future<LogAccessOutcome> resolve({
    LogAccessMethod? preferred,
    bool forceDisableAfterUse = false,
    Future<void>? abort,
    bool requireGame = true,
  }) async {
    forceDisables.add(forceDisableAfterUse);
    requireGames.add(requireGame);
    return outcome;
  }
}

/// resolve 一律丟例外的 resolver 替身。
class _ThrowingResolver extends _FakeResolver {
  /// 建立替身。
  _ThrowingResolver()
    : super(const LogAccessBlocked(LogAccessUnavailable.unsupported));

  @override
  Future<LogAccessOutcome> resolve({
    LogAccessMethod? preferred,
    bool forceDisableAfterUse = false,
    Future<void>? abort,
    bool requireGame = true,
  }) async => throw StateError('resolve failed');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(CaptureServicePlatform.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const residue = ProxyResidue(port: 40123, original: '1.2.3.4:8080');

  /// 假系統代理值（`null` 表示沒設定）。
  String? systemProxy = '127.0.0.1:40123';

  /// 是否有 `WRITE_SECURE_SETTINGS`。
  var canWrite = true;

  /// 為 true 時寫入回報成功卻沒有生效。
  var writeIgnored = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    systemProxy = '127.0.0.1:40123';
    canWrite = true;
    writeIgnored = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'readGlobalProxy':
          return systemProxy;
        case 'writeGlobalProxy':
          if (!canWrite) return false;
          if (writeIgnored) return true;
          systemProxy = (call.arguments as Map)['value'] as String?;
          return true;
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// 取得測試用的 [ProviderContainer]。
  ProviderContainer container({List<Override> overrides = const []}) {
    final c = ProviderContainer(overrides: overrides);
    addTearDown(c.dispose);
    return c;
  }

  test('no marker is no residue', () async {
    final c = container();
    expect(await c.read(proxyResidueCheckProvider.future), isA<NoResidue>());
  });

  test('a throwing marker load is no residue', () async {
    SharedPreferences.setMockInitialValues({'pref.captureProxyResidue': 5});
    final c = container();
    expect(await c.read(proxyResidueCheckProvider.future), isA<NoResidue>());
  });

  test('residue changed by the player only clears the marker', () async {
    await ProxyResidueStore.save(residue);
    systemProxy = '9.9.9.9:3128';
    final c = container();
    expect(
      await c.read(proxyResidueCheckProvider.future),
      isA<ResidueCleared>(),
    );
    expect(systemProxy, '9.9.9.9:3128');
    expect(await ProxyResidueStore.load(), isNull);
  });

  test(
    'residue still pointing at us is restored with the setting permission',
    () async {
      await ProxyResidueStore.save(residue);
      final c = container();
      expect(
        await c.read(proxyResidueCheckProvider.future),
        isA<ResidueRestored>(),
      );
      expect(systemProxy, '1.2.3.4:8080');
      expect(await ProxyResidueStore.load(), isNull);
    },
  );

  test(
    'residue without an original proxy is cleared with the setting permission',
    () async {
      // 多數玩家原本沒有代理：寫回 null 後讀回空值，要算還原成功。
      await ProxyResidueStore.save(
        const ProxyResidue(port: 40123, original: null),
      );
      final c = container();
      expect(
        await c.read(proxyResidueCheckProvider.future),
        isA<ResidueRestored>(),
      );
      expect(systemProxy, isNull);
      expect(await ProxyResidueStore.load(), isNull);
    },
  );

  test('no permission asks before restoring with a shell', () async {
    await ProxyResidueStore.save(residue);
    canWrite = false;
    final c = container();
    final check = await c.read(proxyResidueCheckProvider.future);
    expect(check, isA<ResidueNeedsShell>());
    expect((check as ResidueNeedsShell).residue.port, 40123);
    expect(systemProxy, '127.0.0.1:40123');
    expect(await ProxyResidueStore.load(), isNotNull);
  });

  test(
    'a write that does not take effect is logged and asks for a shell',
    () async {
      final records = <LogRecord>[];
      final level = Logger.root.level;
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(() {
        sub.cancel();
        Logger.root.level = level;
      });
      await ProxyResidueStore.save(residue);
      writeIgnored = true;
      final c = container();
      expect(
        await c.read(proxyResidueCheckProvider.future),
        isA<ResidueNeedsShell>(),
      );
      final messages = records.map((r) => r.message).toList();
      expect(
        messages,
        contains('proxy residue write did not take effect port=40123'),
      );
      // 玩家自己設的代理位址不能寫進 log。
      expect(messages.join('\n'), isNot(contains('1.2.3.4')));
    },
  );

  group('restore with a shell', () {
    /// 假手機 shell 與其收到的指令。
    final commands = <String>[];
    var released = 0;

    LogAccessReady ready() => LogAccessReady(
      exec: (command) async {
        commands.add(command);
        if (command == getProxyCommand) return utf8.encode('$systemProxy');
        systemProxy = '1.2.3.4:8080';
        return Uint8List(0);
      },
      method: LogAccessMethod.root,
      release: () async {
        released++;
        return false;
      },
    );

    setUp(() {
      commands.clear();
      released = 0;
    });

    test('restores, clears the marker and releases the shell', () async {
      await ProxyResidueStore.save(residue);
      final c = container(
        overrides: [
          logAccessResolverProvider.overrideWithValue(_FakeResolver(ready())),
        ],
      );
      expect(await c.read(proxyResidueRestorerProvider)(residue), isTrue);
      expect(systemProxy, '1.2.3.4:8080');
      expect(await ProxyResidueStore.load(), isNull);
      expect(released, 1);
    });

    test('the shell release is queued into the android teardown', () async {
      await ProxyResidueStore.save(residue);
      final releasing = Completer<bool>();
      final r = LogAccessReady(
        exec: ready().exec,
        method: LogAccessMethod.root,
        release: () => releasing.future,
      );
      final c = container(
        overrides: [
          logAccessResolverProvider.overrideWithValue(_FakeResolver(r)),
        ],
      );
      final restoring = c.read(proxyResidueRestorerProvider)(residue);
      await pumpEventQueue();
      final pending = c.read(androidTeardownQueueProvider).pending;
      expect(pending, isNotNull);
      var done = false;
      unawaited(pending!.then((_) => done = true));
      await pumpEventQueue();
      expect(done, isFalse);
      releasing.complete(false);
      expect(await restoring, isTrue);
      await pumpEventQueue();
      expect(done, isTrue);
    });

    test('a throwing resolver returns false', () async {
      await ProxyResidueStore.save(residue);
      final c = container(
        overrides: [
          logAccessResolverProvider.overrideWithValue(_ThrowingResolver()),
        ],
      );
      expect(await c.read(proxyResidueRestorerProvider)(residue), isFalse);
      expect(await ProxyResidueStore.load(), isNotNull);
    });

    test(
      'a retry after asking to turn on wireless debugging turns it off after use',
      () async {
        await ProxyResidueStore.save(residue);
        final resolver = _FakeResolver(
          const LogAccessBlocked(LogAccessUnavailable.wirelessDebuggingOff),
        );
        final c = container(
          overrides: [logAccessResolverProvider.overrideWithValue(resolver)],
        );
        final restore = c.read(proxyResidueRestorerProvider);
        expect(await restore(residue), isFalse);
        resolver.outcome = const LogAccessBlocked(
          LogAccessUnavailable.adbConnectFailed,
        );
        expect(await restore(residue), isFalse);
        resolver.outcome = ready();
        expect(await restore(residue), isTrue);
        await ProxyResidueStore.save(residue);
        systemProxy = '127.0.0.1:40123';
        expect(await restore(residue), isTrue);
        expect(resolver.forceDisables, [false, true, true, false]);
        // 遊戲已解除安裝也要能還原代理。
        expect(resolver.requireGames, everyElement(isFalse));
      },
    );

    test('blocked keeps the marker', () async {
      await ProxyResidueStore.save(residue);
      final c = container(
        overrides: [
          logAccessResolverProvider.overrideWithValue(
            _FakeResolver(
              const LogAccessBlocked(LogAccessUnavailable.unsupported),
            ),
          ),
        ],
      );
      expect(await c.read(proxyResidueRestorerProvider)(residue), isFalse);
      expect(await ProxyResidueStore.load(), isNotNull);
    });
  });
}
