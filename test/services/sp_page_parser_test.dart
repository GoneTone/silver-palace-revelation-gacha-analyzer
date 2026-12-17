import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_type_kind.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/sp_page_parser.dart';

/// 讀 `test/fixtures/sp/` 的樣本檔。
String _fixture(String name) =>
    File('test/fixtures/sp/$name').readAsStringSync();

void main() {
  test('parses a character page in every language', () {
    final d = parseItemPage(
      _fixture('character_1501.html'),
      kind: kItemKindCharacter,
    );
    expect(
      d.keys,
      containsAll([
        'zh-Hans',
        'zh-Hant',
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
      ]),
    );
    expect(d['en']!.title, 'Cinderella');
    expect(d['en']!.tags, ['Ignis', 'Outlaw', 'Skill Striker']);
    expect(d['en']!.intro, startsWith('A Gravelkin woman'));
    expect(d['zh-Hant']!.title, '灰姑娘'); // page-i18n 為 0 → 退回簡中
    expect(d['zh-Hant']!.tags, ['燃燒', '兇手', '戰技輸出']);
    expect(d['zh-Hans']!.tags, ['燃烧', '凶手', '战技输出']);
  });

  test('groups character images by outfit with the outfit description', () {
    final d = parseItemPage(
      _fixture('character_1501.html'),
      kind: kItemKindCharacter,
    );
    final en = d['en']!;
    expect(en.gallery, hasLength(22));
    expect(en.gallery.map((g) => g.group).toSet().toList(), [
      'Cinderella',
      'Night of Enchantment',
      'The New Assistant',
    ]);
    expect(en.gallery.where((g) => g.group == 'Cinderella'), hasLength(8));
    expect(en.gallery.first.label, 'Apparel Preview');
    expect(
      en.gallery.first.url,
      'https://sp.csxylic.com/icons/Character/SkinDisplayIcon/T_SkinDisplayIcon_1501.webp',
    );
    expect(
      en.gallery.firstWhere((g) => g.url.contains('GachaResultCharacter')).url,
      endsWith('T_GachaResultCharacter_1501-full.webp'),
    );
    expect(
      en.groupDescriptions['Cinderella'],
      startsWith("This character&#39;s usual attire"),
    );
    expect(
      en.groupDescriptions['Night of Enchantment'],
      startsWith('This is a night of magic.'),
    );
    final zhHant = d['zh-Hant']!;
    expect(zhHant.gallery.first.group, '灰姑娘'); // page-i18n 為 0 → 退回簡中
    expect(zhHant.gallery.first.label, '服裝展示');
    expect(zhHant.groupDescriptions['灰姑娘'], startsWith('該角色最常用的穿著'));
  });

  test('parses a motive page with stat value and both stories', () {
    final d = parseItemPage(
      _fixture('motive_12052002.html'),
      kind: kItemKindWeapon,
    );
    expect(d['zh-Hant']!.title, '');
    expect(d['zh-Hant']!.tags, ['護衛', '攻擊力百分比 · 14.00%']);
    expect(d['zh-Hant']!.intro, startsWith('「多實用的舊圍裙！')); // 索引 1 在前
    expect(d['zh-Hant']!.intro, contains('<br><br>「十二點的鐘聲')); // 索引 5 在後
    expect(d['zh-Hant']!.gallery, hasLength(7));
    expect(d['zh-Hant']!.gallery.first.group, '初始');
    expect(d['zh-Hant']!.gallery.first.label, '大圖');
    expect(d['zh-Hant']!.gallery.last.group, '心謎揭示');
    expect(d['zh-Hant']!.groupDescriptions, isEmpty);
    expect(
      d['zh-Hant']!.gallery.first.url,
      'https://sp.csxylic.com/icons/Character/Bg/T_Icon_CharacterWeapon_BG_12052002-full.webp',
    );
  });

  test('falls back to lightbox-src when there is no original', () {
    final html = _fixture(
      'character_1501.html',
    ).replaceAll(RegExp(r' data-lightbox-original="[^"]*"'), '');
    final d = parseItemPage(html, kind: kItemKindCharacter);
    expect(
      d['en']!.gallery
          .firstWhere((g) => g.url.contains('GachaResultCharacter'))
          .url,
      'https://sp.csxylic.com/icons/Character/GachaResultCharacter/T_GachaResultCharacter_1501.webp',
    );
  });

  test('returns an empty map for unrelated html', () {
    expect(
      parseItemPage('<html><body></body></html>', kind: kItemKindCharacter),
      isEmpty,
    );
    expect(
      parseItemPage('<html><body></body></html>', kind: kItemKindWeapon),
      isEmpty,
    );
  });

  test('keeps going when page-i18n is missing', () {
    final html = _fixture(
      'character_1501.html',
    ).replaceAll(RegExp(r'<script id="page-i18n"[\s\S]*?</script>'), '');
    final d = parseItemPage(html, kind: kItemKindCharacter);
    expect(d['zh-Hans']!.title, '灰姑娘');
    expect(d['en']!.title, '灰姑娘');
    expect(d['en']!.gallery.first.group, '灰姑娘');
    expect(d['en']!.gallery.first.label, '服装展示');
  });

  test('stripItemNamePrefix drops the first segment only', () {
    expect(stripItemNamePrefix('厄什栗 · 灰姑娘 · 立繪'), '灰姑娘 · 立繪');
    expect(stripItemNamePrefix('Ashley · Avatar'), 'Avatar');
    expect(stripItemNamePrefix('Illustration'), 'Illustration');
  });
}
