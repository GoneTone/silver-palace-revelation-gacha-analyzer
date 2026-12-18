# 子專案 C 階段 2：讀取方式判斷與 Android 等待流程 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把原神版的 Android 讀取架構移植過來，改成白銀之城用：
- 讀取方式判斷（root → 無線偵錯）。
- 遊戲安裝偵測與「開啟遊戲」。
- repository 的 Android 等待流程與狀態欄位。

拿到 shell 後啟動 C1 的擷取，結束時先停擷取，再釋放 shell。

**Architecture（使用者要求：架構與 UI/UX 盡可能和鳴潮版、原神版一致）：**
- **範本是原神版**（`E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`，master）。它已經拿掉直接讀檔，判斷結果 `LogAccessReady` 直接帶 `ShellExec`，和本專案需要的一樣。對應關係：
  - 原神的 `logcatUrlWatchProvider.start(ready.exec)` → 本專案的 `androidCaptureProvider.start(ready.exec)`。
  - 原神的 `_runAndroidWait` 等一個網址 → 本專案等多個卡池，沿用既有的 `CaptureCollector`、完成與取消流程。
- **類別、方法、欄位、檔名、log 訊息**都沿用原神版；只有白銀之城需要的地方才不同，見文末「和原神版不同的地方」。
- **A 階段抽出的 `AdbConnection` 併回 `LogAccessResolver`**：配對狀態改回用 resolver 找連接埠，和姊妹專案相同。
- **本階段不做畫面**。等待畫面內容（原神版的 `AndroidLogWaitBody`）、標題文字與 ARB 都在 C3。Android 的「更新資料」入口仍顯示不支援對話框，所以 C2 在正式版裡走不到，只靠單元測試驗證。

**Tech Stack:** Flutter（FVM）／Dart、Riverpod、Kotlin MethodChannel（`LogAccessChannel`）。

**Spec:** `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`（〈五〉〈六〉〈十四〉）

**C 的階段劃分**（C1 計畫訂的，本計畫調整 C2、C3 的界線）：

| 階段 | 內容 |
| --- | --- |
| C1（完成） | 核心元件、前景服務、實機驗證 |
| **C2（本計畫）** | 移植原神版的讀取方式判斷、遊戲偵測、repository 的 Android 等待流程與狀態欄位；移除 `legacyDirect` |
| C3 | 串接與畫面：`androidCaptureProvider` 實作、等待畫面（移植原神版 `AndroidLogWaitBody`，白銀之城特有的部分先給 mockup）、啟動清殘留與「還原」對話框、通知進度、配對引導頁與設定頁、不支援對話框、ARB、`startGachaUpdate` 改走擷取、移除 C1 暫時入口與 feature gate |
| C4 | 文件與驗收 |

## Global Constraints

- **分支**：`silver-palace-c-android-capture`，接在 C1 之後，不 push。
- **每個 commit 前**依序執行：
  1. `fvm dart format lib/ test/`（不要對 `.` 跑）。
  2. `fvm flutter analyze`，必須輸出 `No issues found!`。
  3. `fvm flutter test`，必須輸出 `All tests passed!`。
  - `log_service_test` 的 "clearAll deletes all .log files and reopens sink" 與偶發的 `gacha_repository_test` 失敗是已知不穩定，重跑到全綠即可。
  - 不用 `--no-verify`。
- **ARB**：改 ARB 後先跑 `fvm flutter gen-l10n`。`lib/l10n/generated` 不進版控。
- **commit message**：英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- **移植規則**：
  - 先讀原神版對應檔（路徑都寫在各 task），照搬結構、名稱與註解。
  - 只替換成白銀之城的內容：套件名、遊戲名、Logger 名稱沿用 `capture.android`。
  - 不要另外重新設計。
  - 原神版有、但本專案沒有的功能（手動輸入網址、`isFallback`、網頁快取、logcat）不搬。
- **反目標【規格〈二〉】**：
  - 不解密任何連線。
  - 不改動、不重簽 redirect 網址。
  - 擷取結束後代理一定還原。
  - 不改變 Windows 版行為：`lib/state` 的改動一律用 `isAndroidProvider` 分支，既有電腦版測試不得修改。
- **套件名【規格〈六〉】**：
  - 白銀之城前綴 `com.elementagames.silverpalace`，已知版本只有 Google Play 版 `com.elementagames.silverpalace.google`。
  - 本 App 是 `tw.reh.silverpalace.gacha`。
