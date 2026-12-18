# 子專案 C 階段 2：讀取方式判斷與 Android 等待流程 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 救回並改寫讀取方式判斷（root → 無線偵錯），移除 `legacyDirect`，在 `GachaRepository` 加上 Android 的等待流程：先判斷讀取方式，擋住時等玩家處理再重試，拿到 shell 才啟動擷取，結束時先停擷取再釋放 shell。

**Architecture:**
- 讀取方式判斷 `CaptureAccessResolver` 從 `7d86b27^` 的 `log_access_resolver.dart` 改寫而來，放在 `lib/services/android/capture/`。連接埠探索與重試重用既有的 `AdbConnection`。結果 `CaptureAccessReady` 帶 `ShellExec`，交給新的 `AndroidGachaCapture.start(access)`。
- `GachaRepository._runCapture` 只在 `isAndroidProvider` 為 true 時走新分支，電腦版流程不變。
- 本階段不做畫面：等待畫面內容、ARB 字串與 mockup 都在 C3。Android 的「更新資料」入口仍顯示不支援對話框，所以 C2 在正式版裡走不到，只靠單元測試驗證。

**Tech Stack:** Flutter（FVM）／Dart、Riverpod、Kotlin MethodChannel（`LogAccessChannel`）。

**Spec:** `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`（〈五〉〈六〉〈十四〉）

**C 的階段劃分**（C1 計畫訂的，本計畫調整 C2、C3 的界線）：

| 階段 | 內容 |
| --- | --- |
| C1（完成） | 核心元件、前景服務、實機驗證 |
| **C2（本計畫）** | 讀取方式判斷、移除 `legacyDirect`、遊戲安裝偵測、repository 的 Android 等待流程與狀態欄位 |
| C3 | 串接與畫面：`AndroidGachaCapture` 實作、等待畫面內容（先給 mockup）、啟動清殘留與「還原」對話框、通知進度、配對引導頁與設定頁、不支援對話框、ARB、`startGachaUpdate` 改走擷取、移除 C1 暫時入口與 feature gate |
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
- **反目標【規格〈二〉】**：
  - 不解密任何連線。
  - 不改動、不重簽 redirect 網址。
  - 擷取結束後代理一定還原。
  - 不改變 Windows 版行為：`lib/state` 的改動一律用 `isAndroidProvider` 分支，既有電腦版測試不得修改。
- **套件名【規格〈六〉】**：
  - 白銀之城 Google Play 版是 `com.elementagames.silverpalace.google`，前綴 `com.elementagames.silverpalace` 沿用 `gamePackagePrefix`。
  - 本 App 是 `tw.reh.silverpalace.gacha`（`appPackageName`）。
- **救回的來源**：用 `git show 7d86b27^:<path>` 讀，不要從零重寫。要救的檔案：
  - `lib/services/android/log_access_resolver.dart`
  - `test/services/android/log_access_resolver_test.dart`
  - `test/state/gacha_repository_android_test.dart`
  - `lib/state/app_foreground.dart`
  - 刪除前 `lib/state/gacha_repository.dart` 的 `_runAndroidWait`、`_queueAndroidTeardown`、`_disableWirelessIfPairingUnused`、`_stopWatchThenRelease`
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
2. **玩家取消後判斷才回來 Ready**：期望晚到的 shell 仍被釋放，不留連線、也不留開著的無線偵錯。由 Task 4 的同一個測試鎖住。
3. **上一次被取消的收尾還沒做完就再按更新**：期望新的判斷等舊的收尾做完，避免晚到的 release 關掉新拿到的 `su` 或無線偵錯。由 Task 5 的 `next update waits for the previous teardown` 鎖住。
4. **查詢遊戲是否安裝時 channel 出錯**：期望不當成沒裝，照常判斷讀取方式並記 warning。由 Task 3 的 `game detection failure is not treated as not installed` 鎖住。
5. **舊版存過 `legacyDirect`**：期望讀成 null，照預設順序判斷，不會崩潰。由 Task 1 的 `persisted legacyDirect loads as null` 鎖住。

---

## 檔案結構

