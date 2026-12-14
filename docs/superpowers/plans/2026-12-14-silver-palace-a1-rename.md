# 子專案 A 階段 1：改名與身分識別 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 App 的身分識別（Dart 與 Android 套件名稱、App 名稱、repo、安裝程式、資料夾、憑證、檔名）全部從鳴潮版換成白銀之城版，行為不變，現有測試全綠。

**Architecture:** 純機械替換，分五個任務，每個任務各自全綠、各自 commit。替換一律「點名檔案、點名字串」，不對整個 repo 做無差別取代，因為「其他遊戲版本」清單裡的鳴潮那一筆必須保留舊值。

**Tech Stack:** Flutter（FVM 釘版）／Dart、Kotlin（Android）、Rust crate `gacha_capture_core`、Inno Setup、Windows runner（C++／CMake）。

**Spec:** `docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md`（〈四〉身分識別、〈十七〉階段 1）

## Global Constraints

- 新舊對照（規格〈四〉，原樣照抄）：
  - 英文名稱 `Wuthering Waves Convene Gacha Analyzer` → `Silver Palace Revelation Gacha Analyzer`
  - 繁中 `鳴潮喚取卡池分析` → `白銀之城破幕卡池分析`；簡中 `鸣潮唤取卡池分析` → `白银之城破幕卡池分析`；日文 `鳴潮集音分析ツール` → `白銀の城撃幕分析ツール`
  - Dart 套件 `wuthering_waves_convene_gacha_analyzer` → `silver_palace_revelation_gacha_analyzer`
  - Android 套件 `tw.reh.wuwa.gacha` → `tw.reh.silverpalace.gacha`；channel 前綴 `tw.reh.wuwa.gacha/` → `tw.reh.silverpalace.gacha/`
  - Inno Setup AppId → `{2ADE7146-8ACD-405B-AD53-2B269EEC7311}`（本計畫產生的新 GUID，往後不得再變）
  - 安裝程式檔名與安裝資料夾 `Wuthering_Waves_Convene_Gacha_Analyzer` → `Silver_Palace_Revelation_Gacha_Analyzer`
  - repo／Crowdin slug `wuthering-waves-convene-gacha-analyzer` → `silver-palace-revelation-gacha-analyzer`
  - 雲端同步檔名 `wuwa_convene_sync.json` → `silver_palace_revelation_sync.json`；備份與分享圖檔名前綴 `wuwa_convene_backup_`／`wuwa_convene_share_` → `silver_palace_revelation_backup_`／`silver_palace_revelation_share_`
  - 根憑證 CN → `Silver Palace Revelation Gacha Analyzer Root CA`，目錄 `%APPDATA%\silver_palace_revelation_gacha_analyzer\ca\`
  - ADB 金鑰名稱 `wuwa-convene-analyzer` → `silver-palace-revelation-analyzer`；root shell 結束記號 `__wuwa_end_` → `__sp_end_`
- **鳴潮那一筆要保留舊值**：`lib/data/game_versions.dart` 的 `GameVersionId.wuwa` 項目、`SisterAppsChannel.kt` 的 `ALLOWED` 裡的 `tw.reh.wuwa.gacha`、ARB 的 `gameNameWuwa`，以及斷言它們的測試，都不能被替換。
- 不動 `docs/`、`README*.md`、`CLAUDE.md`、`AGENTS.md`、`.claude/`（屬於子專案 B）；不動 `rust_builder/`（自動產生）。
- 不在本階段的身分素材（留給 B）：App 圖示、啟動畫面 `assets/splash/branding*.png`（`tool/generate_splash_branding.py`）、Play 宣傳圖文字（`tool/generate_feature_graphic.py` 的 `LINES`）。
- 遊戲邏輯字串（`mitm.rs` 的鳴潮網域、`AndroidManifest.xml` 的 `com.kurogame.*`、`wuwa_game_package.dart` 等）不在本階段處理，階段 2、4 才會移除或改寫。
- 非四大語言的 27 個 ARB 與 Android `values-*/strings.xml`：App 名稱一律填英文名稱 `Silver Palace Revelation Gacha Analyzer`，等 Crowdin 建好再翻譯。**【計畫決定】**
- ARB 的範本是 `app_zh.arb`（`l10n.yaml` 的 `template-arb-file`），缺鍵的語言會退回繁中而不是英文，所以 27 個語言檔都要明寫值，不能靠刪鍵退回。
- 每個任務的檢查（依序、全部通過才 commit）：
  1. `fvm dart format lib/ test/`
  2. `fvm flutter analyze` → `No issues found!`
  3. `fvm flutter test` → `All tests passed!`
  - 動到 ARB 的任務另加：`fvm flutter gen-l10n`，以及 `fvm dart run tool/normalize_arb_locale.dart` 後 `git status lib/l10n` 沒有多出變更。
  - 動到 Rust 的任務另加：`cargo test --manifest-path rust/Cargo.toml` 全綠。
  - 動到 Windows runner、CMake、安裝程式的任務另加：`fvm flutter build windows --release` 成功。
  - 動到 Android 的任務另加：`fvm flutter build apk --release` 成功。使用者決定 A 期間只建置、不實機執行。**【使用者決定】**
- commit message 用英文 conventional commits，結尾加 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。不 push、不用 `--no-verify`。
- 檔名路徑有中文時，`git add`／`git commit` 一律在路徑前加 `--`。

## Review Focus

1. **無差別取代誤傷鳴潮那一筆**：`kGameVersions` 的鳴潮項目、`ALLOWED`、`gameNameWuwa` 被換成新值，「其他遊戲版本」頁會連到自己。由 Task 2 保留並擴充 `each version carries its own app identifiers` 測試，釘住鳴潮與原神兩筆的舊值。
2. **`currentGameVersion` 找不到本 App**：`AppRepo.githubUrl` 改了但清單沒有對應的一筆時，`firstWhere` 會丟例外，「所有遊戲版本」頁一開就當掉。由 Task 2 新增 `currentGameVersion is Silver Palace` 測試。
3. **Dart 與 Kotlin 的 channel 名稱不一致**：只改了一邊時，執行期才會出現 `MissingPluginException`，單元測試抓不到。由 Task 3 新增讀 Kotlin 原始碼核對 channel 名稱的測試。
4. **安裝程式與程式內的路徑、CN、AppId 不一致**：`Runner.rc` 的 ProductName 決定使用者資料夾，`ca.rs` 決定憑證 CN 與目錄，`installer.iss` 的解除安裝清理要對上這些值，否則解除安裝會留下憑證或資料。由 Task 4 新增讀 `installer.iss`、`Runner.rc`、`ca.rs` 核對一致性的測試。
5. **殘留舊字串**：390 個檔案的替換容易漏掉。由 Task 5 最後一步的殘留掃描（附允許清單）把關。

---

### Task 1: Dart 套件名稱

**Files:**
- Modify: `pubspec.yaml`（第 1 行 `name:`）
- Modify: `lib/**/*.dart`、`test/**/*.dart`、`tool/**/*.dart` 裡的 `package:wuthering_waves_convene_gacha_analyzer/` import（調查時約 lib 153 檔、test 208 檔、tool 2 檔）
- Modify: `tool/measure_ui_stalls.py:164`

**Interfaces:**
- Produces: 之後所有任務的 import 都寫成 `package:silver_palace_revelation_gacha_analyzer/...`。

- [ ] **Step 1：替換 import 與套件名稱**

只替換字串 `package:wuthering_waves_convene_gacha_analyzer/`（含冒號與斜線），範圍限 `lib/`、`test/`、`tool/` 的 `.dart` 檔；`pubspec.yaml` 只改第 1 行 `name:`；`tool/measure_ui_stalls.py:164` 單獨改。**不要**替換裸字串 `wuthering_waves_convene_gacha_analyzer`：`accounts_bundle.dart`、`windows_installer.dart`、`game_versions.dart` 裡的同名字串分別屬於 Task 5、Task 4、鳴潮那一筆。

- [ ] **Step 2：重新取得套件並檢查**

Run: `fvm flutter pub get`，再依序跑 Global Constraints 的三項檢查。
Expected: `No issues found!`、`All tests passed!`

- [ ] **Step 3：確認沒有漏網的 import**

Run: `git grep -n "package:wuthering_waves_convene_gacha_analyzer" -- lib test tool`
Expected: 沒有輸出。

- [ ] **Step 4：Commit**

```bash
git add -A -- pubspec.yaml lib test tool
git commit -m "refactor: rename Dart package to silver_palace_revelation_gacha_analyzer"
```

---

### Task 2: 本 App 的 repo 與「其他遊戲版本」清單

**Files:**
- Modify: `lib/data/app_repo.dart`（`repo`）
- Modify: `lib/data/contributors.dart:37,41,45`（contributors、Crowdin、LICENSE 網址）
- Modify: `lib/data/game_versions.dart`（新增一筆，鳴潮與原神兩筆不動）
- Create: `assets/game_versions/silver_palace.png`、`assets/game_versions/2.0x/silver_palace.png`、`assets/game_versions/3.0x/silver_palace.png`（暫用圖，見 Step 3）
- Modify: 31 個 `lib/l10n/app_*.arb`（新增 `gameNameSilverPalace`）
- Modify: `android/app/src/main/kotlin/tw/reh/wuwa/gacha/SisterAppsChannel.kt:24`（`ALLOWED` 加上新套件名稱）
- Modify: `android/app/src/main/AndroidManifest.xml`（`<queries>` 加上 `tw.reh.wuwa.gacha`）
- Modify: `.github/release-footer.md:3,18`（repo 圖片網址與 Crowdin 網址；同一行的 Play 連結留給 Task 3）
- Modify: `tool/generate_feature_graphic.py:30`（`REPO`）
- Test: `test/data/game_versions_test.dart`、`test/pages/game_versions_page_test.dart`、`test/pages/contributors_page_test.dart:72,92`、`test/widgets/dialogs/platform_picker_dialog_test.dart:108`、`test/services/app_release_checker_test.dart:472`、`test/state/app_release_test.dart:100`、`test/helpers/release_body_fixtures.dart:35-77`、`test/pages/app_shell_test.dart:634`

**Interfaces:**
- Produces: `GameVersionId.silverPalace`（enum 最後一個值）；`String _silverPalaceName(AppLocalizations l) => l.gameNameSilverPalace;`；ARB 鍵 `gameNameSilverPalace`。
- 新的那一筆（Task 3、Task 4 會用到相同的值）：
  - `githubUrl: 'https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer'`
  - `playPackage: 'tw.reh.silverpalace.gacha'`
  - `windowsAppId: '{2ADE7146-8ACD-405B-AD53-2B269EEC7311}'`
  - `windowsExeName: 'silver_palace_revelation_gacha_analyzer.exe'`
  - `iconAsset: 'assets/game_versions/silver_palace.png'`

- [ ] **Step 1：先寫會失敗的測試**

在 `test/data/game_versions_test.dart`：

```dart
test('currentGameVersion is Silver Palace', () {
  expect(currentGameVersion.id, GameVersionId.silverPalace);
  expect(
    currentGameVersion.githubUrl,
    'https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer',
  );
});
```

- 版本順序的期望改成 `[GameVersionId.wuwa, GameVersionId.genshin, GameVersionId.silverPalace]`。
- `each version carries its own app identifiers` 保留鳴潮與原神的舊值斷言，並加上新那一筆的 `windowsAppId`、`windowsExeName`、`playPackage`（值見 Interfaces）。

- [ ] **Step 2：跑測試確認失敗**

Run: `fvm flutter test test/data/game_versions_test.dart`
Expected: FAIL（`GameVersionId.silverPalace` 不存在）

- [ ] **Step 3：實作**

- `AppRepo.repo` 改成 `silver-palace-revelation-gacha-analyzer`。
- `game_versions.dart`：enum 尾端加 `silverPalace`（dartdoc：`/// 白銀之城破幕卡池分析。`），`kGameVersions` 尾端加上 Interfaces 列的那一筆。
- 暫用圖：把 `assets/game_versions/wuwa.png` 及 `2.0x/`、`3.0x/` 的同名檔各複製一份成 `silver_palace.png`。目前 App 圖示本身也還是鳴潮的，正式圖示在 B 替換。**【計畫決定】**
- ARB：31 個檔都在 `gameNameGenshin` 之後加 `gameNameSilverPalace`。
  - 值：en `Silver Palace Revelation Gacha Analyzer`、zh `白銀之城破幕卡池分析`、zh_Hans `白银之城破幕卡池分析`、ja `白銀の城撃幕分析ツール`，其餘 27 個用英文名稱。
  - `app_zh.arb` 加 `@gameNameSilverPalace`，description 比照 `@gameNameWuwa` 的寫法。
  - 用一次性腳本（放 scratchpad，不 commit）以 JSON 方式插入，保留原本的鍵順序與縮排。
