# 子專案 A 階段 3：卡池與資料格式 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 12 個鳴潮卡池換成白銀之城的 5 個，`GachaRecord` 改成白銀之城的欄位（`level`、`isUp`，存檔不放物品 ID），合併改成與語言無關的 `(time, level)` 並移植鳴潮版 PR #180／#182，限時池保底只在 UP 五星歸零，歷史表格與時間軸的名稱旁加上「UP」標籤。

**Architecture:** 依規格〈五〉〈六〉〈七〉拆成六個任務，每個任務各自全綠、各自 commit。卡池仍以 `lib/data/gacha_types.dart` 為單一來源；`qualityLevel`、`resourceId` 改成 getter，現有依星級與 `resourceId` 運作的統計、顏色、圖片索引不用改。保底的「哪一筆讓計數歸零」集中成一個函式，保底進度、表格序號、時間軸抽數共用。抓取網路流程（`GachaFetcher` 的請求、翻頁）與憑證格式留給階段 4、5，本階段只把 API 單筆紀錄的解析換成白銀之城的欄位。

**Tech Stack:** Flutter（FVM 釘版）／Dart、Riverpod、ARB／gen-l10n。

**Spec:** `docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md`（〈五〉卡池與保底、〈六〉資料格式與 UP 標籤、〈七〉合併、〈十七〉階段 3）

## Global Constraints

- 側欄與所有清單的卡池順序 **【使用者決定】**：限時劇目 2001 → 限時獨白 3001 → 固定劇目 1001 → 固定獨白 1002 → 首演劇目 4001。
- 保底 **【規格〈五〉】**：2001 五星 100 抽、3001 五星 80 抽，都「從上一個 UP 五星起算」；1001、1002 五星 80 抽；4001 五星 50 抽；全部四星 10 抽。四星不分 UP（四星 UP 20 抽進度是非目標）。
- `level` 對照 **【規格〈六〉】**：`qualityLevel` 0→3、1／2→4、3／4→5；`isUp` 為 `level` 2 或 4。`level` 4 = 當期限定五星仍是待驗證假設，程式照此實作即可。
- 存檔不放物品 ID **【使用者決定】**：`resourceId` 改成 `syntheticResourceIdForName(name)` 的 getter。
- 合併 **【規格〈七〉】**：`recordsEqual` 比 `(time, level)`；錨點對不上時改走 `mergeBackupRecords`，不再整池取代；`hasRetentionGap` 與 `kOfficialRecordRetention`（180 天）照 PR #180（鳴潮 repo `E:\IdeaProjects\wuthering-waves-convene-gacha-analyzer` 的 commit `9606e437`），提示字串照 PR #182（commit `d4fa1d4e`）的寫法換成白銀之城用語。
- 伺服器時區 **【使用者決定，2026-12-15：照規格存下來】**：帳號存檔新增 `serverUtcOffset`（`Duration?`），JSON 鍵 `server_utc_offset_seconds`（int 秒，與紀錄頁 `timeoffset` 同義，28800 = UTC+8），null 時不寫入。本階段沒有來源會寫它（階段 5 由擷取到的 `timeoffset` 寫入），`hasRetentionGap` 用它把牆上時間換成時間點，null 時以 `Duration.zero` 計算。
- UP 標籤 **【使用者決定】**：文字「UP」不翻譯、顏色用該筆的稀有度色（`accentForRank`）；只放在歷史紀錄表格（電腦與手機兩種列）與時間軸（水平與垂直兩種）的名稱旁；總覽、分享圖、物品詳情不加；不標「歪」。
- 卡池名稱 **【使用者決定，2026-12-15：先用暫定譯名，B 再複核】**：

  | nameKey | zh | zh_Hans | en | ja（暫定） |
  | --- | --- | --- | --- | --- |
  | `gachaTypeLimitedRepertoire` | 限時劇目 | 限时剧目 | Limited Repertoire（暫定） | 限定演目 |
  | `gachaTypeLimitedMonologue` | 限時獨白 | 限时独白 | Limited Monologue（暫定） | 限定モノローグ |
  | `gachaTypeStandardRepertoire` | 固定劇目 | 固定剧目 | Standard Repertoire | 常設演目 |
  | `gachaTypeStandardMonologue` | 固定獨白 | 固定独白 | Standard Monologue（暫定） | 常設モノローグ |
  | `gachaTypeDebutPerformance` | 首演劇目 | 首演剧目 | Debut Performance | 初演演目 |

  `…Short` 鍵的值與全名相同（名稱本來就短）。其餘 27 個語言檔**寫英文值**：已釋出語言缺鍵時 gen-l10n 會退回範本 `app_zh.arb` 的繁中，不是英文（規格〈五〉已在寫計畫時更正）。
