# 子專案 A 階段 2：移除 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 拿掉只對鳴潮有意義的流程（Android 讀遊戲記錄、電腦版 Client.log、WuWa Tracker 匯入、喚取立繪、WinDivert helper），共用骨架保留但入口隱藏；電腦版擷取暫時回「不支援」，Android 按「更新資料」改為說明技術限制。

**Architecture:** 依規格〈十七〉的順序拆成七個任務，每個任務各自全綠、各自 commit。圖片、詳情與資料語言這條線依使用者決定「切斷呼叫，程式先留著」：encore 用戶端與抓圖管線不刪，改由新的功能閘門 provider 擋下所有觸發點，D 時改接 sp.csxylic.com 再打開。Android 的自我 ADB 骨架同樣保留並用閘門隱藏入口，C 時再打開。

**Tech Stack:** Flutter（FVM 釘版）／Dart、Riverpod、Kotlin（Android）、Rust crate `gacha_capture_core`（hudsucker）、CMake、Inno Setup。

**Spec:** `docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md`（〈十二〉移除與隱藏、〈十三〉Android 在 A 期間的行為、〈十七〉階段 2）

## Global Constraints

- 規格〈十二〉的依據：「只對鳴潮有意義的移除；共用骨架保留、入口隱藏」，並維持與原神、鳴潮版一致的分層與命名。**【使用者決定】**
- **encore 與抓圖管線：切斷呼叫，程式先留著。** `ItemImageFetcher`、`GachaRepository._fetchItemImages`、語言轉換、`lang_catalog_*`、圖片索引、物品詳情對話框都保留；更新、匯入、雲端同步都不抓圖也不轉換語言，點物品不開詳情，設定頁的資料語言、物品資料、圖片快取三個區塊隱藏。喚取立繪（`luckdraw_capture_*`）、`flutter_inappwebview`、WebView2 安裝段落、`utils/encore_entry_text.dart` 照規格刪除。**【使用者決定，2026-12-15】**
- 設定頁在 A 期間隱藏：資料語言、物品資料、圖片快取、記錄讀取方式（Android）、匯入其他平台。**【使用者決定】**
- Android「更新資料」：保留按鈕，按下後用 `AppDialog` 說明技術限制，四份主要語言 ARB 都要有。**【使用者決定】**
- 功能閘門集中在新檔 `lib/state/feature_gates.dart`，兩個 `Provider<bool>`，預設都是 `false`：`itemDataEnabledProvider`（D 打開）、`androidLogAccessEnabledProvider`（C 打開）。保留下來的既有測試要繼續跑，就在它的 `ProviderScope`／`ProviderContainer` 加 `overrideWithValue(true)`。**【計畫決定】**
- 不動 `docs/`、`README*.md`、`CLAUDE.md`、`AGENTS.md`（屬於子專案 B）；`tool/capture_store_screenshots.py` 的鳴潮套件名稱也留給 B。不動 `rust_builder/`。
- 不改 `GachaCredential` 與 `CapturedRequest` 的格式（階段 3、4 才改），所以本階段不跑 frb codegen。
- 已釋出語言缺鍵時 gen-l10n 會退回範本 `app_zh.arb` 的繁中，所以新增的 ARB 鍵在其他 27 個語言檔都要明寫英文值。
- 每個任務的檢查（依序、全部通過才 commit）：
  1. `fvm dart format lib/ test/`
  2. `fvm flutter analyze` → `No issues found!`
  3. `fvm flutter test` → `All tests passed!`
  - 動到 ARB 的任務另加：`fvm flutter gen-l10n` 成功。
  - 動到 Rust 的任務另加：`cargo test --manifest-path rust/Cargo.toml` 全綠。
  - 動到 `pubspec.yaml`、CMake、安裝程式的任務另加：`fvm flutter build windows --release` 成功。
  - 動到 Android（Kotlin、manifest、pubspec 的 Android 外掛）的任務另加：`fvm flutter build apk --release` 成功。A 期間只建置、不實機執行。**【使用者決定】**
- 刪除程式時連同只屬於它的測試一起刪；保留的程式若有測試只測到被刪的行為，刪那幾個 test，不刪整份檔。
- log 訊息英文；所有新宣告一行 `///` dartdoc；dialog 用 `AppDialog`。
- commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。不 push、不用 `--no-verify`。
- 工作分支：`silver-palace-a2-removal`，完成後依使用者選擇合併回 `master`。

## Review Focus

1. **舊資料被轉換或寫入**：使用者匯入的資料若帶著已設定的資料語言，閘門漏擋時更新或匯入會連 encore 並改寫紀錄名稱。Task 1 加 `update with a data language set leaves records unconverted` 測試。
2. **進度視窗卡住**：雲端同步補圖原本會把 `_isUpdating` 設成 true 並可能送出 `FetchingItemImages`；閘門若擋在錯的位置，之後的「更新資料」會被當成重入而沒反應。Task 1 加 `cloud sync image fetch is a no-op and leaves the repository idle` 測試。
3. **Android 按「更新資料」進入等待畫面**：任何一個入口（側欄按鈕、帳號管理「新增帳號」、UID 選單「重新擷取」）漏改，Android 就會進到電腦版的等待流程。Task 4 對三個入口各測一次。
4. **電腦版擷取錯誤讓等待畫面卡住**：移除 Client.log 後，擷取失敗不能再改成「只等 log」，必須直接變成更新失敗。Task 5、Task 6 各有一個測試。
5. **Windows 安裝包仍帶 helper**：CMake 的 install 規則漏刪時建置會失敗，或把舊的 `capture_helper.exe`、WinDivert 驅動裝進使用者電腦。Task 6 建置後檢查輸出資料夾。