- `SisterAppsChannel.kt`：`ALLOWED` 改成 `setOf("tw.reh.wuwa.gacha", "tw.reh.genshin.gacha", "tw.reh.silverpalace.gacha")`。
- `AndroidManifest.xml` 的 `<queries>`：在 `tw.reh.genshin.gacha` 旁加 `<package android:name="tw.reh.wuwa.gacha"/>`，因為鳴潮版現在變成「其他 App」。
- 其餘 Files 列的網址照 Global Constraints 的 slug 對照替換。

- [ ] **Step 4：重新產生 l10n 並跑全部檢查**

Run: `fvm flutter gen-l10n`、`fvm dart run tool/normalize_arb_locale.dart`，再依序跑三項檢查。
Expected: 全綠。測試失敗時，修正 Files 列的那些測試期望（多半是 repo 網址字串）。

- [ ] **Step 5：建置 Android release**

Run: `fvm flutter build apk --release`
Expected: 成功（這一步只確認 manifest 與 Kotlin 改動能編譯）。

- [ ] **Step 6：Commit**

```bash
git add -A -- lib test assets/game_versions android .github/release-footer.md tool/generate_feature_graphic.py
git commit -m "feat: register Silver Palace as this app in the sister app list"
```

---

### Task 3: Android 套件名稱與 channel