- 紀錄頁 `lang`→語言碼的對照與 `role_id`→`playerId` 屬於解析 redirect，本階段沒有呼叫端，**留給階段 4 與憑證解析一起做**（YAGNI）。
- 不動 `docs/`（本計畫與規格本身除外）、`README*.md`、`CLAUDE.md`；「涵蓋 N 種卡池」等文件敘述屬於 B。不動 `rust_builder/`、Rust、Kotlin，本階段不需要建置 Windows 或 APK。
- 每個任務的檢查（依序、全部通過才 commit）：
  1. `fvm dart format lib/ test/`
  2. `fvm flutter analyze` → `No issues found!`
  3. `fvm flutter test` → `All tests passed!`（全套約 70 秒，背景執行並把輸出寫到檔案再讀結尾）
  - 動到 ARB 的任務另加：`fvm flutter gen-l10n` 成功，並以 lib／test 兩邊掃孤立鍵為 0。
- 新宣告一行 `///` dartdoc；log 訊息英文；註解節制；dialog 用 `AppDialog`。
- commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。不 push、不用 `--no-verify`；`git add` 不加 `2>/dev/null`。
- 工作分支：`silver-palace-a3-pools-records`（從 `master` 切出），完成後依使用者選擇合併回 `master`。

## Review Focus

1. **換遊戲語言後再更新**：同一批抽卡以另一種語言抓回來，名稱全變了；必須對齊成同一批、不重複、保留本機原本的名稱。Task 2 加 `records fetched in another language align with stored ones`。
2. **十連裡多筆指紋相同**：一次十連常有 7 筆 `(同一秒, level 0)`；改用較粗的指紋後，錨點對齊與多重數封頂不能漏筆或多筆。Task 2 加 `ten-pull with repeated (time, level) merges without loss or duplicates`。
3. **限時池先歪再出 UP**：歪的那抽不能讓保底歸零，時間軸上 UP 的「第幾抽」要從上一個 UP 算起，歪的那一筆也要從上一個 UP 算起。Task 4 加三個測試（保底進度、表格序號、時間軸）。
4. **本機殘留不相容的存檔**（鳴潮格式或缺 `level`）：要跳過那份檔，App 照常啟動，不能整個開不起來。Task 2 改寫既有的舊檔測試為 `skips a records file whose records lack level`。
5. **窄手機上很長的名稱加 UP 標籤**：名稱要被截斷，標籤不能被擠出畫面或造成溢出。Task 5 在 320 寬度測一次。

---

### Task 1: 五個卡池

**Files:**
- Modify: `lib/data/gacha_types.dart`、`lib/widgets/gacha_type_icons.dart`、`lib/pages/app_shell.dart`（`_railLabel`、`_railIconActive`）、`lib/widgets/banner_colors.dart`
- Modify: `lib/l10n/app_*.arb`（31 檔）
- Test: `test/data/gacha_types_test.dart`、`test/widgets/banner_colors_test.dart`，以及因卡池改變而失敗的既有測試

**Interfaces:**
- Produces: `PityRule({required int rank, required int threshold, bool upOnly = false})` 新增欄位 `final bool upOnly`；`gachaTypes` 為上表 5 筆；`BannerColors` 欄位 `limitedRepertoire`、`limitedMonologue`、`standardRepertoire`、`standardMonologue`、`debutPerformance`、`fallback`，`colorFor('2001')` 等對應。

- [ ] **Step 1: 建分支**：`git switch -c silver-palace-a3-pools-records`

- [ ] **Step 2: 改寫 `test/data/gacha_types_test.dart` 的卡池斷言（先失敗）**

```dart
test('five Silver Palace pools in side-rail order', () {
  expect(gachaTypes.map((t) => t.cardPoolType), [2001, 3001, 1001, 1002, 4001]);
  expect(gachaTypes.map((t) => t.nameKey), [
    'gachaTypeLimitedRepertoire',
    'gachaTypeLimitedMonologue',
    'gachaTypeStandardRepertoire',
    'gachaTypeStandardMonologue',
    'gachaTypeDebutPerformance',
  ]);
});

test('limited pools reset five-star pity only on rate-up', () {
  PityRule five(String key) => gachaTypeFor(key).primaryPity;
  expect([five('2001').threshold, five('2001').upOnly], [100, true]);
  expect([five('3001').threshold, five('3001').upOnly], [80, true]);
  expect([five('1001').threshold, five('1001').upOnly], [80, false]);
  expect([five('1002').threshold, five('1002').upOnly], [80, false]);
  expect([five('4001').threshold, five('4001').upOnly], [50, false]);
  for (final t in gachaTypes) {
    expect(t.secondaryPity!.threshold, 10);
    expect(t.secondaryPity!.upOnly, isFalse);
  }
});
```

  同檔裡其他依舊卡池鍵（`'1'`、`'5'` 等）的斷言改用新鍵；`gachaTypeFor` 查無時的預設保底（5★80／4★10、`upOnly` false）照舊。`test/widgets/banner_colors_test.dart` 改成斷言 5 個鍵各對到不同顏色、未知鍵回 `fallback`。

- [ ] **Step 3: 跑兩個測試檔確認失敗**：`fvm flutter test test/data/gacha_types_test.dart test/widgets/banner_colors_test.dart` → FAIL（編譯錯誤 `upOnly` 未定義或斷言不符）。

