import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/android_capture_runner.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_proxy.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/error_page_reader.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/proxy_residue.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/reader_link.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';

/// 假 token。
const _token = 'fake-token-0123456789012345678901234567890';

/// 假網址的 ticket 以外的部分，結尾要接 `ticket=`。
const _urlBase =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?inapp=1&lang=c_zhtw&packtype=release&pool_id=2001&region=asia&role_id=123456789&ticket=';

/// 假網址的尾端參數。
const _urlTail =
    '&timeoffset=28800&timestamp=1700000000&udid=0000000000000000&user_id=1&world_id=976&sign=0123456789abcdef0123456789abcdef';

/// 組出帶 [ticket] 的假 redirect 網址。
String _url(String ticket) => '$_urlBase$ticket$_urlTail';

/// 把 [urls] 包成 uiautomator dump。
Uint8List _dump(List<String> urls) => utf8.encode(
  '<hierarchy>${urls.map((u) => '<node text="${u.replaceAll('&', '&amp;')}" content-desc=""/>').join()}</hierarchy>',
);

/// 含 token 的入口頁。
http.Response _ok() => http.Response(
  '<script>window.GACHA_ACCESS_TOKEN = "$_token";window.GACHA_LIST_URL = "/server/index.php/gacha/get_list";</script>',
  200,
);

/// 測試替身：不碰真的 MethodChannel。
class _FakeService extends CaptureServicePlatform {
  /// 是否讓 start 成功。
  bool startResult = true;

  /// 收到的 start 參數。
  Map<String, Object?>? startArgs;

  /// stop 被呼叫的次數。
  int stopCalls = 0;

  /// 收到的 update，格式 `title|text|showCancel`。
  final updates = <String>[];

  /// 每次 stop 是否要求保留通知。
  final stopKeeps = <bool>[];

  /// 收到的遊戲內提示文字。
  final announces = <String>[];

  /// 與 [announces] 對應的是否震動。
  final announceVibrates = <bool>[];

  /// 與 [announces] 對應的是否有轉圈。
  final announceSpinners = <bool>[];

  /// 與 [announces] 對應的是否為「已取得全部卡池」提示。
  final announceLasts = <bool>[];

  /// [announce] 回傳的路徑。
  String announceRoute = 'overlay';

  /// 為 true 時 [announce] 回傳失敗的 Future。
  bool announceFails = false;

  /// 事件記錄（與指令共用時間軸）。
  List<String> events;

  /// 以共用的 [events] 建立。
  _FakeService(this.events);

  @override
  Future<bool> start({
    required String notificationChannelName,
    required String title,
    required String text,
    required String cancelLabel,
    required int proxyPort,
    required String? originalProxy,
  }) async {
    events.add('service.start');
    startArgs = {'proxyPort': proxyPort, 'originalProxy': originalProxy};
    return startResult;
  }

  @override
  Future<void> update({
    required String title,
    required String text,
    bool showCancel = true,
  }) async => updates.add('$title|$text|$showCancel');

  @override
  Future<String> announce(
    String text, {
    bool vibrate = true,
    bool spinner = false,
    bool last = false,
  }) async {
    announces.add(text);
    announceVibrates.add(vibrate);
    announceSpinners.add(spinner);
    announceLasts.add(last);
    if (announceFails) throw StateError('announce failed');
    return announceRoute;
  }

  @override
  Future<void> stop({bool keepNotification = false}) async {
    events.add('service.stop');
    stopKeeps.add(keepNotification);
    stopCalls++;
  }
}

/// 假本機代理：不開 socket，只把 close 記進時間軸。
class _FakeProxy implements CaptureProxy {
  /// 以共用的 [events] 與 [port] 建立。
  _FakeProxy(this.events, this.port);

  /// 事件記錄（與指令共用時間軸）。
  final List<String> events;

  @override
  final int port;

  /// 是否已呼叫過 close。
  bool closed = false;

  /// 為 true 時 close 丟例外。
  bool closeThrows = false;

  @override
  int get blockedCount => 0;

  @override
  Future<void> close() async {
    events.add('proxy.close');
    closed = true;
    if (closeThrows) throw StateError('close failed');
  }
}

/// 假手機：依指令前綴回應並記錄。
class _Phone {
  /// 指令與服務事件的時間軸。
  final events = <String>[];

  /// 目前的系統代理值。
  String proxy = 'null';

  /// 為 true 時 `settings put` 不生效（模擬 apply 驗證失敗）。
  bool ignorePut = false;

  /// 每次 monitor 的回應；null 表示丟例外，用完回空輸出。
  List<Uint8List?> rounds = [];

  /// 為 true 時 monitor 永不回應。
  bool hangMonitor = false;

  /// 為 true 時看門狗指令永不回應。
  bool hangWatchdog = false;

  /// monitor 已被呼叫的次數。
  int monitorCalls = 0;

  /// monitor 是否正在執行（檢查不重疊）。
  bool inMonitor = false;

  /// 是否曾重疊。
  bool overlapped = false;

  /// 等待 monitor 次數的 completer。
  final _waiters = <int, Completer<void>>{};

  /// 等到 monitor 至少被呼叫 [n] 次。
  Future<void> monitorReached(int n) =>
      monitorCalls >= n ? Future.value() : (_waiters[n] ??= Completer()).future;

  /// 為 true 時指令依序執行，模擬 `AdbShellClient` 的鎖：前一條卡住，後面的都得等。
  bool serialise = false;

  /// 每次 monitor 佔用 shell 的時間；null 表示立即回應。
  Duration? monitorHold;

  /// 先於預設行為處理指令；回傳非 null 就當成輸出，也可以丟例外模擬失敗。
  Uint8List? Function(String command)? intercept;

  /// 序列化模式下最後一條指令完成的 future。
  Future<void> _tail = Future.value();

  /// 假 ShellExec。
  Future<Uint8List> exec(String command) {
    if (!serialise) return _run(command);
    final prev = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return prev.then((_) => _run(command)).whenComplete(done.complete);
  }

  /// 實際回應一條指令。
  Future<Uint8List> _run(String command) async {
    if (command == monitorCommand) {
      if (inMonitor) overlapped = true;
      inMonitor = true;
      final i = monitorCalls++;
      if (hangMonitor) {
        inMonitor = false;
        for (final k in _waiters.keys.toList()) {
          if (monitorCalls >= k) _waiters.remove(k)!.complete();
        }
        return Completer<Uint8List>().future;
      }
      await Future<void>.delayed(Duration.zero);
      inMonitor = false;
      for (final k in _waiters.keys.toList()) {
        if (monitorCalls >= k) _waiters.remove(k)!.complete();
      }
      final hold = monitorHold;
      if (hold != null) await Future<void>.delayed(hold);
      if (i >= rounds.length) return Uint8List(0);
      final r = rounds[i];
      if (r == null) throw StateError('shell down');
      return r;
    }
    events.add(command);
    if (hangWatchdog && command.startsWith("trap '' HUP;")) {
      return Completer<Uint8List>().future;
    }
    final intercepted = intercept?.call(command);
    if (intercepted != null) return intercepted;
    if (command == getProxyCommand) return utf8.encode(proxy);
    const put = 'settings put global http_proxy ';
    if (ignorePut) return Uint8List(0);
    if (command == restoreProxyCommand(null)) {
      proxy = 'null';
    } else if (command.startsWith(put)) {
      proxy = command.substring(put.length).replaceAll('"', '');
    }
    return Uint8List(0);
  }
}