| 檔案 | 責任 |
| --- | --- |
| `lib/services/android/log_access_method.dart` | 移除 `legacyDirect` |
| `lib/services/android/log_access_platform.dart` | 移除儲存權限方法；新增 `isGameInstalled` |
| `android/.../LogAccessChannel.kt`、`AndroidManifest.xml` | 同上的 Kotlin 端；manifest 移除 `READ_EXTERNAL_STORAGE`，`<queries>` 加白銀之城 |
| `lib/widgets/cards/log_access_section.dart`、31 個 ARB | 移除 `logAccessMethodLegacy` |
| `lib/services/android/capture/error_page_reader.dart` | 新增常數 `silverPalaceGooglePlayPackage` |
| `lib/services/android/capture/capture_access_resolver.dart`（新） | 讀取方式判斷 |
| `lib/state/app_foreground.dart` | 救回 `untilForeground()` |
| `lib/state/gacha_capture.dart` | 新增 `AndroidGachaCapture` 介面 |
| `lib/state/update_progress.dart` | `WaitingForCapture`、`UpdateCompleted` 的 Android 欄位 |
| `lib/state/gacha_repository.dart` | Android 等待流程 |

---

### Task 1: 移除 `legacyDirect`

**Files:**
- Modify:
  - `lib/services/android/log_access_method.dart`
  - `lib/services/android/log_access_platform.dart`
  - `lib/widgets/cards/log_access_section.dart`
  - `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/LogAccessChannel.kt`
  - `android/app/src/main/AndroidManifest.xml`
  - `lib/l10n/app_*.arb`（31 個）
- Test:
  - `test/services/settings_storage_test.dart`（沒有就新增在既有設定測試檔）
  - `test/services/android/log_access_platform_test.dart`

**Interfaces:**
- Produces: `enum LogAccessMethod { root, wirelessDebugging }`，`fromName` 不變（不認得的名稱回 null）。

- [ ] **Step 1: 寫失敗的測試** `persisted legacyDirect loads as null`：`SharedPreferences.setMockInitialValues({'pref.logAccessMethod': 'legacyDirect'})` → `SettingsStorage.load()` 的 `logAccessMethod` 為 null。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test <該測試檔> --name "persisted legacyDirect"`。Expected：FAIL（目前讀成 `legacyDirect`）。
- [ ] **Step 3: 移除以下項目**：
  - enum 值 `legacyDirect`，以及 `log_access_section.dart` 的那個 case。
  - ARB key `logAccessMethodLegacy` 與它的 `@` 說明（31 個 ARB 都刪），刪完跑 `fvm flutter gen-l10n`。
  - `LogAccessPlatform.hasStoragePermission`、`requestStoragePermission`。
  - Kotlin 的 `hasStoragePermission`、`requestStoragePermission` 分支、相關私有方法、`REQ_STORAGE` 與只為它存在的 import。
  - manifest 的 `READ_EXTERNAL_STORAGE`（`maxSdkVersion="29"`）連同上方註解。
  - `log_access_platform_test.dart` 裡的儲存權限測試。

  刪之前先 `grep -rn "READ_EXTERNAL_STORAGE\|StoragePermission\|legacyDirect\|logAccessMethodLegacy" lib android/app/src test`，確認沒有其他用處。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。再跑一次同一個 grep，Expected：沒有輸出（`lib/l10n/generated` 除外）。
- [ ] **Step 5: 提交前檢查並 commit**：`refactor(android): remove the legacy direct log read method`

### Task 2: 白銀之城安裝偵測

**Files:**
- Modify:
  - `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/LogAccessChannel.kt`
  - `android/app/src/main/AndroidManifest.xml`
  - `lib/services/android/log_access_platform.dart`
  - `lib/services/android/capture/error_page_reader.dart`
- Test: `test/services/android/log_access_platform_test.dart`

**Interfaces:**
- Produces:
  - `const silverPalaceGooglePlayPackage = 'com.elementagames.silverpalace.google';`（`error_page_reader.dart`，放在 `gamePackagePrefix` 旁）。
  - `Future<bool?> LogAccessPlatform.isGameInstalled(String package)`：回傳 true／false；channel 出錯或沒有 plugin 時記 warning 並回 null（呼叫端不得當成沒裝）。

- [ ] **Step 1: 寫失敗的測試**（mock channel，寫法同檔內既有測試）：
  - `isGameInstalled passes the package and returns the answer`：handler 收到方法 `isGameInstalled`、參數 `{'package': 'com.elementagames.silverpalace.google'}`，回 true 時結果是 true，回 false 時是 false。
  - `isGameInstalled returns null on platform error`：handler 丟 `PlatformException`，結果是 null。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/services/android/log_access_platform_test.dart`。Expected：FAIL（方法不存在）。