- [ ] **Step 4: 實作**
  - `gacha_types.dart`：`PityRule` 加 `upOnly`；`gachaTypes` 換成 5 筆；`resolveName` 換成 5 個鍵；`cardPoolType` 的 dartdoc 改成「白銀之城紀錄頁的 `pool_id`（2001、3001、1001、1002、4001）」；保底常數的 dartdoc 寫清楚是哪幾池。
  - 圖示（`gachaTypeOutlinedIcon`／`_railIconActive`）：2001 `theater_comedy`、3001 `record_voice_over`、1001 `person_pin`、1002 `menu_book`、4001 `school`（outlined／實心兩組）。
  - `banner_colors.dart`：5 個欄位沿用原本前 5 個色相（青藍、天藍、矢車菊藍、紫羅蘭、灰藍，dark／light 各一組），刪掉其餘 7 個。
  - ARB：31 檔刪掉 24 個舊鍵（12 全名＋12 `Short`），加上 10 個新鍵，值見 Global Constraints；`app_zh.arb` 的新鍵各附 `@` 描述（英文，例如 `"Name of the limited Repertoire pool (pool_id 2001)"`）。用逐行腳本改，不重排整份檔，改完確認每份仍是合法 JSON。

- [ ] **Step 5: `fvm flutter gen-l10n`，再跑 Step 3 的兩個測試檔** → PASS。

- [ ] **Step 6: 全套檢查，修因卡池改變而失敗的既有測試**
  - `grep -rnE "gachaType(Character|Weapon|Standard(Character|Weapon)|Beginner|NewVoyage|Collab|Reverb)" lib test` 必須沒有輸出。
  - 斷言側欄標籤、路由（例如 `/banner/1`）、卡池數（12）、卡池顏色的測試改成新卡池；只是拿 `'1'` 當任意卡池鍵、不依賴卡池定義的測試不必改。
  - 跑 Global Constraints 的三項檢查與孤立鍵掃描。

- [ ] **Step 7: Commit**：`feat: replace the twelve WuWa pools with the five Silver Palace pools`

### Task 2: 紀錄格式與語言無關的對齊

**Files:**
- Modify: `lib/models/gacha_record.dart`、`lib/models/banner_storage.dart`（`_sameRecord`、`toJson` 的 dartdoc）、`lib/services/gacha_storage.dart`（舊檔辨識的 dartdoc）、`lib/services/record_merge.dart`、`lib/services/gacha_language_converter.dart`、`lib/services/gacha_fetcher.dart`（只有 dartdoc）
- Test: `test/models/gacha_record_test.dart`、`test/services/record_merge_test.dart`、`test/services/gacha_storage_test.dart`，以及所有建構 `GachaRecord` 或模擬 API 回應的測試

**Interfaces:**
- Consumes: Task 1 的卡池鍵（測試用 `'2001'` 等）。
- Produces:
  - `const GachaRecord({required int level, required String resourceType, required String cardPoolType, required String name, required DateTime time, String languageCode = ''})`；欄位 `level`。
  - getter：`int get qualityLevel`（0→3、1／2→4、3／4→5，其他值→3）、`bool get isUp`（`level == 2 || level == 4`）、`int get resourceId => syntheticResourceIdForName(name)`。
  - 拿掉 `count` 欄位 **【使用者決定，2026-12-15】**（API 沒有這個欄位；全專案只有合併指紋與 `_sameRecord` 用到）。
  - `factory GachaRecord.fromApiJson(Map<String, dynamic> json, {required String cardPoolType, required String languageCode})` 讀白銀之城 `log_data` 單筆：`item_name`→`name`、`item_type_name`→`resourceType`、`level`、`date`→`time`（`parseGachaTime`）；`pool_type_name` 不讀。
  - 存檔鍵：`level`、`resource_type`、`card_pool_type`、`name`、`time`、`language_code`；拿掉 `resource_id`、`quality_level`、`count`。`fromStorageJson` 缺 `level` 時丟例外（`GachaStorage.load` 依此跳過舊檔）。
  - `copyWith({int? level, String? resourceType, String? cardPoolType, String? name, DateTime? time, String? languageCode})`。
  - `bool recordsEqual(GachaRecord a, GachaRecord b)` 比 `time` 與 `level`；`_fingerprint` 同兩欄。
  - 刪除 `_healKey`、`_dropSupersededSynthetic`（規格〈七〉第 3 點）與只剩它在用的 `isSyntheticResourceId`（連同測試）。

- [ ] **Step 1: 寫失敗的測試**

  `test/models/gacha_record_test.dart`：