- **隱私**：
  - log 不記 ticket、sign、token、role_id 原文；UID 經 `sanitizeUid`。
  - 測試資料用假 UID `123456789`。
- **log**：
  - 訊息一律英文；例外寫成 `warning('...', e, st)`。
  - 讀取方式與 Android 等待流程用 `capture.android`，repository 的擷取流程沿用 `gacha.capture`。
- **CLAUDE.md**：
  - 每個宣告都要有一行 `///` dartdoc（Kotlin 照既有檔案的 KDoc 慣例）。
  - 註解與 dartdoc 用中文全形標點。
  - 不做額外功能（YAGNI）。

## Review Focus

1. **root 授權視窗等待中玩家按取消**（su 最多等 60 秒）：期望立刻結束判斷、進度清掉，不再試無線偵錯。由 Task 3 的 `abort while root verify is pending closes su and stops` 與 Task 4 的 `cancel while resolving clears progress and releases a late ready` 鎖住。
2. **玩家取消後判斷才回來 Ready**：期望晚到的 shell 仍被釋放，不留連線、也不留開著的無線偵錯。由 Task 5 的 `late release of an abandoned resolve` 鎖住。
3. **上一次被取消的收尾還沒做完就再按更新**：期望新的判斷等舊的收尾做完，避免晚到的 release 關掉新拿到的 `su` 或無線偵錯。由 Task 5 的 `a cancelled wait finishes its teardown before the next one` 那組鎖住。
4. **查詢已安裝遊戲時 channel 出錯**：期望不當成沒裝，照常判斷讀取方式。由 Task 3 的 `detection failure still resolves with no game` 鎖住。
5. **舊版存過 `legacyDirect`**：期望讀成 null，照預設順序判斷，不會崩潰。由 Task 1 的 `persisted legacyDirect loads as null` 鎖住。

---

## 檔案結構

| 檔案 | 原神版對應 | 責任 |
| --- | --- | --- |
| `lib/services/android/log_access_method.dart` | 同名 | 移除 `legacyDirect` |
| `lib/services/android/silver_palace_game_package.dart`（新） | `genshin_game_package.dart` | 套件前綴、已知版本、驗證與排序 |
| `lib/services/android/log_access_platform.dart` | 同名 | 移除儲存權限；新增 `installedGamePackages`、`launchGame` |
| `android/.../LogAccessChannel.kt`、`AndroidManifest.xml` | 同名 | 同上的 Kotlin 端與 `<queries>` |
| `lib/services/android/shell_exec.dart`（由 `capture/` 搬上來） | 同名 | `ShellExec` |
| `lib/services/android/log_access_resolver.dart`（新） | 同名 | 讀取方式判斷，併入 `AdbConnection` |
| `lib/services/android/adb_connection.dart` | 無 | 刪除 |
| `lib/state/adb_pairing.dart` | 同名 | 改回用 resolver；救回 `wirelessWasOnAtStart` |
| `lib/state/android_capture.dart`（新） | `logcat_url_watch.dart` 的介面部分 | `AndroidCapture.start(ShellExec)` 與 provider |
| `lib/state/app_foreground.dart` | 同名 | 救回 `untilForeground()` |
| `lib/state/update_progress.dart` | 同名 | Android 欄位 |
| `lib/state/gacha_repository.dart` | 同名的 Android 段落 | Android 等待流程 |

---

### Task 1: 移除 `legacyDirect`（同原神版）

**Files:**
- Modify:
  - `lib/services/android/log_access_method.dart`
  - `lib/services/android/log_access_platform.dart`
  - `lib/widgets/cards/log_access_section.dart`
  - `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/LogAccessChannel.kt`
  - `android/app/src/main/AndroidManifest.xml`
  - `lib/l10n/app_*.arb`（31 個）
- Test:
  - `test/services/settings_storage_test.dart`
  - `test/services/android/log_access_platform_test.dart`

**Interfaces:**
- Produces：`enum LogAccessMethod { root, wirelessDebugging }`，內容與原神版 `log_access_method.dart` 相同（dartdoc 第一行改成「Android 擷取破幕紀錄時取得 shell 的方式。」）。

