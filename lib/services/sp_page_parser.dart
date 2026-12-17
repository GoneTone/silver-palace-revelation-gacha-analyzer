import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';

/// Logger 實例（item_image.parser 命名空間）。
final _log = Logger('item_image.parser');

/// 詳情頁 `page-i18n` 裡的網站語言碼（簡中不在裡面，直接用 HTML 原文）。
const _i18nLangs = [
  'zhtw',
  'en',
  'ja',
  'ko',
  'de',
  'es',
  'fr',
  'id',
  'pt',
  'ru',
  'th',
];

/// 把 sp.csxylic.com 的角色頁或動機頁 [html] 解析成各語言的詳情；鍵為 App 語言碼
/// （`zh-Hans` 加上 [_i18nLangs] 對應的 11 種）。頁面上找不到任何欄位時回空 map。
///
/// HTML 本身是簡中：`data-t="N"` 的元素文字、`data-th="N"` 的元素 innerHTML 是簡中原文，
/// 其他語言取 `page-i18n[語言][N]`；值是 `0`、空字串或索引超出時退回簡中。
Map<String, ItemDetailL10n> parseItemPage(String html, {required String kind}) {
  final doc = html_parser.parse(html);
  final i18n = _readI18n(doc);
  final isCharacter = kind == kItemKindCharacter;

  final titleEl = isCharacter
      ? doc.querySelector('.char-stage-sub [data-t]')
      : null;
  final tagParts = isCharacter
      ? [
          for (final e in doc.querySelectorAll('.char-stage-pills [data-t]'))
            (el: e, value: ''),
        ]
      : [
          for (final pill in doc.querySelectorAll(
            '.motive-stage__meta .char-pill',
          ))
            if (pill.querySelector('[data-t]') case final e?)
              (el: e, value: _pillValue(pill)),
        ];
  final introEls = isCharacter
      ? [?doc.querySelector('p.char-stage-bio[data-t]')]
      : (doc.querySelectorAll('blockquote.quote[data-th]')..sort(
          (a, b) => _index(a, 'data-th').compareTo(_index(b, 'data-th')),
        ));
  // 角色圖取「立繪與時裝」區：每套時裝一個 panel，內含服裝展示圖與補充畫廊。
  final images = isCharacter
      ? [
          for (final panel in doc.querySelectorAll('.skin-panel'))
            for (final img in panel.querySelectorAll(
              '.skin-dossier__preview, .material-frame',
            ))
              (
                img: img,
                outfit: panel.querySelector('.skin-dossier__name[data-t]'),
                desc: panel.querySelector('.skin-dossier__desc[data-th]'),
              ),
        ]
      : [
          for (final img in doc.querySelectorAll('img.motive-stage__img'))
            (img: img, outfit: null, desc: null),
        ];

  if (titleEl == null &&
      tagParts.isEmpty &&
      introEls.isEmpty &&
      images.isEmpty) {
    _log.warning('page has no known fields kind=$kind');
    return const {};
  }

  /// 取 [el] 在網站語言 [lang] 的文字（null 為簡中）。
  String textOf(Element el, String? lang) {
    final html = el.attributes.containsKey('data-th');
    final zh = html ? el.innerHtml.trim() : el.text.trim();
    return _translate(i18n, lang, _index(el, html ? 'data-th' : 'data-t'), zh);
  }

  /// 組網站語言 [lang]（null 為簡中）的一張圖庫圖片；角色的分組是時裝名稱，
  /// 動機的分組是標題的第二段（「初始」「心謎揭示」）。
  ItemGalleryImage? imageFor(
    ({Element img, Element? outfit, Element? desc}) e,
    String? lang,
  ) {
    final url = _imageUrl(e.img);
    if (url == null) return null;
    final rest = stripItemNamePrefix(_caption(e.img, i18n, lang));
    final outfit = e.outfit;
    if (outfit != null) {
      return ItemGalleryImage(
        url: url,
        label: rest,
        group: textOf(outfit, lang),
      );
    }
    final i = rest.indexOf(' · ');
    return ItemGalleryImage(
      url: url,
      label: i < 0 ? rest : stripItemNamePrefix(rest),
      group: i < 0 ? '' : rest.substring(0, i),
    );
  }

  /// 組網站語言 [lang]（null 為簡中）的詳情。
  ItemDetailL10n detailFor(String? lang) => ItemDetailL10n(
    title: titleEl == null ? '' : textOf(titleEl, lang),
    tags: [
      for (final p in tagParts)
        p.value.isEmpty
            ? textOf(p.el, lang)
            : '${textOf(p.el, lang)} · ${p.value}',
    ],
    intro: introEls.map((e) => textOf(e, lang)).join('<br><br>'),
    gallery: [for (final e in images) ?imageFor(e, lang)],
    groupDescriptions: {
      for (final e in images)
        if ((e.outfit, e.desc) case (final outfit?, final desc?))
          textOf(outfit, lang): textOf(desc, lang),
    },
  );

  final out = {
    'zh-Hans': detailFor(null),
    for (final lang in _i18nLangs) appLangOfSp(lang): detailFor(lang),
  };
  _log.fine(
    'page parsed kind=$kind tags=${tagParts.length} intro=${introEls.length} '
    'gallery=${images.length} i18n=${i18n.length}',
  );
  return out;
}