```dart
test('fromApiJson reads a Silver Palace log_data row', () {
  final r = GachaRecord.fromApiJson(
    {
      'pool_type_name': '限時劇目',
      'item_name': '法索',
      'item_type_name': '角色',
      'date': '2026-12-15 11:01:12',
      'level': 2,
    },
    cardPoolType: '2001',
    languageCode: 'zh-Hant',
  );
  expect(r.name, '法索');
  expect(r.resourceType, '角色');
  expect(r.time, DateTime(2026, 12, 15, 11, 1, 12));
  expect([r.level, r.qualityLevel, r.isUp], [2, 4, true]);
  expect(r.resourceId, syntheticResourceIdForName('法索'));
});

test('level maps to rarity and rate-up', () {
  GachaRecord at(int level) => GachaRecord(
    level: level, resourceType: '角色', cardPoolType: '2001',
    name: 'x', time: DateTime(2026),
  );
  expect([for (var l = 0; l <= 4; l++) at(l).qualityLevel], [3, 4, 4, 5, 5]);
  expect([for (var l = 0; l <= 4; l++) at(l).isUp], [false, false, true, false, true]);
});

test('storage round trip keeps level and drops resource_id', () {
  final json = rec(level: 4).toStorageJson();
  expect(json.containsKey('resource_id'), isFalse);
  expect(json['level'], 4);
  expect(GachaRecord.fromStorageJson(json).level, 4);
});

test('fromStorageJson rejects a record without level', () {
  expect(
    () => GachaRecord.fromStorageJson({
      'resource_type': '角色', 'card_pool_type': '2001', 'name': 'x',
      'time': '2026-12-15 11:01:12', 'language_code': 'zh-Hant',
    }),
    throwsA(anything),
  );
});
```

  `test/services/record_merge_test.dart`（`rec` 是檔內 helper，依 Step 3 的新建構子改寫）：

```dart
test('records fetched in another language align with stored ones', () {
  final t1 = DateTime(2026, 12, 15, 11, 1, 12);
  final t0 = DateTime(2026, 12, 14, 13, 19, 51);
  final existing = [rec(t1, 2, '法索', 'zh-Hant'), rec(t0, 1, '阿芙', 'zh-Hant')];
  final fresh = [
    rec(DateTime(2026, 12, 16), 0, 'The Coin Mystery', 'en'),
    rec(t1, 2, 'Faso', 'en'),
    rec(t0, 1, 'Alf', 'en'),
  ];
  final merged = mergeOrderedRecords(fresh, existing);
  expect(merged.map((r) => r.name), ['The Coin Mystery', '法索', '阿芙']);
});

test('ten-pull with repeated (time, level) merges without loss or duplicates', () {
  final a = DateTime(2026, 12, 15, 11, 1, 12);
  final b = DateTime(2026, 12, 16, 9);
  List<GachaRecord> tenPull(DateTime t) =>
      [for (final l in [0, 2, 0, 1, 0, 3, 0, 2, 0, 0]) rec(t, l, 'n$l', 'zh-Hant')];
  final existing = tenPull(a);
  final fresh = [...tenPull(b), ...tenPull(a)];
  expect(mergeOrderedRecords(fresh, existing), hasLength(20));
  expect(mergeBackupRecords(existing, fresh), hasLength(20));
  expect(mergeBackupRecords(fresh, existing), hasLength(20));
});

test('partial fresh page from an early stop aligns onto stored records', () {
  // 抓取在碰到本機已有的紀錄後就停止翻頁：fresh 只有 5 筆新的加上本機最新 3 筆。
  final existing = [
    for (var i = 0; i < 30; i++) rec(DateTime(2026, 12, 1).subtract(Duration(hours: i)), i % 4, 'old$i', 'zh-Hant'),
  ];
  final fresh = [
    for (var i = 5; i > 0; i--) rec(DateTime(2026, 12, 2, i), 0, 'new$i', 'zh-Hant'),
    ...existing.take(3),
  ];
  final merged = mergeOrderedRecords(fresh, existing);
  expect(merged, hasLength(35));
  expect(merged.skip(5).map((r) => r.name), existing.map((r) => r.name));
});
```

  `test/services/gacha_storage_test.dart`：把既有「缺 `resource_id` 視為舊檔」的測試改成 `skips a records file whose records lack level`：寫入一份鳴潮格式（每筆有 `resource_id`、`quality_level`、`count`，沒有 `level`）的檔案，`load` 回 null 且不丟例外，同目錄另一份新格式檔照常載入。

- [ ] **Step 2: 跑三個測試檔確認失敗**：`fvm flutter test test/models/gacha_record_test.dart test/services/record_merge_test.dart test/services/gacha_storage_test.dart` → FAIL（編譯錯誤：`level` 不是建構子參數）。

- [ ] **Step 3: 實作 Interfaces 列出的模型與合併改動**
  - `GachaRecord` 類別 dartdoc 改寫成白銀之城（沒有唯一 ID、同十連同一秒、`resourceId` 由名稱算出、D 以前換過遊戲語言時同一物品會得到不同的 `resourceId`）。`syntheticResourceIdForName` 的 dartdoc 改成「官方紀錄沒有物品 ID，以名稱決定性產生」。
  - `recordsEqual` 的 dartdoc 改成比 `(time, level)` 及理由（規格〈七〉第 2 點）。
  - `gacha_language_converter.dart`：回查成功那條改成 `r.copyWith(name: viaBackfill.name, languageCode: targetLang)`（`resourceId` 會跟著新名稱改變），`backfilledId` 計數照舊；類別 dartdoc 拿掉「改 resourceId」。轉換整條仍在物品資料閘門後面，D 會重做。
  - `banner_storage.dart` 的 `_sameRecord` 改比 `level`、`resourceType`、`cardPoolType`、`name`、`time`、`languageCode`；`toJson` 與 `gacha_storage.dart` 的舊檔辨識 dartdoc 改成「缺 `level`」。
  - `gacha_fetcher.dart`：本階段只改 dartdoc，說明單筆格式已是白銀之城 `log_data`，請求與翻頁留給階段 5。