- [ ] **Step 1: 寫失敗的測試** `persisted legacyDirect loads as null`：`SharedPreferences.setMockInitialValues({'pref.logAccessMethod': 'legacyDirect'})` → `SettingsStorage.load()` 的 `logAccessMethod` 為 null。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/services/settings_storage_test.dart --name "persisted legacyDirect"`。Expected：FAIL。
- [ ] **Step 3: 移除以下項目**：
  - enum 值，以及 `log_access_section.dart` 的那個 case。
  - ARB key `logAccessMethodLegacy` 與它的 `@` 說明（31 個 ARB 都刪），刪完跑 `fvm flutter gen-l10n`。
  - `LogAccessPlatform.hasStoragePermission`、`requestStoragePermission`。
  - Kotlin 的儲存權限分支、私有方法、`REQ_STORAGE` 與只為它存在的 import（對照原神版 `LogAccessChannel.kt`）。
  - manifest 的 `READ_EXTERNAL_STORAGE` 連同上方註解。
  - 平台測試裡的儲存權限測試。

  刪之前先 `grep -rn "READ_EXTERNAL_STORAGE\|StoragePermission\|legacyDirect\|logAccessMethodLegacy" lib android/app/src test`，確認沒有其他用處。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。再跑同一個 grep，Expected：沒有輸出（`lib/l10n/generated` 除外）。
- [ ] **Step 5: 提交前檢查並 commit**：`refactor(android): remove the legacy direct log read method`

### Task 2: 遊戲套件偵測與開啟遊戲（移植原神版）

**Files:**
- Create：
  - `lib/services/android/silver_palace_game_package.dart`
  - `test/services/android/silver_palace_game_package_test.dart`
- Modify：
  - `lib/services/android/log_access_platform.dart`
  - `lib/services/android/capture/error_page_reader.dart`
  - `LogAccessChannel.kt`
  - `AndroidManifest.xml`
- Test：`test/services/android/log_access_platform_test.dart`

範本：
- `genshin_impact_wish_gacha_analyzer/lib/services/android/genshin_game_package.dart`
- `genshin_impact_wish_gacha_analyzer/test/services/android/genshin_game_package_test.dart`
- 原神版 `log_access_platform.dart` 的 `installedGamePackages`、`launchGame`
- 原神版 `LogAccessChannel.kt` 的 `installedGames`、`launchGame`
- 原神版 manifest 的 `<queries>`

**Interfaces:**
- Produces：
  - `const silverPalacePackagePrefix = 'com.elementagames.silverpalace';`
  - `const silverPalaceGooglePlayPackage = 'com.elementagames.silverpalace.google';`
  - `const knownSilverPalacePackages = [silverPalaceGooglePlayPackage];`
  - `bool isSilverPalacePackage(String package)`：regex `^com\.elementagames\.silverpalace(\.[A-Za-z0-9_]+)*$`。
  - `List<String> sortSilverPalacePackages(Iterable<String> packages)`
  - `Future<List<String>?> LogAccessPlatform.installedGamePackages()`：出錯時回 null。
  - `Future<bool> LogAccessPlatform.launchGame(String package)`
  - `error_page_reader.dart` 的 `gamePackagePrefix` 改用 `silverPalacePackagePrefix`（刪掉舊常數、更新引用）。

- [ ] **Step 1: 寫失敗的測試**，照原神版測試逐條改名：
  - 套件判斷與排序：Google Play 版排第一、其他前綴相符的依字母排、不相符與含 shell 特殊字元的被濾掉、去重。
  - 平台測試：
    - `installedGames` 帶 `prefix`、`known` 參數。
    - 回傳值經過排序與過濾。
    - 平台錯誤時回 null。
    - `launchGame` 帶 `package` 參數。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/services/android/silver_palace_game_package_test.dart test/services/android/log_access_platform_test.dart`。Expected：FAIL。