---

### Task 1: 功能閘門，切斷圖片與資料語言

**Files:**
- Create: `lib/state/feature_gates.dart`
- Modify: `lib/state/gacha_repository.dart`（`_convertAccountToDataLanguage` 約 L1720、`_fetchItemImages` 約 L1767、`fetchItemImagesForCloudSync` 約 L2052）
- Modify: `lib/widgets/dialogs/gacha_item_detail_dialog.dart`（`hasItemDetailContent` L38-50）
- Modify: `lib/pages/settings_page.dart`（L103-107 資料語言、L147-157 物品資料與圖片快取）
- Test: `test/state/feature_gates_test.dart`（新增）
- Test: 既有圖片、資料語言、詳情相關測試加上 override（見 Step 6）

**Interfaces:**
- Produces: `final itemDataEnabledProvider = Provider<bool>((ref) => false);`、`final androidLogAccessEnabledProvider = Provider<bool>((ref) => false);`（後者在 Task 4 使用）

- [ ] **Step 1: 建分支**

Run: `git switch -c silver-palace-a2-removal`

- [ ] **Step 2: 寫失敗的測試** `test/state/feature_gates_test.dart`

沿用 `test/state/gacha_repository_item_image_test.dart` 的 fake fetcher／container 寫法，不 override 閘門：
- `item data is disabled by default`：`container.read(itemDataEnabledProvider)` 為 `false`；`androidLogAccessEnabledProvider` 也是 `false`。
- `update with a data language set leaves records unconverted`：預先把 `dataLanguage` 設成與紀錄語言不同的值，跑一次成功的更新；fake fetcher 的 `fetchCatalog`／`fetchItemDetail`／`downloadImage` 呼叫次數都是 0，存檔紀錄的 `name` 與 fake API 回傳的原文相同。
- `update fetches no item images`：更新成功後 `UpdateCompleted.itemImagesDownloaded == 0`，fake fetcher 沒被呼叫。
- `cloud sync image fetch is a no-op and leaves the repository idle`：呼叫 `fetchItemImagesForCloudSync()` 後 fake fetcher 沒被呼叫、`state.progress` 為 null，接著呼叫 `update()` 仍會進入 `Preparing`（不會被當成重入）。
- `hasItemDetailContent is false while item data is disabled`：放好 icon 快取檔與索引項目，`GachaItemTapTarget` 不包 `GestureDetector`（`find.byType(GestureDetector)` 在子 widget 外找不到）。
- 設定頁：`settings hides data language, item data and image cache sections`，`find.text(l.settingsDataLanguage)`、`settingsItemData`、`settingsImageCache` 都是 `findsNothing`。

- [ ] **Step 3: 跑測試確認失敗**

Run: `fvm flutter test test/state/feature_gates_test.dart`
Expected: 編譯失敗，`itemDataEnabledProvider` 未定義。

- [ ] **Step 4: 實作**

- `lib/state/feature_gates.dart`：兩個 provider，各一行 dartdoc，說明誰在哪個子專案打開（`/// 物品圖示、詳情與資料語言；子專案 D 改接 sp.csxylic.com 後打開。`、`/// Android 讀取紀錄的方式（自我 ADB）；子專案 C 打開。`）。
- `GachaRepository`：三個函式開頭各加一行閘門，`ref.read(itemDataEnabledProvider)` 為 false 時：`_convertAccountToDataLanguage` 回傳原 `data`；`_fetchItemImages` 回傳 `(imagesDownloaded: 0, itemsRefreshed: 0, staleItemsPruned: 0)`；`fetchItemImagesForCloudSync` 在動任何狀態（含 `_imageFetchPending`、`_isUpdating`）之前 return，並 `_cloudSyncLog.fine('image fetch skipped: item data disabled')`。
- `hasItemDetailContent`：開頭 `if (!ref.watch(itemDataEnabledProvider)) return false;`。
- 設定頁：三個 `SectionCard` 和它們後面的 `SizedBox` 用 `if (ref.watch(itemDataEnabledProvider)) ...[ ... ]` 包起來。

- [ ] **Step 5: 跑新測試確認通過**

Run: `fvm flutter test test/state/feature_gates_test.dart`
Expected: All tests passed!

- [ ] **Step 6: 既有測試補 override**

Run: `fvm flutter test`，對每個因閘門而失敗、且測的是保留下來的圖片／資料語言／詳情程式的檔案，在它的 container／`ProviderScope` 加 `itemDataEnabledProvider.overrideWithValue(true)`，不改斷言。預期會是：`gacha_repository_item_image_test`、`update_converts_data_language_test`、`import_converts_data_language_test`、`unify_data_language_test`、`gacha_language_converter_provider_test`、`cloud_sync_test`、`gacha_repository_cloud_import_test`、`settings_data_language_section_test`、`settings_item_data_section_test`、`settings_image_cache_section_test`、`gacha_item_detail_dialog_test`、`luckdraw_chip_test`、`five_star_overview_test`、`timeline_vertical_test`、`timeline_horizontal_test`、`sortable_table_test`。實際清單以失敗結果為準，失敗原因不是閘門的要另外查。

