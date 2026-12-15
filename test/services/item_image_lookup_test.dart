import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_lookup.dart';
import '../helpers/gacha_record_helpers.dart';

GachaRecord _rec(int resourceId) => GachaRecord(
  level: 3,
  resourceType: '角色',
  cardPoolType: '1',
  name: itemNameForId(resourceId),
  time: DateTime.utc(2026, 5, 21),
);

void main() {
  group('hasItemImage', () {
    test('索引有成功 icon → true', () {
      final index = ItemImageIndex(
        items: {
          resourceIdForItem(1211): const ItemImageEntry(
            iconUrl: 'https://x/card.png',
            noImage: false,
            permanentNoImage: false,
          ),
        },
      );
      expect(hasItemImage(index, _rec(1211)), isTrue);
    });

    test('索引為負取 → false', () {
      final index = ItemImageIndex(
        items: {
          resourceIdForItem(21010024): const ItemImageEntry(
            iconUrl: null,
            noImage: true,
            permanentNoImage: false,
          ),
        },
      );
      expect(hasItemImage(index, _rec(21010024)), isFalse);
    });

    test('索引無此 resourceId（未抓）→ false', () {
      const index = ItemImageIndex.empty();
      expect(hasItemImage(index, _rec(1211)), isFalse);
    });
  });
}
