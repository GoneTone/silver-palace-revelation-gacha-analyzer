import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_proxy.dart';

/// 測試用的 socket 包裝：累積收到的位元組，並可等到內容符合條件或連線關閉。
class _TestSocket {
  /// 包住 [socket] 並開始累積收到的資料。
  _TestSocket(this.socket) {
    socket.done.catchError((_) {});
    socket.listen(
      (data) {
        _received.add(data);
        _notify();
      },
      onDone: _onClosed,
      onError: (_) => _onClosed(),
    );
  }

  /// 底層 socket。
  final Socket socket;

  /// 目前為止收到的位元組。
  final _received = BytesBuilder(copy: true);

  /// 連線關閉時完成。
  final _closed = Completer<void>();

  /// 等待中的條件與其 completer。
  final _waiters = <(bool Function(String), Completer<String>)>[];

  /// 目前為止收到的內容（Latin-1 解碼）。
  String get text => latin1.decode(_received.toBytes());

  /// 連線被對方關閉時完成的 Future。
  Future<void> get closed => _closed.future;

  /// 標記關閉並喚醒所有等待者。
  void _onClosed() {
    if (!_closed.isCompleted) _closed.complete();
    _notify();
  }

  /// 檢查等待中的條件，符合的就完成。
  void _notify() {
    final current = text;
    for (final w in _waiters.toList()) {
      if (w.$1(current)) {
        _waiters.remove(w);
        w.$2.complete(current);
      } else if (_closed.isCompleted) {
        _waiters.remove(w);
        w.$2.complete(current);
      }
    }
  }

  /// 等到收到的內容符合 [test]（或連線關閉）後回傳內容。
  Future<String> waitFor(bool Function(String) test) {
    if (test(text) || _closed.isCompleted) return Future.value(text);
    final c = Completer<String>();
    _waiters.add((test, c));
    return c.future;
  }

  /// 送出 [data]。
  void write(String data) => socket.add(latin1.encode(data));
}

/// 測試用的上游伺服器：記下第一條連線。
class _Upstream {
  /// 以已綁定的 [server] 建立並開始接受連線。
  _Upstream(this.server) {
    server.listen((s) {
      if (!_first.isCompleted) _first.complete(_TestSocket(s));
    });
  }

  /// 底層伺服器。
  final ServerSocket server;

  /// 第一條進來的連線。
  final _first = Completer<_TestSocket>();

  /// 第一條進來的連線（等待到達）。
  Future<_TestSocket> get connection => _first.future;
}