- [ ] **Step 3: 實作**
  - **Dart**：`_call<bool?>('isGameInstalled', null, {'package': package})`。
  - **Kotlin**：新增分支 `"isGameInstalled"`。
    - 參數 `package` 不是 `com.elementagames.silverpalace` 本身、也不以 `com.elementagames.silverpalace.` 開頭時，回 `false`。
    - 其餘用 `packageManager.getPackageInfo(pkg, 0)` 判斷：找得到回 `true`，`NameNotFoundException` 回 `false`。
  - **manifest**：`<queries>` 加 `<package android:name="com.elementagames.silverpalace.google"/>`，附中文註解：「擷取前判斷白銀之城是否已安裝（CaptureAccessResolver）」。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。再跑 `fvm flutter build apk --debug`，Expected：成功。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(android): detect whether Silver Palace is installed`

### Task 3: `CaptureAccessResolver`

**Files:**
- Create: `lib/services/android/capture/capture_access_resolver.dart`
- Test: `test/services/android/capture/capture_access_resolver_test.dart`

改寫來源：`git show 7d86b27^:lib/services/android/log_access_resolver.dart`（測試：`git show 7d86b27^:test/services/android/log_access_resolver_test.dart`，裡面的假 platform、假 root、假 key store 照搬改名）。

**Interfaces:**
- Consumes：
  - `AdbConnection`：`makeConnector`、`discoverConnectPorts`、`connectWithRetry`，以及 `grantWriteSecureSettingsCommand`、`pmOutputForLog`（`adb_connection.dart`）。
  - `RootShell`、`AdbKeyStore`、`AdbShellClient`、`LogAccessPlatform.isGameInstalled`、`silverPalaceGooglePlayPackage`、`ShellExec`。
- Produces：
  - `enum CaptureAccessUnavailable { notPaired, noWifi, adbConnectFailed, wirelessPortNotFound, wirelessDebuggingOff, networkNotAllowed, unsupported, gameNotInstalled }`。比舊版少了 `storagePermissionDenied`、`chooseGame`，多了 `wirelessPortNotFound`：配對過、無線偵錯開著，但 mDNS 找不到連接埠【規格〈十四〉】。
  - `sealed class CaptureAccessOutcome`，有兩種結果：
    - `final class CaptureAccessReady`，欄位：
      - `ShellExec exec`
      - `LogAccessMethod method`
      - `Future<bool> Function() release`：回 true 代表照規則應該關無線偵錯，但沒權限關。
      - `Stream<bool> healthChanges`
    - `final class CaptureAccessBlocked(reason, {bool rootDenied = false, bool enabledWireless = false, bool wirelessLeftOn = false})`
  - `class CaptureAccessResolver({required LogAccessPlatform platform, required RootShell root, required AdbKeyStore keyStore, required AdbConnection connection, Duration enableSettleDelay = const Duration(milliseconds: 500)})`
  - `Future<CaptureAccessOutcome> resolve({LogAccessMethod? preferred, bool forceDisableAfterUse = false, Future<void>? abort})`
  - `final captureAccessResolverProvider = Provider<CaptureAccessResolver>`：用 `RootShell()`、`adbKeyStoreProvider`、`logAccessPlatformProvider`、`adbConnectionProvider`。

**和舊版的差異**（其餘行為照舊）：
- 拿掉 `requestPermissions` 參數（只有儲存權限用到）、`preferredGame`、`_pickGame`、`_tryLegacy`、`_shellSource`／`_logIfMissing`，以及 resolver 自己的 `discoverConnectPorts`／`connectWithRetry`（改用 `AdbConnection`）。
- 判斷讀取方式之前先呼叫 `platform.isGameInstalled(silverPalaceGooglePlayPackage)`：
  - `false`：回 `CaptureAccessBlocked(gameNotInstalled)`，不碰 root 與無線偵錯。
  - `null`：記 `warning('game detection failed, assuming installed')`，繼續判斷。
- 順序是 `{?preferred, root, wirelessDebugging}`。
- 無線偵錯在開好開關之後、建立 client 之前，先 `connection.discoverConnectPorts()`：
  - 空的時候，照「連不上」的規則關回無線偵錯（`turnOff = !wasOn || forceDisableAfterUse`），回 `CaptureAccessBlocked(wirelessPortNotFound, enabledWireless: turnOff, wirelessLeftOn: leftOn)`。
  - 有連接埠時，才建 `AdbShellClient(connect: await connection.makeConnector(isAborted), rediscover: …)` 並呼叫 `connection.connectWithRetry(client, isAborted: …)`。
- `ready.exec` 用 root 的 `root.exec` 或無線偵錯的 `client.exec`。
- log 訊息改成 `capture access ready method=… ms=…`、`capture access blocked reason=… rootDenied=… ms=…`、`capture access resolve aborted ms=…`。

- [ ] **Step 1: 寫失敗的測試**（從舊測試改寫；斷言照舊，只換型別名稱）：
  - **保留的舊測試**：
    - `abort while root verify is pending closes su and stops`（舊版 229 行那組）
    - `abort after resolve finished does not close the session`
    - `connect failure after turning wireless on is flagged`
    - `connect failure without permission reports it left on`
    - `connect failure with wireless already on is not flagged`
    - `root wins when su present and verified`
    - `root ready reports the su session health`
    - `no su means root was not denied`
    - `root release closes the su session`
    - `root denied falls through to wireless debugging`
    - `not paired is blocked before touching wifi debugging`
    - `no wifi is blocked`
    - `cannot enable wifi debugging means manual toggle mode`
    - `manual toggle mode works once the user turned it on`
    - `release turns wifi debugging off only if we turned it on`
    - `forceDisableAfterUse turns it off even if it was on`
    - `release reports wifi debugging left on without permission`
    - `connect failure turns wifi debugging back off`
    - `grants write secure settings once when missing`
    - `preferred method is tried first`
    - `network not allowed is blocked with enabledWireless`
  - **新增**：
    - `game not installed is blocked before asking for root`：`isGameInstalled` 回 false → `gameNotInstalled`，`root.isSuPresent` 與 `setAdbWifiEnabled` 都沒被呼叫。
    - `game detection failure is not treated as not installed`：回 null → 照常判斷，root 可用時回 `CaptureAccessReady(method: root)`。
    - `no port found blocks with wirelessPortNotFound and turns wireless back off`：無線偵錯原本關著，`discoverAdbConnectPorts` 一律回空 → `wirelessPortNotFound`、`enabledWireless` 為 true、最後呼叫了 `setAdbWifiEnabled(false)`，且 `makeConnector` 沒被呼叫。
    - `android 10 without root is unsupported`：`sdkInt` 為 29、沒有 `su` → `unsupported`。
  - **刪除**的舊測試：`connect retry after a stale port` 整組（`adb_connection_test` 已有）、`game detection` 整組，以及 3 個 Android 10 儲存權限測試。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/services/android/capture/capture_access_resolver_test.dart`。Expected：FAIL（檔案不存在）。