/// 去掉圖片標題的第一段（物品名稱）與其後的 `' · '`；沒有分隔符時原樣回傳。
String stripItemNamePrefix(String caption) {
  const sep = ' · ';
  final i = caption.indexOf(sep);
  return i < 0 ? caption : caption.substring(i + sep.length);
}

/// 讀 `<script id="page-i18n">` 的 JSON：網站語言碼 → 字串陣列；缺或格式不符回空 map。
Map<String, List<dynamic>> _readI18n(Document doc) {
  final raw = doc.querySelector('script#page-i18n')?.text;
  if (raw == null) return const {};
  try {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return {
      for (final e in json.entries)
        if (e.value is List) e.key: e.value as List<dynamic>,
    };
  } catch (e, st) {
    _log.warning('page-i18n json invalid', e, st);
    return const {};
  }
}

/// 取 [lang] 語言第 [index] 個翻譯；沒有可用的翻譯時回簡中原文 [zh]。
String _translate(
  Map<String, List<dynamic>> i18n,
  String? lang,
  int? index,
  String zh,
) {
  if (lang == null || index == null) return zh;
  final values = i18n[lang];
  if (values == null || index < 0 || index >= values.length) return zh;
  final v = values[index];
  return v is String && v.isNotEmpty ? v : zh;
}

/// 讀元素 [attr] 屬性的整數索引；沒有或不是整數回 -1（[_translate] 會因此退回簡中）。
int _index(Element el, String attr) =>
    int.tryParse(el.attributes[attr] ?? '') ?? -1;

/// 取動機 pill 直屬文字裡 `·` 之後的數值（例如 `14.00%`）；沒有回空字串。
String _pillValue(Element pill) {
  final text = pill.nodes.whereType<Text>().map((t) => t.text).join().trim();
  final i = text.indexOf('·');
  return i < 0 ? '' : text.substring(i + 1).trim();
}

/// 圖庫圖片網址：優先用原尺寸 `data-lightbox-original`，依序退回
/// `data-lightbox-src`、`src`、`data-src`；相對路徑補上網站根網址。
String? _imageUrl(Element img) {
  for (final attr in const [
    'data-lightbox-original',
    'data-lightbox-src',
    'src',
    'data-src',
  ]) {
    final v = img.attributes[attr];
    if (v == null || v.isEmpty) continue;
    return v.startsWith('http') ? v : '$kSpBaseUrl$v';
  }
  return null;
}

/// 圖片在 [lang] 語言的標題：索引取自 `data-ta` 裡的 `data-lightbox-caption:N`，
/// 簡中原文取 `data-lightbox-caption`（沒有時用 `alt`）。
String _caption(Element img, Map<String, List<dynamic>> i18n, String? lang) {
  final zh =
      img.attributes['data-lightbox-caption'] ?? img.attributes['alt'] ?? '';
  int? index;
  for (final pair in (img.attributes['data-ta'] ?? '').split(',')) {
    final parts = pair.split(':');
    if (parts.length == 2 && parts[0].trim() == 'data-lightbox-caption') {
      index = int.tryParse(parts[1].trim());
    }
  }
  return _translate(i18n, lang, index, zh);
}
