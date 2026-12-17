# 子專案 D：物品圖示、詳情與資料語言改接 sp.csxylic.com 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 encore.moe 時代留下、目前被 `itemDataEnabledProvider` 關掉的物品圖示、詳情、類型統一與資料語言轉換，改接 sp.csxylic.com 後重新打開。

**Architecture:** 沿用既有管線與類別名稱（`ItemImageFetcher`、`LangCatalog`、`LangCatalogService`、`GachaLanguageConverter`、`ItemImageIndex`、`GachaItemDetailDialog`），只換資料來源與欄位：
- `ItemImageFetcher` 改成 sp.csxylic.com 用戶端（探索資料檔、物品清單、稱號、詳情頁、下載圖片）。
- `LangCatalog` 變成「名稱＋類型（＋稱號）→ 網站 id」的比對器。
- 新的 `sp_page_parser.dart` 把詳情頁解析成 12 種語言的 `ItemDetailL10n`。
- 圖片索引仍以合成 `resourceId` 為鍵，另記網站 `sourceId`。
- 最後拿掉功能閘門、打開設定頁區塊、更新文件。

**Tech Stack:** Flutter（FVM 釘版）／Dart、Riverpod、`http`（`MockClient` 測試）、`html`（已在 pubspec）、ARB／gen-l10n。

**Spec:** `docs/superpowers/specs/2026-12-17-silver-palace-d-item-data-design.md`

## Global Constraints

- **分支**：`silver-palace-d-item-data`（已建立，規格已 commit）。不 push。
- **每個 commit 前**：
  - `fvm dart format lib/ test/`（不要對 `.` 跑）
  - `fvm flutter analyze` 輸出 `No issues found!`
  - `fvm flutter test` 輸出 `All tests passed!`
  - 不用 `--no-verify`。
- **commit message**：英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- **網站與語言碼**：
  - 網站根網址 `https://sp.csxylic.com`。
  - 網站語言碼對照：`zh`↔`zh-Hans`、`zhtw`↔`zh-Hant`；`en`、`ja`、`ko`、`de`、`es`、`fr`、`id`、`pt`、`ru`、`th` 同名。**【規格〈3.1〉】**
- **類型與比對**：
  - 破幕只比對 `typeKey` 為 `角色`（→ `kind:character`）與 `动机`（→ `kind:weapon`）的項目。**【規格〈3.2〉〈五〉】**
  - 比對規則依規格〈四〉，依序為：
    1. 名稱（多個時用 `typeName == resourceType` 篩）；
    2. 稱號；
    3. 仍多個則不猜；
    4. 對不到則下次再試；
    5. 合成 ID 跨語言對到不同 `sourceId` 則不猜。
- **不防劇透**：用稱號對到的紀錄一律改成本名，紀錄語言與目標語言相同時也要改。**【規格〈四〉，使用者決定】**
- **圖庫圖片**：用 `data-lightbox-original`（`-full` 原檔），沒有時退回 `data-lightbox-src`。**【規格〈3.4〉，使用者決定】**
- **索引**：不加版本號、不遷移舊索引。**【規格〈九〉】**
- **不放的詳情**：不放數值、技能、天賦、潛質突破；截圖不做。**【規格〈二〉】**
- **log**：
  - 訊息一律英文；例外寫成 `warning('...', e, st)`；playerId 經 `sanitizeUid`。
  - Logger 名稱：沿用 `item_image.*`，`wish.langconvert*` 改成 `gacha.langconvert*`。**【規格〈九〉〈十一〉】**
- **新增的 ARB 字串**：zh、zh_Hans、en、ja 用本計畫給的文字；其餘 27 種語言放英文（沿用 A 的慣例）。
- **測試樣本**：只能用 `test/fixtures/sp/` 裡已裁好的網站樣本，不得包含使用者資料；測試不得連網。
- **CLAUDE.md 規則**：每個宣告都要有一行 `///` dartdoc；Dialog 一律用 `AppDialog`。
- **共用程式碼**：`lib/state`、`lib/services` 是 Android 與電腦版共用的。Android 在 D 只驗證 `fvm flutter build apk --release` 能建置。
- **實機操作**：啟動 App、點按、移動滑鼠、調整視窗，每次都先問使用者。

## Review Focus

1. **網站改版**，任何一步回非 2xx、找不到檔名或 JSON 格式不符：
   - 期望：退回預設圖示、不報錯、不寫入負面快取以外的東西，log 記下是哪一步。
   - 由 Task 1 的探索失敗測試與 Task 4 的「清單抓不到」管線測試鎖住。
2. **同一合成 ID 在兩種語言對到不同 `sourceId`**（規則 5），或同語言同名多個 `id`（洞若觀火之謎）：
   - 期望：預設圖示、不開詳情、不猜。
   - 由 Task 2、Task 4 的測試鎖住。
3. **用稱號對到的紀錄**（"Cinderella"）：
   - 期望：統一資料語言後變成目標語言本名，即使紀錄語言已是目標語言；5★ 一覽與用本名記錄的紀錄合併成一格。
   - 由 Task 5、Task 6 的測試鎖住。
4. **詳情頁缺欄位或 `page-i18n` 值為 `0`**：
   - 期望：缺的欄位留空、`0` 退回簡中原文，視窗仍可開啟並顯示基本欄位。
   - 由 Task 3 的解析測試與 Task 7 的「沒有詳情」視窗測試鎖住。
5. **長字串版面**：德文、泰文的身份、定位、主屬性標籤與長稱號，在手機直向 360 寬、橫向與電腦版的詳情視窗裡不能溢出。
   - 由 Task 7 的版面測試鎖住。

---

## 測試樣本（已在 `test/fixtures/sp/`，由規劃時從網站實抓後裁剪）