- [ ] **Step 3: 照範本實作**：
  - Kotlin 的 `GAME_PACKAGE_PREFIX = "com.elementagames.silverpalace"`。
  - manifest 的 `<queries>` 加 `<package android:name="com.elementagames.silverpalace.google"/>` 與 LAUNCHER `<intent>`，註解照原神版改寫成白銀之城。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。再跑 `fvm flutter build apk --debug`，Expected：成功。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(android): detect and launch Silver Palace`

### Task 3: `LogAccessResolver`（移植原神版，併入 `AdbConnection`）

**Files:**
- Create：
  - `lib/services/android/log_access_resolver.dart`
  - `test/services/android/log_access_resolver_test.dart`
- Move：`lib/services/android/capture/shell_exec.dart` → `lib/services/android/shell_exec.dart`（更新所有 import，含 `test/`）。
- Delete：
  - `lib/services/android/adb_connection.dart`
  - `test/services/android/adb_connection_test.dart`（測試併入 resolver 測試）
- Modify：
  - `lib/state/adb_pairing.dart`、`test/state/adb_pairing_test.dart`
  - `lib/services/android/flutter_adb_session.dart`
  - `lib/services/android/capture/android_capture_runner.dart`
  - `lib/pages/debug_capture_check_page.dart`：只換 import 與 provider，C3 會刪掉這頁。

範本：
- `genshin_impact_wish_gacha_analyzer/lib/services/android/log_access_resolver.dart`
- 同專案 `test/services/android/log_access_resolver_test.dart`
- 同專案 `lib/state/adb_pairing.dart`（`_resolver`、`wirelessWasOnAtStart`、`logAccessResolverProvider` 的用法）

**Interfaces:**
- Produces（名稱與原神版相同）：
  - `enum LogAccessUnavailable`，值為 `notPaired, noWifi, adbConnectFailed, wirelessPortNotFound, wirelessDebuggingOff, networkNotAllowed, unsupported, gameNotInstalled`。`wirelessPortNotFound` 是本專案新增的：配對過、無線偵錯開著，但 mDNS 找不到連接埠【規格〈十四〉】。
  - `sealed class LogAccessOutcome`，有兩種結果：
    - `LogAccessReady({required ShellExec exec, required LogAccessMethod method, required Future<bool> Function() release, String? game, Stream<bool>? healthChanges})`
    - `LogAccessBlocked(reason, {rootDenied, enabledWireless, wirelessLeftOn})`
  - `LogAccessResolver`：建構參數與原神版相同（`platform, root, keyStore, makeConnector, discoverAttempts, discoverRetryDelay, enableSettleDelay, connectRetryDelay, connectRetryAttempts`）。
  - `resolve({preferred, forceDisableAfterUse, abort})`、`discoverConnectPorts()`、`connectWithRetry(client, {isAborted})`。
  - `logAccessResolverProvider`
  - 從 `adb_connection.dart` 搬進 resolver 檔的公開常數與函式（原名、原內容，因為 C1 有用到）：
    - `appPackageName`
    - `grantWriteSecureSettingsCommand`
    - `revokeWriteSecureSettingsCommand`
    - `disableAdbWifiCommand`
    - `pmOutputForLog`
  - `AdbPairing.wirelessWasOnAtStart`：照原神版救回，C3 的配對引導頁用它決定 `update(afterPairing:)`。

**和原神版不同的地方**：
- 遊戲名與套件改用 Task 2 的函式；Ready 的 `game` 取 `sortSilverPalacePackages(games).first`。
- 無線偵錯連線前若 `discoverConnectPorts()` 為空：
  - 照「連不上」的規則關回無線偵錯。
  - 回 `LogAccessBlocked(wirelessPortNotFound, enabledWireless: turnOff, wirelessLeftOn: leftOn)`。
  - 不呼叫 `makeConnector`。

- [ ] **Step 1: 寫失敗的測試**：
  - 照搬原神版 `log_access_resolver_test.dart` 全部測試（名稱不變）。
  - 再把 `adb_connection_test.dart` 裡原神版沒有的案例改成呼叫 resolver 併進來。
  - `no port found at all fails without retrying` 改為期望 `wirelessPortNotFound`，並斷言 `setAdbWifiEnabled(false)` 有被呼叫、connector 沒被建立。
  - `adb_pairing_test` 改成 override `logAccessResolverProvider`（照原神版）。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/services/android/log_access_resolver_test.dart test/state/adb_pairing_test.dart`。Expected：FAIL。
- [ ] **Step 3: 照範本實作、搬檔、刪檔。** 完成後 `grep -rn "AdbConnection\|adbConnectionProvider\|adb_connection.dart\|capture/shell_exec.dart" lib test`，Expected：沒有輸出。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，再跑 `test/services/android/`。Expected：全部 PASS。
- [ ] **Step 5: 提交前檢查並 commit**：`refactor(android): restore the log access resolver from the sister apps`

