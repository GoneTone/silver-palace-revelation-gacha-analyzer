import 'package:xml/xml.dart';

import '../../gacha_host.dart';
import '../silver_palace_game_package.dart';

/// 錯誤頁 dump 在手機上的暫存路徑。
const dumpPath = '/data/local/tmp/sp_capture.xml';

/// 刪除 dump 暫存檔的指令。
const removeDumpCommand = 'rm -f $dumpPath';

/// 監看指令：遊戲在前景時才 dump 並印出 XML，否則沒有輸出。
///
/// 暫存檔含完整網址（ticket、sign 等），dump 前後都刪掉，失敗時也不會讀到上次留下的檔；
/// dump 失敗印出 `dump-failed`，與「遊戲不在前景」的空輸出區分（root shell 會丟掉 stderr）。
/// `grep -m1` 提早結束會讓 dumpsys 在 stderr 印 Broken pipe，adb shell 會把它混進輸出，所以要丟掉。
const monitorCommand =
    "dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|mResumedActivity' | grep -q $silverPalacePackagePrefix && "
    '{ $removeDumpCommand; uiautomator dump $dumpPath >/dev/null 2>&1; '
    'cat $dumpPath 2>/dev/null || echo dump-failed; $removeDumpCommand; }';

/// 在文字中找網址的樣式；到空白、引號、`<>`、`)` 與全形標點為止，空白只算 ASCII（`&nbsp` 還原前是 U+00A0，要留在網址內）。
final _urlPattern = RegExp('https://[^ \\t\\r\\n\u3000"\'<>)）】》〉」』。，、；：！？]+');

/// HTML legacy 實體名稱（可省略分號者），依序對應 U+00A0 到 U+00FF。
const _legacyEntityNames = [
  'nbsp', 'iexcl', 'cent', 'pound', 'curren', 'yen', 'brvbar', 'sect', //
  'uml', 'copy', 'ordf', 'laquo', 'not', 'shy', 'reg', 'macr',
  'deg', 'plusmn', 'sup2', 'sup3', 'acute', 'micro', 'para', 'middot',
  'cedil', 'sup1', 'ordm', 'raquo', 'frac14', 'frac12', 'frac34', 'iquest',
  'Agrave', 'Aacute', 'Acirc', 'Atilde', 'Auml', 'Aring', 'AElig', 'Ccedil',
  'Egrave', 'Eacute', 'Ecirc', 'Euml', 'Igrave', 'Iacute', 'Icirc', 'Iuml',
  'ETH', 'Ntilde', 'Ograve', 'Oacute', 'Ocirc', 'Otilde', 'Ouml', 'times',
  'Oslash', 'Ugrave', 'Uacute', 'Ucirc', 'Uuml', 'Yacute', 'THORN', 'szlig',
  'agrave', 'aacute', 'acirc', 'atilde', 'auml', 'aring', 'aelig', 'ccedil',
  'egrave', 'eacute', 'ecirc', 'euml', 'igrave', 'iacute', 'icirc', 'iuml',
  'eth', 'ntilde', 'ograve', 'oacute', 'ocirc', 'otilde', 'ouml', 'divide',
  'oslash', 'ugrave', 'uacute', 'ucirc', 'uuml', 'yacute', 'thorn', 'yuml',
];

/// 比對 U+00A0 到 U+00FF 的單一字元。
final _latin1Symbol = RegExp('[\u00A0-\u00FF]');

/// 把錯誤頁依 legacy 實體解出的字元還原成 `&name`；真正的網址只含 ASCII，所以這些字元必然來自實體。
///
/// 還原不了的：`&amp`、`&lt`、`&gt`、`&quot` 解出的是 ASCII，分不出來；`&COPY`、`&REG` 等大寫寫法會還原成小寫。目前網址的參數名都撞不到。
String _restoreLegacyEntities(String url) => url.replaceAllMapped(
  _latin1Symbol,
  (m) => '&${_legacyEntityNames[m[0]!.codeUnitAt(0) - 0xA0]}',
);

/// 從一段畫面文字取出依出現順序去重的抽卡 redirect 網址。
List<String> redirectUrlsFromText(String text) {
  final urls = <String>{};
  for (final m in _urlPattern.allMatches(text)) {
    // 錯誤頁把網址裡的 `&reg`、`&times` 等顯示成實體字元，還原回原樣。
    final url = _restoreLegacyEntities(m[0]!);
    final uri = Uri.tryParse(url);
    if (uri != null && isGachaRedirectUri(uri)) urls.add(url);
  }
  return urls.toList();
}

/// 從 uiautomator dump 取出依出現順序去重的抽卡 redirect 網址。
///
/// 空輸出（遊戲不在前景）回空清單；有輸出卻不是 XML（dump 失敗）回 null。
List<String>? redirectUrlsFromDump(String xml) {
  if (xml.trim().isEmpty) return const [];
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } on XmlException {
    return null;
  }
  final urls = <String>{};
  for (final node in doc.findAllElements('node')) {
    for (final attr in const ['text', 'content-desc']) {
      final value = node.getAttribute(attr);
      if (value != null) urls.addAll(redirectUrlsFromText(value));
    }
  }
  return urls.toList();
}

/// 取出 [url] 的 `ticket` 參數；沒有該參數回 `null`，空值照實回傳空字串。
String? ticketOf(String url) => Uri.parse(url).queryParameters['ticket'];