| 檔案 | 內容 |
| --- | --- |
| `home.html` | 首頁，只留 `Base.astro…js` 的 script 標籤 |
| `base.js` | `Base.astro…js` 開頭，`import{A as D}from"./asset-manifest.sCZM771B.js"` |
| `asset-manifest.js` | `data.items` 與 `search`（en、zhtw），含真實 hash 檔名：`/data/items-en.bf2730cf.json`、`/data/items-zhtw.274a24e6.json`、`/search/index-en.e5423cc4.json`、`/search/index-zhtw.430e3e42.json` |
| `items-en.json`、`items-zhtw.json` | 只留 11 筆：11051501（Ashley／厄什栗）、11041003（Firtho／法索）、11041001 與 11051002（兩個 Detective／偵探）、12041002 與 12041003（兩個 The Lucidity Mystery／洞若觀火之謎）、12052002（The Cinderella Mystery／灰姑娘之謎）、12044008、72500017（启示「Cinderella」／「灰姑娘」）、12400001、12400002 |
| `search-en.json` | `v`=`1.0.0.31`、`m`、`r` 只留角色 1001、1002、1501、1003；1501 摘要為 `"Ignis · Outlaw · 5★ · Cinderella"` |
| `character_1501.html` | 角色頁標題區、15 張 `img.char-view-img`（3 組 `data-skin-id`：101501000／001／002）與裁剪後的 `page-i18n` |
| `motive_12052002.html` | 動機頁標題區、7 張 `img.motive-stage__img`（`initial` 4 張、`break` 3 張）、兩個 `blockquote.quote[data-th]`（索引 5、1）與裁剪後的 `page-i18n` |

樣本已確認的值：
- **1501 en**：名稱 `Ashley`、稱號 `Cinderella`、屬性 `Ignis`、身份 `Outlaw`、定位 `Skill Striker`、第一張圖的標題 `Ashley · Cinderella · Illustration`。
- **1501 zhtw**：名稱與稱號在 `page-i18n` 是 `0`，退回簡中原文「厄什栗」「灰姑娘」；屬性「燃燒」、身份「兇手」、定位「戰技輸出」、第一張圖的標題「厄什栗 · 灰姑娘 · 立繪」。
- **12052002 zhtw**：名稱「灰姑娘之謎」、身份「護衛」、主屬性「攻擊力百分比」＋HTML 裡的「 · 14.00%」、故事文字索引 1 開頭「「多實用的舊圍裙！」、第一張圖的標題「灰姑娘之謎 · 初始 · 大圖」。

---

### Task 1: sp.csxylic.com 用戶端

**Files:**
- Modify: `lib/services/item_image_fetcher.dart`（整個改寫，保留類別名 `ItemImageFetcher` 與 `downloadImage`）
- Test: `test/services/item_image_fetcher_test.dart`（整個改寫）

**Interfaces:**
- Produces:
  - `const kSpBaseUrl = 'https://sp.csxylic.com';`
  - `String? spLangOf(String languageCode)`：App 語言碼 → 網站語言碼，不支援回 `null`。
  - `String appLangOfSp(String spLang)`：網站語言碼 → App 語言碼。
  - `typedef SpItem = ({int id, String name, String typeKey, String typeName, int rarity, String iconUrl});`（`iconUrl` 為絕對網址）
  - `String spItemPageUrl({required int sourceId, required String kind})`：
    - `kind:character` → `$kSpBaseUrl/characters/${sourceId % 10000}/`
    - `kind:weapon` → `$kSpBaseUrl/motives/$sourceId/`
  - `class ItemImageFetcher`，建構子參數 `downloadConcurrency = 8`、`timeout = 10s` 不變：
    - `Future<List<SpItem>?> fetchItems({required String lang, required http.Client client})`：只回 `typeKey` 為 `角色`／`动机` 的項目；失敗回 `null`。
    - `Future<Map<String, int>?> fetchCharacterTitles({required String lang, required http.Client client})`：稱號 → 角色編號（4 位數）；失敗回 `null`。
    - `Future<String?> fetchItemPage({required int sourceId, required String kind, required http.Client client})`：回 HTML，失敗回 `null`。
    - `Future<Uint8List?> downloadImage(String url, http.Client client)`：保留現行行為，拿掉 encore 網址修正重試。