### Task 4: repository 的 Android 判斷與啟動（移植原神版 `_runAndroidWait`）

**Files:**
- Create：`lib/state/android_capture.dart`
- Modify：
  - `lib/state/update_progress.dart`
  - `lib/state/gacha_repository.dart`
  - `test/helpers/capture_fakes.dart`
- Test：`test/state/gacha_repository_android_test.dart`（新增；範本是原神版同名測試，加上現在的 `test/state/gacha_repository_capture_test.dart` 寫法）

範本：原神版 `lib/state/gacha_repository.dart` 的以下部分：
- `_acquireUrl`、`retryLogAccess`、`_runAndroidWait`
- `_queueAndroidTeardown`、`waitAndroidTeardown`、`_stopWatchThenRelease`
- 相關欄位：`_androidTeardown`、`_logAccessRetry`、`_androidWaitRan`、`_captureCancelRequested`

**Interfaces:**
- Consumes：Task 3 的 `LogAccessResolver`、`LogAccessReady`、`LogAccessBlocked`、`LogAccessUnavailable`、`logAccessResolverProvider`；Task 2 的 `LogAccessPlatform.launchGame`（C3 畫面才用）。
- Produces：
  - `lib/state/android_capture.dart`（照原神版 `LogcatUrlWatch` 的介面寫法）：
    - `abstract class AndroidCapture { Future<CaptureSession> start(ShellExec exec); }`
    - `final androidCaptureProvider = Provider<AndroidCapture>((ref) => throw UnimplementedError('android capture is not wired yet'));`，C3 換成包裝 `AndroidCaptureRunner` 的實作。
  - `WaitingForCapture` 加入原神版欄位，名稱、預設值、dartdoc 照搬，內容改成白銀之城：
    - `checkingLogAccess`
    - `logAccessUnavailable`
    - `logConnectionLost`
    - `credentialReady`
    - `rootDenied`
    - `gamePackage`

    `neededPools`、`obtainedPools`、`stopping` 保留。
  - `GachaRepository.retryLogAccess()`
  - 測試替身（`capture_fakes.dart`）：
    - `ScriptedAndroidCapture`：同 `ScriptedCapture`，`start(exec)` 記下拿到的 exec，stop 時在共用的 events 記 `'stop'`。
    - 假 resolver 照原神版測試檔的寫法。

**流程**：
- `_runCapture` 取得 `CaptureSession` 的那一步依平台分開：
  - 電腦版照舊 `gachaCaptureProvider.start()`。
  - Android 走 `_runAndroidWait`：判斷、擋住時重試、`setLogAccessMethod`、`androidCaptureProvider.start(ready.exec)`。
- 之後的 `CaptureCollector`、打勾、自動完成、完成與取消，兩個平台共用同一段，不要複製。
- 判斷期間的完成與取消要生效：在判斷之前就設好 `_collector` 與 `_captureOutcome`。
  - 判斷中取消 → 回 null。
  - 判斷中按完成（有已抓好的卡池時）→ 回目前的 `collector.obtained`。
- 結束時先停擷取（`session.stop()`），再 `ready.release()`，最後 `invalidate(wirelessPairingStatusProvider)`。這對應原神版的 `_stopWatchThenRelease`。

- [ ] **Step 1: 寫失敗的測試**（`isAndroidProvider` 覆寫為 true、5 個卡池側欄順序、假 UID `123456789`）：
  - **從原神版移植**（名稱照原神版；把「網址命中」改成「送卡池憑證後完成」）：
    - `checking state lasts until the resolver answers`（期間 `starts == 0`、`neededPools` 有 5 個）
    - `ready: waiting state names the game to open`
    - `blocked: root denial is shown in the waiting state`
    - `game not installed is a blocked reason`
    - `blocked: cancel clears progress`
    - `retryLogAccess switches blocked wait to watching`
    - `preferred method comes from settings`
    - `resolver error fails the update instead of hanging`
    - `desktop path still uses capture`：只驗證電腦版不呼叫 resolver、`ScriptedCapture.starts == 1`。
  - **本專案新增**：
    - `ready starts capture with the ready exec and persists the method`
    - `cancel while resolving clears progress and releases a late ready`
    - `finish while resolving uses the prefetched pools`：已存 token 先抓到 2 個卡池（寫法同 `gacha_repository_reuse_test`），其餘被拒。
    - `stop runs before release`：events 順序是 `['stop', 'release']`。
    - `start failure releases the access and fails`：進度是 `UpdateFailed(UpdateErrorCapture(startFailed))`。
    - `refreshes pairing status after release`
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/state/gacha_repository_android_test.dart`。Expected：FAIL。
- [ ] **Step 3: 照範本與上面的流程實作。** `_queueAndroidTeardown` 與 `waitAndroidTeardown` 照原神版原樣搬入。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，再跑全部 `test/state/`。Expected：全綠，電腦版既有測試未修改。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(capture): resolve android capture access before starting capture`

