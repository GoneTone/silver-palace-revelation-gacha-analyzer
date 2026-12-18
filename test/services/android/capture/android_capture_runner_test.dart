import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/android_capture_runner.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/error_page_reader.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';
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

  /// 收到的 update。
  final updates = <String>[];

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
  Future<void> update({required String title, required String text}) async =>
      updates.add('$title|$text');

  @override
  Future<void> stop() async {
    events.add('service.stop');
    stopCalls++;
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

  /// 假 ShellExec。
  Future<Uint8List> exec(String command) async {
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
      if (i >= rounds.length) return Uint8List(0);
      final r = rounds[i];
      if (r == null) throw StateError('shell down');
      return r;
    }
    events.add(command);
    if (command == 'settings get global http_proxy') {
      return utf8.encode(proxy);
    }
    if (command.startsWith('settings put global http_proxy 127.0.0.1:') &&
        !ignorePut) {
      proxy = command.substring(command.lastIndexOf(' ') + 1);
    }
    return Uint8List(0);
  }
}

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
  }) {
    phone
      ..rounds = [...rounds]
      ..proxy = proxy;
    service = _FakeService(phone.events)..startResult = startOk;
    runner = AndroidCaptureRunner(
      exec: phone.exec,
      service: service,
      httpClient: client,
      pollInterval: const Duration(milliseconds: 1),
      maxShellFailures: maxShellFailures,
      shellTimeout: shellTimeout,
    );
  }

  /// 假手機。
  final phone = _Phone();

  /// 服務是否啟動成功。
  final bool startOk;

  /// 假服務。
  late final _FakeService service;

  /// 被測物件。
  late final AndroidCaptureRunner runner;

  /// 啟動擷取。
  Future<CaptureSession> start() => runner.start(_notice);
}

/// 測試用通知文字。
const _notice = CaptureNotice(
  notificationChannelName: 'ch',
  title: 't',
  text: 'x',
  cancelLabel: 'c',
);

/// 斷言丟出指定種類的 [CaptureFailure]。
Matcher _failure(CaptureFailureKind kind) =>
    isA<CaptureFailure>().having((f) => f.kind, 'kind', kind);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  test('start failure after proxy set restores it', () async {
    final t = _Rig(
      client: MockClient((_) async => _ok()),
      proxy: '1.2.3.4:8080',
    );
    t.phone.ignorePut = true;
    await expectLater(
      t.start(),
      throwsA(_failure(CaptureFailureKind.proxyApply)),
    );
    expect(t.phone.events, contains(restoreProxyCommand('1.2.3.4:8080')));
    expect(t.service.stopCalls, 1);
  });

  test('service start failure undoes proxy', () async {
    final t = _Rig(client: MockClient((_) async => _ok()), startOk: false);
    await expectLater(
      t.start(),
      throwsA(_failure(CaptureFailureKind.startFailed)),
    );
    expect(t.phone.events.where((e) => e.startsWith('settings put')), isEmpty);
  });

  test('service stopped emits interrupted', () async {
    final t = _Rig(client: MockClient((_) async => _ok()));
    final session = await t.start();
    final errors = <Object>[];
    session.credentials.listen((_) {}, onError: errors.add);
    t.service.onServiceStopped!();
    await Future<void>.delayed(const Duration(milliseconds: 20));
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
}
