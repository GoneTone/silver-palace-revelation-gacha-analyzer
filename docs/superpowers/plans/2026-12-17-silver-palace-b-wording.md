# 子專案 B：文件與用詞清理 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 App 字串、程式註解、圖示素材、README、docs 與專案指引裡的鳴潮用語與素材換成《白銀之城》的，並用測試鎖住 ARB 不再出現鳴潮用語。

**Architecture:** 純文字與素材改動，不改任何行為。ARB 依語言分三批改（主要 4 種 → 遊戲支援的 8 份 → 其他 19 種），每批改完都跑 `gen-l10n` 與整套測試；最後加掃殘留測試與佔位符測試。素材用現有的 `tool/` 腳本重新產生。文件依範圍分批 commit。

**Tech Stack:** Flutter（FVM 釘版）／Dart、ARB／gen-l10n、Python（Pillow，素材腳本）、`flutter_native_splash`。

**Spec:** `docs/superpowers/specs/2026-12-16-silver-palace-b-wording-design.md`

## Global Constraints

- 分支：`silver-palace-b-wording`，從 master 開。不 push。
- 每個 commit 前：`fvm dart format lib/ test/`（不要對 `.` 跑）→ `fvm flutter analyze` 輸出 `No issues found!` → `fvm flutter test` 輸出 `All tests passed!`。不用 `--no-verify`。commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- 不改任何行為；程式碼只動註解、dartdoc、測試描述與期望值。**【規格〈二〉】**
- 保留不動 **【規格〈二〉】**：
  - 姊妹作：`kGameVersions` 鳴潮一筆、`gameNameWuwa`、`SisterAppsChannel.kt`、`AndroidManifest.xml` 的 `tw.reh.wuwa.gacha`、`.github/release-footer.md`、對應測試。
  - D 範圍：`item_image_fetcher.dart`、`item_image_index.dart`、`item_type_kind.dart`、`gacha_item_icon.dart`、`gacha_item_detail_dialog.dart`，以及 `kindWeapon`、`kind:weapon` 等內部名稱；README 功能列表的物品圖示、物品詳情與立繪、資料語言轉換、伺服器支援那幾行；README 截圖段落與 `docs/images/` 所有圖檔。
  - C 範圍：`lib/services/android/`、ARB `setupWhyBody`／`setupWhatBody`、`androidUpdateUnavailableTitle`／`androidUpdateUnavailableBody`（維持英文）、README 的 Android 段落、`docs/Android移植筆記.md`、`tool/capture_store_screenshots.py`、`docs/privacy-policy.md` 只講 Android 讀 log 的段落。
  - 歷史敘述：說明本專案源自鳴潮版、引用鳴潮版 PR 的段落。
- 用語對照照規格〈五〉的表格逐字使用（抽卡用語 5.2、物品類型 5.3、卡池名稱 5.4）。卡池名稱 `Short` 與全名相同。首演除 zh、zh_Hans、en、ko 外一律 "Debut Performance"。**不加任何「未經官方確認」的註記。**
- 遊戲紀錄頁的「破幕類型」下拉選單名稱（`progressOpenGameHint` 用到）取自 `gacha.js`：zh「破幕類型」、zh_Hans「破幕类型」、en "Revelation Type"、ja「撃幕タイプ」、ko「개막 유형」、de "Enthüllungstyp"、fr "Type de révélation"、es "Tipo de Revelación"、pt／pt_BR "Tipo da Revelação"、ru "Тип откровения"、th「ประเภทการเปิดม่านความจริง」；其他 19 種用 "Revelation Type"。
- 繁中名詞「記錄」→「紀錄」；動詞用法（「記錄下來」「記錄 log」）保留「記錄」。日文「記録」、簡中「记录」不動。**【規格〈6.2〉】**
- 27 種非主要語言的 `appName`、`gameNameSilverPalace` 維持英文。`kindItem` 值不改。**【規格〈5.3〉〈5.5〉】**
- 日文遊戲名一律「白銀の城」；日文紀錄頁標題一律「撃幕履歴」（A 的「撃幕記録」要改）。
- 不得把使用者的 UID、email 寫進任何檔案。
- 實機操作（啟動 App、切換語言、移動滑鼠、送按鍵、調整視窗）每次都要先問使用者。

## Review Focus