### Task 5: 連線中斷、回到 App、無線偵錯收尾（移植原神版）

**Files:**
- Modify：
  - `lib/state/app_foreground.dart`
  - `lib/state/update_progress.dart`
  - `lib/state/gacha_repository.dart`
- Test：
  - `test/state/gacha_repository_android_test.dart`
  - `test/state/app_foreground_test.dart`（原神版有就照搬，沒有就新增）

範本：
- 原神版 `app_foreground.dart`（`untilForeground`）
- 原神版 `update_progress.dart` 的 `UpdateCompleted.wirelessDebuggingLeftOn`
- 原神版 repository 的 `update({afterPairing})`、`_afterPairing`、`_wirelessLeftOn`、`_disableWirelessIfPairingUnused`
- 原神版 `_runAndroidWait` 的 `healthSub`、`credentialReady`、`blockedLeftOn` 段落

**Interfaces:**
- Produces（名稱照原神版）：
  - `AppForeground.untilForeground()`
  - `UpdateCompleted.wirelessDebuggingLeftOn`
  - `GachaRepository.update({bool afterPairing = false})`：電腦版忽略這個參數。

**和原神版不同的地方**：
- 原神版拿到網址時若 App 在背景，就等它回到前景（`credentialReady`）。
- 本專案在擷取以完成結束、而且 App 在背景時才這樣做，而且要先停擷取、release，再送出 `WaitingForCapture(neededPools:, obtainedPools:, credentialReady: true, gamePackage:)` 等回到前景。原因是代理要盡快還原。

- [ ] **Step 1: 寫失敗的測試**：
  - **從原神版移植**（名稱照搬，網址改成卡池憑證）：
    - `afterPairing passes forceDisableAfterUse`
    - `release left wireless debugging on is reported`
    - `health false shows connection lost, true clears it`
    - `hit while in background waits for the app before fetching`：另外斷言等待期間 events 已有 `stop`、`release`，fetcher 還沒被呼叫。
    - `cancel while waiting for the app clears progress`
    - `connect failure that left wireless debugging on` 整組：本專案沒有手動輸入，第一個案例改成「Blocked 後按完成，用已存 token 的卡池完成更新時顯示提示」。
    - `after pairing without an android wait` 整組（`a valid cached url` 改成「已存 token 全部可用」）
    - `a cancelled wait finishes its teardown before the next one` 整組，包括 `late release of an abandoned resolve`、`a second cancel keeps the earlier pending teardown`。
  - `untilForeground completes at once in the foreground`
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/state/gacha_repository_android_test.dart test/state/app_foreground_test.dart`。Expected：FAIL。
- [ ] **Step 3: 照範本實作。**
- [ ] **Step 4: 執行，確認通過**：同 Step 2，再跑全部 `test/state/`。Expected：全綠。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(capture): handle android connection loss, app return and wireless debugging teardown`

---

## 和原神版不同的地方（需回報使用者）

- **白銀之城特有、原神版沒有**：
  - 等多個卡池（`CaptureCollector`）。
  - 擷取用 C1 的 `AndroidCaptureRunner`，不是 logcat。
  - 新增原因 `wirelessPortNotFound`，用來顯示規格〈十四〉「把無線偵錯關掉再打開」的提示，文案在 C3。