Expected: `fvm flutter test` → All tests passed!

- [ ] **Step 7: 檢查並 commit**

依 Global Constraints 跑 format／analyze／test。

```bash
git add lib/state/feature_gates.dart lib/state/gacha_repository.dart lib/widgets/dialogs/gacha_item_detail_dialog.dart lib/pages/settings_page.dart test/
git commit -m "feat: gate item images, details and data language until item data returns"
```

---

### Task 2: 移除喚取立繪、WebView2 與 encore 文字工具

**Files:**
- Delete: `lib/services/luckdraw_capture_service.dart`、`lib/state/luckdraw_capture.dart`、`lib/utils/encore_entry_text.dart`
- Delete: `test/services/luckdraw_capture_service_test.dart`、`test/utils/encore_entry_text_test.dart`、`test/widgets/luckdraw_chip_test.dart`
- Modify: `lib/widgets/dialogs/gacha_item_detail_dialog.dart`（`_refetchEntry` 的 `_ChipKind.luckdraw` case L159-167、`_captureLuckdraw` L215-249、立繪 chip L645-657、載入狀態 case L675-686、`_ChipKind.luckdraw` L1122-1124、`stripEntryLinkTags` L516）
- Modify: `test/widgets/dialogs/gacha_item_detail_dialog_test.dart`（移除 luckdraw 相關 import、override 與 test）
- Modify: `pubspec.yaml`（刪 `flutter_inappwebview: 6.2.0-beta.3`）、`pubspec.lock`（`fvm flutter pub get` 產生）
- Modify: `windows/CMakeLists.txt` L6-10（只為 inappwebview_windows 設的 `CMP0175` 政策與註解）
- Modify: `scripts/build_installer/build_release.ps1` L101-106（`_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`）、L134-145（步驟 3b 下載 WebView2）
- Modify: `scripts/build_installer/installer.iss`（`[Files]` L103-109、`[Run]` L117-122、`[CustomMessages]` 的 `InstallingWebView2` 三行、`[Code]` 的 `WebView2NotInstalled` L144-163）
- Modify: `.gitignore` L80-81
- Modify: `lib/services/item_image_index.dart:375` 的 dartdoc（不再提 WebView2，改成「喚取立繪快取檔（功能已移除，只保留讀舊快取的命名）」之類的一句）

**Interfaces:** 無。`ItemImageEntry.hasLuckdraw`、`itemLuckdrawCacheFile` 屬於索引資料格式，保留給 D 決定。**【計畫決定】**

- [ ] **Step 1: 寫失敗的測試**

在 `test/widgets/dialogs/gacha_item_detail_dialog_test.dart` 加 `character with hasLuckdraw shows no convene art chip`：`ItemImageEntry(hasLuckdraw: true, kind: character)`、放好 icon 與立繪快取檔，pump 詳情對話框，`find.text(l.galleryLuckdrawLabel)` 為 `findsNothing`。另加 `intro text is shown as-is`：intro 含 encore 的連結標籤字串時，畫面顯示原文（不再經 `stripEntryLinkTags`）。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/dialogs/gacha_item_detail_dialog_test.dart`
Expected: 兩個新 test 失敗（目前會出現立繪 chip、intro 被去掉標籤）。

- [ ] **Step 3: 實作刪除**

依 Files 清單刪檔、刪對話框的立繪分支與 `stripEntryLinkTags` 呼叫（`_detailHtml` 直接用原文）、刪 pubspec 相依後跑 `fvm flutter pub get`、刪 CMake／build_release.ps1／installer.iss／.gitignore 的段落。`actionViewOnEncore` 按鈕保留（屬於詳情骨架，D 換連結）。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/widgets/dialogs/gacha_item_detail_dialog_test.dart`
Expected: All tests passed!

- [ ] **Step 5: 檢查、建置並 commit**

Global Constraints 三項，加 `fvm flutter build windows --release` 與 `fvm flutter build apk --release`（pubspec 拿掉了含 Android 實作的外掛）。另跑 `git grep -n -i "inappwebview\|webview2\|luckdraw_capture\|encore_entry_text" -- lib test windows scripts pubspec.yaml .gitignore`，Expected: 沒有輸出。

```bash
git add -A lib test pubspec.yaml pubspec.lock windows/CMakeLists.txt scripts/build_installer .gitignore
git commit -m "refactor: remove convene art capture, WebView2 and encore entry text"
```

---

### Task 3: 移除 WuWa Tracker 匯入，隱藏「匯入其他平台」

**Files:**
- Delete: `lib/services/importers/wuwa_tracker_importer.dart`、`assets/platforms/wuwa_tracker.png`、`test/services/importers/wuwa_tracker_importer_test.dart`
- Modify: `lib/services/platform_import.dart`（`kPlatformImporters` 改成 `[]`，拿掉 import）
- Modify: `pubspec.yaml`（刪 `- assets/platforms/`，資料夾變空，Flutter 會因找不到目錄而建置失敗）
- Modify: `lib/pages/settings_page.dart`（L689-695「匯入其他平台」按鈕）
- Modify: `test/pages/settings_page_import_button_test.dart`、`test/widgets/dialogs/platform_picker_dialog_test.dart`