- [ ] **Step 1: 寫失敗測試**

  用 `MockClient` 依路徑回 `test/fixtures/sp/` 的檔案：`/` → `home.html`、`/_astro/Base.astro_astro_type_script_index_0_lang.Ds7Vg51T.js` → `base.js`、`/_astro/asset-manifest.sCZM771B.js` → `asset-manifest.js`、各資料檔 → 對應 JSON。測試至少：

  ```dart
  test('fetchItems follows home → Base → asset-manifest and keeps only characters and motives', () async {
    final items = await fetcher.fetchItems(lang: 'en', client: client);
    expect(items!.map((i) => i.id), containsAll([11051501, 12052002]));
    expect(items.any((i) => i.id == 72500017), isFalse); // 启示 不收
    final ashley = items.firstWhere((i) => i.id == 11051501);
    expect(ashley.name, 'Ashley');
    expect(ashley.typeKey, '角色');
    expect(ashley.typeName, 'Character');
    expect(ashley.rarity, 5);
    expect(ashley.iconUrl, startsWith('https://sp.csxylic.com/icons/'));
  });
  test('fetchItems maps zh-Hant to the zhtw file', ...); // 名稱「厄什栗」
  test('fetchItems reads data paths straight from Base when it has no asset-manifest import', ...); // 舊版面相容：base.js 直接含 /data/items-en.<hash>.json
  test('fetchItems returns null when any discovery step fails', ...); // 首頁 404、找不到 Base、找不到 manifest、找不到該語言各一
  test('fetchItems rediscovers once when a data file returns 404', ...); // 第一次 manifest 指向的檔 404 → 重新探索後成功；探索結果在同一實例內快取
  test('fetchItems returns null for an unsupported language', ...); // 'xx'
  test('fetchCharacterTitles maps the last summary segment to the character number', () async {
    final titles = await fetcher.fetchCharacterTitles(lang: 'en', client: client);
    expect(titles!['Cinderella'], 1501);
    expect(titles['Doctor'], 1003);
    expect(titles.containsKey('Detective'), isFalse); // 1001、1002 同稱號 → 剔除
  });
  test('spItemPageUrl builds character and motive pages', () {
    expect(spItemPageUrl(sourceId: 11051501, kind: kItemKindCharacter), 'https://sp.csxylic.com/characters/1501/');
    expect(spItemPageUrl(sourceId: 12052002, kind: kItemKindWeapon), 'https://sp.csxylic.com/motives/12052002/');
  });
  test('fetchItemPage returns the page html and null on non-2xx', ...);
  test('spLangOf and appLangOfSp map the 12 languages', ...); // zh-Hans↔zh、zh-Hant↔zhtw、pt↔pt、'en-US'→null
  test('downloadImage keeps magic-byte validation', ...); // 沿用現有 PNG／非圖片案例
  ```

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/services/item_image_fetcher_test.dart`
  Expected: 編譯失敗（`fetchItems`、`spItemPageUrl` 等不存在）。

- [ ] **Step 3: 改寫 `item_image_fetcher.dart`**

  - 探索流程：
    1. 首頁 HTML 用 `RegExp(r'/_astro/Base\.astro[^"]*\.js')`。
    2. 先在 Base 腳本裡找資料路徑。
    3. 找不到就用 `RegExp(r'\./(asset-manifest\.[A-Za-z0-9_-]+\.js)')` 找資產清單，再到清單裡找。
    4. 資料路徑一律用 `RegExp(r'/data/items-([a-z]+)\.[A-Za-z0-9_-]+\.json')`、`RegExp(r'/search/index-([a-z]+)\.[A-Za-z0-9_-]+\.json')` 擷取，不解析 JS 物件結構。
  - 探索成功的結果存在實例欄位；任何資料檔回 404 時清掉，重新探索一次。
  - 搜尋索引：`m` 找出 `"characters"` 的位置，`r` 中第 0 欄等於該位置的列，第 1 欄是角色編號，第 3 欄以 `' · '` 切開取最後一段為稱號。同稱號對到多個編號則剔除。
  - encore 的程式（`_encoreLangs`、`encoreLang`、`encoreItemUrl`、`normalizeEncoreResourceUrl`、`_encoreApiBase`、`_kindToSegment`、Luckdraw 相關函式、`EncoreCatalog`、`EncoreSkin`、`EncoreItemDetail`、`fetchCatalog`、`fetchItemDetail`）**這個 Task 先保留**，由 Task 4 在管線改接後刪除，讓每個 commit 都能編譯、測試全綠。`downloadImage` 的 encore 網址修正重試也留到 Task 4 再拿掉。
  - log：
    - 每個探索步驟的結果用 `info`（找到的檔名）；
    - 失敗用 `warning`，帶步驟名與狀態碼；
    - `fetchItems` 成功時記 `lang`、筆數、搜尋索引的 `v`（若有）。

- [ ] **Step 4: 跑測試確認通過**

  Run: `fvm flutter test test/services/item_image_fetcher_test.dart` → PASS；再跑 `fvm flutter analyze`、`fvm flutter test` → 全綠（新測試加在原檔，encore 的舊測試留到 Task 4 隨程式一起刪）。

- [ ] **Step 5: Commit**

  ```bash
  git add lib/services/item_image_fetcher.dart test/services/item_image_fetcher_test.dart test/fixtures/sp
  git commit -m "feat(item-data): fetch item lists and pages from sp.csxylic.com"
  ```

---

### Task 2: 語言目錄與名稱比對

**Files:**
- Modify: `lib/services/lang_catalog_storage.dart`、`lib/services/lang_catalog_service.dart`、`lib/state/lang_catalog.dart`（只在需要時改註解）
- Test: `test/services/lang_catalog_storage_test.dart`、`test/services/lang_catalog_service_test.dart`（改寫）、新增 `test/services/lang_catalog_match_test.dart`
- Delete: `test/services/encore_catalog_name_test.dart`

**Interfaces:**
- Consumes：Task 1 的 `SpItem`、`ItemImageFetcher.fetchItems`／`fetchCharacterTitles`。
- Produces:
  - `typedef CatalogEntry = ({String name, String kind, String typeName, String iconUrl});`
  - `typedef CatalogMatch = ({int id, String kind, bool viaTitle});`
  - `class LangCatalog`：
    - 建構子 `LangCatalog({required String lang, required DateTime fetchedAt, required Map<int, CatalogEntry> byId, Map<String, int> titleIds = const {}})`。
    - `titleIds`：稱號 → 網站 `id`（不是角色編號）。
    - `CatalogMatch? match(String name, String resourceType)`：實作規則 1～3。
    - `fromJson`／`toJson`：JSON 為 `{lang, fetched_at, items: {id: {name, kind, type_name, icon_url}}, titles: {稱號: id}}`。
    - `factory LangCatalog.fromSp({required String lang, required DateTime fetchedAt, required List<SpItem> items, required Map<String, int> titleNumbers})`：
      - `typeKey` 對應 `kind`；
      - 稱號的角色編號換成 `id % 10000 == 編號` 的角色 `id`；
      - 對不到或對到多個的稱號丟掉。
  - `LangCatalogService.ensure(String lang, {bool forceRefresh = false})` 簽名不變，改用 `fetchItems` + `fetchCharacterTitles` 建目錄。
    - `fetchItems` 回 `null` 時拋 `StateError('catalog unavailable lang=$lang')`（呼叫端已有 try/catch）。
    - 稱號抓不到時用空表，不影響目錄。
  - `Future<LangCatalog> LangCatalogService.refreshIfStale(String lang)`：目錄 `fetchedAt` 早於 `kCatalogRefreshAge`（`const Duration(hours: 24)`）才 `forceRefresh`，否則回現有目錄。
    - 供「有對不到的紀錄」時使用，避免每次更新都重抓。
- `LangCatalog.idByName` 這個 Task 先保留（`GachaLanguageConverter` 還在用），Task 5 改用 `match` 後刪除。`LangCatalog.fromEncore` 在服務改用 `fromSp` 後已無人使用，這個 Task 就刪。

- [ ] **Step 1: 寫失敗測試**

  `lang_catalog_match_test.dart` 用 `LangCatalog.fromSp` 搭配樣本 JSON 建出 en、zh-Hant 目錄：

  ```dart
  test('matches by name within characters and motives', () {
    expect(en.match('Firtho', 'Character'), (id: 11041003, kind: kItemKindCharacter, viaTitle: false));
    expect(en.match('The Cinderella Mystery', 'Motive')!.id, 12052002);
  });
  test('ignores non-gacha types with the same name', () {
    // 启示「Cinderella」不在目錄裡，所以 "Cinderella" 走稱號
    expect(en.match('Cinderella', 'Character'), (id: 11051501, kind: kItemKindCharacter, viaTitle: true));
  });
  test('falls back to the title when the name misses', ...); // 同上，另驗 resourceType 拼法不同（'Characters'）也能命中
  test('uses typeName only to break ties', ...); // 自建同名一角色一動機的目錄：'X','Motive' → 動機；'X','Unknown' → null
  test('returns null for ambiguous names', () {
    expect(en.match('The Lucidity Mystery', 'Motive'), isNull);
    expect(zhHant.match('偵探', '角色'), isNull);
  });
  test('returns null for unknown names', ...);
  test('round-trips through json', ...);
  ```

  `lang_catalog_service_test.dart` 改用 fake `ItemImageFetcher`（覆寫 `fetchItems`／`fetchCharacterTitles`）：
  - memo、讀碟、`forceRefresh` 三條路徑沿用現有測試意圖；
  - 加 `refreshIfStale`：25 小時前的目錄會重抓、1 小時前的不會；
  - 加 `fetchItems` 回 `null` → `ensure` 拋 `StateError`。

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/services/lang_catalog_match_test.dart test/services/lang_catalog_service_test.dart test/services/lang_catalog_storage_test.dart`
  Expected: 編譯失敗（`fromSp`、`match` 不存在）。

