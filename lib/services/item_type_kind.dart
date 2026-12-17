import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';

/// 角色類型聚合鍵；以 `kind:` 前綴與遊戲原始 resourceType 字串（角色／Character…）
/// 區隔，永不碰撞。
const kItemKindCharacter = 'kind:character';

/// 動機類型聚合鍵（沿用鳴潮時代的 `weapon` 名稱）；`kind:` 前綴的用意參見 [kItemKindCharacter]。
const kItemKindWeapon = 'kind:weapon';

/// 解析單筆 [r] 的類型聚合鍵：以 [index] 的網站歸屬 kind（`resourceId → kind`）
/// 判定（角色／動機），跨語系天然一致；index 無此 id 或尚未分類（kind==null）
/// 時 fallback 回原始 `resourceType` 字串（含空字串）。
///
/// 等價於原神版 `itemTypeKeyOf(r, HoYoWikiIndex)`。
String itemTypeKeyOf(GachaRecord r, ItemImageIndex index) =>
    index.lookupImage(r.resourceId)?.kind ?? r.resourceType;

/// 將 [key]（[itemTypeKeyOf] 產物）轉成顯示用在地化標籤：canonical 鍵套 [l]
/// 譯名、空字串顯示「未知」、其餘原始字串 fallback 原樣顯示。
String itemTypeKeyLabel(String key, AppLocalizations l) => switch (key) {
  kItemKindCharacter => l.kindCharacter,
  kItemKindWeapon => l.kindWeapon,
  '' => l.kindUnknown,
  _ => key,
};