- [ ] **Step 4: 跑 Step 2 的三個測試檔** → PASS。

- [ ] **Step 5: 修其餘測試**
  - 所有 `GachaRecord(` 建構改成 `level:`（5★→3、4★→1、3★→0；需要 UP 的測試用 2／4），拿掉 `resourceId:`、`qualityLevel:`、`count:`。
  - 模擬 API 回應的測試（`gacha_fetcher_test`、`gacha_repository_test`、`gacha_repository_update_test`、`feature_gates_test`、`update_converts_data_language_test`）的單筆改成 `{'item_name', 'item_type_name', 'level', 'date'}`；外層 `{code, message, data: [...]}` 照舊（請求格式階段 5 才改）。
  - 存檔 JSON fixture（`banner_storage_test`、`gacha_storage_test`、`item_image_index_test`、`cloud_sync_test`、`gacha_repository_cloud_import_test`）改成新鍵。
  - 依特定 `resourceId`（例如 1211）查圖片索引或快取檔的測試，改用 `record.resourceId` 或 `syntheticResourceIdForName(name)` 取得 ID。
  - 語言轉換測試裡斷言「回查後 `resourceId` 等於真實 ID」的，改成斷言名稱與 `languageCode`，以及 `resourceId == syntheticResourceIdForName(新名稱)`。
  - 跑三項檢查。

- [ ] **Step 6: Commit**：`refactor: switch GachaRecord to Silver Palace fields and align merges on (time, level)`

### Task 3: 超過 6 個月不覆蓋與缺口提示（移植 PR #180／#182）

**Files:**
- Modify: `lib/services/record_merge.dart`、`lib/models/banner_storage.dart`、`lib/state/update_progress.dart`、`lib/state/gacha_repository.dart`（`_fetchAllBanners`）、`lib/widgets/update_progress_dialog.dart`、`lib/l10n/app_*.arb`（31 檔）
- Test: `test/services/record_merge_test.dart`、`test/models/banner_storage_test.dart`、`test/state/gacha_repository_update_test.dart`、`test/widgets/update_progress_dialog_test.dart`

**Interfaces:**
- Consumes: Task 2 的 `GachaRecord`、`mergeBackupRecords`。
- Produces:
  - `const kOfficialRecordRetention = Duration(days: 180);`（附 PR #180 的 `shortcut:` 註解）
  - `bool hasRetentionGap({required List<GachaRecord> fresh, required List<GachaRecord> existing, required DateTime lastSynced, required DateTime now, Duration serverUtcOffset = Duration.zero})`：PR #180 的條件；牆上時間換時間點用 `serverUtcOffset`（取代鳴潮的 `kWuwaServerUtcOffset`，不加那個常數）。
  - `mergeOrderedRecords` 找不到錨點時回 `mergeBackupRecords(existing, fresh)` 並記 warning（PR #180 的訊息）。
  - `BannerStorage.serverUtcOffset`（`Duration?`，建構子選填）；JSON `server_utc_offset_seconds`；`copyWith` 可設定；`mergeWith` 在 incoming 較新且有值時採用 incoming 的，否則保留本機的；`sameContentAs` 一併比較。
  - `UpdateCompleted.retentionGapBanners`（`List<String>`，預設 `const []`，存卡池 `nameKey`）。
  - ARB 鍵 `progressRetentionGapHint`，placeholder `names`（String）。

- [ ] **Step 1: 寫失敗的測試**
  - `record_merge_test.dart`：移植 PR #180 的 `hasRetentionGap` group（`上次更新超過保留期且新舊不重疊 → true`、`上次更新仍在保留期內（池子久未抽後再抽）→ false`、`新舊有重疊 → false`、`fresh 或 existing 為空 → false`），以及 `超過 API 保留期未更新（fresh 與 existing 不重疊）→ 舊紀錄全數保留`。鳴潮的合成 ID 那個測試與 UTC 牆鐘那個測試不移植（相關程式已刪）。另加：