**Files:**
- Modify: `android/app/build.gradle.kts:28,38`（`namespace`、`applicationId`）
- Move: `android/app/src/main/kotlin/tw/reh/wuwa/gacha/*.kt`（6 檔）→ `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/`，每檔第 1 行 `package` 同步改
- Modify（channel 名稱，Dart 與 Kotlin 成對）：
  - `app_prefs`：`lib/services/android/app_prefs_platform.dart:18` ↔ `AppPrefsChannel.kt:21`
  - `log_access`：`lib/services/android/log_access_platform.dart:15` ↔ `LogAccessChannel.kt:36`
  - `play_update_progress`：`lib/services/play_update.dart:145` ↔ `PlayUpdateProgressChannel.kt:21`
  - `sister_apps`：`lib/services/sister_apps.dart:59` ↔ `SisterAppsChannel.kt:21`
- Modify: `lib/services/android/log_access_resolver.dart:115`（`_appPackage`）
- Modify: `lib/widgets/update_status_bar.dart:17`（Play 網址）
- Modify: `.github/workflows/release.yml:438`（`packageName`）、`.github/release-footer.md:3`（Play 連結）
- Modify: `tool/apk_signer_certs.py:8`、`tool/capture_store_screenshots.py:39`、`tool/measure_frame_pacing.sh:17`、`tool/measure_ui_stalls.py:30`、`tool/play_upload_internal.py:9,27`（`tw.reh.wuwa.gacha` 改成新套件名稱，`GAME_PKG` 不動）
- Test: `test/data/game_versions_test.dart`（Kotlin 路徑）、`test/services/android/log_access_resolver_test.dart:557`、`test/widgets/update_status_bar_test.dart:195,200`、`test/pages/app_shell_test.dart:367`、`test/widgets/dialogs/release_notes_content_test.dart:58`
- Create: `test/services/android/channel_names_test.dart`