- [ ] **Step 3: 實作**

  - 依 Interfaces 改寫兩個檔案。
  - Logger 名稱改成 `gacha.langconvert.catalog`。
  - 註解裡的 encore 說法換掉。

- [ ] **Step 4: 跑測試確認通過**

  Run: 同 Step 2 → PASS；再跑 `fvm flutter analyze`、`fvm flutter test` → 全綠。

- [ ] **Step 5: Commit**

  ```bash
  git commit -m "feat(item-data): match record names to sp.csxylic.com items" -- lib/services/lang_catalog_storage.dart lib/services/lang_catalog_service.dart test/services/lang_catalog_match_test.dart test/services/lang_catalog_service_test.dart test/services/lang_catalog_storage_test.dart test/services/encore_catalog_name_test.dart
  ```

---

### Task 3: 詳情頁解析與索引欄位

**Files:**
- Create: `lib/services/sp_page_parser.dart`
- Modify:
  - `lib/services/item_image_index.dart`、`lib/state/item_image_index.dart`
  - 為了讓這個 commit 能編譯，同步做最小調整：
    - `lib/state/gacha_repository.dart`：encore 詳情暫時對應成新欄位，`tags = [elementName, weaponTypeName]` 去空、`gallery = skins 的 formationCard（label 用造型名）`、`title = ''`，Task 4 整段換掉；
    - `lib/widgets/dialogs/gacha_item_detail_dialog.dart`：改讀 `tags`／`gallery`，拿掉造型說明，Task 7 再完成版面。
- Test: 新增 `test/services/sp_page_parser_test.dart`；改 `test/services/item_image_index_test.dart`、`test/state/item_image_index_test.dart`，以及因欄位改名而壞掉的既有測試（最小修正）

**Interfaces:**
- Produces（`item_image_index.dart`）：
  - `class ItemGalleryImage { const ItemGalleryImage({required this.url, required this.label}); final String url; final String label; }`，JSON 鍵 `url`、`label`。
  - `class ItemDetailL10n { const ItemDetailL10n({required this.title, required this.tags, required this.intro, required this.gallery}); final String title; final List<String> tags; final String intro; final List<ItemGalleryImage> gallery; }`，JSON 鍵 `title`、`tags`、`intro`、`gallery`。
  - 刪除 `ItemSkin`。
  - `ItemImageEntry` 加 `final int? sourceId;`（JSON 鍵 `source_id`），刪除 `hasLuckdraw`（連同 JSON 鍵 `has_luckdraw`）。
  - 刪除 `itemLuckdrawCacheFile`；`purgeNonImageFiles`、`deleteIllustrationCacheFiles`、用量統計裡的 `_luckdraw` 比對一併拿掉。
  - `save` 裡的 `'version': 2` 保留原值，不加讀取檢查（規格〈九〉）。
- Produces（`state/item_image_index.dart`）：
  - `mergeIcon({required int resourceId, required String? iconUrl, required bool noImage, required bool permanentNoImage, String? kind, int? sourceId})`：`sourceId` 為 `null` 時保留舊值。
  - `mergeItemDetail({required int resourceId, required String lang, required ItemDetailL10n detail})`：拿掉 `hasLuckdraw`。
- Produces（`sp_page_parser.dart`）：
  - `Map<String, ItemDetailL10n> parseItemPage(String html, {required String kind})`：回傳鍵為 App 語言碼的 12 種語言；解析不出任何欄位時回空 map。
  - `String stripItemNamePrefix(String caption)`：去掉第一段與其後的 `' · '`（`'厄什栗 · 灰姑娘 · 立繪'` → `'灰姑娘 · 立繪'`）；沒有分隔符時原樣回傳。
- 解析規則（用 `package:html/parser.dart`）：
  - **文字來源**：
    - `data-t="N"` 的元素：簡中用元素文字（trim）；
    - `data-th="N"` 的元素：簡中用 innerHTML；
    - 其他語言用 `page-i18n[siteLang][N]`；值為數字 `0`、空字串或索引超出時退回簡中。
  - **角色**（`kind:character`）：
    - `title` ← `.char-stage-sub [data-t]`
    - `tags` ← `.char-stage-pills` 裡所有帶 `data-t` 的元素，依文件順序（屬性、身份、定位）
    - `intro` ← `p.char-stage-bio[data-t]`
    - `gallery` ← 所有 `img.char-view-img`
  - **動機**（`kind:weapon`）：
    - `title` 為空字串
    - `tags` ← `.motive-stage__meta .char-pill`：每個 pill 取其中 `[data-t]` 的文字，再接上 pill 直屬文字節點裡 `·` 之後的數值（例如「攻擊力百分比 · 14.00%」）；沒有數值就只放文字
    - `intro` ← 所有 `blockquote.quote[data-th]` 依索引由小到大，以 `<br><br>` 串起
    - `gallery` ← 所有 `img.motive-stage__img`
  - **圖庫每張圖**：
    - `url` ← `data-lightbox-original` ?? `data-lightbox-src` ?? `src` ?? `data-src`，相對路徑補成 `kSpBaseUrl` 開頭；
    - `label` ← `stripItemNamePrefix(該語言的 caption)`，caption 的索引取自 `data-ta` 裡的 `data-lightbox-caption:N`，簡中取 `data-lightbox-caption` 屬性。