- **原神版有、本專案不搬**：手動輸入網址（白銀之城的網址只能用一次）、`isFallback`、`abandonPairing`（只給手動輸入用）。
- **`AdbConnection` 併回 resolver**：它是 A 階段刪掉 resolver 時才抽出來的，現在 resolver 回來了，改回和姊妹專案相同的結構。
- **畫面在 C3**：等待畫面照原神版 `AndroidLogWaitBody` 移植，包括「開啟白銀之城」、前往 Google Play、三星 Auto Blocker 提示。白銀之城特有的部分（卡池打勾清單、擷取說明、「網頁無法使用是正常的」）先給 mockup。
- **`FlutterSecureStorage decryption failed` 不處理**：
  - 錯誤來自套件 10.3.4 檢查已淘汰的 `EncryptedSharedPreferences` 舊資料（`EncryptedSharedPreferences.java:561`），跟配對金鑰無關。
  - C1 實測時這行之後 0.1 秒內就讀到金鑰並連上。
  - 金鑰真的讀不到時，`AdbKeyStore` 會記 `adb key read failed`。

## 帶到 C3 的事項（從 C1 進度紀錄搬來）

1. **擷取執行器**：
   - 全 App 共用一個 `AndroidCaptureRunner`，並接上 `onCancelRequested`；不接的話，通知上的「取消」沒有作用。
   - 待還原時要重新掛上 `onServiceStopped`。
   - 一次只能有一個擷取會話（`_stop` 會清掉服務回呼）。
2. **等待畫面**：
   - 待還原的最壞情況約 150 秒，等待畫面要能撐住。
   - 待還原時**不要 release** shell，`retryRestore` 還要用它。C3 要讓 `CaptureSession` 帶出待還原狀態，repository 據此延後 release。
3. **兌換用的 HTTP client**：必須是 `dart:io` 的 `IOClient`。會照系統代理走的 client 會被我們自己的代理拒絕。
4. **`CaptureService`**：要留在主程序（不設 `android:process`），因為看門狗用 `pidof <套件名>` 判斷 App 是否還活著。
5. **通知與卡池**：
   - 通知即時顯示「已取得 N 個卡池」。
   - 卡池已不存在（例如新手池結束）時，玩家按「完成」結束。
   - 等待畫面要提醒「每個卡池停留到取得再切下一個」。
6. **通知權限**：Android 13 以上沒有 `POST_NOTIFICATIONS` 時，通知與「取消」都看不到；root 路徑要在開始擷取前要求一次。
7. **還原狀態讀取**：`_readStrict` 把玩家自設的特殊代理值或空輸出視為讀不到，會一直停在待還原（照使用者決定，保守處理）。
8. **本計畫產生的事項**：
   - `androidCaptureProvider` 換成實作。
   - `startGachaUpdate` 在 Android 改走擷取。
   - 配對引導頁完成後依 `wirelessWasOnAtStart` 呼叫 `update(afterPairing: …)`，設定頁解除配對前呼叫 `waitAndroidTeardown()`（照原神版）。
   - `installedGames`、`launchGame` 與 `<queries>` 的實機確認。
9. **C2 審查留下的事項**：
   - 真正的 `AndroidCapture` 的 `stop` 必須在 `credentials` 從沒被訂閱時也能完成；否則被放棄的 start 會讓收尾鏈卡住，之後每次判斷都停在等上一次收尾。
   - 擷取中斷（shell 斷線）時 release 是 inline 執行，若重連卡住，畫面會停在 `stopping` 且沒有取消可按；C3 實機測斷線時確認。
   - 判斷讀取方式時（resolver 或 `setLogAccessMethod`）丟出一般例外，第一輪用已存 token 抓到的卡池不會存檔；修法要用 `isAndroidProvider` 限定在 Android，不能放寬電腦版的 catch。
   - 取消（或判斷中按完成）且有第一輪結果時會顯示完成畫面，但 release 在背景執行，結果只記 log，`wirelessDebuggingLeftOn` 永遠是 false；C3 決定是否在背景收尾回報 `leftOn` 時設 `_wirelessLeftOn`。
   - App 在背景等玩家回來時，兌換到的 token 只在記憶體；若被系統殺掉，只能用一次的網址就浪費了。可考慮把等前景移到 `_saveTokens` 之後、`_fetchInto` 之前，但這會改變取消語意，**要先問使用者**。
   - `AndroidCaptureRunner` 的 `exec` 在建構時固定，和「全 App 共用一個 runner」及每次 `start(ShellExec)` 帶新 exec 互相衝突；待還原時 `retryRestore` 也需要還沒 release 的 shell。C3 要一起設計（每次 start 換 exec，或每次更新建新 runner 並另存待還原狀態）。
10. **C4**：`docs/Android移植筆記.md` 第 25 行還寫著直接讀檔與 `READ_EXTERNAL_STORAGE`，C2 已移除。