**Interfaces:**
- Consumes: Task 2 的 `ALLOWED`（只搬檔，內容不變）。
- Produces: channel 名稱 `tw.reh.silverpalace.gacha/{app_prefs,log_access,play_update_progress,sister_apps}`。

- [ ] **Step 1：先寫會失敗的測試**

`test/services/android/channel_names_test.dart`：讀 `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/` 下所有 `.kt`，用 `RegExp(r'"(tw\.reh\.[a-z.]+/[a-z_]+)"')` 收集 Kotlin 端的 channel 名稱；對 Dart 端 4 個 Files 列的檔案做同樣收集，然後斷言：

```dart
expect(dartChannels, kotlinChannels);
expect(
  kotlinChannels.every((c) => c.startsWith('tw.reh.silverpalace.gacha/')),
  isTrue,
);
expect(kotlinChannels, hasLength(4));
```

`game_versions_test.dart` 的 Kotlin 路徑改成 `tw/reh/silverpalace/gacha/SisterAppsChannel.kt`。

- [ ] **Step 2：跑測試確認失敗**

Run: `fvm flutter test test/services/android/channel_names_test.dart test/data/game_versions_test.dart`
Expected: FAIL（新目錄不存在）

- [ ] **Step 3：實作**

用 `git mv` 搬 Kotlin 目錄，其餘依 Files 列替換；`ALLOWED` 裡的三個套件名稱保持原樣。