- [ ] **Step 3: 實作**，照上面的差異改寫舊檔。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(android): resolve capture access through root or wireless debugging`

### Task 4: repository 的 Android 判斷與啟動

**Files:**
- Modify:
  - `lib/state/gacha_capture.dart`
  - `lib/state/update_progress.dart`
  - `lib/state/gacha_repository.dart`
- Test：
  - `test/state/gacha_repository_android_test.dart`（新增；寫法參考 `git show 7d86b27^:test/state/gacha_repository_android_test.dart` 與現在的 `test/state/gacha_repository_capture_test.dart`）
  - `test/helpers/capture_fakes.dart`

**Interfaces:**
- Consumes：Task 3 的 `CaptureAccessResolver`、`CaptureAccessReady`、`CaptureAccessBlocked`、`CaptureAccessUnavailable`、`captureAccessResolverProvider`。
- Produces：
  - `gacha_capture.dart`：
    - `abstract class AndroidGachaCapture { Future<CaptureSession> start(CaptureAccessReady access); }`
    - `final androidGachaCaptureProvider = Provider<AndroidGachaCapture>((ref) => throw UnimplementedError('android capture is not wired yet'));`，由 C3 換成實作。
  - `WaitingForCapture` 新增欄位，預設值讓電腦版不受影響：
    - `bool checkingAccess = false`
    - `CaptureAccessUnavailable? accessUnavailable`
    - `bool rootDenied = false`
  - `GachaRepository.retryCaptureAccess()`：停在擋住狀態時重新判斷，其他時候不做事。
  - 測試替身（`capture_fakes.dart`）：
    - `ScriptedAccessResolver`：每次 `resolve` 回傳測試排好的 `Completer<CaptureAccessOutcome>`，並記下參數。
    - `ScriptedAndroidCapture`：同 `ScriptedCapture`，但 `start(access)` 記下拿到的 access。
    - `fakeReady({List<String>? events})`：產生 `CaptureAccessReady`，release 時在 events 記 `'release'`。

**流程**（`_runCapture` 內；`ref.read(isAndroidProvider)` 為 false 時完全照舊）：
1. 建 `collector` 與 `outcome`，**在判斷之前**就設好 `_collector` 與 `_captureOutcome`，讓判斷期間的取消、完成都能生效。
2. 送出 `WaitingForCapture(neededPools:, obtainedPools: prefetched, checkingAccess: true)`。
3. 迴圈呼叫 `resolver.resolve(preferred: settings.logAccessMethod, forceDisableAfterUse: …, abort: outcome.future)`，用 `Future.any` 與 `outcome.future` 競速：
   - **outcome 先完成**：晚到的 Ready 交給 `_queueAndroidTeardown`（Task 5）去 release。outcome 為 true 回 `collector.obtained`，false 回 null。
   - **Blocked**：送出 `WaitingForCapture(…, accessUnavailable: reason, rootDenied:)`，等 `retryCaptureAccess` 或 outcome。重試時回到 `checkingAccess: true` 再判斷一次。
   - **Ready**：`settings.setLogAccessMethod(ready.method)`；送出 `WaitingForCapture(neededPools:, obtainedPools:)`；呼叫 `androidGachaCaptureProvider.start(ready)`。
     - 丟例外時：release，記 warning，丟 `_CaptureFailedException(startFailed)`。
     - 成功時：之後接上 `session.credentials`，與電腦版同一段處理。
4. `finally`：先 `session.stop()`，再 `ready.release()`，最後 `ref.invalidate(wirelessPairingStatusProvider)`。

- [ ] **Step 1: 寫失敗的測試**（`isAndroidProvider` 覆寫為 true；用假 UID `123456789`、5 個卡池側欄順序）：
  - `checking state lasts until the resolver answers`：判斷未完成時進度是 `WaitingForCapture(checkingAccess: true, neededPools: 5 個)`，`ScriptedAndroidCapture.starts == 0`。
  - `ready starts capture with that access and persists the method`：Ready(root) → `start` 收到同一個 access；`settingsProvider.logAccessMethod == root`；送兩個憑證後按完成 → 抓取完成。
  - `preferred method comes from settings`：設定 `wirelessDebugging` → resolver 收到 `preferred: wirelessDebugging`。
  - `blocked shows the reason and root denial`：`Blocked(notPaired, rootDenied: true)` → 進度的 `accessUnavailable == notPaired`、`rootDenied` 為 true、`checkingAccess` 為 false。
  - `retryCaptureAccess resolves again and starts capture`：Blocked 之後呼叫 `retryCaptureAccess()` → resolver 第 2 次被呼叫；第 2 次回 Ready → `starts == 1`。
  - `retryCaptureAccess does nothing when not blocked`：判斷中呼叫 → resolver 仍只被呼叫 1 次。
  - `cancel while blocked clears progress`
  - `cancel while resolving clears progress and releases a late ready`：判斷中 `cancelCapture()` → 進度變成 null；之後才完成的 Ready 會被 release（等 `repo.waitAndroidTeardown()` 後 events 含 `'release'`），而且 `starts == 0`。
  - `finish while resolving uses the prefetched pools`：已存 token 先抓到 2 個卡池（同 `gacha_repository_reuse_test` 的寫法）、其餘被拒 → 判斷中按完成 → 不啟動擷取，完成畫面列出那 2 個卡池的結果。
  - `stop runs before release`：結束時的 events 順序是 `['stop', 'release']`（`ScriptedAndroidCapture` 的 stop 也記進同一個 events）。
  - `start failure releases the access and fails`：`start` 丟例外 → events 含 `'release'`，進度是 `UpdateFailed(UpdateErrorCapture(startFailed))`。
  - `refreshes pairing status after release`：`wirelessPairingStatusProvider` 在 release 之後被重新讀取（照舊測試 315 行的做法）。
  - `windows path never calls the resolver`：`isAndroidProvider` 為 false → resolver 呼叫次數 0，`ScriptedCapture.starts == 1`。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/state/gacha_repository_android_test.dart`。Expected：FAIL（型別與欄位不存在）。