- [ ] **Step 1: 寫失敗測試**

  ```dart
  test('parses a character page in every language', () {
    final d = parseItemPage(fixture('character_1501.html'), kind: kItemKindCharacter);
    expect(d.keys, containsAll(['zh-Hans', 'zh-Hant', 'en', 'ja', 'ko', 'de', 'es', 'fr', 'id', 'pt', 'ru', 'th']));
    expect(d['en']!.title, 'Cinderella');
    expect(d['en']!.tags, ['Ignis', 'Outlaw', 'Skill Striker']);
    expect(d['en']!.intro, startsWith('A Gravelkin woman'));
    expect(d['zh-Hant']!.title, '灰姑娘'); // page-i18n 為 0 → 退回簡中
    expect(d['zh-Hant']!.tags, ['燃燒', '兇手', '戰技輸出']);
    expect(d['en']!.gallery, hasLength(15));
    expect(d['en']!.gallery.first.url, 'https://sp.csxylic.com/icons/Character/GachaResultCharacter/T_GachaResultCharacter_1501-full.webp');
    expect(d['en']!.gallery.first.label, 'Cinderella · Illustration');
    expect(d['zh-Hant']!.gallery.first.label, '灰姑娘 · 立繪');
  });
  test('parses a motive page with stat value and both stories', () {
    final d = parseItemPage(fixture('motive_12052002.html'), kind: kItemKindWeapon);
    expect(d['zh-Hant']!.title, '');
    expect(d['zh-Hant']!.tags, ['護衛', '攻擊力百分比 · 14.00%']);
    expect(d['zh-Hant']!.intro, startsWith('「多實用的舊圍裙！'));   // 索引 1 在前
    expect(d['zh-Hant']!.intro, contains('<br><br>「十二點的鐘聲'));  // 索引 5 在後
    expect(d['zh-Hant']!.gallery, hasLength(7));
    expect(d['zh-Hant']!.gallery.first.label, '初始 · 大圖');
  });
  test('falls back to lightbox-src when there is no original', ...); // 改寫樣本字串拿掉 data-lightbox-original
  test('returns an empty map for unrelated html', ...);              // '<html><body></body></html>'
  test('keeps going when page-i18n is missing', ...);                // 拿掉 script → 只有 zh-Hans，其他語言退回簡中
  test('stripItemNamePrefix drops the first segment only', ...);
  ```

  `item_image_index_test.dart`：
  - JSON 讀寫改用新欄位；
  - 加 `source_id` 讀寫；
  - 確認舊 `has_luckdraw` 鍵被忽略。

  `state/item_image_index_test.dart`：
  - `mergeIcon` 不帶 `sourceId` 時保留舊值；
  - `mergeItemDetail` 保留其他語言。

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/services/sp_page_parser_test.dart test/services/item_image_index_test.dart test/state/item_image_index_test.dart`
  Expected: 編譯失敗。

- [ ] **Step 3: 實作**

  依 Interfaces 實作。`kSpBaseUrl` 從 Task 1 匯入。管線不再傳 `hasLuckdraw`；`needsWork` 裡「hasLuckdraw 尚未評估」的條件一併刪除。

- [ ] **Step 4: 跑測試確認通過**

  Run: 同 Step 2 → PASS；再跑 `fvm flutter analyze`、`fvm flutter test` → 全綠。

- [ ] **Step 5: Commit**

  ```bash
  git add -A lib test
  git commit -m "feat(item-data): parse sp.csxylic.com item pages into per-language details"
  ```

---

### Task 4: 抓圖管線改接新來源，並統一類型

**Files:**
- Modify:
  - `lib/state/gacha_repository.dart`（`_fetchItemImages`）
  - `lib/services/item_image_fetcher.dart`（刪 encore 程式）、`lib/pages/settings_page.dart`（刪 encore 名稱解析）
  - `lib/services/item_type_kind.dart`
  - `lib/services/gacha_stats.dart`
  - 31 份 ARB（刪 `kindItem`）
- Test:
  - `test/state/gacha_repository_item_image_test.dart`（改寫）
  - `test/services/item_type_kind_test.dart`
  - `test/services/gacha_stats_test.dart`（若有 `kindItem` 相關斷言）
  - `test/helpers/` 內的 fake fetcher

**Interfaces:**
- Consumes：Task 1 `ItemImageFetcher`、Task 2 `LangCatalogService.ensure`／`refreshIfStale`、`LangCatalog.match`、Task 3 `parseItemPage`、`mergeIcon(sourceId:)`、`mergeItemDetail`。
- Produces：
  - `_fetchItemImages` 簽名與回傳值不變。
  - `kItemKindItem`、`l.kindItem` 刪除。
  - `itemTypeKeyLabel` 只剩角色、動機、未知、原字串四種。

- [ ] **Step 1: 寫失敗測試**

  沿用 `gacha_repository_item_image_test.dart` 的 Riverpod 測試架構。fake fetcher 覆寫 `fetchItems`／`fetchCharacterTitles`／`fetchItemPage`／`downloadImage`，回樣本內容與一個 PNG。

  > 這時功能閘門還在，測試要用 `itemDataEnabledProvider.overrideWithValue(true)`；Task 8 拿掉閘門時再刪掉 override。

  測試至少：
  - `en "Firtho" 與 zh-Hant "法索" 兩筆各自寫入索引，sourceId 都是 11041003，kind 為 kind:character，icon 檔已下載`
  - `en "Cinderella" 經稱號對到 11051501，詳情 en.title == "Cinderella"`
  - `每個 sourceId 只抓一次詳情頁`：兩種語言的同一角色只呼叫 `fetchItemPage` 一次，各自的語言都寫入 `detailByLang`。
  - `"The Lucidity Mystery" 對不到 → noImage，不抓詳情頁`
  - `同一名稱字串在 en 與 zh-Hant 對到不同 sourceId → 視為對不到`（自建目錄：兩語言都有名為 "Echo" 但 id 不同）
  - `清單抓不到（fetchItems 回 null）→ 所有物品 noImage，不拋例外`
  - `有對不到的紀錄且目錄超過 24 小時 → 重抓一次目錄；未超過則不重抓`
  - `詳情頁抓不到 → icon 照樣寫入，detailByLang 為空，下次更新會再抓`
  - `forceDetailRefetch 會重抓已存在的詳情`

  `item_type_kind_test.dart`：刪掉 `kind:item` 案例，加一筆「索引 kind 為 null → 原字串」。

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/state/gacha_repository_item_image_test.dart test/services/item_type_kind_test.dart`
  Expected: FAIL／編譯失敗

