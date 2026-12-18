import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/error_page_reader.dart';

/// 錯誤頁顯示的假網址，`®` 與 `×` 是 `&reg`、`&times` 被當成實體後的樣子。
const _url =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?inapp=1&lang=c_zhtw&packtype=release&pool_id=2001®ion=asia&role_id=123456789&ticket=faketicket0001&timeoffset=28800×tamp=1700000000&udid=0000000000000000&user_id=1&world_id=976&sign=0123456789abcdef0123456789abcdef';

/// 組出含 [urlNodes] 的 uiautomator dump，其餘節點仿實測的錯誤頁。
String _dump(String urlNodes) =>
    '''<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
<hierarchy rotation="0">
  <node class="android.widget.TextView" text="網頁無法使用" content-desc="" />
  <node class="android.widget.TextView" text="無法載入位於 " content-desc="" />
  $urlNodes
  <node class="android.widget.TextView" text="net::ERR_TUNNEL_CONNECTION_FAILED" content-desc="" />
</hierarchy>''';

/// 把網址放進 `text` 的單一 View 節點。
String _textNode(String url) =>
    '<node class="android.view.View" text="${url.replaceAll('&', '&amp;')}" content-desc="" />';

void main() {
  test('extracts redirect url and restores entities', () {
    final urls = redirectUrlsFromDump(_dump(_textNode(_url)));
    expect(urls, hasLength(1));
    final q = Uri.parse(urls.single).queryParameters;
    expect(q['region'], 'asia');
    expect(q['timestamp'], '1700000000');
    expect(q['pool_id'], '2001');
  });

  test('ignores non gacha urls', () {
    expect(
      redirectUrlsFromDump(_dump(_textNode('https://example.com/x'))),
      isEmpty,
    );
  });

  test('ignores spoofed hosts and wrong paths', () {
    final spoofed = _url.replaceFirst(
      'pd-release-asia-gacha.silverpalacegame.com',
      'evil-gacha.silverpalacegame.com.attacker',
    );
    final wrongPath = _url.replaceFirst('/gacha/redirect', '/gacha/other');
    expect(
      redirectUrlsFromDump(_dump(_textNode(spoofed) + _textNode(wrongPath))),
      isEmpty,
    );
  });

  test('deduplicates the same url across nodes', () {
    final escaped = _url.replaceAll('&', '&amp;');
    final node =
        '<node class="android.view.View" text="$escaped" content-desc="$escaped" />';
    expect(redirectUrlsFromDump(_dump(node)), hasLength(1));
  });

  test('malformed xml returns empty', () {
    expect(redirectUrlsFromDump('<hierarchy><node'), isEmpty);
  });

  test('empty dump returns empty', () {
    expect(redirectUrlsFromDump(''), isEmpty);
  });

  test('ticketOf returns empty string for blank ticket', () {
    expect(ticketOf('https://h/gacha/redirect?a=1&ticket=&b=2'), '');
    expect(ticketOf('https://h/gacha/redirect?a=1'), isNull);
    expect(ticketOf(_url), 'faketicket0001');
  });
}