- [ ] **Step 3: 依上面的流程實作。** `_queueAndroidTeardown` 與 `waitAndroidTeardown` 在本 task 先做最小版本（取消時把晚到的 release 接上去，`waitAndroidTeardown` 回傳它），Task 5 補齊串接規則。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。再跑全部 `test/state/`，Expected：電腦版既有測試全綠、未修改。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(capture): resolve android capture access before starting capture`

### Task 5: 連線中斷、回到 App、無線偵錯收尾

**Files:**
- Modify:
  - `lib/state/app_foreground.dart`
  - `lib/state/update_progress.dart`
  - `lib/state/gacha_repository.dart`
- Test:
  - `test/state/gacha_repository_android_test.dart`
  - `test/state/app_foreground_test.dart`（沒有就新增）

**Interfaces:**
- Consumes：Task 4 的流程、`fakeReady`、`ScriptedAndroidCapture`。
- Produces：
  - `AppForeground.untilForeground()`：照 `7d86b27^` 原樣救回。
  - `WaitingForCapture` 新增 `bool connectionLost = false`、`bool awaitingReturn = false`。
  - `UpdateCompleted` 新增 `bool wirelessDebuggingLeftOn = false`。
  - `GachaRepository.update({bool afterPairing = false})`：電腦版忽略這個參數。
  - `Future<void> GachaRepository.waitAndroidTeardown()`

**規則**（照救回的舊版，並配合現在的多卡池流程）：
- `ready.healthChanges` 送 false 時，進度加上 `connectionLost: true`；送 true 時清掉。`neededPools`、`obtainedPools` 不變。
- **回到 App**：擷取以完成（`outcome == true`）結束、而且 `!appForeground.isForeground` 時：
  - 先照 Task 4 的 `finally` 停擷取、release。
  - 再送出 `WaitingForCapture(neededPools:, obtainedPools:, awaitingReturn: true)`。
  - 等 `untilForeground()` 或 `cancelCapture()`：取消回 null，回到前景才回傳憑證。
  - 原因：新版 Android 會擋背景 App 的網路（`app_foreground.dart` 的說明）。
- **配對後的關閉規則**：
  - `afterPairing` 為 true 時，第一次判斷傳 `forceDisableAfterUse: true`。
  - 任何一次 Blocked 帶 `enabledWireless`，或原因是 `wirelessDebuggingOff`，之後的判斷都改傳 `forceDisableAfterUse: true`。
- **無線偵錯留著開**：以下情況要讓完成畫面帶 `wirelessDebuggingLeftOn: true`：
  - 有拿到憑證時，`release()` 回 true。
  - 最後一次判斷是帶 `wirelessLeftOn` 的 Blocked。
  - `afterPairing` 為 true，但這次沒跑 Android 判斷（已存 token 夠用、沒進擷取），呼叫 `setAdbWifiEnabled(false)` 卻失敗。成功則不提示。這條就是舊版的 `_disableWirelessIfPairingUnused`，在 `_runUpdate` 的 finally 與完成前各呼叫一次，只做一次。
- **收尾串接**：取消時的 release 改在背景做，接到 `_androidTeardown`（`_queueAndroidTeardown`，照舊版）。下一次判斷開始前先等它做完；等待期間仍可取消。

- [ ] **Step 1: 寫失敗的測試**：
  - `untilForeground completes at once in the foreground`（`app_foreground_test.dart`；純 Dart 測試裡沒有 binding 時視為前景）。
  - `health false shows connection lost, true clears it`
  - `finished in the background waits for the app before fetching`：假前景回 false、`untilForeground` 由測試控制 → 完成後進度是 `awaitingReturn: true`，events 已有 `stop`、`release`，fetcher 還沒被呼叫；完成 `untilForeground` 後才抓取。
  - `cancel while awaiting return clears progress`
  - `afterPairing forces wireless off after use`：`update(afterPairing: true)` → resolver 收到 `forceDisableAfterUse: true`。
  - `blocked with enabledWireless forces disable on the retry`
  - `release leaving wireless on is shown on completion`
  - `blocked connect failure that left wireless on is shown on completion`：Blocked(`adbConnectFailed`, `wirelessLeftOn: true`) 後按完成，只用已存 token 的卡池 → `UpdateCompleted.wirelessDebuggingLeftOn` 為 true。
  - `after pairing without capture turns wireless debugging off`：token 全部可用 → 呼叫了 `setAdbWifiEnabled(false)`、resolver 沒被呼叫。
  - `after pairing without capture shows the hint when it cannot turn it off`
  - `next update waits for the previous teardown`：第一次判斷中取消、晚到 Ready 的 release 被測試卡住 → 第二次 `update()` 的 resolver 呼叫次數維持 1；放行 release 後才變 2。
  - `a second cancel keeps the earlier pending teardown`（照舊版）。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/state/gacha_repository_android_test.dart test/state/app_foreground_test.dart`。Expected：FAIL。