- [ ] **Step 3: 改寫 `_fetchItemImages`**

  順序如下，取代現行步驟 (1)～(7)：

  1. **收集 work**：從所有帳號的紀錄收集 `resourceId → {lang → (name, resourceType)}`。`pruneStaleLangs` 沿用現行邏輯。
  2. **判斷要處理哪些 id**：
     - `needsItemImageFetch` 為真；
     - 或 `kind == null`；
     - 或正取但某個用到的語言沒有 `detailByLang`；
     - 或 `forceDetailRefetch`。
     全無則提早回傳。
  3. **比對**：
     - 對每個用到的語言，取 `langCatalogServiceProvider` 的 `ensure(lang)`；拋例外就記 `warning`，把該語言的紀錄當作對不到。
     - 每筆用 `match(name, resourceType)` 求 `CatalogMatch`。
     - 有對不到的語言時，對該語言呼叫一次 `refreshIfStale`，然後再比對一次。
     - 同一 `resourceId` 的各語言結果 `id` 不同時，整個 `resourceId` 視為對不到（規則 5）。
     - 對不到的名稱在同一次執行中，同一 `(lang, name)` 只記一次 `info`，帶 `viaTitle` 是否嘗試過。
  4. **寫索引**：
     - 對到的：`mergeIcon(iconUrl: 目錄的 iconUrl, kind:, sourceId:, noImage: false)`，需要時排入下載。
     - 對不到且需要 icon 的：`mergeIcon(noImage: true)`。
  5. **抓詳情**：
     - 以 `sourceId` 去重，`runConcurrent` 並行抓 `fetchItemPage`，再 `parseItemPage`。
     - 對每個共用此 `sourceId` 的 `resourceId`，只寫入它用到的語言（`mergeItemDetail`）。
     - 進度 `ItemImagePhase.checking` 的 total 改為「去重後的 sourceId 數」。
     - 解析結果為空時記 `warning`（`sourceId`、`kind`）。
  6. **下載 icon**：沿用現行步驟 (7)。

  刪除 HD icon 升級與 `hasLuckdraw` 相關程式。`gacha_stats.dart` 的 canonical 判斷拿掉 `kItemKindItem`。

- [ ] **Step 4: 刪 `kindItem`**

  - 31 份 ARB 刪除 `kindItem` 與 `@kindItem`；
  - 跑 `fvm flutter gen-l10n`；
  - 修掉其他引用（`rg -n "kindItem|kItemKindItem" lib test` 應為空）。

- [ ] **Step 5: 刪掉 encore 用戶端**

  管線不再呼叫 encore 後，刪除 Task 1 保留的 encore 程式與它們的舊測試，`downloadImage` 拿掉 encore 網址修正重試。
  - 設定頁的平台匯入名稱解析 `_buildEncoreNameResolver` 依賴 `fetchCatalog`，一併刪除，改成 `platform.parse(text, nameResolver: null)`（規格〈八〉）。
  - `rg -n "fetchCatalog|fetchItemDetail|EncoreCatalog|EncoreItemDetail|encoreLang|normalizeEncoreResourceUrl|luckdrawBelongsToCharacter" lib test` 應為空。

  Run: `fvm flutter analyze` → `No issues found!`；`fvm flutter test` → `All tests passed!`

- [ ] **Step 6: 跑全部測試並 commit**

  Run: `fvm flutter analyze` → `No issues found!`；`fvm flutter test` → `All tests passed!`

  ```bash
  git add -A lib test
  git commit -m "feat(item-data): run the image pipeline on sp.csxylic.com data"
  ```

---

### Task 5: 資料語言轉換與 12 種語言

**Files:**
- Modify:
  - `lib/services/gacha_language_converter.dart`
  - `lib/services/data_language.dart`
  - `lib/state/gacha_repository.dart`（`Logger('wish.langconvert')` → `gacha.langconvert`）
- Test:
  - `test/services/gacha_language_converter_test.dart`（改寫）
  - `test/services/data_language_test.dart`
  - `test/state/unify_data_language_test.dart`
  - `test/state/import_converts_data_language_test.dart`
  - `test/state/update_converts_data_language_test.dart`

**Interfaces:**
- Consumes：Task 2 `LangCatalog.match`、`byId`、`LangCatalogService.refreshIfStale`。
- Produces：
  - `GachaLanguageConverter({required this.ensureCatalog, this.refreshCatalog})`：`refreshCatalog` 型別 `Future<LangCatalog> Function(String lang)?`，生產環境接 `refreshIfStale`。
  - `convert` 簽名不變。
  - `kDataLanguageOptions` 12 筆，依序：`zh-Hant` 繁體中文、`zh-Hans` 简体中文、`en` English、`ja` 日本語、`ko` 한국어、`fr` Français、`de` Deutsch、`es` Español、`th` ภาษาไทย、`id` Bahasa Indonesia、`pt` Português、`ru` Русский。