/// 寫入一律失敗、讀取與刪除照常的偏好設定替身（模擬殘留標記存不進去）。
class _SetFailingStore extends InMemorySharedPreferencesStore {
  /// 以既有的 [data] 建立。
  _SetFailingStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      throw StateError('disk full');
}

/// 假常駐讀取程式連線：由測試推送文字、結束連線。
class _FakeReader implements ReaderLink {
  /// 推送文字用的 controller。
  final controller = StreamController<String>();

  /// 連線結束的 completer。
  final closedCompleter = Completer<void>();

  /// [stop] 被呼叫的次數。
  int stopCalls = 0;

  @override
  Stream<String> get texts => controller.stream;

  @override
  Future<void> get closed => closedCompleter.future;

  @override
  Future<void> stop() async {
    stopCalls++;
    if (!closedCompleter.isCompleted) closedCompleter.complete();
  }

  /// 推送一段畫面文字。
  void say(String text) => controller.add(text);

  /// 模擬讀取程式斷線。
  void disconnect() {
    unawaited(controller.close());
    if (!closedCompleter.isCompleted) closedCompleter.complete();
  }
}

/// 測試用的 APK 路徑。
const _apk = '/data/app/~~x==/pkg-y==/base.apk';

/// 一組測試用的 runner 與替身。
class _Rig {
  /// 建立 runner，輪詢間隔壓到 1ms。
  _Rig({
    required http.Client client,
    List<Uint8List?> rounds = const [],
    String proxy = 'null',
    int maxShellFailures = 3,
    this.startOk = true,
    Duration shellTimeout = const Duration(seconds: 15),
    Duration restoreTimeout = const Duration(seconds: 45),
    Duration pollInterval = const Duration(milliseconds: 1),
    Duration blockedBurst = const Duration(seconds: 5),
    Duration readingToastDelay = const Duration(milliseconds: 40),
    void Function()? onCancelRequested,
    void Function()? onRestoreSettled,
    String? apkPath,
    Future<String?> Function()? apkPathFn,
    Future<ReaderLink> Function({
      required ShellExec exec,
      required String apkPath,
    })?
    openReader,
  }) {
    phone
      ..rounds = [...rounds]
      ..proxy = proxy;
    service = _FakeService(phone.events)..startResult = startOk;
    runner = AndroidCaptureRunner(
      service: service,
      httpClient: client,
      pollInterval: pollInterval,
      blockedBurst: blockedBurst,
      readingToastDelay: readingToastDelay,
      maxShellFailures: maxShellFailures,
      shellTimeout: shellTimeout,
      restoreTimeout: restoreTimeout,
      onCancelRequested: onCancelRequested,
      onRestoreSettled: onRestoreSettled,
      apkPath: apkPathFn ?? () async => apkPath,
      openReader: openReader,
      startProxy: ({onGachaBlocked}) async {
        blocked = onGachaBlocked;
        final p = _FakeProxy(phone.events, 40000 + proxies.length);
        proxies.add(p);
        return p;
      },
    );
  }

  /// 假手機。
  final phone = _Phone();

  /// 依序啟動過的假本機代理。
  final proxies = <_FakeProxy>[];

  /// 服務是否啟動成功。
  final bool startOk;

  /// runner 交給代理的「抽卡網域被擋」回呼。
  void Function()? blocked;

  /// 假服務。
  late final _FakeService service;

  /// 被測物件。
  late final AndroidCaptureRunner runner;

  /// 啟動擷取。
  Future<CaptureSession> start([ShellExec? exec]) =>
      runner.start(_notice, exec ?? phone.exec);
}

/// 測試用通知文字。
const _notice = CaptureNotice(
  notificationChannelName: 'ch',
  title: 't',
  text: 'x',
  cancelLabel: 'c',
  poolRead: _readText,
  poolReadingText: 'reading',
  restorePendingTitle: 'pending',
  restorePendingText: 'back',
);

/// 測試用的「讀到卡池」提示文字。
String _readText(String poolId) => 'read:$poolId';

/// 斷言丟出指定種類的 [CaptureFailure]。
Matcher _failure(CaptureFailureKind kind) =>
    isA<CaptureFailure>().having((f) => f.kind, 'kind', kind);