1. 非主要語言改寫時漏掉佔位符（例如 `{count}`、`{names}`），gen-l10n 不會報錯，畫面會少數字 → Task 4 的佔位符測試鎖住。
2. 較長的官方卡池名稱（德文 "Zeitlich begrenztes Repertoire"、泰文、葡文）在側欄或手機抽屜溢出 → Task 2 的版面測試鎖住。
3. 各語言殘留鳴潮特有的譯法（德文 "Zusammenrufen"、韓文「튜닝」等），不在通用禁用詞裡 → Task 4 的各語言禁用詞清單鎖住。
4. `@key.description`（給譯者的說明）仍寫著喚取、共鳴者 → Task 4 的掃描連 description 一起檢查。
5. 新圖示在 16×16 或 Android 圓形裁切時看不清或被切掉 → Task 6 的目視檢查，有問題就停下回報。

---

### Task 1: 主要 4 種語言的 ARB

**Files:**
- Modify: `lib/l10n/app_zh.arb`、`app_zh_Hans.arb`、`app_en.arb`、`app_ja.arb`
- Regenerate: `lib/l10n/generated/`
- Test: 斷言這些字串的既有測試（例如 `test/widgets/data/search_filter_bar_test.dart`、`test/widgets/item_type_pie_test.dart`、`test/services/item_type_kind_test.dart`），以 `git grep -n -E "Resonator|Convene|Limited Repertoire|限定演目|撃幕記録|喚取|記錄"` 在 `test/` 找出全部

- [ ] **Step 1: 開分支**

Run: `git switch -c silver-palace-b-wording`

- [ ] **Step 2: 改 4 份 ARB 的值與 `@key.description`**

範圍是規格〈6.1〉列的鍵，加上以 `git grep -n -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|wuwa|convene|resonator|共鳴者|共鸣者|集音" -- lib/l10n/app_zh.arb lib/l10n/app_zh_Hans.arb lib/l10n/app_en.arb lib/l10n/app_ja.arb` 找到的其他鍵（白名單 `gameNameWuwa`、`setupWhyBody`、`setupWhatBody` 除外）。具體值：

| 鍵 | zh | zh_Hans | en | ja |
|---|---|---|---|---|
| `navSectionGacha` | 破幕 | 破幕 | Revelation | 撃幕 |
| `pageOverviewGachaSection` | 破幕綜合 | 破幕综合 | Revelation Overview | 撃幕総合 |
| `tableTime` | 破幕時間 | 破幕时间 | Revelation Time | 撃幕時刻 |
| `kindCharacter` | 角色 | 角色 | Character | キャラクター |
| `kindWeapon` | 動機 | 动机 | Motive | モーティヴ |

卡池 10 個鍵照規格〈5.4〉。ja 所有「撃幕記録」改「撃幕履歴」。`app_zh.arb` 的名詞「記錄」全改「紀錄」（已知 17 個鍵，例如 `pageBannerRecordList`「紀錄列表」、`accountRecordCount`「{n} 筆紀錄」）。其餘句子把喚取改成破幕、鳴潮改成白銀之城，語意不變。

- [ ] **Step 3: 重新產生 l10n**

Run: `fvm flutter gen-l10n`
Expected: 無錯誤輸出，`lib/l10n/generated/` 有變動。

- [ ] **Step 4: 跑測試，找出斷言舊字串的測試**

Run: `fvm flutter test`
Expected: FAIL，失敗的都是斷言舊字串（如 `'Resonator'`、`'Limited Repertoire'`）的測試。

- [ ] **Step 5: 更新這些測試的期望值與描述**

只改期望字串與描述（例如 `search_filter_bar_test.dart:83` 的註解改成 `kindCharacter → 'Character'、kindWeapon → 'Motive'`），不改測試邏輯。

- [ ] **Step 6: 品質檢查**

Run: `fvm dart format lib/ test/` → `fvm flutter analyze` → `fvm flutter test`
Expected: `No issues found!`、`All tests passed!`

- [ ] **Step 7: Commit**

```bash
git add lib/l10n test
git commit -m "feat(l10n): use Silver Palace terms in the main locales"
```

### Task 2: 遊戲支援的 8 份 ARB（ko、de、fr、es、pt、pt_BR、ru、th）

**Files:**
- Modify: `lib/l10n/app_{ko,de,fr,es,pt,pt_BR,ru,th}.arb`、`lib/l10n/generated/`
- Test: `test/pages/app_shell_test.dart`（新增版面測試）

- [ ] **Step 1: 寫版面測試**