- [ ] **Step 1: 寫失敗測試**

  ```dart
  test('converts names and types through the site id', ...);
  // en 'Firtho'/'Character' → zh-Hant '法索'/'角色'，languageCode 'zh-Hant'
  test('rewrites a title-matched record to the real name even in the same language', ...);
  // en 'Cinderella' → target en → 'Ashley'；target zh-Hant → '厄什栗'
  test('leaves same-language name-matched records untouched and uncounted', ...);
  test('leaves unmatched and ambiguous records untouched', ...);
  // 'The Lucidity Mystery' 原樣保留，計入 unresolved
  test('refreshes stale catalogs once when something is unresolved', ...);
  // 第一次目錄沒有該物品、refreshCatalog 回有 → 轉換成功；refreshCatalog 只呼叫一次
  test('offers the 12 capture languages', () {
    expect(kDataLanguageOptions.map((o) => o.code), ['zh-Hant','zh-Hans','en','ja','ko','fr','de','es','th','id','pt','ru']);
    expect(isSupportedDataLanguage('pt'), isTrue);
  });
  ```

  三個 state 測試改用新的 fake 目錄（`LangCatalog.fromSp` + 樣本）。

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/services/gacha_language_converter_test.dart test/services/data_language_test.dart`
  Expected: FAIL

- [ ] **Step 3: 實作**

  - 每筆紀錄：
    - 先取紀錄語言的目錄，`match(name, resourceType)`；
    - 對不到計 `unresolved`；
    - `languageCode == targetLang && !viaTitle` 時原樣保留、不計 `converted`；
    - 其餘取 `targetCat.byId[id]`，改寫 `name`、`resourceType`（`typeName`）、`languageCode`。
  - `LangConvertResult` 欄位不變，`backfilledId` 改為「用稱號對到」的筆數。
  - 有 `unresolved` 時，對用到的語言呼叫 `refreshCatalog` 一次後重跑一次。
  - 類別說明改成新行為（會改寫 `resourceType`）。
  - `state/gacha_language_converter.dart` 接上 `refreshCatalog: service.refreshIfStale`。
  - 註解「對齊 encore」改掉。

- [ ] **Step 4: 跑測試確認通過**

  Run: `fvm flutter test` → `All tests passed!`

- [ ] **Step 5: Commit**

  ```bash
  git add -A lib test
  git commit -m "feat(data-language): convert records through sp.csxylic.com ids in 12 languages"
  ```

---

### Task 6: 5★ 一覽用網站 id 合併

**Files:**
- Modify:
  - `lib/services/five_star_collection.dart`
  - `lib/pages/banner_page.dart`
  - `lib/pages/overview_page.dart`
  - `lib/widgets/share/share_card.dart`（呼叫端傳入索引）
- Test: `test/services/five_star_collection_test.dart`

**Interfaces:**
- Produces：
  - `List<FiveStarCollectionItem> buildFiveStarCollection(List<GachaRecord> records, {ItemImageIndex index = const ItemImageIndex.empty()})`
  - `buildFiveStarCollectionAcrossBanners(Map<String, List<GachaRecord>> banners, {ItemImageIndex index = const ItemImageIndex.empty()})`
  - 合併鍵 = `index.lookupImage(r.resourceId)?.sourceId ?? r.resourceId`。

- [ ] **Step 1: 寫失敗測試**

  ```dart
  test('merges the same character recorded under different names', () {
    // en 'Cinderella' 與 zh-Hant '厄什栗' 兩筆 5★，索引都指向 sourceId 11051501
    final items = buildFiveStarCollection(records, index: index);
    expect(items, hasLength(1));
    expect(items.single.count, 2);
  });
  test('keeps the old resourceId key without an index', ...); // 不傳 index → 兩格
  ```

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/services/five_star_collection_test.dart`
  Expected: FAIL

- [ ] **Step 3: 實作並更新呼叫端**

  - 呼叫端用 `ref.watch(itemImageIndexProvider)` 傳入。
  - `share_card.dart` 若不是 Consumer，就從上層把索引傳進來，或改用其所在的 Consumer 範圍。

- [ ] **Step 4: 跑測試確認通過**

  Run: `fvm flutter test` → `All tests passed!`

- [ ] **Step 5: Commit**

  ```bash
  git add -A lib test
  git commit -m "feat(five-star): merge the same item across languages by site id"
  ```

---

### Task 7: 詳情視窗換成白銀之城欄位

**Files:**
- Modify:
  - `lib/widgets/dialogs/gacha_item_detail_dialog.dart`
  - 31 份 ARB（`actionViewOnEncore` → `actionViewOnSite`；刪 `galleryIllustrationLabel`）
- Test: `test/widgets/dialogs/gacha_item_detail_dialog_test.dart`（改寫鳴潮欄位相關案例）

**Interfaces:**
- Consumes：Task 3 `ItemDetailL10n`／`ItemGalleryImage`、`ItemImageEntry.sourceId`／`kind`，Task 1 `spItemPageUrl`。
- Produces：ARB `actionViewOnSite`：
  - zh「在 sp.csxylic.com 查看」
  - zh_Hans「在 sp.csxylic.com 查看」
  - en "View on sp.csxylic.com"
  - ja「sp.csxylic.com で見る」
  - 其餘 27 種用英文
  - `@actionViewOnSite.description`："Item detail dialog actions: external link button to open the item's page on sp.csxylic.com, an unofficial fan site. 'sp.csxylic.com' is a site name, do not translate."