```dart
test('server UTC offset is applied to both sides of the gap check', () {
  // existing 最新一筆與 fresh 最舊一筆相差 1 小時；兩邊用同一個時區換算，結論不變。
  final now = DateTime.utc(2027, 9, 1);
  final existing = [rec(DateTime(2027, 1, 1, 10), 0)];
  final fresh = [rec(DateTime(2027, 1, 1, 11), 0)];
  final lastSynced = DateTime.utc(2027, 1, 1, 3);
  for (final offset in [Duration.zero, const Duration(hours: 8), const Duration(hours: -5)]) {
    expect(
      hasRetentionGap(fresh: fresh, existing: existing, lastSynced: lastSynced, now: now, serverUtcOffset: offset),
      isTrue,
    );
  }
});
```

  - `banner_storage_test.dart`：`serverUtcOffset round-trips as seconds and is omitted when null`（28800 秒 ↔ `Duration(hours: 8)`；null 時 JSON 沒有這個鍵）；`mergeWith keeps the local offset unless the newer incoming one has a value`。
  - `gacha_repository_update_test.dart`：移植 PR #180 的 `超過官方保留期未更新` group 兩個測試（卡池鍵用 `'2001'`，模擬回應用 Task 2 的單筆格式），斷言 `retentionGapBanners == ['gachaTypeLimitedRepertoire']` 與舊紀錄全數保留。
  - `update_progress_dialog_test.dart`：移植 `UpdateProgressDialog — 保留期缺口提示` 兩個 widget 測試，名稱用 `l.gachaTypeLimitedRepertoire`。

- [ ] **Step 2: 跑四個測試檔確認失敗**（編譯錯誤或斷言不符）。

- [ ] **Step 3: 實作**
  - `record_merge.dart`、`update_progress.dart`、`update_progress_dialog.dart`、`gacha_repository.dart` 照 PR #180 的 diff 移植（`git -C E:/IdeaProjects/wuthering-waves-convene-gacha-analyzer show 9606e437 -- lib/`），差異：`_serverInstant` 收 `serverUtcOffset` 參數；repository 呼叫時傳 `existing.serverUtcOffset ?? Duration.zero`；不改 `kWuwaServerUtcOffset`、不碰已刪除的匯入器。
  - `_fetchAllBanners` 建 `newData` 時帶上 `serverUtcOffset: existing.serverUtcOffset`（階段 5 改成用擷取到的 `timeoffset`），避免更新把它洗掉。
  - PR #180 對 `gacha_fetcher.dart` 的 dartdoc 修正（「整池全歷史」改「約 6 個月內」）一併套用。
  - ARB `progressRetentionGapHint`：
    - zh：`⚠ {names}超過 6 個月沒有抓取破幕紀錄。官方只保留 6 個月內的紀錄，中間這段期間可能缺少紀錄。`
    - zh_Hans：`⚠ {names}超过 6 个月没有抓取破幕记录。官方只保留 6 个月内的记录，中间这段期间可能缺少记录。`
    - en（其餘 27 檔同此值）：`⚠ Revelation records not fetched in over 6 months: {names}. The game only keeps the last 6 months of records, so some records from the period in between may be missing.`
    - ja：`⚠ {names}は 6 か月以上撃幕記録を取得していません。公式には直近 6 か月分の記録しか残らないため、その間の記録が欠けている可能性があります。`
    - `@progressRetentionGapHint` 的描述與 placeholder 照 PR #180，只放在 `app_zh.arb`（與本專案其他鍵相同的做法；若其他語言檔也帶 `@` 描述就照現況一致處理）。

- [ ] **Step 4: `fvm flutter gen-l10n`，跑 Step 2 的四個測試檔** → PASS。

- [ ] **Step 5: 三項檢查與孤立鍵掃描**

- [ ] **Step 6: Commit**：`fix(merge): keep records beyond the 6-month window and warn about gaps`

### Task 4: 限時池的保底只在 UP 五星歸零

**Files:**
- Modify: `lib/services/gacha_pity.dart`、`lib/services/gacha_row.dart`、`lib/services/timeline_entries.dart`、`lib/services/overview_sections.dart`、`lib/pages/banner_page.dart`、`lib/widgets/cards/banner_top_rarity_bars.dart`、`lib/widgets/share/share_card.dart`
- Test: `test/services/gacha_pity_test.dart`、`test/services/gacha_row_test.dart`、`test/services/timeline_entries_test.dart`、`test/services/overview_sections_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `PityRule.upOnly`、Task 2 的 `GachaRecord.isUp`。
- Produces（三處共用同一個判斷，規格〈五〉要求不各寫一份）：
  - `bool resetsPityCount(GachaRecord r, {required int rank, bool upOnly = false})` 放在 `gacha_pity.dart`：`r.qualityLevel >= rank && (!upOnly || r.isUp)`。
  - `computePity(records, {required int threshold, int rank = 5, bool upOnly = false})`：`current`／`lastRecordAt` 改用 `resetsPityCount`；`averageInterval`／`hitCount`／`completedInterval` 維持 `== rank`，不受 `upOnly` 影響。
  - `buildRecordRows(records, index, {int mainRank = 5, bool upOnly = false})`：`mainPityIndex` 只在 `resetsPityCount` 時歸零。
  - `buildTimelineEntries(records, {int targetRank = 5, bool upOnly = false})`：條目照舊收錄所有 `qualityLevel == targetRank` 的紀錄（含歪），`pullsSincePrev` 只在 `resetsPityCount` 時歸零。
  - `pullsSinceLastRanked(records, {required int rank, bool upOnly = false})`：數到第一筆 `resetsPityCount` 為止。
  - `buildTimelineEntriesAcrossBanners` 與 `pullsSinceLastRankedAcrossBanners` 加 `bool Function(String gachaType) upOnlyFor = _neverUpOnly`（頂層 `bool _neverUpOnly(String _) => false;`），各卡池用自己的規則。
  - 呼叫端一律傳 `gachaTypeFor(key).primaryPity.upOnly`（或已取得的 `type.primaryPity.upOnly`）；四星的 `computePity` 傳 `secondaryPity.upOnly`（都是 false）。`averageIntervalAcrossBanners` 只算平均，不改。

- [ ] **Step 1: 寫失敗的測試**（記錄由新到舊；`r(level)` 為檔內 helper，卡池 `'2001'`）

```dart
// 由舊到新：20 抽一般 → 歪（level 3）→ 30 抽一般 → UP（level 4）→ 5 抽一般
List<GachaRecord> wailThenUp() => [
  ...List.filled(5, r(0)), r(4), ...List.filled(30, r(0)), r(3), ...List.filled(20, r(0)),
];