- [ ] **Step 3: 依上面的規則實作。**
- [ ] **Step 4: 執行，確認通過**：同 Step 2，Expected：PASS。再跑全部 `test/state/`，Expected：全綠。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(capture): handle android connection loss, app return and wireless debugging teardown`

---

## 本計畫的決定（需回報使用者）

- **C2、C3 界線**：等待畫面內容、Android 標題文字與 ARB 都移到 C3，跟其他畫面一起先給 mockup。原因是舊版等待字串在 `7c20326` 已經刪掉，現在補等於做暫時文案。代價：C2 做完只有單元測試，看不到畫面。
- **介面**：Android 不覆寫 `gachaCaptureProvider`，改成新的 `AndroidGachaCapture.start(CaptureAccessReady)`。原因：擷取要用判斷時拿到的 shell，而電腦版的 `GachaCapture.start()` 不帶參數。規格〈五〉允許調整介面。
- **`LogAccessMethod` 不改名**：設定已用 `pref.logAccessMethod` 存著它的名稱，改名只會多搬遷工作。新型別一律用 `CaptureAccess…` 命名。
- **新原因 `wirelessPortNotFound`**：用來顯示規格〈十四〉「把無線偵錯關掉再打開」的提示，文案在 C3。
- **`FlutterSecureStorage decryption failed` 不處理**：
  - 錯誤來自套件 10.3.4 檢查已淘汰的 `EncryptedSharedPreferences` 舊資料（`EncryptedSharedPreferences.java:561`），跟我們存的配對金鑰無關。
  - C1 實測時這行之後 0.1 秒內就讀到金鑰並連上。
  - 金鑰真的讀不到時，`AdbKeyStore` 會記 `adb key read failed` 並回報未配對，有 log 可查。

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
   - `androidGachaCaptureProvider` 換成實作。
   - `startGachaUpdate` 在 Android 改走擷取。
   - 配對引導頁完成後呼叫 `update(afterPairing: true)`，設定頁解除配對前呼叫 `waitAndroidTeardown()`。
   - 等待畫面的「回到前景重試」、沒有 Wi‑Fi 時的輪詢、廠牌安全功能（三星 Auto Blocker）提示、「開啟白銀之城」與「前往 Google Play」按鈕，這些要不要做由使用者在 mockup 決定。
   - `isGameInstalled` 與 `<queries>` 的實機確認。
