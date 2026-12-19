# 白銀之城 C3 遊戲內懸浮提示 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 擷取時改用本 App 自己畫在遊戲上的懸浮提示顯示「讀取中／已取得／已取得全部」，沒權限或不支援時退回現在的快顯訊息，並在首次設定、第一次擷取、設定頁三處引導開權限。

**Architecture:** 原生端新增 `CaptureOverlay`（Kotlin）負責畫膠囊與判斷權限；`CaptureService.announce` 每次先試懸浮、失敗退回 Toast，並回傳走了哪一種。Dart 端只多傳「是不是最後一個卡池」、記 log。三個入口共用一個本機偏好設定旗標 `overlayPromptAsked` 與一組 ARB 字串。

> 實作後的變更：「已問過」旗標後來從 `AppSettings.overlayPromptAsked` 移到獨立的 `OverlayPromptStore`（本機檔 `overlay_prompt.xml`，不隨備份與換機還原），見設計文件第六節。下文 Task 2、Task 4 對 `overlayPromptAsked`／`setOverlayPromptAsked()` 的描述是當時的計畫，保留作為紀錄。另外 `setupStepOverlaySkipped`「3. 已略過遊戲內提示」後來改名為 `setupStepOverlayOff`「3. 遊戲內提示未開啟」。

**Tech Stack:** Kotlin（Android `WindowManager`、`Settings.canDrawOverlays`）、Flutter／Riverpod、SharedPreferences、ARB（31 語系）。

**Spec:** `docs/superpowers/specs/2026-12-19-silver-palace-c3-overlay-prompt-design.md`

## Global Constraints

- 分支 `silver-palace-c-android-capture`；不要 push。
- 每次 commit 前依序：`fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`）；`log_service_test` 的 "clearAll…" 與 `gacha_repository_test` 偶發失敗，重跑即可。改到 Kotlin／manifest 的 task 另外要 `fvm flutter build apk --debug` 成功。
- Commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`（以實際模型為準）。
- 所有宣告要有一行 `///` dartdoc（Kotlin 用 KDoc）；註解、dartdoc 用繁中全形標點；log 訊息一律英文，例外寫成 `warning('...', e, st)`，原生端例外只記型別。
- `lib/l10n/generated` 被 git 忽略，改 ARB 後跑 `fvm flutter gen-l10n`；31 個 ARB 都要翻譯，`app_zh.arb` 是繁中範本。
- 電腦版（Windows）行為不變，既有電腦版測試不改；鳴潮版、原神版不動。
- 版面：Android 手機 360×640（直）、873×393（橫）不可溢出；電腦版 1280×800 不出現新元件。
- 權限名稱一律引用 spec 附錄 A 該語系的文字（繁中「重疊顯示於其他應用程式上方」）。（2026-12-20 改：各品牌名稱不同，說明文字不再寫名稱，見 spec 第四節。）
- 共用說明文字（繁中，逐字）：`擷取時，本 App 會在遊戲畫面上顯示「已取得」等提示，讓你知道什麼時候可以切下一個卡池。請按「前往設定」，在「重疊顯示於其他應用程式上方」中找到本 App 並開啟，回到本 App 就會繼續。`（2026-12-20 改成「在打開的清單中找到本 App 並開啟」）
- 「前往設定」一律開 `Settings.ACTION_MANAGE_OVERLAY_PERMISSION`（帶 `package:` URI；Android 11 起系統會開清單頁）。
- 膠囊：下方置中；背景 `#141C30` 不透明、1dp 邊框 `#D6A268`、文字 `#DDE3EE`；視窗 `alpha = 0.8f`；`TYPE_APPLICATION_OVERLAY`＋`FLAG_NOT_TOUCHABLE | FLAG_NOT_FOCUSABLE`；讀取中 5000 ms（前面有轉圈、不震動）、已取得 2500 ms、已取得全部 4000 ms；新提示取代舊提示並重新計時。

## Review Focus