/// 收集 [name] 記錄器的紀錄，測試結束時還原 root 等級並取消訂閱。
List<LogRecord> _records(String name) {
  final records = <LogRecord>[];
  final level = Logger.root.level;
  Logger.root.level = Level.ALL;
  addTearDown(() => Logger.root.level = level);
  final sub = Logger(name).onRecord.listen(records.add);
  addTearDown(sub.cancel);
  return records;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('marker is saved before the proxy is applied', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      proxy: '1.2.3.4:8080',
    );
    ProxyResidue? seen;
    final session = await t.start((c) async {
      if (c.startsWith('settings put global http_proxy 127.0.0.1:')) {
        seen = await ProxyResidueStore.load();
      }
      return t.phone.exec(c);
    });
    expect(seen?.port, 40000);
    expect(seen?.original, '1.2.3.4:8080');
    await session.stop();
  });

  test(
    'a leftover marker keeps its original across the next capture',
    () async {
      await ProxyResidueStore.save(
        const ProxyResidue(port: 39999, original: '1.2.3.4:8080'),
      );
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        proxy: '127.0.0.1:39999',
      );
      final session = await t.start();
      expect(t.service.startArgs?['originalProxy'], '1.2.3.4:8080');
      expect((await ProxyResidueStore.load())?.original, '1.2.3.4:8080');
      await session.stop();
      expect(t.phone.proxy, '1.2.3.4:8080');
      expect(await ProxyResidueStore.load(), isNull);
    },
  );

  test('a failed marker save clears an older marker', () async {
    const key = 'flutter.pref.captureProxyResidue';
    final store = _SetFailingStore({
      key: '{"port":39999,"original":"1.2.3.4:8080"}',
    });
    SharedPreferencesStorePlatform.instance = store;
    SharedPreferences.resetStatic();
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    expect((await store.getAll()).containsKey(key), isFalse);
    await session.stop();
  });

  test('marker is cleared after a verified restore', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    expect(await ProxyResidueStore.load(), isNotNull);
    await session.stop();
    expect(await ProxyResidueStore.load(), isNull);
  });

  test('marker is cleared when the player already changed the proxy', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    t.phone.proxy = '9.9.9.9:3128';
    await session.stop();
    expect(await ProxyResidueStore.load(), isNull);
  });

  test('marker stays while restore is pending', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    var failRestore = true;
    t.phone.intercept = (c) => c == restoreProxyCommand(null) && failRestore
        ? throw StateError('shell down')
        : null;
    await session.stop();
    expect(t.runner.restorePending, isTrue);
    expect(await ProxyResidueStore.load(), isNotNull);

    failRestore = false;
    expect(await t.runner.retryRestore(), isTrue);
    expect(await ProxyResidueStore.load(), isNull);
  });

  test('unparsable dumps are warned about every 5th round', () async {
    final records = _records('capture.monitor');
    final garbage = utf8.encode('dump-failed\n');
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: List.filled(11, garbage),
    );
    final session = await t.start();
    await t.phone.monitorReached(12);
    await session.stop();
    final warnings = records
        .where((r) => r.level == Level.WARNING)
        .map((r) => r.message)
        .toList();
    expect(warnings, [
      'monitor output unparsable count=5 length=12',
      'monitor output unparsable count=10 length=12',
    ]);
  });

  test('empty dumps are not warned about', () async {
    final records = _records('capture.monitor');
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: List.filled(10, Uint8List(0)),
    );
    final session = await t.start();
    await t.phone.monitorReached(11);
    await session.stop();
    expect(records.where((r) => r.level >= Level.WARNING), isEmpty);
  });

  test('a new redirect is logged once, not on repeats or retries', () async {
    final records = _records('capture.monitor');
    var calls = 0;
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async {
        if (calls++ == 0) throw http.ClientException('network down');
        return _ok();
      }),
      rounds: [u, u, u, u],
    );
    final session = await t.start();
    await t.phone.monitorReached(5);
    await session.stop();
    expect(
      records.where((r) => r.message == 'redirect found pool_id=2001'),
      hasLength(1),
    );
  });

  test('stop removes the dump file last', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    await session.stop();
    expect(t.phone.events.last, removeDumpCommand);
  });

  test('start sets proxy, starts watchdog and service in order', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      proxy: '1.2.3.4:8080',
    );
    final session = await t.start();
    final ev = t.phone.events;
    final port = int.parse(t.phone.proxy.split(':').last);
    expect(ev[0], 'settings get global http_proxy');
    expect(ev[1], 'service.start');
    expect(ev[2], 'settings put global http_proxy 127.0.0.1:$port');
    expect(ev[3], 'settings get global http_proxy');
    expect(ev[4], startsWith("trap '' HUP; setsid sh -c '"));
    expect(t.service.startArgs, {
      'proxyPort': port,
      'originalProxy': '1.2.3.4:8080',
    });
    await session.stop();
  });

  test('redeemed redirect is emitted as credential', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: [
        _dump([_url('t1')]),
      ],
    );
    final session = await t.start();
    final cred = await session.credentials.first;
    expect(cred.poolId, '2001');
    await session.stop();
  });

  test('same ticket is redeemed once', () async {
    var calls = 0;
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async {
        calls++;
        return _ok();
      }),
      rounds: [u, u, u],
    );
    final session = await t.start();
    await t.phone.monitorReached(4);
    await session.stop();
    expect(calls, 1);
  });

  test('empty ticket is not redeemed', () async {
    var calls = 0;
    final t = _Rig(
      client: MockClient((_) async {
        calls++;
        return _ok();
      }),
      rounds: [
        _dump([_url('')]),
        _dump([_url('')]),
      ],
    );
    final session = await t.start();
    await t.phone.monitorReached(3);
    await session.stop();
    expect(calls, 0);
  });

  test('rejected redeem keeps monitoring', () async {
    final t = _Rig(
      client: MockClient(
        (r) async => r.url.queryParameters['ticket'] == 'bad'
            ? http.Response(
                '',
                302,
                headers: {'location': '/x?result=invalid_ticket'},
              )
            : _ok(),
      ),
      rounds: [
        _dump([_url('bad')]),
        _dump([_url('good')]),
      ],
    );
    final session = await t.start();
    final events = <Object>[];
    final sub = session.credentials.listen(events.add, onError: events.add);
    await t.phone.monitorReached(4);
    await session.stop();
    await sub.cancel();
    expect(events, hasLength(1));
    expect(events.single, isNot(isA<CaptureFailure>()));
  });

  test('start failure after proxy took effect restores it', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      proxy: '1.2.3.4:8080',
    );
    var stale = false;
    // apply 的確認讀到舊值：設定其實已生效，但 apply 判定失敗。
    t.phone.intercept = (c) {
      if (c != getProxyCommand || stale) return null;
      if (!t.phone.proxy.startsWith('127.0.0.1:')) return null;
      stale = true;
      return utf8.encode('1.2.3.4:8080');
    };
    await expectLater(
      t.start(),
      throwsA(_failure(CaptureFailureKind.proxyApply)),
    );
    expect(t.phone.events, contains(restoreProxyCommand('1.2.3.4:8080')));
    expect(t.phone.proxy, '1.2.3.4:8080');
    expect(t.service.stopCalls, 1);
    expect(t.proxies.single.closed, isTrue);
    expect(t.runner.restorePending, isFalse);
  });

  test('start failure with an ineffective apply writes no restore', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      proxy: '1.2.3.4:8080',
    );
    t.phone.ignorePut = true;
    await expectLater(
      t.start(),
      throwsA(_failure(CaptureFailureKind.proxyApply)),
    );
    expect(
      t.phone.events,
      isNot(contains(restoreProxyCommand('1.2.3.4:8080'))),
    );
    expect(t.service.stopCalls, 1);
    expect(t.proxies.single.closed, isTrue);
  });

  test(
    'service start failure undoes proxy and closes the local proxy',
    () async {
      final t = _Rig(client: MockClient((_) async => _ok()), startOk: false);
      await expectLater(
        t.start(),
        throwsA(_failure(CaptureFailureKind.startFailed)),
      );
      expect(
        t.phone.events.where((e) => e.startsWith('settings put')),
        isEmpty,
      );
      expect(t.proxies.single.closed, isTrue);
    },
  );

  test('watchdog start failure does not abort start', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    t.phone.intercept = (c) =>
        c.startsWith("trap '' HUP;") ? throw StateError('shell down') : null;
    final session = await t.start();
    expect(t.phone.proxy, '127.0.0.1:${t.proxies.single.port}');
    await session.stop();
    expect(t.phone.proxy, 'null');
  });

  test('cancel from the notification is forwarded', () async {
    var cancels = 0;
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      onCancelRequested: () => cancels++,
    );
    final session = await t.start();
    t.service.onCancelRequested!();
    expect(cancels, 1);
    await session.stop();
  });

  test(
    'stop restores, then closes the local proxy, then stops the service',
    () async {
      final t = _Rig(client: MockClient((_) async => _ok()));
      final session = await t.start();
      await session.stop();
      final ev = t.phone.events;
      final restore = ev.indexOf(restoreProxyCommand(null));
      expect(restore, greaterThan(0));
      expect(ev.indexOf('proxy.close'), greaterThan(restore));
      expect(
        ev.indexOf('service.stop'),
        greaterThan(ev.indexOf('proxy.close')),
      );
    },
  );

  test('local proxy close failure still stops the service', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    t.proxies.single.closeThrows = true;
    await session.stop();
    expect(t.service.stopCalls, 1);
  });

  test(
    'restore failure keeps the local proxy and service until retried',
    () async {
      final t = _Rig(client: MockClient((_) async => _ok()));
      final session = await t.start();
      var failRestore = true;
      t.phone.intercept = (c) => c == restoreProxyCommand(null) && failRestore
          ? throw StateError('shell down')
          : null;
      await session.stop();
      expect(t.runner.restorePending, isTrue);
      expect(t.proxies.single.closed, isFalse);
      expect(t.service.stopCalls, 0);
      await expectLater(session.credentials, emitsDone);

      failRestore = false;
      expect(await t.runner.retryRestore(), isTrue);
      expect(t.runner.restorePending, isFalse);
      expect(t.phone.proxy, 'null');
      expect(t.proxies.single.closed, isTrue);
      expect(t.service.stopCalls, 1);
    },
  );

  test(
    'start retries a pending restore first and refuses if it still fails',
    () async {
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        proxy: '1.2.3.4:8080',
      );
      final first = await t.start();
      t.phone.ignorePut = true;
      await first.stop();
      expect(t.runner.restorePending, isTrue);
      final starts = t.phone.events.where((e) => e == 'service.start').length;

      await expectLater(
        t.start(),
        throwsA(_failure(CaptureFailureKind.startFailed)),
      );
      expect(
        t.phone.events.where((e) => e == 'service.start'),
        hasLength(starts),
      );
      expect(t.runner.restorePending, isTrue);

      t.phone.ignorePut = false;
      final second = await t.start();
      expect(t.runner.restorePending, isFalse);
      expect(t.proxies.first.closed, isTrue);
      expect(t.service.startArgs!['originalProxy'], '1.2.3.4:8080');
      await second.stop();
      expect(t.phone.proxy, '1.2.3.4:8080');
    },
  );

  test('empty proxy read before restore keeps the restore pending', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    t.phone.intercept = (c) => c == getProxyCommand ? Uint8List(0) : null;
    await session.stop();
    expect(t.runner.restorePending, isTrue);
    expect(t.proxies.single.closed, isFalse);
    expect(t.service.stopCalls, 0);
  });

  test(
    'error text read back after restore keeps the restore pending',
    () async {
      final t = _Rig(client: MockClient((_) async => _ok()));
      final session = await t.start();
      var restored = false;
      t.phone.intercept = (c) {
        if (c == restoreProxyCommand(null)) restored = true;
        return c == getProxyCommand && restored
            ? utf8.encode(
                'cmd: Failure calling service settings: Failed transaction',
              )
            : null;
      };
      await session.stop();
      expect(t.runner.restorePending, isTrue);
      expect(t.proxies.single.closed, isFalse);
      expect(t.service.stopCalls, 0);
    },
  );

  test('read back throwing after restore keeps the restore pending', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    var restored = false;
    t.phone.intercept = (c) {
      if (c == restoreProxyCommand(null)) restored = true;
      return c == getProxyCommand && restored
          ? throw StateError('shell down')
          : null;
    };
    await session.stop();
    expect(t.runner.restorePending, isTrue);
    expect(t.proxies.single.closed, isFalse);
    expect(t.service.stopCalls, 0);
  });

  test('concurrent retryRestore calls share one attempt', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    t.phone.ignorePut = true;
    await session.stop();
    t.phone.ignorePut = false;
    final before = t.phone.events.length;
    final results = await Future.wait([
      t.runner.retryRestore(),
      t.runner.retryRestore(),
    ]);
    expect(results, [true, true]);
    expect(
      t.phone.events
          .sublist(before)
          .where((e) => e == restoreProxyCommand(null)),
      hasLength(1),
    );
    expect(t.service.stopCalls, 1);
  });

  test(
    'start waits for an unfinished stop before reading the original',
    () async {
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        proxy: '1.2.3.4:8080',
      );
      final first = await t.start();
      unawaited(first.stop());
      final second = await t.start();
      expect(t.service.startArgs!['originalProxy'], '1.2.3.4:8080');
      await second.stop();
      expect(t.phone.proxy, '1.2.3.4:8080');
    },
  );

  test('apply and restore both failing still try the watchdog', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    var stale = false;
    t.phone.intercept = (c) {
      if (c == restoreProxyCommand(null)) throw StateError('shell down');
      if (c != getProxyCommand || stale) return null;
      if (!t.phone.proxy.startsWith('127.0.0.1:')) return null;
      stale = true;
      return utf8.encode('null');
    };
    await expectLater(
      t.start(),
      throwsA(_failure(CaptureFailureKind.proxyApply)),
    );
    expect(t.runner.restorePending, isTrue);
    expect(
      t.phone.events.where((e) => e.startsWith("trap '' HUP;")),
      hasLength(1),
    );
  });

  test('restore that does not take effect stays pending', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    t.phone.ignorePut = true;
    await session.stop();
    expect(t.runner.restorePending, isTrue);
    expect(t.proxies.single.closed, isFalse);
    expect(t.service.stopCalls, 0);
    expect(await t.runner.retryRestore(), isFalse);
    expect(t.service.stopCalls, 0);

    t.phone.ignorePut = false;
    expect(await t.runner.retryRestore(), isTrue);
    expect(t.phone.proxy, 'null');
    expect(t.proxies.single.closed, isTrue);
    expect(t.service.stopCalls, 1);
  });

  test('proxy changed by the player mid-capture is left alone', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    final before = t.phone.events.length;
    t.phone.proxy = '9.9.9.9:3128';
    await session.stop();
    final after = t.phone.events.sublist(before);
    expect(after.where((e) => e.startsWith('settings put')), isEmpty);
    expect(t.phone.proxy, '9.9.9.9:3128');
    expect(t.runner.restorePending, isFalse);
    expect(t.proxies.single.closed, isTrue);
    expect(t.service.stopCalls, 1);
  });

  test(
    'stop restores within restoreTimeout behind a slow serialised shell',
    () async {
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        shellTimeout: const Duration(milliseconds: 20),
        restoreTimeout: const Duration(seconds: 5),
      );
      t.phone
        ..serialise = true
        ..monitorHold = const Duration(milliseconds: 300);
      final session = await t.start();
      await t.phone.monitorReached(1);
      await session.stop();
      expect(t.runner.restorePending, isFalse);
      expect(t.phone.proxy, 'null');
      expect(t.service.stopCalls, 1);
    },
  );

  test('stop restores without waiting for an in-flight redeem', () async {
    final requested = Completer<void>();
    final release = Completer<http.Response>();
    final t = _Rig(
      client: MockClient((_) {
        requested.complete();
        return release.future;
      }),
      rounds: [
        _dump([_url('t1')]),
      ],
    );
    final session = await t.start();
    final got = <Object>[];
    session.credentials.listen(got.add, onError: got.add);
    await requested.future;
    final stopping = session.stop();
    await pumpEventQueue();
    expect(t.phone.proxy, 'null');
    expect(t.service.stopCalls, 1);
    release.complete(_ok());
    await stopping;
    await pumpEventQueue();
    expect(got, isEmpty);
  });

  test('stop leaves service callbacks set by a newer session', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final first = await t.start();
    final second = await t.start();
    final stopped = t.service.onServiceStopped;
    final cancel = t.service.onCancelRequested;
    await first.stop();
    expect(t.service.onServiceStopped, same(stopped));
    expect(t.service.onCancelRequested, same(cancel));
    await second.stop();
    expect(t.service.onServiceStopped, isNull);
    expect(t.service.onCancelRequested, isNull);
  });

  test('service stopped emits interrupted', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    final errors = <Object>[];
    session.credentials.listen((_) {}, onError: errors.add);
    t.service.onServiceStopped!();
    await pumpEventQueue();
    expect(errors, hasLength(1));
    expect(errors.single, _failure(CaptureFailureKind.interrupted));
    await session.stop();
    expect(t.phone.events, contains(restoreProxyCommand(null)));
  });

  test('consecutive shell failures interrupt', () async {
    final fail = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: [null, null, null],
    );
    final s1 = await fail.start();
    await expectLater(
      s1.credentials,
      emitsError(_failure(CaptureFailureKind.interrupted)),
    );
    await s1.stop();

    final ok = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: [null, null, Uint8List(0), null, null, Uint8List(0)],
    );
    final s2 = await ok.start();
    final errors = <Object>[];
    s2.credentials.listen((_) {}, onError: errors.add);
    await ok.phone.monitorReached(7);
    await s2.stop();
    expect(errors, isEmpty);
    expect(ok.phone.overlapped, isFalse);
  });

  test('stop restores proxy, closes proxy and stops service once', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    await session.stop();
    await session.stop();
    expect(
      t.phone.events.where((e) => e == restoreProxyCommand(null)),
      hasLength(1),
    );
    expect(t.service.stopCalls, 1);
  });

  test('failed redeem is retried on the next round', () async {
    var calls = 0;
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async {
        if (calls++ == 0) throw http.ClientException('network down');
        return _ok();
      }),
      rounds: [u, u],
    );
    final session = await t.start();
    final cred = await session.credentials.first;
    expect(cred.poolId, '2001');
    expect(calls, 2);
    await session.stop();
  });

  test('failed redeem gives up after 3 attempts', () async {
    var calls = 0;
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async {
        calls++;
        throw http.ClientException('network down');
      }),
      rounds: [u, u, u, u, u],
    );
    final session = await t.start();
    await t.phone.monitorReached(6);
    await session.stop();
    expect(calls, 3);
  });

  test('the final failed redeem attempt logs one line, not two', () async {
    final records = _records('capture.monitor');
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async => throw http.ClientException('down')),
      rounds: [u, u, u, u],
    );
    final session = await t.start();
    await t.phone.monitorReached(5);
    await session.stop();
    final redeemLines = records
        .where((r) => r.loggerName == 'capture.monitor')
        .where((r) => r.level == Level.WARNING)
        .map((r) => r.message)
        .where((m) => m.startsWith('redeem'))
        .toList();
    expect(redeemLines, [
      startsWith('redeem failed pool_id=2001 type=ClientException attempt=1/3'),
      startsWith('redeem failed pool_id=2001 type=ClientException attempt=2/3'),
      startsWith('redeem gave up pool_id=2001 type=ClientException attempts=3'),
    ]);
  });

  test(
    'a hung watchdog command cannot hang stop on the apply failure path',
    () async {
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        shellTimeout: const Duration(milliseconds: 20),
      );
      var stale = false;
      t.phone.intercept = (c) {
        if (c == restoreProxyCommand(null)) throw StateError('shell down');
        if (c != getProxyCommand || stale) return null;
        if (!t.phone.proxy.startsWith('127.0.0.1:')) return null;
        stale = true;
        return utf8.encode('null');
      };
      await expectLater(
        t.start().timeout(const Duration(seconds: 5)),
        throwsA(_failure(CaptureFailureKind.proxyApply)),
      );
      expect(t.runner.restorePending, isTrue);
    },
  );

  test('error in monitor loop emits interrupted and stop restores', () async {
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async => throw StateError('boom')),
      rounds: [u],
    );
    final session = await t.start();
    await expectLater(
      session.credentials,
      emitsError(_failure(CaptureFailureKind.interrupted)),
    );
    await session.stop();
    expect(t.phone.events, contains(restoreProxyCommand(null)));
  });

  test('hung shell times out, interrupts and stop still restores', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      shellTimeout: const Duration(milliseconds: 5),
    );
    t.phone.hangMonitor = true;
    final session = await t.start();
    await expectLater(
      session.credentials,
      emitsError(_failure(CaptureFailureKind.interrupted)),
    );
    expect(t.phone.monitorCalls, 3);
    await session.stop().timeout(const Duration(seconds: 5));
    expect(t.phone.events, contains(restoreProxyCommand(null)));
  });

  test('start uses the exec it is given', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final other = _Phone();
    final first = await t.start(other.exec);
    expect(other.events, contains(getProxyCommand));
    expect(t.phone.events, isNot(contains(getProxyCommand)));
    await first.stop();
    expect(other.events, contains(restoreProxyCommand(null)));

    final second = await t.start();
    expect(t.phone.events, contains(getProxyCommand));
    await second.stop();
    expect(t.phone.events, contains(restoreProxyCommand(null)));
  });

  test('restore retry uses the exec of the pending capture', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final other = _Phone();
    final first = await t.start();
    final port = t.proxies.single.port;
    t.phone.ignorePut = true;
    await first.stop();
    expect(t.runner.restorePending, isTrue);

    t.phone.ignorePut = false;
    other.proxy = '127.0.0.1:$port';
    final before = t.phone.events.length;
    final second = await t.start(other.exec);
    expect(t.phone.events.sublist(before), contains(restoreProxyCommand(null)));
    expect(other.events, isNot(contains(restoreProxyCommand(null))));
    await second.stop();
  });

  test('a dead pending exec falls back to the new exec', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final old = _Phone();
    final first = await t.start(old.exec);
    final port = t.proxies.single.port;
    old.ignorePut = true;
    await first.stop();
    expect(t.runner.restorePending, isTrue);
    expect(await ProxyResidueStore.load(), isNotNull);

    old.intercept = (_) => throw StateError('shell released');
    t.phone.proxy = '127.0.0.1:$port';
    final second = await t.start();
    expect(t.phone.events, contains(restoreProxyCommand(null)));
    expect(t.proxies.first.closed, isTrue);
    expect(t.service.stopCalls, 1);
    expect(t.service.startArgs!['originalProxy'], isNull);
    await second.stop();
    expect(t.runner.restorePending, isFalse);
    expect(t.phone.proxy, 'null');
    expect(await ProxyResidueStore.load(), isNull);
  });

  test('all pools obtained keeps the final notification after stop', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    await t.runner.notify(title: 'all', text: 'back', allObtained: true);
    expect(t.service.updates, ['all|back|false']);
    await session.stop();
    expect(t.service.stopKeeps, [true]);
  });

  test('a capture that ends early removes the notification', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    await t.runner.notify(title: '1/2', text: 'hint');
    expect(t.service.updates, ['1/2|hint|true']);
    await session.stop();
    expect(t.service.stopKeeps, [false]);
  });

  test('a pending restore shows a notification without cancel', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    await t.runner.notify(title: 'all', text: 'back', allObtained: true);
    t.phone.ignorePut = true;
    await session.stop();
    expect(t.service.updates.last, 'pending|back|false');
    expect(t.service.stopKeeps, isEmpty);

    t.phone.ignorePut = false;
    expect(await t.runner.retryRestore(), isTrue);
    expect(t.service.stopKeeps, [false]);
  });

  test('a blocked gacha connect wakes the monitor at once', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    await t.phone.monitorReached(2).timeout(const Duration(seconds: 5));
    await session.stop();
  });

  test(
    'after a block the monitor dumps back-to-back until a url shows',
    () async {
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        pollInterval: const Duration(hours: 1),
        rounds: [
          Uint8List(0),
          Uint8List(0),
          Uint8List(0),
          _dump([_url('t1')]),
        ],
      );
      final session = await t.start();
      await t.phone.monitorReached(1);
      t.blocked!();
      await t.phone.monitorReached(4).timeout(const Duration(seconds: 5));
      await pumpEventQueue(times: 50);
      expect(t.phone.monitorCalls, 4);
      await session.stop();
    },
  );

  test('a stale redeemed url does not end the burst', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
      rounds: [
        _dump([_url('t1')]),
        _dump([_url('t1')]),
        Uint8List(0),
        _dump([_url('t2')]),
      ],
    );
    final session = await t.start();
    final got = session.credentials.take(2).toList();
    await t.phone.monitorReached(1);
    await pumpEventQueue(times: 50);
    t.blocked!();
    expect(await got.timeout(const Duration(seconds: 5)), hasLength(2));
    await session.stop();
  });

  test(
    'a shell failure during the burst goes back to normal polling',
    () async {
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        pollInterval: const Duration(hours: 1),
        rounds: [Uint8List(0), null],
      );
      final session = await t.start();
      await t.phone.monitorReached(1);
      t.blocked!();
      await t.phone.monitorReached(2).timeout(const Duration(seconds: 5));
      await pumpEventQueue(times: 50);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(t.phone.monitorCalls, 2);
      await session.stop();
    },
  );

  test('the burst ends after its window and polling sleeps again', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
      blockedBurst: const Duration(milliseconds: 50),
    );
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    await t.phone.monitorReached(3).timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final settled = t.phone.monitorCalls;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(t.phone.monitorCalls, settled);
    await session.stop();
  });

  test('a new redirect url announces its pool once', () async {
    final requested = Completer<void>();
    final release = Completer<http.Response>();
    var calls = 0;
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) {
        if (!requested.isCompleted) requested.complete();
        if (++calls == 1) return release.future;
        if (calls == 2) throw http.ClientException('network down');
        return Future.value(_ok());
      }),
      rounds: [u, u, u, u],
    );
    final session = await t.start();
    await requested.future;
    expect(t.service.announces, ['read:2001']);
    release.completeError(http.ClientException('network down'));
    await session.credentials.first;
    expect(calls, 3);
    await session.stop();
    expect(t.service.announces, ['read:2001']);
  });

  test('a pool read never claims to be the last', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: [
        _dump([_url('t1')]),
      ],
    );
    final session = await t.start();
    await session.credentials.first;
    expect(t.service.announces, ['read:2001']);
    expect(t.service.announceLasts, [false]);
    expect(t.service.announceVibrates, [true]);
    await session.stop();
  });

  test('announce route is logged', () async {
    final records = _records('capture.monitor');
    final u = _dump([_url('t1')]);
    final t = _Rig(client: MockClient((_) async => _ok()), rounds: [u]);
    t.service.announceRoute = 'toast:noPermission';
    final session = await t.start();
    await session.credentials.first;
    await pumpEventQueue();
    expect(
      records.map((r) => r.message),
      contains('announce via=toast reason=noPermission pool_id=2001'),
    );
    await session.stop();

    final records2 = _records('capture.monitor');
    final t2 = _Rig(client: MockClient((_) async => _ok()), rounds: [u]);
    final session2 = await t2.start();
    await session2.credentials.first;
    await pumpEventQueue();
    expect(
      records2.map((r) => r.message),
      contains('announce via=overlay pool_id=2001'),
    );
    await session2.stop();
  });

  test('reading announce route is logged', () async {
    final records = _records('capture.monitor');
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    t.service.announceRoute = 'toast:revoked';
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      records.map((r) => r.message),
      contains('announce reading via=toast reason=revoked'),
    );
    await session.stop();
  });

  test('a failing announce does not stop the capture', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: [
        _dump([_url('t1')]),
        _dump([_url('t1'), _url('t2')]),
      ],
    );
    t.service.announceFails = true;
    final session = await t.start();
    final creds = await session.credentials.take(2).toList();
    expect(creds, hasLength(2));
    expect(t.service.announces, ['read:2001', 'read:2001']);
    await session.stop();
  });

  test('a read within the delay shows no reading toast', () async {
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
      // 延遲留得夠長，忙碌的 CI 上讀取也一定落在延遲內。
      readingToastDelay: const Duration(seconds: 1),
      rounds: [Uint8List(0), u],
    );
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    await session.credentials.first;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(t.service.announces, ['read:2001']);
    expect(t.service.announceVibrates, [true]);
    await session.stop();
  });

  test('no read within the delay shows the reading toast once', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    t.blocked!();
    expect(t.service.announces, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    t.blocked!();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(t.service.announces, ['reading']);
    expect(t.service.announceVibrates, [false]);
    expect(t.service.announceSpinners, [true]);
    await session.stop();
  });

  test('announceAllRead shows a quiet last prompt and logs it', () async {
    final records = _records('capture.monitor');
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    final session = await t.start();
    t.runner.announceAllRead('all');
    await pumpEventQueue();
    expect(t.service.announces, ['all']);
    expect(t.service.announceVibrates, [false]);
    expect(t.service.announceSpinners, [false]);
    expect(t.service.announceLasts, [true]);
    expect(records.map((r) => r.message), contains('announce all via=overlay'));
    await session.stop();
    t.runner.announceAllRead('late');
    await pumpEventQueue();
    expect(t.service.announces, ['all']);
  });

  test('a later block after a read can show the reading toast again', () async {
    final u = _dump([_url('t1')]);
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    t.phone.monitorHold = const Duration(milliseconds: 30);
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(t.service.announces, ['reading']);
    t.phone.rounds = [
      ...List.filled(t.phone.monitorCalls + 2, Uint8List(0)),
      u,
    ];
    await session.credentials.first;
    expect(t.service.announces, ['reading', 'read:2001']);
    t.blocked!();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(t.service.announces, ['reading', 'read:2001', 'reading']);
    expect(t.service.announceVibrates, [false, true, false]);
    await session.stop();
  });

  test('no reading toast after the run stops', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    final session = await t.start();
    await t.phone.monitorReached(1);
    t.blocked!();
    await session.stop();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    t.blocked!();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(t.service.announces, isEmpty);
  });

  test('unknown pool_id is not announced', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      rounds: [
        _dump([_url('t1').replaceFirst('pool_id=2001', 'pool_id=9999')]),
      ],
    );
    final session = await t.start();
    await t.phone.monitorReached(3);
    await session.stop();
    expect(t.service.announces, isEmpty);
  });

  test('a pending restore that later succeeds reports it settled', () async {
    var settled = 0;
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      onRestoreSettled: () => settled++,
    );
    final session = await t.start();
    t.phone.ignorePut = true;
    await session.stop();
    expect(settled, 0);
    t.phone.ignorePut = false;
    expect(await t.runner.retryRestore(), isTrue);
    expect(settled, 1);
  });

  test('a throwing settled callback still reports the restore', () async {
    final records = _records('capture.android');
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      // 例如 App 已在關閉，容器釋放後再讀 provider。
      onRestoreSettled: () => throw StateError('disposed'),
    );
    final session = await t.start();
    t.phone.ignorePut = true;
    await session.stop();
    t.phone.ignorePut = false;
    expect(await t.runner.retryRestore(), isTrue);
    expect(
      records.map((r) => r.message),
      contains('restore settled callback failed'),
    );
  });

  test('restore pending re-arms onServiceStopped', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    t.phone.ignorePut = true;
    await session.stop();
    expect(t.runner.restorePending, isTrue);
    expect(t.service.onServiceStopped, isNotNull);

    t.phone.ignorePut = false;
    t.service.onServiceStopped!();
    await pumpEventQueue();
    expect(t.runner.restorePending, isFalse);
    expect(t.proxies.single.closed, isTrue);
    expect(t.service.onServiceStopped, isNull);
  });

  test('a service stop during a failing restore retries the restore', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    var restores = 0;
    t.phone.intercept = (c) {
      if (c == restoreProxyCommand(null)) {
        restores++;
        t.phone.ignorePut = restores == 1;
        if (restores == 1) t.service.onServiceStopped?.call();
      }
      return null;
    };
    await session.stop();
    await pumpEventQueue();
    expect(restores, 2);
    expect(t.phone.proxy, 'null');
    expect(t.runner.restorePending, isFalse);
    expect(t.proxies.single.closed, isTrue);
    expect(t.service.updates, isEmpty);
    // 補還原排在刪暫存檔之後：shell 依序執行，先補還原會讓停止多等一次還原的時間。
    final events = t.phone.events;
    expect(
      events.indexOf(removeDumpCommand),
      lessThan(events.lastIndexOf(restoreProxyCommand(null))),
    );
  });

  test('a block while the monitor sleeps wakes it at once', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      pollInterval: const Duration(hours: 1),
    );
    final session = await t.start();
    await t.phone.monitorReached(1);
    // 等第一輪做完、迴圈進入睡眠，才走「叫醒睡眠中的迴圈」那條路。
    await pumpEventQueue();
    t.blocked!();
    await t.phone.monitorReached(2).timeout(const Duration(seconds: 5));
    await session.stop();
  });

  test('a redeem finishing after stop is logged as discarded', () async {
    final records = _records('capture.monitor');
    final requested = Completer<void>();
    final release = Completer<http.Response>();
    final t = _Rig(
      client: MockClient((_) {
        requested.complete();
        return release.future;
      }),
      rounds: [
        _dump([_url('t1')]),
      ],
    );
    final session = await t.start();
    await requested.future;
    final stopping = session.stop();
    await pumpEventQueue();
    release.complete(_ok());
    await stopping;
    await pumpEventQueue();
    final messages = records.map((r) => r.message);
    expect(messages, contains('credential discarded after stop pool_id=2001'));
    expect(messages, isNot(contains('credential captured pool_id=2001')));
  });

  group('resident reader', () {
    /// 讓 runner 用 [reader] 當讀取程式的 rig。
    _Rig readerRig(
      _FakeReader reader, {
      List<Uint8List?> rounds = const [],
      Duration pollInterval = const Duration(milliseconds: 1),
      Duration readingToastDelay = const Duration(milliseconds: 40),
      http.Client? client,
    }) => _Rig(
      client: client ?? MockClient((_) async => _ok()),
      rounds: rounds,
      pollInterval: pollInterval,
      readingToastDelay: readingToastDelay,
      apkPath: _apk,
      openReader: ({required exec, required apkPath}) async => reader,
    );

    /// 讓 runner 的 openReader 丟 [error] 的 rig。
    _Rig failingRig(
      Object error, {
      List<Uint8List?> rounds = const [],
      int maxShellFailures = 3,
    }) => _Rig(
      client: MockClient((_) async => _ok()),
      rounds: rounds,
      maxShellFailures: maxShellFailures,
      apkPath: _apk,
      openReader: ({required exec, required apkPath}) async => throw error,
    );

    /// 記錄每次 [readerKillCommand] 執行當下 monitor 已被呼叫的次數。
    List<int> trackKills(_Rig t) {
      final killsAt = <int>[];
      t.phone.intercept = (c) {
        if (c == readerKillCommand) killsAt.add(t.phone.monitorCalls);
        return null;
      };
      return killsAt;
    }

    test(
      'reader mode redeems a url from reader text without running dump',
      () async {
        final reader = _FakeReader();
        final t = readerRig(reader);
        final session = await t.start();
        reader.say('位於 ${_url('t1')} 的網頁');
        await session.credentials.first;
        expect(t.service.announces, ['read:2001']);
        expect(t.phone.monitorCalls, 0);
        await session.stop();
        expect(t.phone.monitorCalls, 0);
      },
    );

    test('reader timeout falls back to the dump loop', () async {
      final t = failingRig(
        const ReaderTimeout(),
        rounds: [
          _dump([_url('t1')]),
        ],
      );
      final records = _records('capture.reader');
      final killsAt = trackKills(t);
      final session = await t.start();
      await session.credentials.first;
      expect(killsAt, hasLength(2));
      expect(killsAt.last, 0, reason: 'killed before the first dump');
      expect(t.phone.monitorCalls, greaterThanOrEqualTo(1));
      expect(
        records.map((r) => r.message),
        contains('reader fallback reason=timeout'),
      );
      await session.stop();
    });

    test('any launch exception falls back to the dump loop', () async {
      final records = _records('capture.reader');
      final t = failingRig(
        StateError('bind failed'),
        rounds: [
          _dump([_url('t1')]),
        ],
      );
      final session = await t.start();
      await session.credentials.first;
      expect(
        records.map((r) => r.message),
        contains('reader fallback reason=launchFailed'),
      );
      await session.stop();
    });

    test('a failing kill command never counts as a shell failure', () async {
      final t = failingRig(
        const ReaderTimeout(),
        maxShellFailures: 1,
        rounds: [
          _dump([_url('t1')]),
        ],
      );
      t.phone.intercept = (c) =>
          c == readerKillCommand ? throw StateError('exit 1') : null;
      final session = await t.start();
      await session.credentials.first;
      await session.stop();
    });

    test('fallback after disconnect keeps the redeemed tickets', () async {
      final reader = _FakeReader();
      final t = readerRig(
        reader,
        rounds: [
          _dump([_url('t1'), _url('t2')]),
        ],
      );
      final killsAt = trackKills(t);
      final session = await t.start();
      final got = <Object>[];
      final sub = session.credentials.listen(got.add);
      reader.say(_url('t1'));
      await pumpEventQueue();
      expect(got, hasLength(1));
      reader.disconnect();
      await t.phone.monitorReached(1);
      await pumpEventQueue();
      expect(got, hasLength(2));
      expect(t.service.announces, ['read:2001', 'read:2001']);
      expect(reader.stopCalls, 1);
      expect(killsAt, hasLength(2));
      expect(killsAt.last, 0, reason: 'killed before the first dump');
      await sub.cancel();
      await session.stop();
    });

    test('reader mode retries a failed redeem up to the attempt cap', () async {
      var gets = 0;
      final reader = _FakeReader();
      final t = readerRig(
        reader,
        client: MockClient((_) async {
          if (++gets == 1) throw http.ClientException('network down');
          return _ok();
        }),
      );
      final session = await t.start();
      reader.say(_url('t1'));
      await session.credentials.first;
      expect(gets, 2);
      expect(t.service.announces, ['read:2001']);
      await session.stop();
    });

    test('reader mode gives up after the attempt cap and stops retrying', () {
      fakeAsync((async) {
        var gets = 0;
        final reader = _FakeReader();
        final t = readerRig(
          reader,
          pollInterval: const Duration(seconds: 1),
          client: MockClient((_) async {
            gets++;
            throw http.ClientException('network down');
          }),
        );
        CaptureSession? session;
        unawaited(t.start().then((s) => session = s));
        async.flushMicrotasks();
        reader.say(_url('t1'));
        async.elapse(const Duration(seconds: 10));
        expect(gets, 3);
        expect(t.service.announces, ['read:2001']);
        // 放棄後不能再排任何重試計時器（即使只是空轉）。
        expect(async.pendingTimers, isEmpty);
        unawaited(session!.stop());
        async.flushMicrotasks();
      });
    });

    test(
      'the same ticket in two texts is not attempted twice at once',
      () async {
        var gets = 0;
        final reader = _FakeReader();
        final t = readerRig(
          reader,
          pollInterval: const Duration(hours: 1),
          client: MockClient((_) async {
            gets++;
            throw http.ClientException('network down');
          }),
        );
        final session = await t.start();
        reader.say(_url('t1'));
        reader.say('另一段 ${_url('t1')}');
        await pumpEventQueue(times: 50);
        expect(gets, 1);
        await session.stop();
      },
    );

    test('a redeem retry pending at halt is not executed', () async {
      var gets = 0;
      final reader = _FakeReader();
      final t = readerRig(
        reader,
        pollInterval: const Duration(milliseconds: 50),
        client: MockClient((_) async {
          gets++;
          throw http.ClientException('network down');
        }),
      );
      final session = await t.start();
      reader.say(_url('t1'));
      await pumpEventQueue();
      expect(gets, 1);
      await session.stop();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(gets, 1);
    });

    test(
      'a redeem failing during the disconnect drain schedules no retry into dump mode',
      () async {
        final reader = _FakeReader();
        final hold = Completer<void>();
        var gets = 0;
        var inFlight = 0;
        var maxInFlight = 0;
        final t = readerRig(
          reader,
          pollInterval: const Duration(milliseconds: 20),
          rounds: List.filled(10, _dump([_url('t1')])),
          client: MockClient((_) async {
            final first = ++gets == 1;
            maxInFlight = ++inFlight > maxInFlight ? inFlight : maxInFlight;
            try {
              if (first) {
                await hold.future;
              } else {
                await Future<void>.delayed(const Duration(milliseconds: 30));
              }
              throw http.ClientException('network down');
            } finally {
              inFlight--;
            }
          }),
        );
        final session = await t.start();
        reader.say(_url('t1'));
        await pumpEventQueue();
        reader.disconnect();
        await pumpEventQueue();
        hold.complete();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(gets, 3);
        expect(maxInFlight, 1);
        await session.stop();
      },
    );

    test(
      'a handling error keeps the reader queue alive and logs no url',
      () async {
        final records = _records('capture');
        final reader = _FakeReader();
        final t = readerRig(reader);
        final session = await t.start();
        // 查詢字串含截斷的 UTF-8 百分比編碼，ticketOf 會丟例外。
        reader.say('${_url('bad')}&x=%E0%A4%A');
        await pumpEventQueue();
        reader.say(_url('t1'));
        await session.credentials.first;
        for (final r in records) {
          final text = '${r.message} ${r.error} ${r.stackTrace}';
          expect(text, isNot(contains('ticket=')));
          expect(text, isNot(contains('silverpalacegame')));
        }
        await session.stop();
      },
    );

    test('an apk path error falls back to dump', () async {
      final records = _records('capture.reader');
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        rounds: [
          _dump([_url('t1')]),
        ],
        apkPathFn: () async => throw StateError('boom'),
      );
      final session = await t.start();
      await session.credentials.first;
      expect(
        records.map((r) => r.message),
        contains('reader fallback reason=noApkPath'),
      );
      await session.stop();
    });

    test('stop during reader startup starts no monitor', () async {
      final reader = _FakeReader();
      final opening = Completer<ReaderLink>();
      final entered = Completer<void>();
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        apkPath: _apk,
        openReader: ({required exec, required apkPath}) {
          entered.complete();
          return opening.future;
        },
      );
      final session = await t.start();
      await entered.future;
      final stopping = session.stop();
      await pumpEventQueue();
      opening.complete(reader);
      await stopping;
      await pumpEventQueue();
      expect(reader.stopCalls, 1);
      expect(t.phone.monitorCalls, 0);
      expect(t.phone.events.where((e) => e == readerKillCommand), hasLength(2));
    });

    test('stop during a hung reader startup does not wait for it', () async {
      final entered = Completer<void>();
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        apkPath: _apk,
        openReader: ({required exec, required apkPath}) {
          entered.complete();
          return Completer<ReaderLink>().future;
        },
      );
      final session = await t.start();
      await entered.future;
      await session.stop().timeout(const Duration(seconds: 2));
      expect(t.phone.monitorCalls, 0);
      expect(t.phone.proxy, 'null');
    });

    test(
      'a real reader link that connects but never gets ready falls back to dump',
      () async {
        final records = _records('capture.reader');
        final t = _Rig(
          client: MockClient((_) async => _ok()),
          rounds: [
            _dump([_url('t1')]),
          ],
          apkPath: _apk,
          openReader: ({required exec, required apkPath}) => ReaderLink.open(
            exec: exec,
            apkPath: apkPath,
            readyTimeout: const Duration(milliseconds: 300),
          ),
        );
        t.phone.intercept = (c) {
          if (!c.contains('CLASSPATH=')) return null;
          final m = RegExp(r'ScreenReader (\d+) ([0-9a-f]+) ').firstMatch(c)!;
          unawaited(() async {
            final s = await Socket.connect(
              InternetAddress.loopbackIPv4,
              int.parse(m.group(1)!),
            );
            addTearDown(s.destroy);
            s.write('hello ${m.group(2)}\n');
          }());
          return Uint8List(0);
        };
        final session = await t.start();
        await session.credentials.first.timeout(const Duration(seconds: 5));
        expect(
          records.map((r) => r.message),
          contains('reader fallback reason=timeout'),
        );
        await session.stop();
      },
    );

    test('the reader is stopped on capture stop', () async {
      final reader = _FakeReader();
      final t = readerRig(reader);
      final session = await t.start();
      await pumpEventQueue();
      await session.stop();
      expect(reader.stopCalls, 1);
      expect(t.phone.events.last, removeDumpCommand);
      expect(t.phone.events, contains(restoreProxyCommand(null)));
    });

    test('apk path unavailable falls back to dump', () async {
      final records = _records('capture.reader');
      final t = _Rig(
        client: MockClient((_) async => _ok()),
        rounds: [
          _dump([_url('t1')]),
        ],
      );
      final session = await t.start();
      await session.credentials.first;
      expect(
        records.map((r) => r.message),
        contains('reader fallback reason=noApkPath'),
      );
      await session.stop();
    });

    test(
      'the reading toast still shows in reader mode when no text arrives',
      () async {
        final reader = _FakeReader();
        final t = readerRig(reader, pollInterval: const Duration(hours: 1));
        final session = await t.start();
        await pumpEventQueue();
        t.blocked!();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(t.service.announces, ['reading']);
        await session.stop();
      },
    );
  });
}