**Interfaces:** `PlatformImporter`、`showPlatformPickerDialog`、`_importFromPlatform`、`_buildEncoreNameResolver` 保留為骨架。按鈕以 `if (kPlatformImporters.isNotEmpty)` 顯示，之後加 exporter 匯入時自然出現，不另設閘門。**【計畫決定】**

- [ ] **Step 1: 寫失敗的測試**

`settings_page_import_button_test.dart` 加 `other-platform import button is hidden when no importer is registered`：`find.text(l.settingsImportOtherPlatform)` 為 `findsNothing`；備份匯入按鈕仍在。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/pages/settings_page_import_button_test.dart`
Expected: 新 test 失敗（按鈕仍顯示）。

- [ ] **Step 3: 實作**

依 Files 清單修改。測試裡依賴 WuWa Tracker 的 test 一併刪除：`settings_page_import_button_test` 的「其他平台匯入按鈕 enabled／disabled」、`platform import of invalid UTF-8 …`、`cancelling the platform import file picker …`；`platform_picker_dialog_test` 的 `lists WuWa Tracker and returns it on tap`。`platform_picker_dialog_test` 若刪完只剩依賴清單內容的 test，整份刪除。

- [ ] **Step 4: 跑測試確認通過，檢查並 commit**

Global Constraints 三項，加 `fvm flutter build windows --release`。

```bash
git add -A lib test assets pubspec.yaml
git commit -m "refactor: remove WuWa Tracker import and hide the other-platform entry"
```

---

### Task 4: 移除 Android 的鳴潮部分，「更新資料」改為說明

**Files:**
- Create: `lib/services/android/adb_connection.dart`（從 resolver 搬出的通用部分）
- Create: `lib/widgets/dialogs/android_update_unavailable_dialog.dart`
- Delete: `lib/services/android/log_access_resolver.dart`、`lib/services/android/wuwa_game_package.dart`、`lib/widgets/android_log_wait_body.dart`
- Delete: `test/services/android/log_access_resolver_test.dart`、`test/services/android/wuwa_game_package_test.dart`、`test/state/gacha_repository_android_test.dart`、`test/widgets/android_log_wait_test.dart`
- Modify: `lib/state/gacha_repository.dart`、`lib/state/update_progress.dart`、`lib/widgets/update_progress_dialog.dart`
- Modify: `lib/state/adb_pairing.dart`、`lib/pages/log_access_setup_page.dart`、`lib/widgets/cards/log_access_section.dart`、`lib/pages/settings_page.dart`
- Modify: `lib/services/android/log_access_platform.dart`、`lib/services/settings_storage.dart`、`lib/state/settings.dart`
- Modify: `lib/pages/app_shell.dart:199-200`、`lib/widgets/cards/account_management.dart:97`、`lib/widgets/uid_indicator.dart:123`
- Modify: `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/LogAccessChannel.kt`、`android/app/src/main/AndroidManifest.xml`
- Modify: 31 個 `lib/l10n/app_*.arb`（新增兩個鍵）
- Test: `test/services/android/adb_connection_test.dart`（新增）、`test/widgets/dialogs/android_update_unavailable_dialog_test.dart`（新增）、`test/state/adb_pairing_test.dart`、`test/services/android/log_access_platform_test.dart`、`test/pages/settings_page_log_access_test.dart`、`test/pages/log_access_setup_page_test.dart`、`test/widgets/update_progress_dialog_test.dart`

**Interfaces:**
- Consumes: `androidLogAccessEnabledProvider`（Task 1）。
- Produces（`adb_connection.dart`）：
  - `class AdbConnection`：建構參數 `platform`（`LogAccessPlatform`）、`makeConnector`（`Future<AdbConnector> Function(bool Function() isAborted)`）、`discoverAttempts = 5`、`discoverRetryDelay = 1s`、`connectRetryDelay = 1500ms`、`connectRetryAttempts = 3`；方法 `Future<List<int>> discoverConnectPorts()`、`Future<bool> connectWithRetry(AdbShellClient client, {bool Function() isAborted})`，本體原樣搬自 resolver L354-392。名稱不用 `AdbConnector`，因為那已是連線函式的 typedef。**【計畫決定】**
  - `final adbConnectionProvider = Provider<AdbConnection>(...)`：內容同原 `logAccessResolverProvider` L502-515，拿掉 `root`。
  - 原樣搬移的常數與函式：`grantWriteSecureSettingsCommand`、`pmOutputForLog`、`revokeWriteSecureSettingsCommand`、`disableAdbWifiCommand`（含私有的 `_appPackage`、`_never`）。
- Produces（`android_update_unavailable_dialog.dart`）：
  - `Future<void> showAndroidUpdateUnavailableDialog(BuildContext context)`：`AppDialog(size: AppDialogSize.sm, title: Text(l.androidUpdateUnavailableTitle), content: Text(l.androidUpdateUnavailableBody), actions: [確定])`，寫法同 `settings_page.dart` 的 `_showResultDialog`。
  - `Future<void> startGachaUpdate(BuildContext context, WidgetRef ref, {bool recapture = false})`：Android 時記 `Logger('ui.update').info('update requested on Android: showing unavailable dialog')` 並顯示上面的對話框；否則呼叫 `forceRecaptureAndUpdate()`（`recapture` 為 true）或 `update()`。
- Produces（`GachaRepository`）：`Future<void> update()` 不再有 `afterPairing` 參數；刪除 `switchGameVersion`、`selectGame`、`retryLogAccess`、`waitAndroidTeardown`。

**ARB 新鍵**（`@` 描述用英文；27 個其他語言填 en 的值）：

| 鍵 | zh | zh_Hans | en | ja |
| --- | --- | --- | --- | --- |
| `androidUpdateUnavailableTitle` | 無法在手機上取得紀錄 | 无法在手机上获取记录 | Records can't be fetched on mobile | スマートフォンでは記録を取得できません |
| `androidUpdateUnavailableBody` | 因為技術限制，Android 版目前無法自動取得破幕紀錄：遊戲在手機上不會留下紀錄頁的網址，紀錄頁的連結也只能使用一次。請在電腦版取得紀錄後，透過雲端同步在手機上查看。 | 由于技术限制，Android 版目前无法自动获取破幕记录：游戏在手机上不会留下记录页的网址，记录页的链接也只能使用一次。请在电脑版获取记录后，通过云同步在手机上查看。 | Due to a technical limitation, the Android version can't fetch Revelation records automatically yet: the game doesn't leave the record page's address on the phone, and the page link can only be used once. Fetch your records with the Windows version, then view them on your phone through cloud sync. | 技術的な制約により、Android 版では現在、撃幕記録を自動で取得できません。ゲームがスマートフォンに記録ページのアドレスを残さず、記録ページのリンクも一度しか使えないためです。Windows 版で記録を取得し、クラウド同期でスマートフォンから確認してください。 |

- [ ] **Step 1: 寫失敗的測試**

`test/widgets/dialogs/android_update_unavailable_dialog_test.dart`（fake repo 記錄 `update`／`forceRecaptureAndUpdate` 呼叫次數，`isAndroidProvider` override）：
- `Android: sidebar update shows the unavailable dialog and never starts an update`：pump `AppShell`（`isAndroidProvider` true），點「更新資料」，看到 `androidUpdateUnavailableTitle`，`update` 次數 0。
- `Android: account add shows the unavailable dialog`：`AccountManagement` 的新增帳號按鈕，`forceRecaptureAndUpdate` 次數 0。
- `Android: uid menu recapture shows the unavailable dialog`：`UidIndicator` 選單的重新擷取，`forceRecaptureAndUpdate` 次數 0。
- `desktop: startGachaUpdate calls update` 與 `desktop: recapture calls forceRecaptureAndUpdate`：`isAndroidProvider` false，次數各 1、沒有對話框。

`test/services/android/adb_connection_test.dart`：把 `log_access_resolver_test.dart` 的 group `connect retry after a stale port`（L174-227）改成直接呼叫 `AdbConnection.connectWithRetry`；另加 `discoverConnectPorts retries until NSD reports a port`（前兩次空、第三次 `[37000]`，回傳 `[37000]`，呼叫 3 次）。

`test/pages/settings_page_log_access_test.dart` 加 `Android hides the log access section while capture is unavailable`：`isAndroidProvider` true、不 override 閘門，`find.text(l.settingsLogAccess)` 為 `findsNothing`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/dialogs/android_update_unavailable_dialog_test.dart test/services/android/adb_connection_test.dart test/pages/settings_page_log_access_test.dart`
Expected: 編譯失敗（新檔、新 ARB 鍵未定義）。