1. 擷取途中玩家關掉權限：下一則提示改走 Toast、服務不當掉（原生端，靠實機驗收；Dart 端由 Task 1 的「平台回傳失敗時擷取照常」測試釘住）。
2. 第一次擷取詢問畫面上按取消：不開始擷取、已拿到的 shell 照常 release（Task 4 測試）。
3. 權限查詢失敗或非 Android（沒有 plugin）：一律視為不支援，三個入口都不出現、也不詢問（Task 1、2、3、4 各有測試）。
4. 先前已略過、之後重走首次設定：第 3 步顯示「已略過」，不擋配對（Task 2 測試）。
5. 長翻譯在橫向 873×393：設定頁第 3 步與擷取詢問畫面不溢出（Task 2、4 測試以德文 `de` 驗證）。

---

### Task 1: 原生懸浮提示與權限通道

**Files:**
- Create: `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureOverlay.kt`
- Modify: `android/app/src/main/AndroidManifest.xml`、`android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureService.kt`、`android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureChannel.kt`、`android/app/src/main/kotlin/tw/reh/silverpalace/gacha/LogAccessChannel.kt`
- Modify: `lib/services/android/log_access_platform.dart`、`lib/services/android/capture/capture_service_platform.dart`、`lib/services/android/capture/android_capture_runner.dart`、`lib/state/android_capture.dart`
- Test: `test/services/android/log_access_platform_test.dart`、`test/services/android/capture/capture_service_platform_test.dart`、`test/services/android/capture/android_capture_runner_test.dart`、`test/state/android_capture_test.dart`

**Interfaces:**
- Produces（Dart）:
  - `enum OverlayPermission { granted, denied, unsupported }`（放在 `log_access_platform.dart`）。
  - `LogAccessPlatform.overlayPermission() → Future<OverlayPermission>`：channel `overlayPermission` 回 `'granted'|'denied'|'unsupported'`；錯誤、沒有 plugin、不認得的值一律 `unsupported`。
  - `LogAccessPlatform.openOverlaySettings() → Future<void>`：channel `openOverlaySettings`。
  - `CaptureServicePlatform.announce(String text, {bool vibrate = true, bool last = false}) → Future<String>`：channel 參數 `{'text','vibrate','last'}`；回傳原生端的路徑字串（`'overlay'` 或 `'toast:<reason>'`），失敗時回 `'toast:error'`。
  - `CaptureNotice.poolRead`（取代 `poolReadText`）：`({String text, bool last}) Function(String poolId)`。
- Produces（Kotlin）:
  - `object CaptureOverlay`：`fun permission(context: Context): String`（`isLowRamDevice` → `"unsupported"`、`Settings.canDrawOverlays` → `"granted"`／`"denied"`）；`fun show(context: Context, text: String, spinner: Boolean, durationMs: Long): String?`（成功回 null，失敗回 reason：`unsupported`、`noPermission`、`revoked`（本次擷取曾顯示成功過、現在沒權限）、`addViewFailed`）；`fun hide()`。
  - `CaptureService.announce(context, text, vibrate, last): String`：先 `CaptureOverlay.show`（`spinner = !vibrate`；`durationMs` = `!vibrate` 5000、`last` 4000、其餘 2500），成功回 `"overlay"`、不顯示 Toast；失敗照現在的 Toast，回 `"toast:<reason>"`。震動兩條路都照舊。

- [ ] **Step 1: 寫失敗測試**

`log_access_platform_test.dart`：
- `overlayPermission maps channel values`：channel 回 `'granted'`／`'denied'`／`'unsupported'` 分別得到對應 enum。
- `overlayPermission is unsupported on errors and unknown values`：`PlatformException`、`MissingPluginException`、回 `'weird'` 都得到 `OverlayPermission.unsupported`。
- `openOverlaySettings calls the channel`：收到 method `openOverlaySettings`。

`capture_service_platform_test.dart`：
- `announce sends last and returns the route`：`announce('All read', last: true)` 送出 `{'text': 'All read', 'vibrate': true, 'last': true}`，channel 回 `'overlay'` 時回傳 `'overlay'`。
- `announce falls back to toast:error when the channel fails`：channel 丟 `PlatformException` 時回 `'toast:error'`，不往外丟。