test('limited pool pity keeps counting through an off-banner five-star', () {
  final records = [...List.filled(10, r(0)), r(3), ...List.filled(20, r(0))];
  final p = computePity(records, threshold: 100, upOnly: true);
  expect(p.current, 31);
  expect(p.lastRecordAt, isNull);
  expect(computePity(records, threshold: 80).current, 10);
  expect(p.hitCount, 1); // 平均出貨仍算剛好 5★，含歪
});

test('limited pool row index resets only after the rate-up five-star', () {
  final rows = buildRecordRows(wailThenUp(), const ItemImageIndex.empty(), upOnly: true);
  final byLevel = {for (final row in rows) if (row.record.level >= 3) row.record.level: row.mainPityIndex};
  expect(byLevel, {3: 21, 4: 52});
  expect(rows.first.mainPityIndex, 5);
});

test('limited pool timeline counts each five-star from the previous rate-up', () {
  final entries = buildTimelineEntries(wailThenUp(), upOnly: true);
  expect(entries.map((e) => e.pullsSincePrev), [52, 21]);
  expect(pullsSinceLastRanked(wailThenUp(), rank: 5, upOnly: true), 5);
});
```

  `overview_sections_test.dart` 加一個跨卡池測試：`'2001'` 放 `wailThenUp()`、`'1001'` 放一筆較舊的五星，`buildTimelineEntriesAcrossBanners(..., upOnlyFor: (k) => gachaTypeFor(k).primaryPity.upOnly)` 的 2001 條目抽數為 `[52, 21]`。（若 `buildOverviewSections` 已有可直接斷言的欄位，改在那裡驗證呼叫端有傳 `upOnlyFor`。）

- [ ] **Step 2: 跑四個測試檔確認失敗**（編譯錯誤：`upOnly` 參數不存在）。

- [ ] **Step 3: 實作 Interfaces 的函式與呼叫端**；`computePity`、`buildRecordRows`、`buildTimelineEntries` 的 dartdoc 補一句 `upOnly` 的意思。

- [ ] **Step 4: 跑 Step 2 的四個測試檔** → PASS。

- [ ] **Step 5: 呼叫端各加一個測試**，鎖住有把 `upOnly` 傳下去：
  - 資料（由新到舊）：10 筆一般、1 筆歪（level 3）、20 筆一般，卡池 `'2001'`。
  - `test/pages/banner_page_test.dart`（或現有測 banner 頁保底卡的檔）：保底卡顯示的已抽數是 31（沒傳 `upOnly` 會是 10）。
  - `test/widgets/cards/banner_top_rarity_bars_test.dart`：`2001` 那條的已抽數是 31。
  - 跑三項檢查。

- [ ] **Step 6: Commit**：`feat: count limited-pool five-star pity from the last rate-up`

### Task 5: UP 標籤

**Files:**
- Create: `lib/widgets/up_tag.dart`
- Modify: `lib/widgets/data/sortable_table.dart`（手機列約 L378、電腦列約 L721）、`lib/widgets/cards/timeline_horizontal.dart`（約 L410、L428）、`lib/widgets/cards/timeline_vertical.dart`（`_nameRow` 約 L366）
- Test: `test/widgets/up_tag_test.dart`（新增）、`test/widgets/data/sortable_table_test.dart`、`test/widgets/cards/timeline_horizontal_test.dart`、`test/widgets/cards/timeline_vertical_test.dart`

**Interfaces:**
- Consumes: Task 2 的 `GachaRecord.isUp`；`accentForRank(int rank, GachaTokens t)`（`lib/widgets/rank_palette.dart`）。
- Produces: `class UpTag extends StatelessWidget { const UpTag({super.key, required this.rank}); final int rank; }`：膠囊外觀比照 `sortable_table.dart` 的 `_Pill`（底色 `color.withValues(alpha: 0.18)`、圓角 99），文字固定 `'UP'`、粗體、字級 11，顏色 `accentForRank(rank, Theme.of(context).gacha)`，水平內距 `AppSpacing.xs`。

- [ ] **Step 1: 寫失敗的測試**
  - `up_tag_test.dart`：`UpTag(rank: 5)` 顯示文字 `UP`，文字顏色等於 `tokens.fiveStar`；`rank: 4` 時等於 `tokens.fourStar`。
  - `sortable_table_test.dart`，電腦寬度（1280）與手機寬度（360）各一次：

```dart
testWidgets('UP tag shows only next to rate-up records', (tester) async {
  // 三筆：level 2（法索）、level 1（梭閃）、level 3（摩戈）
  await pumpTable(tester, records: [r(2, '法索'), r(1, '梭閃'), r(3, '摩戈')]);
  expect(find.text('UP'), findsOneWidget);
  final tagRow = find.ancestor(of: find.text('UP'), matching: find.byType(Row)).first;
  expect(find.descendant(of: tagRow, matching: find.text('法索')), findsOneWidget);
});