- [ ] **Step 3: 搬出通用 ADB 連線**

建 `adb_connection.dart`（照 Interfaces），`adb_pairing.dart` 改用 `AdbConnection`／`adbConnectionProvider`（`_resolver` 欄位與 `unpairWirelessDebugging` 的 `resolver` 參數改名 `connection`），`adb_pairing_test.dart` 跟著改（L168-177 建真實 `AdbConnection`）。`log_access_section.dart` 改為直接 import `log_access_method.dart`。

- [ ] **Step 4: 刪 Android 等待流程**

- `GachaRepository`：刪 `_androidLog`、`switchGameVersion`、`selectGame`、`retryLogAccess`、`_isGameStep`、`_runAndroidWait`、`waitAndroidTeardown`、`_queueAndroidTeardown`、`_disableWirelessIfPairingUnused`（含 L419、L1066 的呼叫）、`_stopWatchThenRelease`，欄位 `_afterPairing`、`_wirelessLeftOn`、`_androidWaitRan`、`_androidTeardown`、`_logAccessRetry`；`update()` 拿掉參數；`_acquireCredential` 刪掉、兩處呼叫改成 `_runMitm`；import 拿掉 `log_access_platform`、`log_access_resolver`、`adb_pairing`。
- `update_progress.dart`：`WaitingForCapture` 刪 `gamePackage`、`installedGames`、`checkingLogAccess`、`logAccessUnavailable`、`logConnectionLost`、`credentialReady`、`rootDenied`；`UpdateCompleted` 刪 `wirelessDebuggingLeftOn`。
- `update_progress_dialog.dart`：刪 `AndroidLogWaitBody` 分支與 import、`_Title` 的 Android 標題分支（`WaitingForCapture` 一律 `l.progressWaiting`）、L414-420 無線偵錯提示。
- `log_access_setup_page.dart`：`_finish` 只 `Navigator.of(context).pop()`，不再呼叫 `update`；`wirelessWasOnAtStart` 若因此沒有讀者，連同 `adb_pairing.dart` 的對應欄位一起刪。`_useManual` 留到 Task 5。
- `log_access_section.dart`：刪 L120、L153 的 `waitAndroidTeardown()`。
- `settings_page.dart`：Android 的「記錄讀取方式」區塊改為 `if (ref.watch(isAndroidProvider) && ref.watch(androidLogAccessEnabledProvider))`；電腦版的遊戲資料夾區塊留到 Task 5。
- `settings_storage.dart`／`settings.dart`：刪 `gamePackage`、`_kGamePackage`、`setGamePackage`。`logAccessMethod` 保留（骨架）。
- `log_access_platform.dart`：刪 `installedGamePackages`、`launchGame` 與 `wuwa_game_package` import；儲存權限保留。
- Kotlin `LogAccessChannel.kt`：刪 `GAME_PACKAGE_PREFIX`、`"installedGames"`、`"launchGame"` 分支與 `installedGames()`，KDoc 拿掉「開遊戲」。
- Manifest `<queries>`：刪兩個 `com.kurogame.*` 與只給 `installedGames` 用的 MAIN/LAUNCHER `<intent>`（含 L72-73 註解中提到它們的部分），保留姊妹 App 與 PROCESS_TEXT。
- 三個「更新資料」入口改呼叫 `startGachaUpdate`（`account_management` 與 `uid_indicator` 傳 `recapture: true`）。
- 新增 ARB 鍵（31 檔），跑 `fvm flutter gen-l10n`。