在 `app_shell_test.dart` 用既有的 `pump(tester, size, locale: …, android: …)` 新增：

```dart
for (final (locale, size, android) in [
  (const Locale('de'), const Size(1280, 800), false),
  (const Locale('de'), const Size(360, 740), true),
  (const Locale('th'), const Size(1280, 800), false),
  (const Locale('pt'), const Size(360, 740), true),
]) {
  testWidgets('pool names fit the rail ($locale, $size)', (tester) async {
    await pump(tester, size, locale: locale, android: android);
    // 手機排版要先開抽屜，側欄才會出現。
    expect(tester.takeException(), isNull);
  });
}
```

手機排版開抽屜的方式照同檔既有測試的寫法。

- [ ] **Step 2: 跑測試**

Run: `fvm flutter test test/pages/app_shell_test.dart --plain-name "pool names fit the rail"`
Expected: PASS（目前是英文暫定名稱）。這個測試是鎖住改名後的版面，Step 4 後重跑。

- [ ] **Step 3: 改 8 份 ARB**

- 卡池 10 個鍵照規格〈5.4〉；`kindCharacter`、`kindWeapon` 照〈5.3〉；含抽卡用語的鍵照〈5.2〉該語言的詞改寫整句（依文法變化），pt 與 pt_BR 用同一組用語。
- 先從這 8 份檔裡把 `navSectionGacha`、`pageOverviewGachaSection`、`tableTime`、`kindCharacter` 的現有鳴潮譯法（例如 ko「튜닝」「공명자」、de "Zusammenrufen"、es "Invocaci…"、"Resonador(a)"、pt "Invocações"、"Ressonante"、fr "Convier"、th「การอัญเชิญ」「เรโซเนเตอร์」）出現的所有鍵找出來，全部改掉。
- 翻譯 A 留下的英文句：`progressOpenGameHint`（下拉選單名稱照 Global Constraints）、`progressCaptureFinish`、`progressCapturePremiereNote`、`progressPoolStatus`、`progressRetentionGapHint`、`errorCaptureCertInstall`、`errorCaptureProxy`、`errorCaptureStart`。另外比對值與 `app_en.arb` 完全相同的其他鍵，非專有名詞、非規定用英文者也一併翻。`androidUpdateUnavailable*` 不翻。
- 佔位符名稱與 ICU plural 結構照 `app_en.arb`。

- [ ] **Step 4: gen-l10n、整套測試**

Run: `fvm flutter gen-l10n` → `fvm dart format lib/ test/` → `fvm flutter analyze` → `fvm flutter test`
Expected: `No issues found!`、`All tests passed!`。版面測試若失敗（溢出），**停下來回報使用者**，不要自行縮短官方名稱或改版面。

- [ ] **Step 5: Commit**

```bash
git add lib/l10n test/pages/app_shell_test.dart
git commit -m "feat(l10n): use official Silver Palace terms in game-supported locales"
```

### Task 3: 其他 19 份 ARB

**Files:**
- Modify: `lib/l10n/app_{af,ar,ca,cs,da,el,fi,he,hu,it,nl,no,pl,ro,sr,sv,tr,uk,vi}.arb`、`lib/l10n/generated/`

- [ ] **Step 1: 改 19 份 ARB**

- 句子維持該語言，遊戲用語嵌入英文官方用語："Revelation"、"Revelation Records"、"Revelation Time"、"Character"、"Motive"、規格〈5.4〉英文卡池名稱。`kindCharacter` = "Character"、`kindWeapon` = "Motive"。
- 把各檔現有的鳴潮譯法全部改掉，已知包括："Convene"、"Resonator"、ar「الاستدعاء」、ca "convocacions"、cs "přivolání"、he「זימונים」、hu "Idézések"、it "convocazioni"、pl "przywołań"、ro "convocări"、ru "созывов"、sr「сазива」、tr "Çağrı"、uk "скликань"、vi "triệu hồi"。
- 翻譯 Task 2 Step 3 列的 A 英文句，規則相同。

- [ ] **Step 2: gen-l10n、品質檢查**

Run: `fvm flutter gen-l10n` → `fvm dart format lib/ test/` → `fvm flutter analyze` → `fvm flutter test`
Expected: `No issues found!`、`All tests passed!`

- [ ] **Step 3: Commit**

```bash
git add lib/l10n
git commit -m "feat(l10n): use Silver Palace terms in the remaining locales"
```