- [ ] **Step 4：跑全部檢查與 Android 建置**

Run: 三項檢查，再跑 `fvm flutter build apk --release`。
Expected: 全綠、建置成功。用 `aapt dump badging` 或 `apkanalyzer manifest application-id` 檢查產出的 APK，確認套件名稱是 `tw.reh.silverpalace.gacha`。兩個工具都找不到時，改看 `build/app/intermediates/merged_manifests/release/` 底下 manifest 的 `package`。

- [ ] **Step 5：Commit**

```bash
git add -A -- android lib test .github tool
git commit -m "refactor(android): rename package to tw.reh.silverpalace.gacha"
```

---

### Task 4: App 顯示名稱、Windows 執行檔、安裝程式與根憑證

**Files:**
- Modify: 31 個 `lib/l10n/app_*.arb` 的 `appName`（值同 Task 2 的 `gameNameSilverPalace`；`gameNameWuwa` 不動）
- Modify: 32 個 `android/app/src/main/res/values*/strings.xml` 的 `app_name`（四大語言對應：`values`／`values-en` 英文、`values-zh-rTW` 繁中、`values-zh-rCN` 簡中、`values-ja` 日文，其餘英文）
- Modify: `pubspec.yaml:2`（description 開頭改成 `白銀之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer`，後半描述在 B 改寫）
- Modify: `windows/CMakeLists.txt:3,7`（`project(...)`、`BINARY_NAME`）
- Modify: `windows/runner/Runner.rc:93,95,97,98`（FileDescription、InternalName、OriginalFilename、ProductName；CompanyName `tw.reh` 不變）
- Modify: `windows/runner/main.cpp:40`（視窗標題 `L"白銀之城破幕卡池分析"`）
- Modify: `lib/data/windows_installer.dart:7,10,14`（AppId、`exeName`、安裝程式檔名）
- Modify: `scripts/build_installer/installer.iss:3,10,11,12,41,59,203,206,221,229`
- Modify: `scripts/build_installer/build_release.ps1:3,170`
- Modify: `rust/src/ca.rs:13,16,21,219`（CN、目錄名稱與測試）
- Modify: `lib/services/log_service.dart:208`（log bundle 標頭）
- Test: `test/services/log_service_test.dart:151`、`test/state/windows_update_test.dart:49,440`、`test/widgets/dialogs/release_notes_content_test.dart:54`、`test/helpers/release_body_fixtures.dart`（Setup 檔名）、`test/pages/game_versions_page_test.dart:58`（若它斷言的是本 App 名稱）
- Create: `test/data/windows_identity_test.dart`