- [ ] **Step 5: 整理測試**

刪 Files 列的四個測試檔。`log_access_platform_test.dart` 刪 L46-82 的遊戲套件與 `launchGame` 測試。`settings_page_log_access_test.dart` 的既有 test 加 `androidLogAccessEnabledProvider.overrideWithValue(true)`，刪依賴 `waitAndroidTeardown` 的 L280-321。`log_access_setup_page_test.dart` 的 fake repo 拿掉 `update({afterPairing})` override，L307-339 改成斷言「完成後返回、沒有呼叫 `update`」。`update_progress_dialog_test.dart` 刪 Android 標題與無線偵錯提示相關的 test（若有）。

- [ ] **Step 6: 跑測試確認通過**

Run: `fvm flutter test`
Expected: All tests passed!

- [ ] **Step 7: 檢查、建置並 commit**

Global Constraints 三項，加 `fvm flutter gen-l10n`、`fvm flutter build apk --release`。另跑 `git grep -n -i "kurogame\|wuwa_game_package\|log_access_resolver\|android_log_wait" -- lib test android`，Expected: 沒有輸出。

```bash
git add -A lib test android
git commit -m "refactor(android): remove WuWa log reading and explain that mobile fetch is unavailable"
```

---

### Task 5: 移除電腦版 Client.log 與遊戲資料夾

**Files:**
- Delete: `lib/services/client_log_credential.dart`、`lib/services/client_log_source.dart`、`lib/state/client_log_watch.dart`、`lib/services/game_dir_locator.dart`、`lib/widgets/game_dir_picker.dart`、`lib/widgets/dialogs/game_dir_help_dialog.dart`、`lib/widgets/dialogs/manual_credential_dialog.dart`
- Delete: `test/services/client_log_credential_test.dart`、`test/services/client_log_source_test.dart`、`test/state/client_log_watch_test.dart`、`test/services/game_dir_locator_test.dart`、`test/widgets/dialogs/game_dir_help_dialog_test.dart`、`test/widgets/manual_credential_dialog_test.dart`、`test/pages/settings_game_dir_section_test.dart`、`test/helpers/no_game_dir.dart`、`test/helpers/client_log_fixtures.dart`
- Modify: `lib/state/gacha_repository.dart`、`lib/state/update_progress.dart`、`lib/widgets/update_progress_dialog.dart`、`lib/pages/settings_page.dart`、`lib/pages/log_access_setup_page.dart`、`lib/services/settings_storage.dart`、`lib/state/settings.dart`、`pubspec.yaml`（刪 `win32_registry`）
- Modify: 用到 `noGameDirOverride` 的 28 個測試檔（`git grep -l "helpers/no_game_dir" -- test`）
- Modify: `test/state/gacha_repository_update_test.dart`、`test/widgets/update_progress_dialog_test.dart`、`test/pages/log_access_setup_page_test.dart`、`test/state/settings_test.dart`（若有 gameDir 測試）

**Interfaces:**
- `GachaRepository._runMitm({required bool isFallback})` 變成：送出 `WaitingForCapture(isFallback: isFallback)`、`start()` 一個 session、記下 `_activeCancel`、`await session.result`，finally 清 `_activeCancel`；收尾期間使用者按過取消時丟棄憑證回 null。擷取丟錯直接往外丟（由 `_runUpdate` 外層 catch 轉成 `UpdateFailed`）。
- `WaitingForCapture` 只剩 `isFallback`。
- `SettingsPage` 建構子拿掉 `pickGameDir`。