### Task 4: 掃殘留與佔位符測試

**Files:**
- Create: `test/l10n/arb_terms_test.dart`

**Interfaces:**
- Produces: `test/l10n/arb_terms_test.dart`，每份 ARB 一個 `test('<檔名> has no Wuthering Waves terms')`，另有 `test('<檔名> keeps every placeholder')`。

- [ ] **Step 1: 寫測試**

讀 `lib/l10n/app_*.arb`（`dart:io` + `jsonDecode`，同 `plural_one_placeholder_test.dart` 的讀法），對每個鍵的值與 `@key.description` 做不分大小寫的子字串比對：

```dart
/// 所有語言都不能出現的鳴潮用語。
const _common = ['鳴潮', '鸣潮', '喚取', '唤取', 'Wuthering', 'WuWa', 'Convene',
  'Resonator', '共鳴者', '共鸣者', '集音'];

/// 各語言的鳴潮特有譯法（取自改動前的 ARB）。
const _perLocale = {
  'zh': ['記錄'],
  'ja': ['撃幕記録'],
  'ko': ['튜닝', '공명자'],
  'de': ['Zusammenrufen'],
  'es': ['Invocaci', 'Resonador'],
  'pt': ['Invocaç', 'Ressonante'],
  'pt_BR': ['Invocaç', 'Ressonante'],
  'fr': ['Convier'],
  'th': ['อัญเชิญ', 'เรโซเนเตอร์'],
  'ar': ['الاستدعاء'],
  'ca': ['convocaci'],
  'cs': ['přivolání'],
  'he': ['זימונים'],
  'hu': ['Idézés'],
  'it': ['convocazion'],
  'pl': ['przywoła'],
  'ro': ['convocări'],
  'ru': ['созыв'],
  'sr': ['сазив'],
  'tr': ['Çağrı'],
  'uk': ['скликан'],
  'vi': ['triệu hồi'],
};

/// 允許出現鳴潮用語的鍵：姊妹作名稱與留給子專案 C 的 Android 設定說明。
const _allowed = {
  'gameNameWuwa', // 姊妹作清單裡的鳴潮版名稱。
  'setupWhyBody', // 子專案 C 改寫 Android 擷取時移除。
  'setupWhatBody', // 子專案 C 改寫 Android 擷取時移除。
};
```

`zh` 的「記錄」若有動詞用法的合法鍵，加進只對 zh 生效的白名單並註明。各語言禁用詞若在與抽卡無關的字串裡命中一般用法（例如土耳其文 "çağrı" 當「呼叫」用），同樣加進該語言的鍵白名單並註明原因，不要縮減禁用詞。`@gameNameWuwa` 等白名單鍵的 description 一併豁免。失敗訊息列出檔名、鍵名、命中的詞。

佔位符測試：以 `app_zh.arb` 每個 `@key.placeholders` 宣告的名稱為準，檢查每份 ARB 該鍵的值都含有 `RegExp('\\{$name\\s*[,}]')`（2026-12-17 掃描時 31 份皆無違規）。

- [ ] **Step 2: 跑測試**

Run: `fvm flutter test test/l10n/arb_terms_test.dart`
Expected: PASS。若有失敗，回到 Task 1～3 對應檔案修正。

- [ ] **Step 3: 證明測試抓得到**

暫時把 `app_af.arb` 的 `navSectionGacha` 改成 `"Convene"`、把 `app_de.arb` 的 `accountRecordCount` 的 `{n}` 拿掉，重跑。
Expected: FAIL，訊息分別指出 `app_af.arb`／`navSectionGacha`／`Convene` 與 `app_de.arb`／`accountRecordCount`／`n`。用 `git checkout -- lib/l10n` 還原後再跑一次，Expected: PASS。

- [ ] **Step 4: 品質檢查並 commit**

Run: `fvm dart format lib/ test/` → `fvm flutter analyze` → `fvm flutter test`
Expected: `No issues found!`、`All tests passed!`

```bash
git add test/l10n/arb_terms_test.dart
git commit -m "test(l10n): guard ARBs against Wuthering Waves terms and lost placeholders"
```

### Task 5: 程式註解、dartdoc 與測試描述

**Files:**
- Modify: `git grep -l -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|wuwa|convene|resonator|共鳴者|集音|記錄" -- lib test ':!lib/l10n'` 列出的檔案，扣掉 Global Constraints 的保留檔案

