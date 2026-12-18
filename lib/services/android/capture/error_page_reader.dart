import 'package:xml/xml.dart';

import '../../gacha_host.dart';

/// 遊戲套件名前綴（已知 `com.elementagames.silverpalace.google`）。
const gamePackagePrefix = 'com.elementagames.silverpalace';

/// 錯誤頁 dump 在手機上的暫存路徑。
const dumpPath = '/data/local/tmp/sp_capture.xml';

/// 監看指令：遊戲在前景時才 dump 並印出 XML，否則沒有輸出。
const monitorCommand =
    "dumpsys activity activities | grep -m1 -E 'topResumedActivity|mResumedActivity' | grep -q $gamePackagePrefix && uiautomator dump $dumpPath >/dev/null && cat $dumpPath";

/// 在文字中找網址的樣式。
final _urlPattern = RegExp('https://[^\\s"\'<>]+');

/// 從 uiautomator dump 取出依出現順序去重的抽卡 redirect 網址；解析失敗回空清單。
List<String> redirectUrlsFromDump(String xml) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } on XmlException {
    return const [];
  }
  final urls = <String>{};
  for (final node in doc.findAllElements('node')) {
    for (final attr in const ['text', 'content-desc']) {
      final value = node.getAttribute(attr);
      if (value == null) continue;
      for (final m in _urlPattern.allMatches(value)) {
        // 錯誤頁把網址裡的 `&reg`、`&times` 顯示成實體字元，還原回原樣。
        final url = m[0]!.replaceAll('®', '&reg').replaceAll('×', '&times');
        final uri = Uri.tryParse(url);
        if (uri != null && isGachaRedirectUri(uri)) urls.add(url);
      }
    }
  }
  return urls.toList();
}

/// 取出 [url] 的 `ticket` 參數；沒有該參數回 `null`，空值照實回傳空字串。
String? ticketOf(String url) => Uri.parse(url).queryParameters['ticket'];