void main() {
  late _Upstream upstream;
  late CaptureProxy proxy;
  late List<(String, int)> connectCalls;
  late Future<Socket> Function(String, int) connectToUpstream;

  setUp(() async {
    upstream = _Upstream(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    connectCalls = [];
    connectToUpstream = (host, port) {
      connectCalls.add((host, port));
      return Socket.connect(InternetAddress.loopbackIPv4, upstream.server.port);
    };
    proxy = await CaptureProxy.start(connect: connectToUpstream);
  });

  tearDown(() async {
    await proxy.close();
    await upstream.server.close();
  });

  /// 連上代理並回傳測試 socket。
  Future<_TestSocket> openClient() async => _TestSocket(
    await Socket.connect(InternetAddress.loopbackIPv4, proxy.port),
  );

  test('connect to gacha host is refused with 502', () async {
    final c = await openClient();
    c.write(
      'CONNECT pd-release-asia-gacha.silverpalacegame.com:443 HTTP/1.1\r\nHost: x\r\n\r\n',
    );
    await c.closed;
    expect(c.text, startsWith('HTTP/1.1 502'));
    expect(proxy.blockedCount, 1);
    expect(connectCalls, isEmpty);
  });

  test('connect to other host is tunnelled', () async {
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\nHost: x\r\n\r\nping');
    final up = await upstream.connection;
    await up.waitFor((t) => t == 'ping');
    up.write('pong');
    final got = await c.waitFor((t) => t.endsWith('pong'));
    expect(got, 'HTTP/1.1 200 Connection Established\r\n\r\npong');
    c.write('more');
    expect(await up.waitFor((t) => t == 'pingmore'), 'pingmore');
    expect(connectCalls, [('login.example.com', 443)]);
    expect(proxy.blockedCount, 0);
  });

  test('spoofed gacha host is tunnelled', () async {
    final c = await openClient();
    c.write(
      'CONNECT evil-gacha.silverpalacegame.com.attacker:443 HTTP/1.1\r\n\r\n',
    );
    await c.waitFor((t) => t.contains('\r\n\r\n'));
    expect(c.text, startsWith('HTTP/1.1 200'));
    expect(proxy.blockedCount, 0);
    expect(connectCalls, [('evil-gacha.silverpalacegame.com.attacker', 443)]);
  });

  test('plain http request is rewritten to origin form', () async {
    final c = await openClient();
    c.write(
      'GET http://example.com/a?b=1 HTTP/1.1\r\nHost: example.com\r\n\r\n',
    );
    final up = await upstream.connection;
    final got = await up.waitFor((t) => t.contains('\r\n\r\n'));
    expect(got.split('\r\n').first, 'GET /a?b=1 HTTP/1.1');
    expect(got, contains('Host: example.com'));
    expect(connectCalls, [('example.com', 80)]);
    up.write('HTTP/1.1 204 No Content\r\n\r\n');
    expect(await c.waitFor((t) => t.contains('204')), contains('204'));
  });

  test('plain http rewrite keeps path and query verbatim', () async {
    final c = await openClient();
    c.write(
      'GET http://example.com/a/../b/%7e?q=%7E&x=1 HTTP/1.1\r\nHost: example.com\r\n\r\n',
    );
    final up = await upstream.connection;
    final got = await up.waitFor((t) => t.contains('\r\n\r\n'));
    expect(got.split('\r\n').first, 'GET /a/../b/%7e?q=%7E&x=1 HTTP/1.1');
  });

  test('plain http without path or with bare query gets a slash', () async {
    final c = await openClient();
    c.write('GET http://example.com?x=1 HTTP/1.1\r\nHost: example.com\r\n\r\n');
    final up = await upstream.connection;
    final got = await up.waitFor((t) => t.contains('\r\n\r\n'));
    expect(got.split('\r\n').first, 'GET /?x=1 HTTP/1.1');
  });

  test('plain http forces connection close', () async {
    final c = await openClient();
    c.write(
      'GET http://example.com/a HTTP/1.1\r\nHost: example.com\r\n'
      'Proxy-Connection: keep-alive\r\nConnection: keep-alive\r\n\r\n',
    );
    final up = await upstream.connection;
    final got = await up.waitFor((t) => t.contains('\r\n\r\n'));
    expect(got, contains('Connection: close\r\n'));
    expect(got.toLowerCase(), isNot(contains('proxy-connection')));
    expect(got.toLowerCase(), isNot(contains('keep-alive')));
  });

  test('connect failures never log the target', () async {
    final records = <LogRecord>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    addTearDown(() => Logger.root.level = level);
    final sub = Logger('capture.proxy').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: (_, _) => throw SocketException(
        'Failed host lookup: example.com, host: 1.2.3.4',
        address: InternetAddress('1.2.3.4'),
      ),
    );
    final c = await openClient();
    c.write('CONNECT example.com:443 HTTP/1.1\r\n\r\n');
    await c.closed;
    final warnings = records.where((r) => r.level >= Level.WARNING);
    expect(warnings, isNotEmpty);
    for (final r in warnings) {
      final all = '${r.message} ${r.error} ${r.stackTrace}';
      expect(all, isNot(contains('example.com')));
      expect(all, isNot(contains('1.2.3.4')));
    }
  });

  test('oversized header closes only that connection', () async {
    final bad = await openClient();
    bad.socket.add(Uint8List(70 * 1024)..fillRange(0, 70 * 1024, 0x41));
    await bad.closed;
    expect(connectCalls, isEmpty);

    final good = await openClient();
    good.write('CONNECT login.example.com:443 HTTP/1.1\r\n\r\n');
    await good.waitFor((t) => t.contains('\r\n\r\n'));
    expect(good.text, startsWith('HTTP/1.1 200'));
  });

  test(
    'header ending beyond the cap in a later chunk is still refused',
    () async {
      final c = await openClient();
      c.write(
        'CONNECT login.example.com:443 HTTP/1.1\r\nX-Pad: ${'a' * (60 * 1024)}',
      );
      await c.socket.flush();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      c.write('${'a' * (10 * 1024)}\r\n\r\n');
      await c.waitFor((t) => t.contains('\r\n\r\n'));
      expect(c.text, isNot(startsWith('HTTP/1.1 200')));
      expect(connectCalls, isEmpty);
    },
  );

  test('malformed request line gets 400', () async {
    final c = await openClient();
    c.write('GARBAGE\r\n\r\n');
    await c.closed;
    expect(c.text, startsWith('HTTP/1.1 400'));
    expect(connectCalls, isEmpty);
  });

  test('upstream connect finishing after close is dropped', () async {
    final pending = Completer<Socket>();
    final called = Completer<void>();
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: (_, _) {
        called.complete();
        return pending.future;
      },
    );
    final c = await openClient();
    c.write(
      'GET http://login.example.com/ HTTP/1.1\r\nHost: login.example.com\r\n\r\n',
    );
    await called.future;
    await proxy.close();
    pending.complete(
      await Socket.connect(InternetAddress.loopbackIPv4, upstream.server.port),
    );
    final up = await upstream.connection;
    await up.closed.timeout(const Duration(seconds: 2));
    expect(up.text, isEmpty);
    await c.closed;
  });

  test('upstream failure returns 502', () async {
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: (_, _) => throw const SocketException('boom'),
    );
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\n\r\n');
    await c.closed;
    expect(c.text, startsWith('HTTP/1.1 502'));
  });

  test('close stops accepting and drops tunnels', () async {
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\n\r\n');
    await c.waitFor((t) => t.contains('\r\n\r\n'));
    final up = await upstream.connection;
    final port = proxy.port;
    await proxy.close();
    await c.closed;
    await up.closed;
    await expectLater(
      Socket.connect(InternetAddress.loopbackIPv4, port),
      throwsA(isA<SocketException>()),
    );
  });
}