- [ ] **Step 1: 改寫註解**

- 「喚取」→「破幕」（例如「喚取紀錄」→「破幕紀錄」）；名詞「記錄」→「紀錄」。
- 描述遊戲事實的註解改成白銀之城的事實（規格〈七〉）：`accounts_import.dart:43` 改寫成「沒有 app 欄位的檔案不是本軟體匯出的」之類的正確說明；`share_card.dart:507`、`rank_palette.dart:5`、`item_type_pie.dart:13`、`gacha_storage.dart:42` 對照白銀之城實際情況改寫，查不到就改成不提遊戲的中性說明。
- 測試描述字串裡的同類用語一併改；測試資料（fixture）裡代表鳴潮的值若只是任意字串，保留；若是姊妹作或匯入舊格式的測試，保留。

- [ ] **Step 2: 掃描**

Run: `git grep -n -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|wuwa|convene|resonator|共鳴者|集音" -- lib test ':!lib/l10n'`
Expected: 剩下的每一筆都在 Global Constraints 的保留清單內。

Run: `git grep -n "記錄" -- lib test ':!lib/l10n'`
Expected: 剩下的都是動詞用法或保留檔案。

- [ ] **Step 3: 品質檢查並 commit**

Run: `fvm dart format lib/ test/` → `fvm flutter analyze` → `fvm flutter test`
Expected: `No issues found!`、`All tests passed!`

```bash
git add lib test
git commit -m "docs(code): replace Wuthering Waves wording in comments"
```

### Task 6: 圖示、啟動畫面與商店宣傳圖

**Files:**
- Modify: `tool/app_icon_source.png`、`tool/generate_splash_branding.py`、`tool/generate_feature_graphic.py`、`android/app/src/main/res/values/ic_launcher_background.xml`、`assets/game_versions/silver_palace.png`
- Regenerate: `generate_app_icons.dart` 的所有輸出、`assets/splash/branding*.png`、`flutter_native_splash` 的輸出、`docs/images/play-store/feature-graphic-*.png`

- [ ] **Step 1: 產生圖示主檔**

用 Python（Pillow，`python -I`）讀 `C:\Users\p2902\.t3\userdata\attachments\e3ac8c0e-e33f-4393-8918-ac7ae8f4c9b7-74f30b32-2ad9-40ae-a8a0-7042438cdb34.jpg`：取四邊中段（例如距邊 40 px 的帶狀區）的平均色當底色（約 `#10182B`），把四角圓角外的白色區（從四個角落 flood fill 接近白色的像素）填成底色，LANCZOS 縮成 1024×1024，存成 RGB PNG 覆蓋 `tool/app_icon_source.png`。腳本放 scratchpad，不進 repo。
Expected: 四個角落像素與底色相差在 8 以內，沒有 alpha 通道。

- [ ] **Step 2: 產生各尺寸圖示**

Run: `fvm dart run tool/generate_app_icons.dart`
Expected: 每個輸出都印出 `✓ <路徑>`。

- [ ] **Step 3: 自適應背景色與姊妹作圖示**

`ic_launcher_background.xml` 的顏色改成 Step 1 的底色，註解改成「取自 tool/app_icon_source.png 邊緣的平均深藍色」。`assets/game_versions/silver_palace.png` 以新主檔縮成與現有檔相同的尺寸覆蓋（`2.0x/`、`3.0x/` 若有也照各自尺寸）。

- [ ] **Step 4: 啟動畫面**

`generate_splash_branding.py` 的 `LINES` 改成 `(("Silver Palace", "roboto-medium.ttf", 68), ("Revelation Gacha Analyzer", "roboto-regular.ttf", 54))`。
Run: `python tool/generate_splash_branding.py` → `fvm dart run flutter_native_splash:create`
Expected: 兩者皆無錯誤。

- [ ] **Step 5: 商店宣傳圖**

`generate_feature_graphic.py` 的 `VARIANTS` 改成：

```python
VARIANTS = {
    'en': ('Revelation Analyzer', 'for Silver Palace', 'Revelation stats · Pity tracking · 5★ timeline', 'segoeuib.ttf', 'msjhbd.ttc'),
    'zh-TW': ('破幕卡池分析', 'for 白銀之城', '破幕紀錄統計・保底進度・5★ 時間軸', 'msjhbd.ttc', 'msjhbd.ttc'),
    'ja': ('撃幕分析', 'for 白銀の城', '撃幕履歴の統計・天井の進捗・★5 タイムライン', 'YuGothB.ttc', 'YuGothB.ttc'),
    'zh-CN': ('破幕卡池分析', 'for 白银之城', '破幕记录统计・保底进度・5★ 时间轴', 'msyhbd.ttc', 'msyhbd.ttc'),
}
```

