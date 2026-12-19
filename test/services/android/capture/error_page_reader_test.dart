import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/error_page_reader.dart';

/// 錯誤頁顯示的假網址，`®` 與 `×` 是 `&reg`、`&times` 被當成實體後的樣子。
const _url =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?inapp=1&lang=c_zhtw&packtype=release&pool_id=2001®ion=asia&role_id=123456789&ticket=faketicket0001&timeoffset=28800×tamp=1700000000&udid=0000000000000000&user_id=1&world_id=976&sign=0123456789abcdef0123456789abcdef';

/// [_url] 還原實體字元後應得到的原始網址。
const _original =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?inapp=1&lang=c_zhtw&packtype=release&pool_id=2001&region=asia&role_id=123456789&ticket=faketicket0001&timeoffset=28800&timestamp=1700000000&udid=0000000000000000&user_id=1&world_id=976&sign=0123456789abcdef0123456789abcdef';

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
  test('redirectUrlsFromText finds a url in plain node text and restores ®ion', () {
    expect(
      redirectUrlsFromText(
        '位於 https://x-gacha.silverpalacegame.com/gacha/redirect?ticket=t1®ion=asia 的網頁',
      ),
      [
        'https://x-gacha.silverpalacegame.com/gacha/redirect?ticket=t1&region=asia',
      ],
    );
  });

  test('redirectUrlsFromText ignores other hosts', () {
    expect(
      redirectUrlsFromText('https://example.com/gacha/redirect?ticket=t1'),
      isEmpty,
    );
  });

  test('extracts redirect url and restores it byte for byte', () {
    expect(redirectUrlsFromDump(_dump(_textNode(_url))), [_original]);
  });

  test('keeps multiple urls in order of appearance', () {
    final second = _url.replaceFirst('faketicket0001', 'faketicket0002');
    expect(redirectUrlsFromDump(_dump(_textNode(second) + _textNode(_url))), [
      _original.replaceFirst('faketicket0001', 'faketicket0002'),
      _original,
    ]);
  });

  test('finds a url present only in content-desc', () {
    final node =
        '<node class="android.view.View" text="" content-desc="${_url.replaceAll('&', '&amp;')}" />';
    expect(redirectUrlsFromDump(_dump(node)), [_original]);
  });

  test('url stops before trailing full-width punctuation and parenthesis', () {
    for (final tail in [
      '）。',
      '，',
      '」',
      '、',
      '；',
      '：',
      '！',
      '？',
      ')',
      '\u3000',
    ]) {
      final node = _textNode('網址：$_url$tail 之後');
      expect(redirectUrlsFromDump(_dump(node)), [_original], reason: tail);
    }
  });

  test('restores every legacy entity character in the url', () {
    final original = _original.replaceFirst(
      'inapp=1',
      'inapp=1&para=1&sect=2&copy=3&not=4&deg=5&yuml=6&nbsp=7&Agrave=8&divide=9',
    );
    final shown = original.replaceFirst(
      'inapp=1&para=1&sect=2&copy=3&not=4&deg=5&yuml=6&nbsp=7&Agrave=8&divide=9',
      'inapp=1¶=1§=2©=3¬=4°=5ÿ=6\u00A0=7À=8÷=9',
    );
    expect(redirectUrlsFromDump(_dump(_textNode(shown))), [original]);
  });

  test('monitor command guards on the game and never leaves the dump behind', () {
    expect(
      monitorCommand,
      "dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|mResumedActivity' | grep -q com.elementagames.silverpalace && "
      '{ rm -f /data/local/tmp/sp_capture.xml; '
      'uiautomator dump /data/local/tmp/sp_capture.xml >/dev/null 2>&1; '
      'cat /data/local/tmp/sp_capture.xml 2>/dev/null || echo dump-failed; '
      'rm -f /data/local/tmp/sp_capture.xml; }',
    );
    expect(removeDumpCommand, 'rm -f /data/local/tmp/sp_capture.xml');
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

  test('non-empty unparsable output returns null', () {
    expect(redirectUrlsFromDump('<hierarchy><node'), isNull);
    expect(redirectUrlsFromDump('dump-failed\n'), isNull);
  });

  test('empty output returns empty', () {
    expect(redirectUrlsFromDump(''), isEmpty);
    expect(redirectUrlsFromDump(' \n'), isEmpty);
  });

  test('ticketOf returns empty string for blank ticket', () {
    expect(ticketOf('https://h/gacha/redirect?a=1&ticket=&b=2'), '');
    expect(ticketOf('https://h/gacha/redirect?a=1'), isNull);
    expect(ticketOf(_url), 'faketicket0001');
  });
}
