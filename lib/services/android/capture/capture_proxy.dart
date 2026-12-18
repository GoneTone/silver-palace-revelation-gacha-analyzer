import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../gacha_host.dart';

/// 連上游伺服器的函式；測試可注入替身。
typedef UpstreamConnector = Future<Socket> Function(String host, int port);

/// 請求標頭的長度上限（位元組），超過就只關掉該條連線。
const _maxHeaderBytes = 64 * 1024;

/// 標頭結尾標記 `\r\n\r\n`。
final _headerEnd = Uint8List.fromList(const [13, 10, 13, 10]);

/// 回給被擋下連線與上游失敗的 502 回應。
final _badGateway = latin1.encode(
  'HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n',
);

/// 回給 CONNECT 成功的回應。
final _connectOk = latin1.encode('HTTP/1.1 200 Connection Established\r\n\r\n');

/// 回給無法解析的請求的 400 回應。
final _badRequest = latin1.encode(
  'HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n',
);

/// 擷取期間手機全域代理指向的本機轉送代理：一律原樣轉送、不解密，只拒絕連往抽卡網域的 CONNECT。
class CaptureProxy {
  CaptureProxy._(this._server, this._connect);

  /// 日誌記錄器。
  static final _log = Logger('capture.proxy');

  /// 監聽中的伺服器。
  final ServerSocket _server;

  /// 連上游的函式。
  final UpstreamConnector _connect;

  /// 進行中的連線（含上游），[close] 時一併關閉。
  final _live = <Socket>{};

  /// 擋下抽卡網域 CONNECT 的次數。
  int blockedCount = 0;