檔頭 docstring 裡的鳴潮用語同步改。
Run: `python tool/generate_feature_graphic.py`
Expected: 產生 4 張 `feature-graphic-*.png`。

- [ ] **Step 6: 目視檢查**

用 Read 工具看：`assets/icons/app_icon.png`（64 px）、`docs/images/play-store/icon-512.png`、`android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_foreground.png`（想像被裁成直徑 66% 的圓）、`assets/splash/branding.png`、`branding_dark.png`、4 張宣傳圖。另把 `windows/runner/resources/app_icon.ico` 的 16×16 圖層存成 PNG 到 scratchpad 檢視。
Expected: 主體清楚、沒被裁掉、文字沒有超出或重疊。有問題就**停下來回報使用者**，不要自行改圖案或文案。

- [ ] **Step 7: 品質檢查並 commit**

Run: `fvm flutter analyze` → `fvm flutter test`
Expected: `No issues found!`、`All tests passed!`

```bash
git add tool assets android windows docs/images/play-store
git commit -m "feat(branding): switch app icon, splash and store graphics to Silver Palace"
```

`git status` 確認 `flutter_native_splash` 產生的 Android／Windows 檔案都已加入，沒有遺漏。

### Task 7: README × 4

**Files:**
- Modify: `README.md`、`README_ZH-HANT.md`、`README_ZH-HANS.md`、`README_JA-JP.md`

- [ ] **Step 1: 改寫**

照規格〈九〉，四份同步：

- 標題「白銀之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer」；最上方圖片 alt 改成白銀之城（圖檔路徑不變，Task 6 已重產）。
- Crowdin 徽章與「協助翻譯」連結改 `https://crowdin.com/project/silver-palace-revelation-gacha-analyzer`（徽章 `https://badges.crowdin.net/silver-palace-revelation-gacha-analyzer/localized.svg`）。
- 電腦版原理與防毒說明：讀 `rust/src/sys_proxy.rs`、`rust/src/api/capture.rs`、`lib/` 的擷取流程與 `installer.iss` 後依實際行為改寫：系統代理、本機根憑證（Windows 會跳憑證安裝確認）、只解密 `*-gacha.silverpalacegame.com`、在遊戲中開啟破幕紀錄並切換「破幕類型」、結束後還原代理。不得提 WinDivert；有沒有 UAC 以程式為準。
- Google Play 按鈕改連 `https://play.google.com/store/apps/details?id=tw.reh.silverpalace.gacha`，商標聲明保留；Windows 下載改連 `https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/releases/latest`。
- 「其他遊戲版本」加入鳴潮版 `https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer`，排在原神版前面（與 `kGameVersions` 順序一致）。
- 使用步驟、功能列表：遊戲名、頁面名、卡池清單（5 種，名稱照該 README 語言的〈5.4〉）、取得紀錄方式改成白銀之城。物品圖示、物品詳情與立繪、資料語言轉換、伺服器支援這幾行不動。
- 刪除「支援匯入的第三方平台」整段。
- 開發說明：`git clone https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer.git`；OAuth 套件名稱改 `tw.reh.silverpalace.gacha`。
- Android 段落、截圖段落不動。

- [ ] **Step 2: 掃描**

Run: `git grep -n -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|wuwa|convene|resonator|共鳴者|集音|WinDivert|1[0-2] ?(個|种|種|池|pools|banners)" -- README*.md`
Expected: 剩下的都是 Android 段落、截圖段落、D 範圍那幾行或姊妹作連結。`README_ZH-HANT.md` 另掃名詞「記錄」，Expected 只剩上述保留段落。

- [ ] **Step 3: Commit**

```bash
git add README*.md
git commit -m "docs(readme): describe the Silver Palace version"
```

### Task 8: docs

**Files:**
- Delete: `docs/鳴潮相關資料.md`；`docs/superpowers/specs/`、`docs/superpowers/plans/` 中檔名不含 `silver-palace` 的所有檔案
- Modify: `docs/術語表.md`、`docs/privacy-policy.md`、`docs/release.md`、`docs/白銀之城抽卡紀錄調查.md`