**Interfaces:**
- Consumes: Task 2 的 `windowsAppId`、`windowsExeName`，兩邊的值必須相同。
- Produces: `WindowsInstaller` 常數（AppId `{2ADE7146-8ACD-405B-AD53-2B269EEC7311}`、`exeName` `silver_palace_revelation_gacha_analyzer.exe`、Setup 檔名 `Silver_Palace_Revelation_Gacha_Analyzer-Setup-$version.exe`）。

- [ ] **Step 1：先寫會失敗的一致性測試**

`test/data/windows_identity_test.dart`：讀 `scripts/build_installer/installer.iss`、`windows/runner/Runner.rc`、`rust/src/ca.rs`、`windows/CMakeLists.txt` 的文字，斷言：

```dart
const pkg = 'silver_palace_revelation_gacha_analyzer';
expect(rc, contains('VALUE "ProductName", "$pkg"'));
expect(iss, contains(r'{userappdata}\tw.reh\' + pkg)); // 使用者資料夾 = CompanyName\ProductName
expect(iss, contains(r'{userappdata}\' + pkg)); // CA 父目錄 = ca.rs 的 join
expect(ca, contains('.join("$pkg")'));
expect(ca, contains('"Silver Palace Revelation Gacha Analyzer Root CA"'));
expect(iss, contains('Root "Silver Palace Revelation Gacha Analyzer Root CA"'));
expect(iss, contains('#define MyAppId       "${WindowsInstaller.appId}"'));
expect(WindowsInstaller.appId, currentGameVersion.windowsAppId);
expect(WindowsInstaller.exeName, currentGameVersion.windowsExeName);
expect(cmake, contains('set(BINARY_NAME "$pkg")'));
```

`WindowsInstaller` 的常數名稱以 `lib/data/windows_installer.dart` 實際名稱為準；`Runner.rc` 的格式以實際內容為準。

- [ ] **Step 2：跑測試確認失敗**

Run: `fvm flutter test test/data/windows_identity_test.dart`
Expected: FAIL

- [ ] **Step 3：實作**

依 Files 列與 Global Constraints 的對照替換。

- `installer.iss`：`MyAppId` 只換 GUID，格式維持 `"{...}"`，`AppId={{#MyAppId}` 那行不動。
- ARB 與 `strings.xml` 用一次性腳本修改，腳本放 scratchpad，不要 commit。
- `strings.xml` 是 XML，日文名稱裡的 `の` 照原樣寫入即可，不需要跳脫。

- [ ] **Step 4：跑全部檢查與建置**

Run（依序）：
- `fvm flutter gen-l10n`
- `fvm dart run tool/normalize_arb_locale.dart`
- 三項檢查
- `cargo test --manifest-path rust/Cargo.toml`
- `fvm flutter build windows --release`
- `fvm flutter build apk --release`

Expected: 全綠。Windows 產出位置是 `build/windows/x64/runner/Release/silver_palace_revelation_gacha_analyzer.exe`。

- [ ] **Step 5：Commit**

