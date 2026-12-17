import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';

import '../helpers/fake_gacha_fetcher.dart';

/// 一筆 API 紀錄，[date] 為伺服器牆上時間字串。
Map<String, Object> _log(String date, {String name = '阿芙', int level = 1}) => {
  'pool_type_name': '固定劇目',
  'item_name': name,
  'item_type_name': '角色',
  'date': date,
  'level': level,
};

/// 組出紀錄 API 的成功回應。
http.Response _page({
  required List<Map<String, Object>> logs,
  required String next,
  int current = 1,
  int total = 99,
}) => http.Response(
  jsonEncode({
    'code': 0,
    'desc': 'ok',
    'data': {
      'page_size': 5,
      'total_page': total,
      'current_page': current,
      'next_cursor': next,
      'log_data': logs,
    },
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// 組出紀錄 API 的錯誤回應。
http.Response _error(String desc) =>
    http.Response(jsonEncode({'code': -1, 'desc': desc}), 200);

/// 第 [day] 日、由新到舊的 [count] 筆紀錄，時間從 [hour] 時往前每筆減 1 小時。
List<Map<String, Object>> _logs(int day, int hour, int count) => [
  for (var i = 0; i < count; i++)
    _log(
      '2026-12-${day.toString().padLeft(2, '0')} '
      '${(hour - i).toString().padLeft(2, '0')}:00:00',
    ),
];

void main() {
  final fetcher = GachaFetcher(rateLimit: Duration.zero);

  /// 依送出的 cursor 回應 [pages]（key 為 cursor），並記下每個請求。
  MockClient pagedClient(
    Map<String, http.Response Function()> pages,
    List<http.Request> sent,
  ) => MockClient((req) async {
    sent.add(req);
    return pages[req.url.queryParameters['cursor']]!();
  });

  test('fetches every page following next_cursor until it is empty', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2', current: 1, total: 3),
      'c2': () =>
          _page(logs: _logs(9, 20, 5), next: 'c3', current: 2, total: 3),
      'c3': () => _page(logs: _logs(8, 20, 2), next: '', current: 3, total: 3),
    }, sent);

    final result = await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
    );

    expect(result.records, hasLength(12));
    expect(result.records.first.time, DateTime(2026, 12, 10, 20));
    expect(result.records.last.time, DateTime(2026, 12, 8, 19));
    expect(sent.map((r) => r.url.queryParameters['cursor']), ['', 'c2', 'c3']);
    expect(sent.map((r) => r.url.queryParameters['page']), ['1', '2', '3']);
    final cred = testCredential();
    for (final r in sent) {
      expect(r.headers['Authorization'], 'Bearer tok');
      expect('${r.url.origin}${r.url.path}', '${cred.origin}${cred.listPath}');
      expect(int.parse(r.url.queryParameters['t']!), greaterThan(0));
    }
  });

  test('stops when current_page reaches total_page', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2', current: 1, total: 1),
    }, sent);

    await fetcher.fetchPool(cred: testCredential(), client: client);

    expect(sent, hasLength(1));
  });

  // 2026-12-16 實測：第 2 頁起伺服器回 total_page=1，只有第 1 頁的值可信（官方前端也只讀第 1 頁）。
  test('ignores total_page after the first page', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2', current: 1, total: 3),
      'c2': () =>
          _page(logs: _logs(9, 20, 5), next: 'c3', current: 2, total: 1),
      'c3': () =>
          _page(logs: _logs(8, 20, 5), next: 'c4', current: 3, total: 1),
    }, sent);

    final result = await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
    );

    expect(result.records, hasLength(15));
    expect(sent, hasLength(3));
  });

  test('stops after the page holding a record older than stopBefore', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2'),
      'c2': () => _page(logs: _logs(9, 20, 5), next: 'c3', current: 2),
      'c3': () => _page(logs: _logs(8, 20, 5), next: '', current: 3),
    }, sent);

    final result = await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
      stopBefore: DateTime(2026, 12, 9, 18),
    );

    expect(sent, hasLength(2));
    expect(result.records, hasLength(10));
  });

  test('keeps paging when a page ends exactly at stopBefore', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2'),
      'c2': () => _page(logs: _logs(9, 20, 5), next: '', current: 2),
    }, sent);

    await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
      stopBefore: DateTime(2026, 12, 10, 16),
    );

    expect(sent, hasLength(2));
  });

  test('returns no records for an empty first page', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: [], next: '', total: 1),
    }, sent);

    final result = await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
    );

    expect(result.records, isEmpty);
    expect(sent, hasLength(1));
  });

  test('retries network_busy and then succeeds', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return calls < 3
          ? _error('network_busy')
          : _page(logs: _logs(10, 20, 2), next: '', total: 1);
    });

    final result = await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
    );

    expect(result.records, hasLength(2));
    expect(calls, 3);
  });

  test('gives up after three network_busy retries', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return _error('network_busy');
    });

    await expectLater(
      fetcher.fetchPool(cred: testCredential(), client: client),
      throwsA(
        isA<GachaApiException>()
            .having((e) => e.desc, 'desc', 'network_busy')
            .having((e) => e.tokenRejected, 'tokenRejected', isFalse),
      ),
    );
    expect(calls, 1 + GachaFetcher.maxBusyRetries);
  });

  test('token errors are rejected without retry', () async {
    for (final desc in [
      'gacha_login_expired',
      'invalid_ticket',
      'invalid_sign',
      'invalid_params',
      'invalid_time',
      'query_failed',
      'invalid_lang',
      'something_new',
    ]) {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return _error(desc);
      });

      await expectLater(
        fetcher.fetchPool(cred: testCredential(), client: client),
        throwsA(
          isA<GachaApiException>()
              .having((e) => e.desc, 'desc', desc)
              .having((e) => e.tokenRejected, 'tokenRejected', isTrue),
        ),
        reason: desc,
      );
      expect(calls, 1, reason: desc);
    }
  });

  test('non-200 status throws GachaHttpStatusException', () async {
    final client = MockClient((_) async => http.Response('', 503));

    await expectLater(
      fetcher.fetchPool(cred: testCredential(), client: client),
      throwsA(
        isA<GachaHttpStatusException>().having(
          (e) => e.statusCode,
          'statusCode',
          503,
        ),
      ),
    );
  });

  test('malformed bodies throw FormatException', () async {
    for (final body in ['not json', '{"code":0,"data":{"log_data":"x"}}']) {
      final client = MockClient((_) async => http.Response(body, 200));
      await expectLater(
        fetcher.fetchPool(cred: testCredential(), client: client),
        throwsFormatException,
        reason: body,
      );
    }
  });

  test('a cursor that does not advance throws FormatException', () async {
    final sent = <http.Request>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2'),
      'c2': () => _page(logs: _logs(9, 20, 5), next: 'c2', current: 2),
    }, sent);

    await expectLater(
      fetcher.fetchPool(cred: testCredential(), client: client),
      throwsFormatException,
    );
  });

  test('stops with FormatException after maxPages pages', () async {
    var served = 0;
    final client = MockClient((req) async {
      served++;
      return _page(
        logs: _logs(10, 20, 5),
        next: 'c$served',
        current: served,
        total: 99999,
      );
    });

    await expectLater(
      fetcher.fetchPool(cred: testCredential(), client: client),
      throwsFormatException,
    );
    expect(served, GachaFetcher.maxPages);
  });

  test('reports each page and the records fetched before it', () async {
    final pages = <(int, int)>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2'),
      'c2': () => _page(logs: _logs(9, 20, 5), next: 'c3', current: 2),
      'c3': () => _page(logs: _logs(8, 20, 1), next: '', current: 3),
    }, []);

    await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
      onPage: (page, fetched) => pages.add((page, fetched)),
    );

    expect(pages, [(1, 0), (2, 5), (3, 10)]);
  });

  test('counts only records newer than stopBefore', () async {
    final pages = <(int, int)>[];
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 5), next: 'c2'),
      // 16:00 與 stopBefore 同一秒：不算新紀錄，也不觸發停止。
      'c2': () => _page(logs: _logs(9, 20, 5), next: 'c3', current: 2),
      'c3': () => _page(logs: _logs(8, 20, 5), next: 'c4', current: 3),
    }, []);

    await fetcher.fetchPool(
      cred: testCredential(),
      client: client,
      stopBefore: DateTime(2026, 12, 9, 16),
      onPage: (page, fetched) => pages.add((page, fetched)),
    );

    expect(pages, [(1, 0), (2, 5), (3, 9)]);
  });

  test('records carry the pool and language of the credential', () async {
    final client = pagedClient({
      '': () => _page(logs: _logs(10, 20, 3), next: '', total: 1),
    }, []);

    final result = await fetcher.fetchPool(
      cred: testCredential(poolId: '3001', lang: 'c_ja'),
      client: client,
    );

    expect(result.records.map((r) => r.cardPoolType), everyElement('3001'));
    expect(result.records.map((r) => r.languageCode), everyElement('ja'));
  });
}
