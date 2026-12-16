import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';

import '../helpers/fake_gacha_fetcher.dart';

const _url =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect'
    '?inapp=1&lang=c_zhtw&packtype=release&pool_id=1001&region=asia'
    '&role_id=123456789&ticket=T&timeoffset=28800&timestamp=1765700000'
    '&udid=U&user_id=9&world_id=976&sign=S';

/// 組出入口頁 HTML；[list] 為 null 時不放 `GACHA_LIST_URL` 那一行。
String _html({
  String token = 'tok',
  String? list = '/server/index.php/gacha/get_list',
}) =>
    '<script>window.GACHA_LANG = "c_zhtw";\n'
    '${list == null ? '' : 'window.GACHA_LIST_URL = "$list";\n'}'
    'window.GACHA_ACCESS_TOKEN = "$token";</script>';

/// 把 [_url] 的 query 參數 [key] 換成 [value]；[value] 為 null 時移除。
String _urlWith(String key, String? value) {
  final uri = Uri.parse(_url);
  final params = Map<String, String>.from(uri.queryParameters);
  if (value == null) {
    params.remove(key);
  } else {
    params[key] = value;
  }
  return uri.replace(queryParameters: params).toString();
}

final _at = DateTime.utc(2026, 12, 15);

/// 以預設 HTML 解析 [url]。
GachaCredential? _parse(String url, {String? html}) =>
    GachaCredential.fromRedirect(
      url: url,
      html: html ?? _html(),
      capturedAt: _at,
    );

void main() {
  test('parses a redirect page into a single-pool credential', () {
    final c = _parse(_url)!;
    expect(c.poolId, '1001');
    expect(c.playerId, '123456789');
    expect(c.region, 'asia');
    expect(c.worldId, '976');
    expect(c.timeOffset, const Duration(hours: 8));
    expect(c.origin, 'https://pd-release-asia-gacha.silverpalacegame.com');
    expect(c.listPath, '/server/index.php/gacha/get_list');
    expect(c.accessToken, 'tok');
    expect(c.languageCode, 'zh-Hant');
    expect(c.capturedAt, _at);
  });

  test('maps every gacha lang code', () {
    const expected = {
      'c_zhtw': 'zh-Hant',
      'c_zh': 'zh-Hans',
      'c_en': 'en',
      'c_ja': 'ja',
      'c_ko': 'ko',
      'c_id': 'id',
      'c_th': 'th',
      'c_de': 'de',
      'c_fr': 'fr',
      'c_es': 'es',
      'c_pt': 'pt',
      'c_ru': 'ru',
    };
    expected.forEach(
      (k, v) => expect(languageCodeForGachaLang(k), v, reason: k),
    );
    expect(languageCodeForGachaLang('c_xx'), 'en');
  });

  test('ignores a page whose token is empty', () {
    expect(_parse(_url, html: _html(token: '')), isNull);
  });

  test('ignores unknown pools', () {
    expect(_parse(_urlWith('pool_id', '9999')), isNull);
  });

  test('ignores pages missing role_id, lang or timeoffset', () {
    for (final key in ['role_id', 'lang', 'timeoffset']) {
      expect(_parse(_urlWith(key, null)), isNull, reason: key);
    }
    expect(_parse(_urlWith('timeoffset', 'abc')), isNull);
  });

  test('ignores pages missing GACHA_LIST_URL', () {
    expect(_parse(_url, html: _html(list: null)), isNull);
  });

  test('rejects list URLs that leave the origin', () {
    for (final list in ['https://evil.example/x', '//evil.example/x']) {
      expect(
        _parse(_url, html: _html(list: list)),
        isNull,
        reason: list,
      );
    }
  });

  test('keeps region and world_id optional', () {
    final url = Uri.parse(_urlWith('region', null)).replace(
      queryParameters: Map.of(
        Uri.parse(_urlWith('region', null)).queryParameters,
      )..remove('world_id'),
    );
    final c = _parse(url.toString())!;
    expect(c.region, '');
    expect(c.worldId, '');
  });

  test('drops the default port from origin', () {
    final c = _parse(
      _url.replaceFirst('silverpalacegame.com/', 'silverpalacegame.com:443/'),
    )!;
    expect(c.origin, 'https://pd-release-asia-gacha.silverpalacegame.com');
  });

  group('JSON', () {
    test('toJson and fromJson round-trip every field', () {
      final original = testCredential(poolId: '3001', lang: 'c_ja');
      final c = GachaCredential.fromJson(original.toJson())!;
      expect(c.poolId, '3001');
      expect(c.roleId, original.roleId);
      expect(c.region, original.region);
      expect(c.worldId, original.worldId);
      expect(c.lang, 'c_ja');
      expect(c.timeOffset, const Duration(hours: 8));
      expect(c.origin, original.origin);
      expect(c.listPath, original.listPath);
      expect(c.accessToken, original.accessToken);
      expect(c.capturedAt, original.capturedAt);
      expect(c.capturedAt.isUtc, isTrue);
    });

    test('fromJson returns null for an unknown pool or a missing token', () {
      final json = testCredential().toJson();
      expect(GachaCredential.fromJson({...json, 'pool_id': '9999'}), isNull);
      expect(
        GachaCredential.fromJson(Map.of(json)..remove('access_token')),
        isNull,
      );
    });
  });
}