```bash
git add -A -- lib test android pubspec.yaml windows scripts rust/src/ca.rs
git commit -m "refactor: rename app display name, Windows binary, installer and root CA"
```

---

### Task 5: 資料檔名與其他標記，加上殘留掃描

**Files:**
- Modify: `lib/services/cloud_sync/cloud_sync_config.dart:39`（`cloudSyncFileName`）
- Modify: `lib/pages/settings_page.dart:757`、`lib/pages/banner_page.dart:552`、`lib/pages/overview_page.dart:205`（備份與分享圖檔名前綴）
- Modify: `lib/models/accounts_bundle.dart:8`（`accountsBundleAppId = 'silver_palace_revelation_gacha_analyzer'`）
- Modify: `lib/services/android/flutter_adb_session.dart:286`（`keyName`）
- Modify: `lib/services/android/root_shell.dart:63`（結束記號前綴 `__sp_end_`）
- Test: `test/services/accounts_export_test.dart:73`、`test/services/accounts_import_test.dart:69,177`、`test/pages/settings_page_import_button_test.dart:260`、`test/pages/settings_page_export_test.dart:211,222,230`、`test/services/android/root_shell_test.dart:43`

**Interfaces:**
- Produces: `accountsBundleAppId` 新值。因為這個值變了，鳴潮版的備份檔會被當成外部檔案拒絕，符合規格〈四〉的預期。

- [ ] **Step 1：先改測試期望，確認失敗**

- 把 Files 列的測試期望改成新值：bundle `app` 欄位改成 `silver_palace_revelation_gacha_analyzer`，備份檔名的 regex 改成 `silver_palace_revelation_backup_`，root shell 的 regex 改成 `__sp_end_\w+__`。
- 在 `test/services/accounts_import_test.dart` 新增一個測試：`'app': 'wuthering_waves_convene_gacha_analyzer'` 的 bundle 會被拒絕。拒絕時的結果型別，照該檔既有「外部檔案」測試的寫法。

Run: `fvm flutter test test/services/accounts_export_test.dart test/services/accounts_import_test.dart test/pages/settings_page_export_test.dart test/services/android/root_shell_test.dart`
Expected: FAIL

- [ ] **Step 2：實作**

依 Files 列替換。

- [ ] **Step 3：跑全部檢查**

Run: 三項檢查。
Expected: 全綠。

- [ ] **Step 4：殘留掃描**

Run:

```bash
git grep -n -i -E "wuthering_waves_convene|tw\.reh\.wuwa|wuwa_convene|wuwa-convene|__wuwa_end|Wuthering_Waves_Convene|Wuthering Waves Convene|wuthering-waves-convene|鳴潮喚取|鸣潮唤取|鳴潮集音|27F3CD23" -- . ":!docs" ":!rust_builder" ":!README*.md" ":!CLAUDE.md" ":!AGENTS.md" ":!.claude" ":!tool/windivert_poc" ":!rust_capture_helper"
```

Expected: 只剩下面這些允許的命中，其他命中都要修掉。

- `lib/data/game_versions.dart` 的鳴潮那一筆，以及 enum dartdoc `/// 鳴潮喚取卡池分析。`
- `test/data/game_versions_test.dart`、`test/pages/game_versions_page_test.dart` 對鳴潮那一筆的斷言
- `SisterAppsChannel.kt` 的 `ALLOWED`、`AndroidManifest.xml` 的 `<queries>`
- 31 個 ARB 的 `gameNameWuwa` 與 `@gameNameWuwa`
- `lib/l10n/generated/` 裡對應 `gameNameWuwa` 的產出

另外跑一次 `git grep -n "Wuthering Waves" -- android/app/src/main/res`，確認 32 個 `strings.xml` 都沒有殘留。

- [ ] **Step 5：Commit**

```bash
git add -A -- lib test
git commit -m "refactor: rename sync, backup and share file names and app markers"
```