testWidgets('long rate-up name on a narrow phone truncates without overflow', (tester) async {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpTable(tester, records: [r(4, '非常非常非常非常非常非常長的限定角色名稱')]);
  expect(find.text('UP'), findsOneWidget);
  expect(tester.takeException(), isNull);
});
```

  - 兩個時間軸測試檔：各加 `UP tag follows rate-up five-star names only`（一筆 level 4、一筆 level 3 的五星條目，只出現一個 `UP`），以及 320 寬度長名稱不溢出。
  - （`pumpTable`、`r` 依各測試檔既有的 pump helper 寫；沒有就照檔內現有測試的寫法建立。）

- [ ] **Step 2: 跑四個測試檔確認失敗**（`UpTag` 未定義或找不到 `UP`）。

- [ ] **Step 3: 實作**
  - 建 `up_tag.dart`。
  - 四個名稱位置都改成「`Flexible`（或原本的 `Expanded`）包名稱 `Text` ＋ `if (record.isUp) ...[SizedBox(width: AppSpacing.xs), UpTag(rank: record.qualityLevel)]`」，名稱照舊 `maxLines: 1`、`ellipsis`，標籤永遠可見。時間軸用 `entry.sourceRecord?.isUp == true` 判斷；沒有 `sourceRecord` 的條目不加。
  - 水平時間軸的名稱原本是置中的單一 `Text`，改成 `Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, ...)`，兩個分支（有、沒有 `sourceRecord`）都要改。
  - 總覽的五星一覽、分享圖、物品詳情不改。

- [ ] **Step 4: 跑 Step 2 的四個測試檔** → PASS。

- [ ] **Step 5: 三項檢查**

- [ ] **Step 6: Commit**：`feat: tag rate-up records with UP in the history table and timelines`

### Task 6: 卡池數與鳴潮用語的殘留

**Files:**
- Modify: `lib/`、`test/` 內提到 12 個卡池、舊卡池代碼或舊卡池名稱的註解、dartdoc 與測試描述

- [ ] **Step 1: 寬鬆掃描**：

```bash
grep -rnE "12 ?(個|池|种|種|pools?)|十二|11 ?池|其餘 ?11|'1'\.\.'13'|1\.\.13|cardPoolType ?(1|2|5|8|12)\b|角色活動|武器活動|常駐喚取|新手喚取|新旅|聯動|憶旅|Resonator|Convene" lib test --include=*.dart | grep -v l10n/generated
```

- [ ] **Step 2: 逐筆改寫**：描述卡池清單的改成 5 個或「所有卡池」；描述鳴潮抓取流程本身（`_fetchAllBanners` 的 recordId、pool 0 早退等）的只改卡池數與池名，流程描述留給階段 5 重寫。測試描述同樣處理。再跑一次 Step 1，剩下的每一筆都要能說明為什麼保留（例如 `relative_time.dart` 的「12 個月」）。

- [ ] **Step 3: 三項檢查**

- [ ] **Step 4: Commit**：`chore: update pool counts and names left over from WuWa`

## 收尾檢查

- `grep -rn "resource_id\|quality_level\|qualityLevel:\|resourceId:" lib test --include=*.dart | grep -v l10n/generated`：只剩圖片索引與物品詳情的具名參數（`resourceId:` 是它們自己的參數名），沒有 `GachaRecord` 建構或存檔鍵。
- `grep -rn "kWuwaServerUtcOffset\|_dropSupersededSynthetic\|isSyntheticResourceId" lib test`：沒有輸出。
- 三項檢查全綠，孤立 ARB 鍵 0。
- 手動在電腦版開 App（不必擷取）：側欄是 5 個卡池、順序正確，名稱與圖示正常，窄視窗不溢出。

## 留給後續階段

- `GachaFetcher` 的請求、cursor 翻頁、錯誤分類與 token 重用（階段 5）；`serverUtcOffset` 的寫入（階段 5）。
- redirect 的 `lang`→語言碼對照、`role_id`→`playerId`（階段 4，與憑證解析一起）。
- 英文、日文卡池名稱的官方用語複核（B）。