- [ ] **Step 1: 寫失敗測試**

  沿用既有測試的建置方式（覆寫索引與快取目錄）：

  ```dart
  testWidgets('shows title and tags for a character', ...);
  // en 詳情：名稱 'Cinderella' 下一行 'Cinderella' 稱號、tags 'Ignis' 'Outlaw' 'Skill Striker' 與 5★
  testWidgets('shows stat tag and story for a motive', ...);
  testWidgets('lists one gallery chip per image with the stripped label, then the icon', ...);
  // 15 張 + Icon；第一個 chip 文字 'Cinderella · Illustration'
  testWidgets('opens the item page on sp.csxylic.com', ...);
  // 點 actionViewOnSite → 開 'https://sp.csxylic.com/characters/1501/'
  testWidgets('falls back to icon, name, stars and type without details', ...);
  // detailByLang 為空 → 視窗可開，沒有 tags 以外的錯誤
  for (final (name, size) in [('phone portrait', Size(360, 740)), ('phone landscape', Size(740, 360)), ('desktop', Size(1280, 800))]) {
    testWidgets('long German tags and title do not overflow ($name)', ...);
    // de 詳情：title 'Eine sehr lange Ehrenbezeichnung für das Layout', tags 三個各 30 字以上 → takeException() isNull
  }
  ```

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/widgets/dialogs/gacha_item_detail_dialog_test.dart`
  Expected: FAIL

- [ ] **Step 3: 實作**

  - **標題區**：
    - 名稱下加一行 `title`（非空才顯示）。
    - 標籤 = `l.rarityStar(qualityLevel)` + `detail.tags`。
    - 介紹沿用 HTML 渲染。
  - **圖庫**：
    - 每張 `ItemGalleryImage` 一個 chip，文字為 `label`（空時用 `l.galleryIconLabel` 以外的通用字樣，沿用 `_ChipKind` 結構，`skin` 改名為 `gallery`），最後一個是 Icon chip。
    - 快取檔用 `itemIllustrationCacheFile(url:)`。
    - 拿掉造型說明（`_skinCaption` 與 `ItemSkin` 用法）。
  - **連結**：「在 sp.csxylic.com 查看」用 `spItemPageUrl(sourceId: entry.sourceId!, kind: entry.kind!)`；`sourceId` 或 `kind` 為空時不顯示按鈕。
  - **ARB**：31 份 ARB 換鍵、刪 `galleryIllustrationLabel`，然後 `fvm flutter gen-l10n`。

- [ ] **Step 4: 跑測試確認通過**

  Run: `fvm flutter test` → `All tests passed!`

- [ ] **Step 5: Commit**

  ```bash
  git add -A lib test
  git commit -m "feat(item-detail): show Silver Palace titles, tags, stories and galleries"
  ```

---

### Task 8: 打開功能並註明資料來源

**Files:**
- Delete: `itemDataEnabledProvider`（`lib/state/feature_gates.dart` 只留 `androidLogAccessEnabledProvider`）
- Modify:
  - `lib/pages/settings_page.dart`
  - `lib/state/gacha_repository.dart`
  - `lib/widgets/dialogs/gacha_item_detail_dialog.dart`
  - 31 份 ARB（新增 `itemDataSourceNote`）
- Test:
  - `test/state/feature_gates_test.dart`
  - 其餘引用閘門的測試（`rg -l itemDataEnabledProvider test`，目前 12 個）
  - `test/pages/settings_item_data_section_test.dart`

**Interfaces:**
- Produces：ARB `itemDataSourceNote`：
  - zh「物品圖示與詳情來自 sp.csxylic.com（非官方粉絲站）。遊戲素材版權歸 HappyElements 所有。」
  - zh_Hans「物品图标与详情来自 sp.csxylic.com（非官方粉丝站）。游戏素材版权归 HappyElements 所有。」
  - en "Item icons and details come from sp.csxylic.com, an unofficial fan site. Game assets are © HappyElements."
  - ja「アイテムのアイコンと詳細は sp.csxylic.com（非公式ファンサイト）から取得しています。ゲーム素材の著作権は HappyElements に帰属します。」
  - 其餘 27 種用英文。

- [ ] **Step 1: 寫失敗測試**

  - `settings_item_data_section_test.dart`：
    - 不 override 任何閘門時，「資料語言」「物品資料」「圖片快取」三個區塊都存在；
    - 「物品資料」區塊顯示 `itemDataSourceNote`；
    - 手機直向 360 寬不溢出。
  - `feature_gates_test.dart`：改成只測 Android 閘門；刪掉物品資料閘門的案例。
  - 點表格物品會開詳情視窗：沿用既有 `GachaItemTapTarget` 測試，拿掉 override。

- [ ] **Step 2: 跑測試確認失敗**

  Run: `fvm flutter test test/pages/settings_item_data_section_test.dart test/state/feature_gates_test.dart`
  Expected: FAIL

- [ ] **Step 3: 實作**

  - 刪除 provider 與剩下的引用點（設定頁、repository、詳情視窗；設定頁的名稱解析已在 Task 4 刪除），各處改成無條件執行。
  - 設定頁：「物品資料」區塊加 `itemDataSourceNote`，樣式比照該區塊既有說明文字。
  - 測試：刪掉所有 `itemDataEnabledProvider.overrideWithValue(...)`；只為閘門存在的測試刪除。
  - ARB：新增 `itemDataSourceNote`，然後 `fvm flutter gen-l10n`。

- [ ] **Step 4: 跑測試確認通過**

  Run: `fvm flutter analyze` → `No issues found!`；`fvm flutter test` → `All tests passed!`

- [ ] **Step 5: Commit**

  ```bash
  git add -A lib test
  git commit -m "feat(item-data): enable item icons, details and data language"
  ```

---

### Task 9: 清掉 encore 字樣並更新文件

**Files:**
- Modify:
  - 註解裡提到 encore 的檔案（`rg -n -i "encore" lib test` 列出的全部）
  - `README.md`、`README_ZH-HANT.md`、`README_ZH-HANS.md`、`README_JA-JP.md`（物品圖示、物品詳情那兩行）
  - `docs/privacy-policy.md`
  - `docs/白銀之城抽卡紀錄調查.md`

- [ ] **Step 1: 掃殘留**

  Run: `rg -n -i "encore|luckdraw|RoleHeadIcon|wish\.langconvert" lib test`
  Expected：只剩已決定保留的（沒有就是空）。每一筆改成白銀之城的說法或刪除。

- [ ] **Step 2: README ×4**

  繁中第 72～73 行改成下面的意思，其他三種語言照同樣意思改寫：
  - 「自動補上物品圖示（來源：[sp.csxylic.com](https://sp.csxylic.com/)，非官方粉絲站）：角色與動機皆有圖示，表格、時間軸與 5★ 一覽皆顯示對應圖示」
  - 「點擊物品開啟詳情：角色顯示稱號、屬性、身份、定位、介紹與各套時裝的立繪；動機顯示適用身份、主屬性、故事，以及初始與心謎揭示的圖」

  截圖與替代文字不動。

- [ ] **Step 3: 隱私權政策**

  - encore.moe 那一行改成：App 會向 sp.csxylic.com 下載物品清單、詳情頁與圖片，不傳送任何使用者資料。
  - 「最後更新」改成實作當天。

- [ ] **Step 4: 調查文件**

  〈物品資料來源〉的 sp.csxylic.com 段落補上一段「2026-12-17 實測」，內容：
  - 資產清單檔 `asset-manifest.<hash>.js`；
  - 搜尋索引與稱號；
  - 詳情頁 `data-t`／`data-th`／`data-ta` 與 `page-i18n`；
  - 資料版本 v1.0.0.31。

  並註明「實作以 `docs/superpowers/specs/2026-12-17-silver-palace-d-item-data-design.md` 為準」。

- [ ] **Step 5: 術語表**

  詳情視窗顯示的都是網站給的值（屬性、身份、定位、稱號），沒有新增介面用語，所以 `docs/術語表.md` 不用改（規格〈十〉「如有需要」）。若實作中新增了介面用語，才補進術語表。

- [ ] **Step 6: 檢查並 commit**

  Run: `fvm flutter analyze`、`fvm flutter test`
  Expected：全綠

  ```bash
  git add -A lib test README*.md docs/privacy-policy.md docs/白銀之城抽卡紀錄調查.md
  git commit -m "docs(item-data): describe sp.csxylic.com as the item data source"
  ```

---

## 收尾驗證

1. **實機（Windows）**：先問使用者能不能啟動 debug 版並操作。
   - 用使用者本機已抓的紀錄按「更新資料」，確認：
     - 圖示出現；
     - "Cinderella" 有圖；
     - 點物品可開詳情；
     - 立繪可載入；
     - 「在 sp.csxylic.com 查看」打開正確頁面。
   - 到設定頁按「統一資料語言」，確認類型篩選與圓餅圖不再中英混雜，"Cinderella" 變成本名。
   - 結束後關掉 App，確認 `ProxyEnable=0`，語言設定還原。
2. **Android**：`fvm flutter build apk --release` 成功（不實機執行）。
3. **殘留掃描**：`rg -n -i "encore" lib test README*.md docs/privacy-policy.md` 只剩歷史敘述（若有）。