  /// 在 loopback 隨機連接埠啟動代理；[connect] 預設為帶 [upstreamTimeout] 的 [Socket.connect]。
  static Future<CaptureProxy> start({
    UpstreamConnector? connect,
    Duration upstreamTimeout = const Duration(seconds: 10),
  }) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = CaptureProxy._(
      server,
      connect ??
          (host, port) => Socket.connect(host, port, timeout: upstreamTimeout),
    );
    server.listen(
      proxy._handle,
      onError: (Object e, StackTrace st) =>
          _log.warning('proxy server error', e, st),
    );
    _log.info('proxy listening on port=${server.port}');
    return proxy;
  }

  /// 代理實際綁定的連接埠。
  int get port => _server.port;

  /// 停止接受新連線並關閉所有進行中的連線。
  Future<void> close() async {
    await _server.close();
    for (final s in _live.toList()) {
      s.destroy();
    }
    _live.clear();
  }

  /// 登記 [socket] 以便 [close] 時關閉，連線結束後自動移除。
  void _track(Socket socket) {
    _live.add(socket);
    socket.done.then(
      (_) => _live.remove(socket),
      onError: (_) {
        _live.remove(socket);
      },
    );
  }

  /// 處理一條新連線：先讀完請求標頭，再依內容分派；任何錯誤都只影響這條連線。
  void _handle(Socket client) {
    _track(client);
    final buf = BytesBuilder(copy: false);
    late final StreamSubscription<Uint8List> sub;
    sub = client.listen(
      (data) {
        buf.add(data);
        final bytes = buf.toBytes();
        final end = _indexOf(bytes, _headerEnd);
        if (end < 0) {
          if (bytes.length > _maxHeaderBytes) {
            _log.warning('request header too large, closing connection');
            client.destroy();
          }
          return;
        }
        sub.pause();
        _dispatch(client, sub, bytes, end + _headerEnd.length).catchError((
          Object e,
          StackTrace st,
        ) {
          _log.warning('connection failed', e, st);
          client.destroy();
        });
      },
      onError: (Object e, StackTrace st) {
        _log.warning('client socket error', e, st);
        client.destroy();
      },
      onDone: client.destroy,
      cancelOnError: true,
    );
  }

  /// 依請求行分派：CONNECT 走隧道（抽卡網域則拒絕），絕對網址的 HTTP 請求改寫後轉送。
  Future<void> _dispatch(
    Socket client,
    StreamSubscription<Uint8List> sub,
    Uint8List bytes,
    int headEnd,
  ) async {
    final head = latin1.decode(bytes, allowInvalid: true).substring(0, headEnd);
    final lines = head.split('\r\n');
    final requestLine = lines.first.split(' ');
    if (requestLine.length != 3) return _reject(client, _badRequest);
    final [method, target, version] = requestLine;
    final rest = bytes.sublist(headEnd);

    if (method.toUpperCase() == 'CONNECT') {
      final hp = _splitHostPort(target, 443);
      if (hp == null) return _reject(client, _badRequest);
      if (isGachaHost(hp.$1)) {
        blockedCount++;
        _log.info('blocked gacha CONNECT count=$blockedCount');
        return _reject(client, _badGateway);
      }
      final upstream = await _openUpstream(client, hp.$1, hp.$2);
      if (upstream == null) return;
      client.add(_connectOk);
      if (rest.isNotEmpty) upstream.add(rest);
      _pipe(client, sub, upstream);
      return;
    }

    final uri = Uri.tryParse(target);
    if (uri == null || uri.scheme != 'http' || uri.host.isEmpty) {
      return _reject(client, _badRequest);
    }
    final hostHeader = lines
        .skip(1)
        .map((l) => l.split(':'))
        .where((p) => p.length > 1 && p.first.trim().toLowerCase() == 'host')
        .map((p) => p.sublist(1).join(':').trim())
        .firstOrNull;
    final hp =
        (hostHeader == null ? null : _splitHostPort(hostHeader, 80)) ??
        (uri.host, uri.hasPort ? uri.port : 80);
    final upstream = await _openUpstream(client, hp.$1, hp.$2);
    if (upstream == null) return;
    final originForm =
        '${uri.path.isEmpty ? '/' : uri.path}'
        '${uri.hasQuery ? '?${uri.query}' : ''}';
    final newHead = head.replaceFirst(
      lines.first,
      '$method $originForm $version',
    );
    // shortcut: 同一條連線後續請求不再改寫，現代瀏覽器對代理都用 CONNECT，需要時再補。
    upstream.add([...latin1.encode(newHead), ...rest]);
    _pipe(client, sub, upstream);
  }

  /// 連上游；失敗就回 502 並回傳 null（log 不帶 host）。
  Future<Socket?> _openUpstream(Socket client, String host, int port) async {
    try {
      final upstream = await _connect(host, port);
      _track(upstream);
      return upstream;
    } catch (e, st) {
      _log.warning('upstream connect failed', e, st);
      await _reject(client, _badGateway);
      return null;
    }
  }

  /// 對 [client] 送出 [response] 後關閉連線。
  Future<void> _reject(Socket client, List<int> response) async {
    try {
      client.add(response);
      await client.flush();
    } catch (_) {
      // 對方已斷線，直接關掉即可。
    }
    client.destroy();
  }

  /// 雙向轉送 [client] 與 [upstream]，任一邊結束就半關另一邊，錯誤則兩邊都關。
  void _pipe(
    Socket client,
    StreamSubscription<Uint8List> sub,
    Socket upstream,
  ) {
    void fail(Object e, StackTrace st) {
      _log.warning('tunnel error', e, st);
      client.destroy();
      upstream.destroy();
    }

    sub
      ..onData(upstream.add)
      ..onError(fail)
      ..onDone(() => upstream.close().catchError((_) {}));
    upstream.listen(
      client.add,
      onError: fail,
      onDone: () => client.close().catchError((_) {}),
      cancelOnError: true,
    );
    sub.resume();
  }
}

/// 把 `host:port`（或 `[v6]:port`、只有 host）拆成 (host, port)；無效回傳 null。
(String, int)? _splitHostPort(String value, int defaultPort) {
  var host = value;
  var port = defaultPort;
  final colon = value.lastIndexOf(':');
  if (colon >= 0 && !value.endsWith(']')) {
    host = value.substring(0, colon);
    final p = int.tryParse(value.substring(colon + 1));
    if (p == null || p < 1 || p > 65535) return null;
    port = p;
  }
  if (host.startsWith('[') && host.endsWith(']')) {
    host = host.substring(1, host.length - 1);
  }
  return host.isEmpty ? null : (host, port);
}

/// 在 [data] 中找 [pattern] 第一次出現的位置，找不到回傳 -1。
int _indexOf(Uint8List data, Uint8List pattern) {
  for (var i = 0; i <= data.length - pattern.length; i++) {
    var j = 0;
    while (j < pattern.length && data[i + j] == pattern[j]) {
      j++;
    }
    if (j == pattern.length) return i;
  }
  return -1;
}
