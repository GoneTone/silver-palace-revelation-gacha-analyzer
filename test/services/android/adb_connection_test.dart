import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/adb_connection.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/adb_shell_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';

/// 依序回傳 NSD 結果的平台替身。
class _FakePlatform extends LogAccessPlatform {
  /// NSD 用完 [discoveries] 後回傳的連接埠。
  List<int> ports = [5555];

  /// 依序回傳的 NSD 結果；用完後改回傳 [ports]。
  final discoveries = <List<int>>[];

  /// NSD 查詢次數。
  int discoverCalls = 0;

  @override
  Future<List<int>> discoverAdbConnectPorts() async {
    discoverCalls++;
    return discoveries.isNotEmpty ? discoveries.removeAt(0) : ports;
  }
}

/// 回應 `id` 為 shell 使用者的連線替身。
class _Session implements AdbSession {
  @override
  Future<Uint8List> shell(String command) async =>
      Uint8List.fromList(utf8.encode(command == 'id' ? 'uid=2000' : ''));

  @override
  Future<void> close() async {}
}

void main() {
  late _FakePlatform platform;
  late bool connectable;
  late Set<int> refusedPorts;
  late List<int> attemptedPorts;

  setUp(() {
    platform = _FakePlatform();
    connectable = true;
    refusedPorts = {};
    attemptedPorts = [];
  });

  AdbConnection connection({
    Duration connectRetryDelay = Duration.zero,
    int connectRetryAttempts = 3,
  }) => AdbConnection(
    platform: platform,
    makeConnector: (_) async =>
        (port) async => null,
    discoverRetryDelay: Duration.zero,
    connectRetryDelay: connectRetryDelay,
    connectRetryAttempts: connectRetryAttempts,
  );

  AdbShellClient client() => AdbShellClient(
    connect: (port) async {
      attemptedPorts.add(port);
      return connectable && !refusedPorts.contains(port) ? _Session() : null;
    },
    retryDelay: Duration.zero,
    minGap: Duration.zero,
  );

  test('discoverConnectPorts retries until NSD reports a port', () async {
    platform.discoveries.addAll([
      [],
      [],
      [37000],
    ]);
    expect(await connection().discoverConnectPorts(), [37000]);
    expect(platform.discoverCalls, 3);
  });

  group('connect retry after a stale port', () {
    test('rediscovers and connects to the new port', () async {
      // 無線偵錯剛關又開時，NSD 還會回報上一輪的連接埠；要等它跟上。
      platform
        ..ports = [37001, 41002]
        ..discoveries.add([37001]);
      refusedPorts = {37001};
      expect(await connection().connectWithRetry(client()), isTrue);
      expect(attemptedPorts, [37001, 41002]);
    });

    test('gives up after the configured attempts', () async {
      platform.ports = [37001];
      refusedPorts = {37001};
      expect(
        await connection(connectRetryAttempts: 2).connectWithRetry(client()),
        isFalse,
      );
      expect(platform.discoverCalls, 3);
      expect(attemptedPorts, [37001], reason: 'refused ports are not retried');
    });

    test('no port found at all fails without retrying', () async {
      platform.ports = [];
      final c = connection();
      expect(await c.connectWithRetry(client()), isFalse);
      expect(platform.discoverCalls, c.discoverAttempts);
    });

    test('abort during the retry wait stops further attempts', () {
      fakeAsync((async) {
        connectable = false;
        var aborted = false;
        bool? connected;
        connection(connectRetryDelay: const Duration(seconds: 1))
            .connectWithRetry(client(), isAborted: () => aborted)
            .then((c) => connected = c);
        async.elapse(const Duration(milliseconds: 1));
        expect(platform.discoverCalls, 1);
        aborted = true;
        async.elapse(const Duration(seconds: 5));
        expect(connected, isFalse);
        expect(platform.discoverCalls, 1);
      });
    });
  });
}