`android_capture_runner_test.dart`（假 service 記錄 `last` 與回傳路徑）：
- `the last pool announces with last=true`：notice 對 `'2001'` 回 `(text: 'all', last: true)` 時，假 service 收到 `last == true`。
- `announce route is logged`：假 service 回 `'toast:noPermission'` 時，`capture.monitor` logger 記到 `announce via=toast reason=noPermission pool_id=2001`；回 `'overlay'` 時記 `announce via=overlay pool_id=2001`。
- `a failing announce does not stop the capture`：假 service 的 `announce` 回傳失敗的 Future，下一個卡池仍兌換並提示。

`android_capture_test.dart`：
- `poolRead marks only the final needed pool as last`：`neededPools = {'2001','1001'}`，第一次 `last == false`、文字為 `capturePoolRead`；第二次 `last == true`、文字為 `capturePoolReadAll`。
- `capture start logs the overlay permission`：假平台 `overlayPermission` 回 `denied` 時記 `overlay permission granted=false supported=true`；回 `unsupported` 時記 `granted=false supported=false`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/services/android/log_access_platform_test.dart test/services/android/capture/ test/state/android_capture_test.dart`
Expected: FAIL（`overlayPermission`、`last`、`poolRead` 未定義）

- [ ] **Step 3: 實作 Dart 端**

- 上述 Interfaces 的 Dart 簽名；runner 的 `_announce` 與「讀取中」都改成 `.then` 取得路徑後記 log（訊息 `announce via=<overlay|toast> [reason=<r>] pool_id=<id>`／`announce reading via=...`，沿用現有 `_monitorLog`），失敗只記型別。
- `RunnerAndroidCapture.start` 在 `_askNotificationPermission()` 之後記 `overlay permission granted=<bool> supported=<bool>`（spec 第七節格式）。
- 既有測試裡 `poolReadText` 的用法改成 `poolRead`，期望值不變。

- [ ] **Step 4: 實作原生端**

- Manifest 加 `<uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>`。
- `CaptureOverlay` 只在主執行緒操作（MethodChannel handler 本來就在主執行緒；`CaptureService.announce` 改成直接同步呼叫、Toast 也在同一執行緒）。膠囊：`WRAP_CONTENT`，最大寬度 `min(螢幕寬 − 32dp, 480dp)`，文字最多 2 行、超出省略；`Gravity.BOTTOM | CENTER_HORIZONTAL`，下方距離 48dp；圓角 24dp；水平 16dp／垂直 10dp padding；轉圈 16dp、accent 色；`accessibilityLiveRegion = POLITE`。外觀數值見 Global Constraints。
- 計時用 `Handler(Looper.getMainLooper())`；`show` 取消上一個計時、換內容；`hide` 移除視窗並清掉「本次曾顯示成功」。`removeView` 失敗只記型別。
- `CaptureService` 的 `stop(...)` 與 `onDestroy` 都呼叫 `CaptureOverlay.hide()`。
- `LogAccessChannel`：`"overlayPermission" -> result.success(CaptureOverlay.permission(activity))`；`"openOverlaySettings" -> startOrLog(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${activity.packageName}")))`。
- `CaptureChannel` 的 `"announce"` 讀 `last`，`result.success(CaptureService.announce(...))`。

- [ ] **Step 5: 跑測試與建置**

Run: `fvm flutter test test/services/android/log_access_platform_test.dart test/services/android/capture/ test/state/android_capture_test.dart` → PASS
Run: `fvm flutter build apk --debug` → `Built build\app\outputs\flutter-apk\app-debug.apk`

- [ ] **Step 6: 全套檢查並 commit**

```bash
fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test
git add android/app/src/main lib/services/android lib/state/android_capture.dart test/services/android test/state/android_capture_test.dart
git commit -m "feat(capture): show capture prompts in an overlay with toast fallback"
```

---

### Task 2: 偏好設定旗標、字串與首次設定第 3 步

**Files:**
- Modify: `lib/services/settings_storage.dart`、`lib/state/settings.dart`、`lib/state/adb_pairing.dart`、`lib/pages/log_access_setup_page.dart`、`lib/l10n/app_*.arb`（31 個）
- Test: `test/state/adb_pairing_test.dart`、`test/pages/log_access_setup_page_test.dart`、`test/services/settings_storage_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `OverlayPermission`、`LogAccessPlatform.overlayPermission()`、`openOverlaySettings()`。
- Produces:
  - `AppSettings.overlayPromptAsked`（`bool`，預設 `false`，SharedPreferences key `pref.overlayPromptAsked`，僅存本機，比照 `logAccessMethod` 不參與雲端同步與匯出）；`SettingsNotifier.setOverlayPromptAsked() → Future<void>`（只會設成 true，已是 true 時 no-op）。
  - `PairingPhase.needOverlay`（排在 `needNotifications` 之後）；`AdbPairingState.overlay`（`OverlayPermission?`，尚未查詢為 null）。
  - `AdbPairing.openOverlaySettings() → Future<void>`、`AdbPairing.skipOverlay() → Future<void>`。
  - ARB 新鍵（繁中值；其他語系翻譯，句中權限名稱用 spec 附錄 A）：
    - `setupStepOverlay`「3. 開啟遊戲內提示」、`setupStepOverlayDone`「3. 已開啟遊戲內提示」、`setupStepOverlaySkipped`「3. 已略過遊戲內提示」
    - `overlayPromptTitle`「開啟遊戲內提示」、`overlayPromptBody`（Global Constraints 的共用說明文字）
    - `overlayPromptOpenSettings`「前往設定」、`overlayPromptSkip`「略過」
    - `settingsOverlay`「遊戲內提示」、`settingsOverlayOn`「已開啟」、`settingsOverlayOff`「未開啟」
    - 既有 `setupStepPair` 改成 `"{step}. 配對"`，`step` 為 `int` placeholder（31 語系同步改）。

- [ ] **Step 1: 寫失敗測試**

`settings_storage_test.dart`：`overlayPromptAsked round-trips and defaults to false`。

`adb_pairing_test.dart`（假平台可設定 `overlayPermission` 回傳值）：
- `denied and not asked stops at needOverlay`：通知已允許、`denied`、旗標 false → `phase == needOverlay`、`overlay == denied`。
- `granted passes through and marks asked`：`granted` → 進到 `ready`、`overlayPromptAsked == true`。
- `asked before skips the overlay step`：旗標 true、`denied` → 進到 `ready`。
- `unsupported skips the overlay step without marking asked`：`unsupported` → `ready`、旗標仍 false。
- `skipOverlay marks asked and moves on`：在 `needOverlay` 呼叫 `skipOverlay()` → 旗標 true、`ready`。
- `returning without permission stays at needOverlay`：`openOverlaySettings()` 後 `refresh()` 仍 `denied` → 仍是 `needOverlay`。
- `returning with permission moves on`：`openOverlaySettings()` 後改回 `granted` 再 `refresh()` → `ready`、旗標 true。

`log_access_setup_page_test.dart`：
- `overlay step shows body and both buttons`：`needOverlay` 時看得到 `overlayPromptBody`、`overlayPromptOpenSettings`（FilledButton）、`overlayPromptSkip`（OutlinedButton），配對標題為 `setupStepPair(4)`。
- `skipped overlay step shows the skipped title`：旗標 true、`denied` → 標題 `setupStepOverlaySkipped`。
- `granted overlay step shows the done title`：`granted` → `setupStepOverlayDone`。
- `unsupported hides the overlay step`：`unsupported` → 沒有 `setupStepOverlay*`，配對標題 `setupStepPair(3)`。
- `overlay step fits 360x640 and 873x393 in de`：`needOverlay`、locale `de`，兩種尺寸 `tester.takeException()` 為 null。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/state/adb_pairing_test.dart test/pages/log_access_setup_page_test.dart test/services/settings_storage_test.dart`
Expected: FAIL（`needOverlay`、`overlayPromptAsked` 等未定義）

- [ ] **Step 3: 實作**

- `refresh()`：通知檢查通過後查 `overlayPermission()` 並寫入 `state.overlay`；`granted` → 呼叫 `setOverlayPromptAsked()`；`denied` 且旗標 false → `_go(needOverlay)` 並 return；其餘繼續原本的 Wi‑Fi 判斷。`needOverlay` 不放進開頭直接 return 的階段清單。
- `openOverlaySettings()`：記下「剛從本頁去設定」，呼叫平台；之後的 `refresh()` 記 `overlay permission after settings granted=<bool> source=setup`（只記一次）。
- `skipOverlay()`：設旗標、記 `overlay prompt skipped source=setup`、`refresh()`。
- 頁面：在通知與配對之間插入第 3 步（`overlay == unsupported` 時不插）；`done` = 已過 `needOverlay`；標題依 granted／skipped／未完成選字串；配對標題 `setupStepPair(overlay == OverlayPermission.unsupported ? 3 : 4)`。按鈕排法照 spec 5.3（FilledButton 前往設定＋OutlinedButton 略過，用 `Wrap` 以免橫向擠出）。
- ARB：31 個檔都加新鍵、改 `setupStepPair`；跑 `fvm flutter gen-l10n`。

- [ ] **Step 4: 跑測試確認通過**

Run: 同 Step 2 → PASS

- [ ] **Step 5: 全套檢查並 commit**

```bash
fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test
git add lib/services/settings_storage.dart lib/state/settings.dart lib/state/adb_pairing.dart lib/pages/log_access_setup_page.dart lib/l10n/*.arb test/state/adb_pairing_test.dart test/pages/log_access_setup_page_test.dart test/services/settings_storage_test.dart
git commit -m "feat(setup): add the in-game prompt permission step"
```

---

### Task 3: 設定頁「遊戲內提示」列

**Files:**
- Modify: `lib/widgets/cards/log_access_section.dart`
- Test: `test/pages/settings_page_log_access_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `overlayPermission()`、`openOverlaySettings()`；Task 2 的 `settingsOverlay`、`settingsOverlayOn`、`settingsOverlayOff`、`overlayPromptTitle` 字串。
- Produces: 無（只有 UI）。

- [ ] **Step 1: 寫失敗測試**

- `overlay row shows on in success color`：`granted` → `_Row` 值為 `settingsOverlayOn`、顏色 `stateSuccess`，沒有「開啟遊戲內提示」按鈕。
- `overlay row shows off with an open button`：`denied` → 值 `settingsOverlayOff`、顏色 `stateWarning`；有 OutlinedButton `overlayPromptTitle`，點了呼叫 `openOverlaySettings`。
- `overlay row refreshes on resume`：`denied` 時點按鈕，假平台改回 `granted`，模擬 `AppLifecycleState.resumed` 後值變 `settingsOverlayOn`。
- `overlay row is hidden when unsupported`：`unsupported` → 找不到 `settingsOverlay`。
- `overlay row fits 360x640`：`denied`、locale `de`，無例外。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/pages/settings_page_log_access_test.dart`
Expected: FAIL

- [ ] **Step 3: 實作**

在區塊最下方（讀取方式、配對相關之後）加一列與按鈕；權限狀態用元件內的 `Future`／state 查詢，`AppLifecycleListener(onResume:)` 時重查。`unsupported` 時整列與按鈕都不畫。不論讀取方式（root、無線偵錯、尚未設定）都顯示。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/pages/settings_page_log_access_test.dart` → PASS

- [ ] **Step 5: 全套檢查並 commit**

```bash
fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test
git add lib/widgets/cards/log_access_section.dart test/pages/settings_page_log_access_test.dart
git commit -m "feat(settings): show the in-game prompt permission state"
```

---

### Task 4: 第一次擷取時詢問

**Files:**
- Modify: `lib/state/update_progress.dart`、`lib/state/gacha_repository.dart`、`lib/widgets/android_log_wait_body.dart`、`lib/widgets/update_progress_dialog.dart`、`docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`
- Test: `test/state/gacha_repository_android_test.dart`、`test/widgets/android_log_wait_test.dart`、`test/widgets/update_progress_dialog_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `overlayPermission()`、`openOverlaySettings()`；Task 2 的 `overlayPromptAsked`、`setOverlayPromptAsked()` 與 `overlayPromptTitle`／`overlayPromptBody`／`overlayPromptOpenSettings`／`overlayPromptSkip` 字串。
- Produces:
  - `WaitingForCapture.overlayPrompt`（`bool`，預設 false）。
  - `GachaRepository.overlayPromptOpenSettings() → Future<void>`：設旗標、開設定頁、等玩家回來。
  - `GachaRepository.overlayPromptReturned() → Future<void>`：等待畫面 `onResume` 時呼叫；只有在「按過前往設定、還在詢問」時才繼續，其餘 no-op。
  - `GachaRepository.overlayPromptSkip() → Future<void>`：設旗標、繼續。

- [ ] **Step 1: 寫失敗測試**

`gacha_repository_android_test.dart`：
- `asks once before starting when denied and not asked`：`denied`、旗標 false → 狀態出現 `WaitingForCapture(overlayPrompt: true)`，`androidCapture.start` 尚未被呼叫；`overlayPromptSkip()` 後旗標 true、`start` 被呼叫一次。
- `open settings continues only after returning`：`overlayPromptOpenSettings()` 後 `start` 仍未被呼叫、`openOverlaySettings` 被呼叫一次、旗標 true；`overlayPromptReturned()` 後 `start` 被呼叫，log 有 `overlay permission after settings granted=false source=capture`。
- `returned without opening settings is a no-op`：詢問中直接呼叫 `overlayPromptReturned()`，仍在詢問。
- `no prompt when granted, unsupported or asked`：三種情況都直接 `start`，從未出現 `overlayPrompt: true`。
- `cancel during the prompt releases and never starts`：詢問中 `cancelCapture()` → `start` 從未被呼叫，假 `LogAccessReady.release` 被呼叫一次。
- 電腦版既有測試不改。

`android_log_wait_test.dart`：
- `overlay prompt shows body and both buttons`：`WaitingForCapture(overlayPrompt: true)` → 看得到 `overlayPromptBody`、FilledButton `overlayPromptOpenSettings`、OutlinedButton `overlayPromptSkip`，沒有「開啟白銀之城」。
- `overlay prompt resume calls overlayPromptReturned`：模擬 `AppLifecycleState.resumed`，假 repository 收到呼叫。
- `overlay prompt fits 360x640 and 873x393 in de`：無例外。
`update_progress_dialog_test.dart`：
- `overlay prompt header and actions`：`overlayPrompt` 時標題為 `overlayPromptTitle`、圖示 `Icons.info_outline`，動作列只有取消。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/state/gacha_repository_android_test.dart test/widgets/android_log_wait_test.dart test/widgets/update_progress_dialog_test.dart`
Expected: FAIL

- [ ] **Step 3: 實作**

- `_runAndroidWait`：拿到 `ready` 跳出迴圈之後、`setLogAccessMethod` 之前，若 `overlayPermission() == denied` 且旗標 false，就把狀態設成 `WaitingForCapture(overlayPrompt: true, gamePackage: ready.game, ...)`，`await Future.any([stop, answer.future])`；`stop` 先完成就 `return null`（交給既有 `finally` release）。回來後狀態改回一般等待畫面再往下走。
- 回答用 `Completer<void>? _overlayAnswer` 加 `bool _overlayAwaitingReturn`；`overlayPromptOpenSettings()` 設旗標、記 `overlay prompt opened settings source=capture`、`_overlayAwaitingReturn = true`、呼叫平台；`overlayPromptReturned()` 查權限、記 `overlay permission after settings granted=<bool> source=capture`、完成；`overlayPromptSkip()` 設旗標、記 `overlay prompt skipped source=capture`、完成。
- `AndroidLogWaitBody`：`overlayPrompt` 時畫說明＋按鈕（排法同 `gameNotInstalled` 的 `Wrap`）；既有 `onResume` 在 `overlayPrompt` 時改呼叫 `overlayPromptReturned()`。
- `update_progress_dialog.dart`：標題、圖示、動作列如測試所述。
- C 總設計文件第八節「通知權限」那條後面加一行：「遊戲內懸浮提示的權限見 `2026-12-19-silver-palace-c3-overlay-prompt-design.md`。」

- [ ] **Step 4: 跑測試確認通過**

Run: 同 Step 2 → PASS

- [ ] **Step 5: 全套檢查、建置並 commit**

```bash
fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test && fvm flutter build apk --debug
git add lib/state/update_progress.dart lib/state/gacha_repository.dart lib/widgets/android_log_wait_body.dart lib/widgets/update_progress_dialog.dart docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md test/state/gacha_repository_android_test.dart test/widgets/
git commit -m "feat(capture): ask for the in-game prompt permission at the first capture"
```

---

## 實機驗收（執行完所有 task 後，由主控與使用者進行，每一步動手前先問）

依 spec 第八節「實機驗收」1–8 項進行，結果寫回 spec 新增的「實機驗收結果」一節。