- [ ] **Step 1: 刪除鳴潮時期文件**

Run: `git rm "docs/鳴潮相關資料.md"`，以及 `git ls-files docs/superpowers | grep -v silver-palace` 列出的檔案全部 `git rm`。
Expected: `ls docs/superpowers/specs docs/superpowers/plans` 只剩檔名含 `silver-palace` 的 8 份（specs 2、plans 6，含本計畫）。

- [ ] **Step 2: 改寫 `docs/術語表.md`**

整份改成白銀之城術語表：規格〈5.1〉語言分組、〈5.2〉〈5.3〉〈5.4〉三張表與「破幕類型」下拉選單名稱、〈四〉來源說明。不寫「未經確認」。

- [ ] **Step 3: 其他三份**

- `privacy-policy.md`：遊戲名與用語改成白銀之城；電腦版擷取段落依 Task 7 確認過的實際行為改寫；Android 讀 log 的段落不動。
- `release.md`：只改名稱、路徑、網址。
- `白銀之城抽卡紀錄調查.md`：名詞「記錄」→「紀錄」，其他不動。

- [ ] **Step 4: 掃描並 commit**

Run: `git grep -n -i -E "鳴潮|喚取|wuthering|convene|鳴潮相關資料" -- docs ':!docs/Android移植筆記.md'`
Expected: 剩下的都是母規格、A 的 plans、調查文件裡的歷史敘述，以及本計畫與 B 規格本身。

```bash
git add -A docs
git commit -m "docs: replace Wuthering Waves documents with Silver Palace ones"
```

### Task 9: CLAUDE.md、AGENTS.md、發版說明 skill

**Files:**
- Modify: `CLAUDE.md`、`AGENTS.md`、`.claude/skills/writing-release-notes/SKILL.md`

- [ ] **Step 1: CLAUDE.md 與 AGENTS.md（兩份改成相同內容）**

- 卡池規則：`docs/鳴潮相關資料.md` → `docs/白銀之城抽卡紀錄調查.md`；「完整改動面前例」改指向 `docs/superpowers/plans/2026-12-15-silver-palace-a3-pools-and-records.md`；卡池數衍生寫法範例改成 5 池的寫法（例如「5 個卡池」「5 池」「其餘 4 池」「`'1'..'5'`」「5 種類の撃幕」）。
- 其他提到鳴潮之處一併檢查改寫。

- [ ] **Step 2: 發版說明 skill**

產品名、遊戲名、用語（喚取→破幕）、Play 套件名稱 `tw.reh.silverpalace.gacha`、repo 網址改成白銀之城；skill 的 `description` 欄位同步。

- [ ] **Step 3: 確認 pubspec**

Run: `git grep -n "^description" pubspec.yaml`
Expected: 為「白銀之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer | …」，不需改。

- [ ] **Step 4: Commit**

```bash
git add CLAUDE.md AGENTS.md .claude/skills/writing-release-notes/SKILL.md
git commit -m "docs: point project guides at Silver Palace references"
```

### Task 10: 全面掃描與實機目視

- [ ] **Step 1: 寬鬆掃描**

Run: `git grep -n -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|wuwa|convene|resonator|共鳴者|集音"`
Expected: 每一筆都屬於 Global Constraints 的保留清單。把剩餘清單依「姊妹作／D／C／歷史敘述」分類，寫進最終報告。

Run: `git grep -n "記錄" -- ':!docs/superpowers' ':!docs/Android移植筆記.md'`
Expected: 只剩動詞用法或 D／C 範圍。

- [ ] **Step 2: 整套品質檢查**

Run: `fvm dart format lib/ test/` → `fvm flutter analyze` → `fvm flutter test`
Expected: 格式化無變動、`No issues found!`、`All tests passed!`

- [ ] **Step 3: 實機目視（先問使用者）**

先問使用者是否可以啟動 debug 版 App（`fvm flutter run -d windows`）。同意後，請使用者切換繁中、英文、日文，各看側欄、總覽、紀錄表格、篩選、設定頁，以及工作列與標題列圖示。切換語言、點擊等操作由使用者自己做；Claude 只讀非焦點截圖與 log。
Expected: 沒有鳴潮用語、圖示是新圖、沒有溢出。結束後關閉 App。

- [ ] **Step 4: 收尾**

把掃描結果與目視結果寫進 ledger，交給 superpowers:finishing-a-development-branch。
