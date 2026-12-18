import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/redirect_redeemer.dart';

/// 假的 redirect 網址，`&reg`、`&times` 保持原樣不當成實體。
const _url =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?inapp=1&lang=c_zhtw&packtype=release&pool_id=2001&region=asia&role_id=123456789&ticket=faketicket0001&timeoffset=28800&timestamp=1700000000&udid=0000000000000000&user_id=1&world_id=976&sign=0123456789abcdef0123456789abcdef';

/// 假 token。
const _token = 'fake-token-0123456789012345678901234567890';

/// 含 [token] 的入口頁 HTML。
String _html(String token) =>
    '<script>window.GACHA_ACCESS_TOKEN = "$token";window.GACHA_LIST_URL = "/server/index.php/gacha/get_list";</script>';

/// 兌換時間。
final _now = DateTime.utc(2026, 12, 18);

void main() {
  test('200 with token yields credential', () async {
    final client = MockClient((_) async => http.Response(_html(_token), 200));
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    final cred = (result as Redeemed).credential;
    expect(cred.poolId, '2001');
    expect(cred.accessToken, _token);
    expect(cred.roleId, '123456789');
  });

  test(
    'request url is sent unchanged and redirects are not followed',
    () async {
      late http.BaseRequest seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response(_html(_token), 200);
      });
      await redeemRedirect(client, _url, capturedAt: _now);
      expect(seen.url.toString(), _url);
      expect(seen.followRedirects, isFalse);
    },
  );

  test('200 with empty token is rejected', () async {
    final client = MockClient((_) async => http.Response(_html(''), 200));
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    expect(result, isA<RedeemRejected>());
    expect((result as RedeemRejected).status, 200);
    expect(result.resultCode, isNull);
  });

  test('200 with empty token logs the pool id', () async {
    final records = <LogRecord>[];
    final oldLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final sub = Logger('capture.redeem').onRecord.listen(records.add);
    addTearDown(() {
      sub.cancel();
      Logger.root.level = oldLevel;
    });
    final client = MockClient((_) async => http.Response(_html(''), 200));
    await redeemRedirect(client, _url, capturedAt: _now);
    expect(
      records.where((r) => r.level == Level.WARNING).map((r) => r.message),
      contains(startsWith('redeem rejected status=200 pool_id=2001 ')),
    );
  });

  test('302 exposes result code', () async {
    final client = MockClient(
      (_) async => http.Response(
        '',
        302,
        headers: {
          'location': '/c_zhtw/gacha?lang=c_zhtw&result=invalid_ticket&t=1',
        },
      ),
    );
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    expect((result as RedeemRejected).status, 302);
    expect(result.resultCode, 'invalid_ticket');
  });

  test('network error is failed', () async {
    final client = MockClient((_) async => throw http.ClientException('x'));
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    expect(result, isA<RedeemFailed>());
  });

  test('malformed url is failed', () async {
    final client = MockClient((_) async => http.Response('', 200));
    final result = await redeemRedirect(
      client,
      'http://[bad',
      capturedAt: _now,
    );
    expect(result, isA<RedeemFailed>());
  });

  test('302 without location is rejected without result code', () async {
    final client = MockClient((_) async => http.Response('', 302));
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    expect((result as RedeemRejected).status, 302);
    expect(result.resultCode, isNull);
  });

  test('302 with malformed location is rejected without result code', () async {
    final client = MockClient(
      (_) async => http.Response('', 302, headers: {'location': 'http://[bad'}),
    );
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    expect((result as RedeemRejected).status, 302);
    expect(result.resultCode, isNull);
  });

  test('500 is rejected without result code', () async {
    final client = MockClient((_) async => http.Response('', 500));
    final result = await redeemRedirect(client, _url, capturedAt: _now);
    expect((result as RedeemRejected).status, 500);
    expect(result.resultCode, isNull);
  });

  test('any exception is failed', () async {
    for (final error in <Exception>[
      const HttpException('x'),
      const TlsException('x'),
      const FormatException('x'),
    ]) {
      final client = MockClient((_) async => throw error);
      final result = await redeemRedirect(client, _url, capturedAt: _now);
      expect(result, isA<RedeemFailed>(), reason: '$error');
    }
  });

  test('timeout is failed', () async {
    final client = MockClient((_) => Completer<http.Response>().future);
    final result = await redeemRedirect(
      client,
      _url,
      capturedAt: _now,
      timeout: const Duration(milliseconds: 20),
    );
    expect((result as RedeemFailed).error, isA<TimeoutException>());
  });

  test('format exception never leaks the ticket into logs', () async {
    const ticket = 'fake-ticket-abcdef0123456789abcdef01';
    const badUrl =
        'ttps://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?ticket=$ticket&x=1:99x';
    final records = <LogRecord>[];
    final oldLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(() {
      sub.cancel();
      Logger.root.level = oldLevel;
    });
    final client = MockClient(
      (_) async => throw FormatException('bad', badUrl, badUrl.length),
    );
    final result = await redeemRedirect(client, badUrl, capturedAt: _now);
    expect(result, isA<RedeemFailed>());
    final mine = records.where((r) => r.loggerName == 'capture.redeem');
    expect(mine, isNotEmpty);
    for (final r in mine) {
      expect(r.message, isNot(contains(ticket)));
      expect(r.error?.toString() ?? '', isNot(contains(ticket)));
      expect(r.stackTrace?.toString() ?? '', isNot(contains(ticket)));
    }
  });
}