- [ ] **Step 1: 寫失敗的測試**

- `gacha_repository_update_test.dart` 加 `capture error fails the update instead of waiting for a log`：fake capture 的 `result` 丟 `StateError('boom')`，`update()` 後 `progress` 是 `UpdateFailed`，且 `_isUpdating` 已釋放（再呼叫 `update()` 會進 `Preparing`）。
- `update_progress_dialog_test.dart` 加 `desktop wait shows only the open-game hint`：`WaitingForCapture()` 時 `l.progressOpenGameHint` 出現，`l.progressManualInputLink` 與 `l.progressNotDetectedLink` 為 `findsNothing`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/state/gacha_repository_update_test.dart test/widgets/update_progress_dialog_test.dart`
Expected: 第一個新 test 失敗或逾時（目前改成只等 log），第二個失敗（連結仍顯示）。

- [ ] **Step 3: 實作刪除**

- `GachaRepository`：刪 `_clientLog`、`submitManualCredential`、`_canWaitLogOnly`、`_waitLogOnly`、`_startClientLogWatch`、`_syncLogOnlyNotice`、`_stopClientLogWatch`、`restartClientLogWatch`、`_logCredentialSource`，欄位 `_logHit`、`_manualHit`、`_logSession`、`_waitCancelled`、`_logWatchGeneration`；`_runMitm` 改成 Interfaces 的樣子；`cancelCapture` 拿掉 log 相關收尾；import 拿掉 `client_log_source`、`client_log_watch`、`game_dir_locator`。
- `update_progress.dart`：刪 `captureUnavailable`、`gameDirMissing`。
- `update_progress_dialog.dart`：電腦版 `WaitingForCapture` 分支只留進度條、`progressOpenGameHint`、`isFallback` 時的 `progressFallbackHint`；刪 `_ChooseGameDirButton` 與相關 import。
- `settings_page.dart`：刪電腦版遊戲資料夾區塊、`_GameDirSection`、L591 的 provider、`pickGameDir`、`game_dir_locator`／`game_dir_picker` import。
- `log_access_setup_page.dart`：刪 `_useManual` 與呼叫它的兩個按鈕（L133 說明區、L267-273 連線失敗），`manual_credential_dialog` import。
- `settings_storage.dart`／`settings.dart`：刪 `gameDir`、`clearGameDir`、`_kGameDir`、`setGameDir`。
- `pubspec.yaml` 刪 `win32_registry`，跑 `fvm flutter pub get`。

- [ ] **Step 4: 整理測試**

刪 Files 列的測試與 helper。28 個測試檔刪掉 `no_game_dir.dart` 的 import 與 `noGameDirOverride` 項目（`git grep -l "noGameDirOverride" -- test | xargs sed -i '/helpers\/no_game_dir.dart/d; /noGameDirOverride,\?$/d'`，跑完用 `git grep -n noGameDir -- test` 確認沒有殘留，一行內有其他 override 的情況手動改）。`gacha_repository_update_test.dart` 刪 group `client log race`（L780-1401 內屬於該 group 的部分，含 `manual credential`）。`update_progress_dialog_test.dart` 刪 L73-148 的「沒有反應」、手動輸入、遊戲資料夾、`captureUnavailable` 相關 test。`log_access_setup_page_test.dart` 刪 L285-305。

- [ ] **Step 5: 跑測試確認通過**

Run: `fvm flutter test`
Expected: All tests passed!

- [ ] **Step 6: 檢查、建置並 commit**

Global Constraints 三項，加 `fvm flutter build windows --release`、`fvm flutter build apk --release`。另跑 `git grep -n -i "client_log\|game_dir\|gameDir\|manual_credential\|win32_registry" -- lib test pubspec.yaml`，Expected: 沒有輸出。

```bash
git add -A lib test pubspec.yaml pubspec.lock
git commit -m "refactor: remove Client.log credential source and game folder settings"
```

---

### Task 6: 移除 WinDivert helper，電腦版擷取暫時回「不支援」

**Files:**
- Delete: `rust/src/helper.rs`、`rust/src/log_relay.rs`、`rust_capture_helper/`（整個資料夾）、`tool/windivert_poc/`（整個資料夾）
- Modify: `rust/src/lib.rs`（刪 `pub(crate) mod helper;`、`mod log_relay;`）
- Modify: `rust/src/api/capture.rs`（`Session` 只剩 `_mitm`，`start_session` 只起 MITM，更新註解）
- Modify: `rust/Cargo.toml`（`windows` features 刪只給 helper 用的 `Win32_System_Threading`、`Win32_UI_Shell`、`Win32_UI_WindowsAndMessaging`）
- Modify: `windows/CMakeLists.txt`（L74-~90 的 `capture_helper` 目標、L122-~135 的 helper 與 WinDivert install 規則）
- Modify: `scripts/build_installer/installer.iss`（L49 註解、`ReleaseWinDivertLock`、`PrepareToInstall` 對它的呼叫（函式只剩這件事就整個刪）、`CurUninstallStepChanged` L225-226 的呼叫與註解）
- Modify: `.gitignore` L44-45
- Modify: `lib/state/gacha_capture.dart`
- Test: `test/state/gacha_capture_test.dart`

**Interfaces:**
- `RustGachaCapture.start()` 不呼叫 Rust，記 `_log.warning('desktop capture is not available yet')`，回傳 `CaptureSession(result: Future.error(UnsupportedError('desktop capture is not available yet')), cancel: () async {})`。`// shortcut:` 註解寫明「階段 4 改接系統代理＋MITM 前的暫時實作」。類別 dartdoc 改成不提 WinDivert。
- Rust `start_capture`／`stop_capture`／`CapturedRequest` 簽名不變，不跑 frb codegen。

