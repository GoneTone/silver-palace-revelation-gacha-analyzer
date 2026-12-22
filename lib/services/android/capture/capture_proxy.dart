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

/// 要被改寫掉的 Connection 標頭行。
final _connectionHeader = RegExp(r'^connection\s*:', caseSensitive: false);

/// 一律要拿掉的 Proxy-Connection 標頭行。
final _proxyConnectionHeader = RegExp(
  r'^proxy-connection\s*:',
  caseSensitive: false,
);

/// 協定升級（如 WebSocket）請求的 Upgrade 標頭行。
final _upgradeHeader = RegExp(r'^upgrade\s*:', caseSensitive: false);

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
  /// 以已綁定的 [_server] 與連上游的 [_connect] 建立；外部請用 [start]。
  CaptureProxy._(
    this._server,
    this._connect,
    this._headerTimeout,
    this._onGachaBlocked,
  );

  /// 日誌記錄器。
  static final _log = Logger('capture.proxy');

  /// 監聽中的伺服器。
  final ServerSocket _server;

  /// 連上游的函式。
  final UpstreamConnector _connect;

  /// 連線後必須在這段時間內送完請求標頭，否則關閉。
  final Duration _headerTimeout;

  /// 進行中的連線（含上游），[close] 時一併關閉。
  final _live = <Socket>{};

  /// 擋下抽卡網域 CONNECT 時呼叫。
  final void Function()? _onGachaBlocked;

  /// 是否已呼叫 [close]；之後才連上的上游要立刻關掉。
  bool _closed = false;

  /// 擋下抽卡網域 CONNECT 的內部計數。
  int _blockedCount = 0;

  /// 擋下抽卡網域 CONNECT 的次數。
  int get blockedCount => _blockedCount;

  /// 在 loopback 隨機連接埠啟動代理；[connect] 預設為帶 [upstreamTimeout] 的 [Socket.connect]，[headerTimeout] 內沒送完請求標頭的連線會被關閉；擋下抽卡網域的 CONNECT 時呼叫 [onGachaBlocked]。
  static Future<CaptureProxy> start({
    UpstreamConnector? connect,
    Duration upstreamTimeout = const Duration(seconds: 10),
    Duration headerTimeout = const Duration(seconds: 30),
    void Function()? onGachaBlocked,
  }) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = CaptureProxy._(
      server,
      connect ??
          (host, port) => Socket.connect(host, port, timeout: upstreamTimeout),
      headerTimeout,
      onGachaBlocked,
    );
    server.listen(
      proxy._handle,
      onError: (Object e) => _log.warning('proxy server error ${_errInfo(e)}'),
    );
    _log.info('proxy listening on port=${server.port}');
    return proxy;
  }

  /// 代理實際綁定的連接埠。
  int get port => _server.port;

  /// 停止接受新連線並關閉所有進行中的連線。
  Future<void> close() async {
    _closed = true;
    await _server.close();
    for (final s in _live.toList()) {
      s.destroy();
    }
    _live.clear();
  }

  /// 登記 [socket] 以便 [close] 時關閉，連線結束後自動移除。
  void _track(Socket socket) {
    _live.add(socket);
    // done／close() 實際是 Future<Socket>，錯誤處理回 null 會變成未捕捉錯誤，所以用 ignore()。
    socket.done.whenComplete(() => _live.remove(socket)).ignore();
  }

  /// 處理一條新連線：先讀完請求標頭，再依內容分派；任何錯誤都只影響這條連線。
  void _handle(Socket client) {
    _track(client);
    final buf = BytesBuilder(copy: false);
    final headerTimer = Timer(_headerTimeout, () {
      _log.warning('request header timed out, closing connection');
      client.destroy();
    });
    late final StreamSubscription<Uint8List> sub;
    sub = client.listen(
      (data) {
        buf.add(data);
        final bytes = buf.toBytes();
        final end = _indexOf(bytes, _headerEnd);
        if (end < 0 ? bytes.length > _maxHeaderBytes : end > _maxHeaderBytes) {
          _log.warning('request header too large, closing connection');
          headerTimer.cancel();
          client.destroy();
          return;
        }
        if (end < 0) return;
        headerTimer.cancel();
        sub.pause();
        _dispatch(client, sub, bytes, end + _headerEnd.length).catchError((
          Object e,
        ) {
          _log.warning('connection failed ${_errInfo(e)}');
          client.destroy();
        });
      },
      onError: (Object e) {
        _log.warning('client socket error ${_errInfo(e)}');
        headerTimer.cancel();
        client.destroy();
      },
      onDone: () {
        headerTimer.cancel();
        client.destroy();
      },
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
        _blockedCount++;
        _log.info('blocked gacha CONNECT count=$_blockedCount');
        _onGachaBlocked?.call();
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
    final afterScheme = target.substring('http://'.length);
    final pathStart = afterScheme.indexOf(RegExp(r'[/?]'));
    final originForm = pathStart < 0
        ? '/'
        : afterScheme[pathStart] == '?'
        ? '/${afterScheme.substring(pathStart)}'
        : afterScheme.substring(pathStart);
    // 拿掉 Proxy-Connection；一般請求的 Connection 也改成 close，讓原站回完就關線，後續請求不會被灌進同一個上游。
    // 真正的升級（如 ws://）要同時帶 Upgrade 與含 upgrade 的 Connection，保留用戶端的 Connection，否則升級會失敗。
    final isUpgrade =
        lines.any((l) => _upgradeHeader.hasMatch(l)) &&
        lines.any(
          (l) =>
              _connectionHeader.hasMatch(l) &&
              l.toLowerCase().contains('upgrade'),
        );
    final headers = lines
        .skip(1)
        .where(
          (l) =>
              l.isNotEmpty &&
              !_proxyConnectionHeader.hasMatch(l) &&
              (isUpgrade || !_connectionHeader.hasMatch(l)),
        );
    final newHead = [
      '$method $originForm $version',
      ...headers,
      if (!isUpgrade) 'Connection: close',
      '',
      '',
    ].join('\r\n');
    upstream.add([...latin1.encode(newHead), ...rest]);
    _pipe(client, sub, upstream);
  }

  /// 連上游；失敗就回 502 並回傳 null（log 不帶 host）。
  Future<Socket?> _openUpstream(Socket client, String host, int port) async {
    try {
      final upstream = await _connect(host, port);
      if (_closed) {
        upstream.destroy();
        client.destroy();
        return null;
      }
      _track(upstream);
      return upstream;
    } catch (e) {
      _log.warning('upstream connect failed ${_errInfo(e)}');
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
    void fail(Object e) {
      _log.warning('tunnel error ${_errInfo(e)}');
      client.destroy();
      upstream.destroy();
    }

    // 用 addStream 轉送：對方收完才繼續讀，否則下載大檔時整份內容會堆在記憶體裡。
    void pump(Stream<Uint8List> from, Socket to) {
      var ended = false;
      final watched = from.transform(
        StreamTransformer<Uint8List, Uint8List>.fromHandlers(
          handleDone: (sink) {
            ended = true;
            sink.close();
          },
        ),
      );
      to.addStream(watched).then((_) {
        if (ended) {
          to.close().ignore();
        } else {
          // 來源還沒結束 addStream 就完成，代表 [to] 已斷線（不一定有錯誤）；不關掉來源會漏 socket。
          client.destroy();
          upstream.destroy();
        }
      }, onError: fail);
    }

    final fromClient = StreamController<Uint8List>(
      sync: true,
      onPause: sub.pause,
      onResume: sub.resume,
    );
    sub
      ..onData(fromClient.add)
      ..onError(fail)
      ..onDone(fromClient.close);
    pump(fromClient.stream, upstream);
    pump(upstream, client);
    sub.resume();
  }
}

/// 錯誤的安全描述：只含型別與 errno；例外訊息會帶其他 App 的連線目標，所以刻意不傳 `e` 與 stack trace。
String _errInfo(Object e) =>
    'type=${e.runtimeType} errno=${e is SocketException ? e.osError?.errorCode : null}';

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
