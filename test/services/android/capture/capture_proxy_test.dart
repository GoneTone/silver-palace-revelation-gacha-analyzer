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

/// 模擬被對方重設的上游：`done` 與 `close()` 都以錯誤結束，型別與真實 socket 一樣是 `Future<Socket>`。
class _ResetSocket extends Stream<Uint8List> implements Socket {
  /// 上游送往 client 的資料流。
  final _incoming = StreamController<Uint8List>();

  /// `done` 的完成器。
  final _done = Completer<Socket>();

  /// 讓連線以重設錯誤結束。
  void reset() {
    if (!_done.isCompleted) _done.completeError(const SocketException('reset'));
  }

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _incoming.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  /// 對方已斷線、收不了資料。
  final _broken = Completer<void>();

  /// 模擬對方斷線：真實的 socket 之後 `flush` 不會完成，`addStream` 則沒收完來源就提早完成。
  void breakPipe() => _broken.complete();

  @override
  void add(List<int> data) {}

  @override
  Future<void> flush() => _broken.future;

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    final sub = stream.listen(add);
    await Future.any([sub.asFuture<void>(), _broken.future]);
    await sub.cancel();
  }

  @override
  Future<Socket> close() =>
      Future<Socket>.error(const SocketException('reset'));

  @override
  void destroy() {
    reset();
    _incoming.close();
  }

  @override
  Future<Socket> get done => _done.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 送出後一直卡住的上游，直到 [release]；用來確認代理會等對方收完才繼續讀。
class _StalledSocket extends _ResetSocket {
  /// 代理交給這個 socket 的位元組數。
  int received = 0;

  /// 代理交過來的次數。
  int chunks = 0;

  /// 卡住接收的閘門。
  final _gate = Completer<void>();

  /// 放行卡住的接收。
  void release() => _gate.complete();

  @override
  void add(List<int> data) {
    received += data.length;
    chunks++;
  }

  @override
  Future<void> flush() => _gate.future;

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final data in stream) {
      add(data);
      await _gate.future;
    }
  }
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

  test('blocked gacha connect calls onGachaBlocked', () async {
    var blocked = 0;
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: connectToUpstream,
      onGachaBlocked: () => blocked++,
    );
    final c = await openClient();
    c.write(
      'CONNECT pd-release-asia-gacha.silverpalacegame.com:443 HTTP/1.1\r\nHost: x\r\n\r\n',
    );
    await c.closed;
    expect(blocked, 1);
  });

  test('other hosts do not call onGachaBlocked', () async {
    var blocked = 0;
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: connectToUpstream,
      onGachaBlocked: () => blocked++,
    );
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\nHost: x\r\n\r\n');
    await upstream.connection;
    await c.waitFor((t) => t.contains('200'));
    expect(blocked, 0);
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

  test('a slow receiver stops the proxy from reading the sender', () async {
    final slow = _StalledSocket();
    await proxy.close();
    proxy = await CaptureProxy.start(connect: (_, _) async => slow);
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\nHost: x\r\n\r\n');
    await c.waitFor((t) => t.contains('200'));
    for (var i = 0; i < 10; i++) {
      c.socket.add(Uint8List(1024 * 1024));
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // 一次讀到多少由系統的接收緩衝決定（Linux 可達數 MB），所以看次數、不看大小。
    expect(slow.chunks, 1);

    slow.release();
    await Future.doWhile(() async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return slow.received < 10 * 1024 * 1024;
    }).timeout(const Duration(seconds: 10));
  });

  test('a receiver that breaks mid-transfer closes the sender too', () async {
    final broken = _ResetSocket();
    await proxy.close();
    proxy = await CaptureProxy.start(connect: (_, _) async => broken);
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\nHost: x\r\n\r\n');
    await c.waitFor((t) => t.contains('200'));
    c.write('data');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    broken.breakPipe();
    await c.closed.timeout(const Duration(seconds: 2));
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

  test('websocket upgrade keeps the client Connection header', () async {
    final c = await openClient();
    c.write(
      'GET http://example.com/ws HTTP/1.1\r\nHost: example.com\r\n'
      'Upgrade: websocket\r\nConnection: Upgrade\r\n\r\n',
    );
    final up = await upstream.connection;
    final got = await up.waitFor((t) => t.contains('\r\n\r\n'));
    expect(got, contains('Connection: Upgrade\r\n'));
    expect(got, contains('Upgrade: websocket\r\n'));
    expect(got, isNot(contains('Connection: close')));
  });

  test(
    'upgrade without a Connection header still closes after one request',
    () async {
      final c = await openClient();
      c.write(
        'GET http://example.com/ws HTTP/1.1\r\nHost: example.com\r\n'
        'Upgrade: websocket\r\n\r\n',
      );
      final up = await upstream.connection;
      final got = await up.waitFor((t) => t.contains('\r\n\r\n'));
      expect(got, contains('Connection: close\r\n'));
    },
  );

  test('a header split across writes within the timeout is served', () async {
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: connectToUpstream,
      headerTimeout: const Duration(milliseconds: 300),
    );
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\n');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    c.write('Host: x\r\n\r\n');
    await c.waitFor((t) => t.contains('\r\n\r\n'));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    c.write('ping');
    final up = await upstream.connection;
    expect(await up.waitFor((t) => t == 'ping'), 'ping');
  });

  test('client that never finishes the header is closed', () async {
    await proxy.close();
    proxy = await CaptureProxy.start(
      connect: connectToUpstream,
      headerTimeout: const Duration(milliseconds: 100),
    );
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\nHost: x\r\n');
    await c.closed.timeout(const Duration(seconds: 2));
    expect(connectCalls, isEmpty);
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

  test('a reset upstream leaves no uncaught error', () async {
    final reset = _ResetSocket();
    await proxy.close();
    proxy = await CaptureProxy.start(connect: (_, _) async => reset);
    final c = await openClient();
    c.write('CONNECT login.example.com:443 HTTP/1.1\r\n\r\n');
    await c.waitFor((t) => t.contains('\r\n\r\n'));
    reset.reset();
    await c.socket.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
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