- [ ] **Step 1: 寫失敗的測試**

`test/state/gacha_capture_test.dart` 加 `RustGachaCapture reports unsupported without starting Rust`：`expect(RustGachaCapture().start().result, throwsA(isA<UnsupportedError>()))`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/state/gacha_capture_test.dart`
Expected: 失敗，錯誤是 Rust 函式庫未初始化，不是 `UnsupportedError`。

- [ ] **Step 3: 實作**

依 Files 清單修改 Dart、Rust、Cargo、CMake、安裝程式與 .gitignore。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/state/gacha_capture_test.dart` 與 `cargo test --manifest-path rust/Cargo.toml`
Expected: 都通過（Rust 少了 `log_relay` 的測試）。

- [ ] **Step 5: 檢查、建置並 commit**

Global Constraints 三項，加 `fvm flutter build windows --release`。建置後 `ls build/windows/x64/runner/Release`，Expected: 沒有 `capture_helper.exe`、`WinDivert.dll`、`WinDivert64.sys`。另跑 `git grep -n -i "windivert\|capture_helper\|log_relay" -- lib test rust windows scripts .gitignore`，Expected: 沒有輸出。

```bash
git add -A rust rust_capture_helper tool/windivert_poc windows/CMakeLists.txt scripts/build_installer .gitignore lib test
git commit -m "refactor: remove WinDivert capture helper; desktop capture reports unsupported until rewritten"
```

---

### Task 7: 清掉孤立的 ARB 鍵，最後掃描

**Files:**
- Modify: 31 個 `lib/l10n/app_*.arb`

- [ ] **Step 1: 列出孤立鍵**

階段 2 開始前的基準是 0 個孤立鍵（2026-12-15 量測），所以這裡列出的都是本階段造成的。

Run（Git Bash）：
```bash
grep -oE '^  "[a-zA-Z][A-Za-z0-9_]*"' lib/l10n/app_zh.arb | tr -d ' "' > "$TMP/keys.txt"
git ls-files 'lib/*.dart' | grep -v '^lib/l10n/' > "$TMP/files.txt"
while read k; do grep -qw "$k" $(cat "$TMP/files.txt") || echo "$k"; done < "$TMP/keys.txt" > "$TMP/orphans.txt"
cat "$TMP/orphans.txt"
```
Expected: 一份非空清單（例如 `progressManualInputLink`、`settingsGameDir…`、`galleryLuckdrawLabel`、`progressCheckingLogAccess` 一類）。逐一確認確實只屬於被刪的功能；若某個鍵屬於保留的骨架卻沒人用（例如只被 D 才會用），從清單拿掉並在 commit 訊息說明。

- [ ] **Step 2: 從 31 個語言檔刪除**

用 scratch 腳本（不 commit）逐檔刪除清單中每個鍵的 `"key": …` 與 `"@key": {…}` 兩個頂層項目，維持原本的縮排與換行，不重排整個檔案：以「兩個空白縮排開頭的 `"name":`」切出頂層項目，項目延續到下一個同層項目或結尾的 `}` 為止；刪除後若最後一個項目尾端多出逗號就拿掉。腳本用 Dart（`dart:io`，同 `tool/normalize_arb_locale.dart` 的做法），不要用會改動跳脫字元的 JSON 解析再輸出。

Run: `fvm flutter gen-l10n`，Expected: 成功；`git diff --stat lib/l10n` 只有 31 個 arb 的刪除行。

- [ ] **Step 3: 再列一次孤立鍵**

重跑 Step 1，Expected: 空清單（或只剩 Step 1 刻意保留並記錄的鍵）。

- [ ] **Step 4: 殘留掃描**

Run: `git grep -n -i "windivert\|capture_helper\|kurogame\|client\.log\|client_log\|game_dir\|luckdraw_capture\|inappwebview\|webview2\|wuwa_tracker\|win32_registry\|android_log_wait\|log_access_resolver" -- lib test android windows rust scripts pubspec.yaml .gitignore`
Expected: 沒有輸出。有輸出時逐筆判斷：屬於保留骨架的（例如 `item_image_index.dart` 的立繪快取命名）在 ledger 記錄原因，其餘清掉。

- [ ] **Step 5: 檢查並 commit**

Global Constraints 三項，加 `fvm flutter gen-l10n`、`fvm flutter build windows --release`、`fvm flutter build apk --release`。

```bash
git add lib/l10n
git commit -m "chore(l10n): drop strings orphaned by the WuWa-only feature removal"
```
