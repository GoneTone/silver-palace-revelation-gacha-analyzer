import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';

void main() {
  group('ItemImageIndex.lookupImage', () {
    test('命中回 entry', () {
      const entry = ItemImageEntry(
        iconUrl: 'https://x/card.png',
        noImage: false,
        permanentNoImage: false,
      );
      final index = ItemImageIndex(items: const {1211: entry});
      expect(index.lookupImage(1211), entry);
    });

    test('未命中回 null', () {
      const index = ItemImageIndex.empty();
      expect(index.lookupImage(1211), isNull);
    });

    test('負取 entry 也能查到（noImage=true）', () {
      const index = ItemImageIndex(
        items: {
          21010024: ItemImageEntry(
            iconUrl: null,
            noImage: true,
            permanentNoImage: false,
          ),
        },
      );
      final e = index.lookupImage(21010024)!;
      expect(e.noImage, isTrue);
      expect(e.iconUrl, isNull);
    });
  });

  group('ItemImageEntry.hasIcon', () {
    test('正取（iconUrl 非空、非負取）→ true', () {
      const e = ItemImageEntry(
        iconUrl: 'https://x/card.png',
        noImage: false,
        permanentNoImage: false,
      );
      expect(e.hasIcon, isTrue);
    });

    test('負取 → false', () {
      const e = ItemImageEntry(
        iconUrl: null,
        noImage: true,
        permanentNoImage: false,
      );
      expect(e.hasIcon, isFalse);
    });

    test('iconUrl 為空字串 → false', () {
      const e = ItemImageEntry(
        iconUrl: '',
        noImage: false,
        permanentNoImage: false,
      );
      expect(e.hasIcon, isFalse);
    });
  });

  group('ItemImageIndexStorage', () {
    late Directory tempDir;
    late ItemImageIndexStorage storage;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('item_image_index_test_');
      storage = ItemImageIndexStorage(tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('load 缺檔回空 index', () async {
      final index = await storage.load();
      expect(index.items, isEmpty);
    });

    test('save → load roundtrip（正取）', () async {
      final original = ItemImageIndex(
        items: const {
          1211: ItemImageEntry(
            iconUrl: 'https://x/card.png',
            noImage: false,
            permanentNoImage: false,
          ),
        },
      );
      await storage.save(original);
      final loaded = await storage.load();
      final e = loaded.lookupImage(1211)!;
      expect(e.iconUrl, 'https://x/card.png');
      expect(e.noImage, isFalse);
      expect(e.permanentNoImage, isFalse);
    });

    test('save → load roundtrip（負取 + 永久負取）', () async {
      final original = ItemImageIndex(
        items: const {
          21010024: ItemImageEntry(
            iconUrl: null,
            noImage: true,
            permanentNoImage: false,
          ),
          21040084: ItemImageEntry(
            iconUrl: null,
            noImage: true,
            permanentNoImage: true,
          ),
        },
      );
      await storage.save(original);
      final loaded = await storage.load();
      expect(loaded.lookupImage(21010024)!.permanentNoImage, isFalse);
      expect(loaded.lookupImage(21040084)!.permanentNoImage, isTrue);
      expect(loaded.lookupImage(21010024)!.noImage, isTrue);
    });

    test('atomic write 不留 .tmp 殘檔', () async {
      await storage.save(const ItemImageIndex.empty());
      final tmp = File('${tempDir.path}/item_image_index.json.tmp');
      expect(await tmp.exists(), isFalse);
    });

    test('save 兩次 → 後者覆蓋', () async {
      await storage.save(
        const ItemImageIndex(
          items: {
            1: ItemImageEntry(
              iconUrl: 'a',
              noImage: false,
              permanentNoImage: false,
            ),
          },
        ),
      );
      await storage.save(
        const ItemImageIndex(
          items: {
            2: ItemImageEntry(
              iconUrl: 'b',
              noImage: false,
              permanentNoImage: false,
            ),
          },
        ),
      );
      final loaded = await storage.load();
      expect(loaded.lookupImage(1), isNull);
      expect(loaded.lookupImage(2)!.iconUrl, 'b');
    });

    test('解析失敗回空 index（不 throw）', () async {
      final f = File('${tempDir.path}/item_image_index.json');
      await f.writeAsString('{not json');
      final loaded = await storage.load();
      expect(loaded.items, isEmpty);
    });

    test('JSON key 為 resource_id 字串，可正確解析回 int', () async {
      final f = File('${tempDir.path}/item_image_index.json');
      await f.writeAsString(
        jsonEncode({
          'version': 1,
          'items': {
            '1211': {
              'icon_url': 'https://x/card.png',
              'illustration_url': 'https://x/illust.png',
              'no_image': false,
              'permanent_no_image': false,
            },
          },
        }),
      );
      final loaded = await storage.load();
      expect(loaded.lookupImage(1211)!.iconUrl, 'https://x/card.png');
    });

    test('clearAll → 空 index', () async {
      await storage.save(
        const ItemImageIndex(
          items: {
            1211: ItemImageEntry(
              iconUrl: 'a',
              noImage: false,
              permanentNoImage: false,
            ),
          },
        ),
      );
      await storage.clearAll();
      final loaded = await storage.load();
      expect(loaded.items, isEmpty);
    });

    test('purgeNonImageFiles 刪掉內容不是圖片的快取檔，保留圖片與 index', () async {
      await storage.save(const ItemImageIndex.empty());
      await File(
        '${tempDir.path}/1_icon.webp',
      ).writeAsString('<!DOCTYPE html><html></html>');
      await File(
        '${tempDir.path}/2_icon.webp',
      ).writeAsBytes([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]);
      await File(
        '${tempDir.path}/3_illustration.png',
      ).writeAsBytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);

      final removed = await storage.purgeNonImageFiles();

      expect(removed, 1);
      expect(File('${tempDir.path}/1_icon.webp').existsSync(), isFalse);
      expect(File('${tempDir.path}/2_icon.webp').existsSync(), isTrue);
      expect(File('${tempDir.path}/3_illustration.png').existsSync(), isTrue);
      expect(
        File('${tempDir.path}/item_image_index.json').existsSync(),
        isTrue,
      );
    });

    test('purgeNonImageFiles 只檢查圖片快取檔名，其他檔案與子目錄不碰', () async {
      const html = '<!DOCTYPE html><html></html>';
      await File('${tempDir.path}/1_illustration_x.webp').writeAsString(html);
      await File('${tempDir.path}/2_icon.webp.tmp').writeAsString(html);
      await File('${tempDir.path}/desktop.ini').writeAsString('[x]');
      await Directory('${tempDir.path}/lang_catalog').create();
      await File(
        '${tempDir.path}/3_icon_y.png',
      ).writeAsBytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);

      final removed = await storage.purgeNonImageFiles();

      expect(removed, 1);
      expect(
        File('${tempDir.path}/1_illustration_x.webp').existsSync(),
        isFalse,
      );
      expect(File('${tempDir.path}/2_icon.webp.tmp').existsSync(), isTrue);
      expect(File('${tempDir.path}/desktop.ini').existsSync(), isTrue);
      expect(Directory('${tempDir.path}/lang_catalog').existsSync(), isTrue);
      expect(File('${tempDir.path}/3_icon_y.png').existsSync(), isTrue);
    });

    test('purgeNonImageFiles 只執行一次（之後不再掃描）', () async {
      const html = '<!DOCTYPE html><html></html>';
      await File('${tempDir.path}/1_icon.webp').writeAsString(html);
      expect(await storage.purgeNonImageFiles(), 1);

      await File('${tempDir.path}/2_icon.webp').writeAsString(html);
      expect(await storage.purgeNonImageFiles(), 0);
      expect(File('${tempDir.path}/2_icon.webp').existsSync(), isTrue);
    });

    test('wipeCacheDirectory 刪光圖檔並重建目錄', () async {
      await File('${tempDir.path}/1211_icon.png').writeAsBytes([1, 2, 3]);
      await File(
        '${tempDir.path}/1211_illustration.png',
      ).writeAsBytes([4, 5, 6]);
      await storage.wipeCacheDirectory();
      expect(await tempDir.exists(), isTrue);
      final remaining = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.png'))
          .toList();
      expect(remaining, isEmpty);
    });

    test('wipeCacheDirectory 目錄不存在時建空目錄', () async {
      final parent = await Directory.systemTemp.createTemp('item_image_wipe_');
      addTearDown(() async {
        if (await parent.exists()) await parent.delete(recursive: true);
      });
      final dir = Directory('${parent.path}/missing');
      expect(await dir.exists(), isFalse);
      final s = ItemImageIndexStorage(dir);
      await s.wipeCacheDirectory();
      expect(await dir.exists(), isTrue);
      expect(dir.listSync(), isEmpty);
    });

    test('deleteIllustrationCacheFiles 只刪立繪、保留 icon、回傳刪除數', () async {
      await File('${tempDir.path}/1211_icon.png').writeAsBytes([1, 2, 3]);
      await File(
        '${tempDir.path}/1211_illustration.png',
      ).writeAsBytes([4, 5, 6]);
      await File(
        '${tempDir.path}/21010024_illustration.jpg',
      ).writeAsBytes([7, 8, 9]);

      final removed = await storage.deleteIllustrationCacheFiles();

      expect(removed, 2);
      expect(
        File('${tempDir.path}/1211_illustration.png').existsSync(),
        isFalse,
      );
      expect(
        File('${tempDir.path}/21010024_illustration.jpg').existsSync(),
        isFalse,
      );
      expect(File('${tempDir.path}/1211_icon.png').existsSync(), isTrue);
    });

    test('deleteIllustrationCacheFiles 目錄不存在回 0、不丟例外', () async {
      final parent = await Directory.systemTemp.createTemp('item_image_del_');
      addTearDown(() async {
        if (await parent.exists()) await parent.delete(recursive: true);
      });
      final dir = Directory('${parent.path}/missing');
      final s = ItemImageIndexStorage(dir);
      expect(await s.deleteIllustrationCacheFiles(), 0);
    });

    test('ItemImageEntry.kind round-trips through storage save/load', () async {
      final dir = await Directory.systemTemp.createTemp('iii_kind');
      addTearDown(() => dir.delete(recursive: true));
      final storage = ItemImageIndexStorage(dir);
      await storage.save(
        ItemImageIndex(
          items: {
            1211: const ItemImageEntry(
              iconUrl: 'https://x/icon.webp',
              noImage: false,
              permanentNoImage: false,
              kind: 'kind:character',
            ),
          },
        ),
      );
      final loaded = await storage.load();
      expect(loaded.lookupImage(1211)!.kind, 'kind:character');
    });

    test('ItemImageEntry.kind defaults to null when absent in JSON', () async {
      final dir = await Directory.systemTemp.createTemp('iii_kind_legacy');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/item_image_index.json');
      await file.writeAsString(
        '{"version":2,"items":{"1211":{"icon_url":"u","no_image":false,'
        '"permanent_no_image":false,"detail_by_lang":{}}}}',
      );
      final loaded = await ItemImageIndexStorage(dir).load();
      expect(loaded.lookupImage(1211)!.kind, isNull);
    });

    test('sourceId round-trips', () async {
      final original = ItemImageIndex(
        items: const {
          -11: ItemImageEntry(
            iconUrl: 'https://sp.csxylic.com/icons/a.webp',
            noImage: false,
            permanentNoImage: false,
            sourceId: 11051501,
          ),
          2: ItemImageEntry(
            iconUrl: 'https://x/w.webp',
            noImage: false,
            permanentNoImage: false,
          ),
        },
      );
      await storage.save(original);
      final loaded = await storage.load();
      expect(loaded.lookupImage(-11)!.sourceId, 11051501);
      expect(loaded.lookupImage(2)!.sourceId, isNull);
    });

    test(
      'an index saved before outfit groups loads with empty groups',
      () async {
        await File('${tempDir.path}/item_image_index.json').writeAsString(
          jsonEncode({
            'version': 2,
            'items': {
              '7': {
                'icon_url': 'https://x/7.webp',
                'no_image': false,
                'permanent_no_image': false,
                'detail_by_lang': {
                  'zh-Hant': {
                    'title': '',
                    'tags': ['偵探'],
                    'intro': '<p>簡介</p>',
                    'gallery': [
                      {'url': 'https://x/a.webp', 'label': '立繪'},
                    ],
                  },
                },
              },
            },
          }),
        );
        final detail = (await storage.load())
            .lookupImage(7)!
            .detailByLang['zh-Hant']!;
        expect(detail.intro, '<p>簡介</p>');
        expect(detail.gallery.single.label, '立繪');
        expect(detail.gallery.single.group, '');
        expect(detail.groupDescriptions, isEmpty);
      },
    );

    test('detailByLang round-trips title, tags, intro and gallery', () async {
      final original = ItemImageIndex(
        items: const {
          -1501: ItemImageEntry(
            iconUrl: 'https://sp.csxylic.com/icons/a.webp',
            noImage: false,
            permanentNoImage: false,
            detailByLang: {
              'zh-Hant': ItemDetailL10n(
                title: '灰姑娘',
                tags: ['燃燒', '兇手', '戰技輸出'],
                intro: '簡介',
                gallery: [
                  ItemGalleryImage(
                    url: 'https://sp.csxylic.com/icons/a-full.webp',
                    label: '立繪',
                    group: '魔法一夜',
                  ),
                ],
                groupDescriptions: {'魔法一夜': '接受命運之人的邀約'},
              ),
              'en': ItemDetailL10n(
                title: 'Cinderella',
                tags: [],
                intro: 'Intro',
                gallery: [],
              ),
            },
          ),
        },
      );
      await storage.save(original);
      final e = (await storage.load()).lookupImage(-1501)!;
      final zh = e.detailByLang['zh-Hant']!;
      expect(zh.title, '灰姑娘');
      expect(zh.tags, ['燃燒', '兇手', '戰技輸出']);
      expect(zh.intro, '簡介');
      expect(zh.gallery.single.url, 'https://sp.csxylic.com/icons/a-full.webp');
      expect(zh.gallery.single.label, '立繪');
      expect(zh.gallery.single.group, '魔法一夜');
      expect(zh.groupDescriptions, {'魔法一夜': '接受命運之人的邀約'});
      expect(e.detailByLang['en']!.title, 'Cinderella');
      expect(e.detailByLang['en']!.gallery, isEmpty);
    });

    test('v1（無 detail_by_lang）載入 → detailByLang 空、其餘欄位保留', () async {
      final f = File('${tempDir.path}/item_image_index.json');
      await f.writeAsString(
        jsonEncode({
          'version': 1,
          'items': {
            '1503': {
              'icon_url': 'https://x/role_1503.webp',
              'illustration_url': 'https://x/old_illust.webp',
              'no_image': false,
              'permanent_no_image': false,
            },
          },
        }),
      );
      final loaded = await storage.load();
      final e = loaded.lookupImage(1503)!;
      expect(e.iconUrl, 'https://x/role_1503.webp');
      expect(e.detailByLang, isEmpty);
    });
  });

  group('itemIconCacheFile', () {
    final baseDir = Directory.systemTemp;

    test('組合為 <resourceId>_icon.<ext>', () {
      final f = itemIconCacheFile(
        baseDir: baseDir,
        resourceId: 1211,
        url: 'https://x/card.png',
      );
      expect(f.path, endsWith('1211_icon.png'));
    });

    test('無副檔名時 fallback png', () {
      final f = itemIconCacheFile(
        baseDir: baseDir,
        resourceId: 1211,
        url: 'https://x/card',
      );
      expect(f.path, endsWith('1211_icon.png'));
    });

    test('帶 query string 不影響 ext 推導', () {
      final f = itemIconCacheFile(
        baseDir: baseDir,
        resourceId: 1211,
        url: 'https://x/card.webp?token=abc',
      );
      expect(f.path, endsWith('1211_icon.webp'));
    });
  });

  group('needsItemImageFetch', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('needs_fetch_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('index 無紀錄 → true', () {
      expect(
        needsItemImageFetch(existing: null, cacheDir: tempDir, resourceId: 1),
        isTrue,
      );
    });

    test('負取非永久 → true', () {
      const e = ItemImageEntry(
        iconUrl: null,
        noImage: true,
        permanentNoImage: false,
      );
      expect(
        needsItemImageFetch(existing: e, cacheDir: tempDir, resourceId: 1),
        isTrue,
      );
    });

    test('永久負取 → false', () {
      const e = ItemImageEntry(
        iconUrl: null,
        noImage: true,
        permanentNoImage: true,
      );
      expect(
        needsItemImageFetch(existing: e, cacheDir: tempDir, resourceId: 1),
        isFalse,
      );
    });

    test('正取且 cache 檔存在 → false', () async {
      const e = ItemImageEntry(
        iconUrl: 'https://x/card.webp',
        noImage: false,
        permanentNoImage: false,
      );
      await itemIconCacheFile(
        baseDir: tempDir,
        resourceId: 1,
        url: e.iconUrl!,
      ).writeAsBytes([1, 2, 3]);
      expect(
        needsItemImageFetch(existing: e, cacheDir: tempDir, resourceId: 1),
        isFalse,
      );
    });

    test('正取但 cache 檔遺失（手動刪快取）→ true', () {
      const e = ItemImageEntry(
        iconUrl: 'https://x/card.webp',
        noImage: false,
        permanentNoImage: false,
      );
      expect(
        needsItemImageFetch(existing: e, cacheDir: tempDir, resourceId: 1),
        isTrue,
      );
    });
  });

  group('writeImageFileAtomic', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('write_atomic_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('寫入完整 bytes 且不留 .tmp 殘檔', () async {
      final target = File('${tempDir.path}/1211_icon.webp');
      await writeImageFileAtomic(target, [1, 2, 3, 4]);
      expect(await target.readAsBytes(), [1, 2, 3, 4]);
      expect(await File('${target.path}.tmp').exists(), isFalse);
    });

    test('覆蓋既有檔（後者勝）', () async {
      final target = File('${tempDir.path}/1211_icon.webp');
      await writeImageFileAtomic(target, [1, 2, 3]);
      await writeImageFileAtomic(target, [9, 9]);
      expect(await target.readAsBytes(), [9, 9]);
    });

    test('父目錄不存在時自動建立（手動刪快取後仍可寫）', () async {
      final target = File('${tempDir.path}/gone/1211_icon.webp');
      await writeImageFileAtomic(target, [1, 2, 3]);
      expect(await target.readAsBytes(), [1, 2, 3]);
    });
  });

  group('itemIllustrationCacheFile', () {
    final baseDir = Directory.systemTemp;

    test('組合為 <resourceId>_illustration_<urlToken>.<ext>', () {
      final f = itemIllustrationCacheFile(
        baseDir: baseDir,
        resourceId: 1211,
        url: 'https://x/T_IconRole_Pile_a_UI.jpg',
      );
      expect(f.path, endsWith('1211_illustration_T_IconRole_Pile_a_UI.jpg'));
    });

    test('同角色不同造型 URL → 不同檔（不互相覆蓋）', () {
      final a = itemIllustrationCacheFile(
        baseDir: baseDir,
        resourceId: 1211,
        url: 'https://x/skin_a.webp',
      );
      final b = itemIllustrationCacheFile(
        baseDir: baseDir,
        resourceId: 1211,
        url: 'https://x/skin_b.webp',
      );
      expect(a.path, isNot(b.path));
      expect(a.path, contains('_illustration_')); // 快取用量／清除仍比對得到
    });
  });

  group('looksLikeImageBytes', () {
    test('PNG／JPEG／WebP／GIF 開頭 → true', () {
      expect(looksLikeImageBytes([0x89, 0x50, 0x4E, 0x47, 0, 0]), isTrue);
      expect(looksLikeImageBytes([0xFF, 0xD8, 0xFF, 0xE0]), isTrue);
      expect(
        looksLikeImageBytes([
          ...'RIFF'.codeUnits,
          1,
          2,
          3,
          4,
          ...'WEBP'.codeUnits,
        ]),
        isTrue,
      );
      expect(looksLikeImageBytes('GIF89a'.codeUnits), isTrue);
    });

    test('HTML 或太短 → false', () {
      expect(looksLikeImageBytes('<!DOCTYPE html>'.codeUnits), isFalse);
      expect(looksLikeImageBytes([0x89, 0x50]), isFalse);
    });
  });
}
