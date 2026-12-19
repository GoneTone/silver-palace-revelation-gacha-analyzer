# 子專案 C 階段 3：擷取串接與畫面 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 讓 Android 按「更新資料」就能真的擷取破幕紀錄：
- 接上 C1 的擷取核心與 C2 的讀取方式判斷。
- 做出等待畫面、通知、遊戲內提示、代理殘留還原。
- 改寫配對引導頁與設定頁。
- 移除 C1 的暫時入口與 feature gate。

**Architecture（使用者要求：架構與 UI/UX 盡可能和鳴潮版、原神版一致）：**
- **範本是原神版**（`E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`，master）：
  - 等待畫面照 `lib/widgets/android_log_wait_body.dart`。
  - 對話框外殼照 `lib/widgets/update_progress_dialog.dart` 的 Android 分支。
  - 引導頁照 `lib/pages/log_access_setup_page.dart` 的 `_finish`。
  - 設定區塊照 `lib/widgets/cards/log_access_section.dart`。
  - 擷取實作的形狀照 `lib/state/logcat_url_watch.dart`：Provider 直接給實作，測試才覆寫。
- **白銀之城特有的部分**都已經過使用者以 mockup 確認（2026-12-19），文案見各 task：
  - 卡池打勾清單。
  - 遊戲內提示（Toast＋震動）。
  - 代理還沒還原的畫面。
  - 啟動時的「還原」對話框。
  - 擷取通知。
- **原神版沒有、本專案不做**：手動輸入網址、`isFallback`、不支援時的獨立對話框。不支援時照原神版，在等待畫面顯示原因（使用者決定）。

**Tech Stack:** Flutter（FVM）／Dart、Riverpod、Kotlin（`CaptureChannel`、`CaptureService`、`LogAccessChannel`）。

**Spec:** `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`（〈二〉〈五〉〈六〉〈八〉〈九〉〈十二〉〈十四〉〈十六〉）。

**前一階段：** `docs/superpowers/plans/2026-12-18-silver-palace-c2-capture-access.md` 的「帶到 C3 的事項」，本計畫逐項對應，見文末。

| 階段 | 內容 |
| --- | --- |
| C1（完成） | 核心元件、前景服務、實機驗證 |
| C2（完成） | 讀取方式判斷、遊戲偵測、repository 的 Android 等待流程 |
| **C3（本計畫）** | 串接、畫面、通知、遊戲內提示、代理殘留還原、引導頁與設定頁、移除暫時入口 |
| C4 | 文件與驗收 |

## Global Constraints

- **分支**：`silver-palace-c-android-capture`，接在 C2 之後，不 push。
- **每個 commit 前**依序執行：
  1. `fvm dart format lib/ test/`（不要對 `.` 跑）。
  2. `fvm flutter analyze`，必須輸出 `No issues found!`。
  3. `fvm flutter test`，必須輸出 `All tests passed!`。
  - `log_service_test` 的 "clearAll deletes all .log files and reopens sink" 與偶發的 `gacha_repository_test` 失敗是已知不穩定，重跑到全綠即可。
  - 不用 `--no-verify`。
- **改到 Kotlin 或 manifest 的 task**：另外跑 `fvm flutter build apk --debug` 確認能編譯。release 實跑等正式發布後才需要（使用者決定）。
- **ARB**：
  - 31 個 ARB 都要補，CJK 用全形標點。改完先跑 `fvm flutter gen-l10n`；`lib/l10n/generated` 不進版控。
  - 新 key 沿用原神版的名稱（例如 `logUnavailableNotPaired`、`progressCredentialReady`），本專案特有的才另取名。
  - 本計畫寫出的是繁中（`app_zh.arb`）定稿，其他語言照意思翻譯。
- **commit message**：英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- **移植規則**：
  - 先讀原神版對應檔，照搬結構、名稱與註解，只換成白銀之城的內容。
  - 原神版的手動輸入網址、`isFallback`、`progressFallbackHint`、`setupUseManual` 不搬。
- **反目標【規格〈二〉】**：
  - 不解密任何連線。
  - 不改動、不重簽 redirect 網址。
  - 擷取結束後代理一定還原。
  - 不改變 Windows 版行為：`lib/state` 的改動一律用 `isAndroidProvider` 分支，既有電腦版測試不得修改。
- **UI**：
  - 對話框一律 `AppDialog`。
  - 手機直向、橫向與電腦版都要有版面測試：直向 360×640、橫向 873×393（原神版的尺寸）、電腦 1280×800，dpr 1。
- **隱私**：
  - log 不記 ticket、sign、token、role_id 原文；UID 經 `sanitizeUid`。
  - log 不記畫面文字與其他 App 的 host。
  - 測試資料用假 UID `123456789`。
- **log**：
  - 訊息一律英文；例外寫成 `warning('...', e, st)`。
  - Logger：`capture.android`、`capture.proxy`、`capture.monitor`、`capture.system_proxy`；啟動清殘留用 `app.startup`。
- **CLAUDE.md**：
  - 每個宣告都要有一行 `///` dartdoc（Kotlin 照既有檔案的 KDoc 慣例）。
  - 註解與 dartdoc 用中文全形標點。
  - 不做額外功能（YAGNI）。
- **實機**：任何啟動 App、改手機設定、強制停止、開模擬器的動作，都要先問使用者，每次都問。測完確認 `settings get global http_proxy` 回到原值。

## Review Focus

1. **擷取中 App 被系統殺掉、手機重開機**：期望代理一定回到原值，下次啟動不會殘留。
   - 由 Task 2 的這些測試鎖住：`residue still pointing at us is restored with the setting permission`、`residue changed by the player only clears the marker`、`no permission asks before restoring with a shell`。
2. **還原失敗後玩家一直按「重試還原」**：期望只有一次還原在進行，成功後才釋放 shell、繼續抓紀錄，失敗時畫面說明再試一次。
   - 由 Task 4 的這些測試鎖住：`restore pending keeps the shell and shows the retry state`、`retry restore twice runs one attempt`、`successful retry releases the shell and fetches`。
3. **玩家快速連切卡池**：期望代理一被連就立刻讀畫面，每個新網址只提示一次。
   - 由 Task 1 的這些測試鎖住：`a blocked gacha connect wakes the monitor at once`、`a new redirect url announces its pool once`。
4. **從通知按「取消」**：期望等同在等待畫面按取消。
   - 由 Task 3 的 `notification cancel cancels the update` 鎖住。
5. **長語言、三星提示、橫向手機**：期望等待畫面不溢出。
   - 由 Task 5 的這些版面測試鎖住：`$label fits a landscape phone without overflow`、`long english ${reason} wraps on a narrow phone`。

---

## 檔案結構

| 檔案 | 原神版對應 | 責任 |
| --- | --- | --- |
| `lib/services/android/capture/android_capture_runner.dart` | 無 | `exec` 改成每次 `start` 帶入；代理被連就喚醒讀畫面；新網址時提示 |
| `lib/services/android/capture/capture_proxy.dart` | 無 | 擋下抽卡網域時回呼 |
| `lib/services/android/capture/capture_service_platform.dart`、`CaptureChannel.kt`、`CaptureService.kt` | 無 | `announce`（Toast＋震動）、讀寫全域代理 |
| `lib/services/android/capture/proxy_residue.dart`（新） | 無 | 代理殘留標記的存取 |
| `lib/state/android_proxy_residue.dart`（新） | 無 | 啟動時檢查並還原殘留 |
| `lib/widgets/dialogs/proxy_residue_dialog.dart`（新） | 無 | 啟動時的「還原」對話框 |
| `lib/state/android_capture.dart` | `logcat_url_watch.dart` | `RunnerAndroidCapture` 實作與 provider、通知進度 |
| `lib/state/gacha_capture.dart` | 同名 | `CaptureSession` 帶出待還原狀態 |
| `lib/state/update_progress.dart`、`lib/state/gacha_repository.dart` | 同名 | 待還原流程、C2 留下的兩項 |
| `lib/services/android/log_access_resolver.dart` | 同名 | 移除 `wirelessPortNotFound` |
| `lib/widgets/android_log_wait_body.dart`（新） | 同名 | Android 等待畫面 |
| `lib/widgets/capture_pool_checklist.dart`（新） | 無 | 卡池打勾清單，電腦版與 Android 共用 |
| `lib/widgets/update_progress_dialog.dart` | 同名 | 選 Android 內容、標題、完成提示、待還原畫面 |
| `lib/pages/log_access_setup_page.dart`、`lib/widgets/cards/log_access_section.dart`、`lib/pages/settings_page.dart` | 同名 | 配對後更新、等收尾、移除 feature gate |
| `lib/widgets/start_gacha_update.dart` | `app_shell.dart` 的更新入口 | Android 改走更新 |
| 刪除：`lib/widgets/dialogs/android_update_unavailable_dialog.dart`、`lib/pages/debug_capture_check_page.dart`、`lib/state/feature_gates.dart` | 無 | |

---

### Task 1: 擷取核心調整（每次帶入 shell、立刻讀畫面、遊戲內提示）

**Files:**
- Modify：
  - `lib/services/android/capture/android_capture_runner.dart`
  - `lib/services/android/capture/capture_proxy.dart`
  - `lib/services/android/capture/capture_service_platform.dart`
  - `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureChannel.kt`、`CaptureService.kt`
  - `android/app/src/main/AndroidManifest.xml`：加 `android.permission.VIBRATE`。
  - `lib/pages/debug_capture_check_page.dart`：跟著新的建構子改，保持能編譯（Task 6 才刪）。
- Test：
  - `test/services/android/capture/android_capture_runner_test.dart`
  - `test/services/android/capture/capture_proxy_test.dart`
  - `test/services/android/capture/capture_service_platform_test.dart`

**Interfaces:**
- Produces：
  - `AndroidCaptureRunner({required CaptureServicePlatform service, required http.Client httpClient, ...})`：拿掉 `exec` 參數，其餘照舊。
  - `Future<CaptureSession> start(CaptureNotice notice, ShellExec exec)`：這次擷取用 `exec`，待還原的重試也用那次擷取的 `exec`。
  - `CaptureNotice` 新增必填欄位 `String Function(String poolId) poolReadText`：讀到新網址時的提示文字。
  - `CaptureProxy.start({..., void Function()? onGachaBlocked})`：擋下抽卡網域的 CONNECT 時呼叫。
  - `CaptureServicePlatform.announce(String text)` → Kotlin 方法 `announce`。

- [ ] **Step 1: 寫失敗的測試**：
  - `start uses the exec it is given`：兩次 `start` 給不同的假 `exec`，各自的指令只出現在各自的 exec。
  - `restore retry uses the exec of the pending capture`。
  - `a blocked gacha connect wakes the monitor at once`：`pollInterval` 設 1 小時，代理呼叫 `onGachaBlocked` 後，下一輪 dump 不必等滿間隔。
  - `a new redirect url announces its pool once`：
    - 同一 ticket 連續讀到兩次，只呼叫一次 `announce(poolReadText('1001'))`。
    - 時機在兌換之前：兌換用的假 client 還沒回應時已經提示。
  - `unknown pool_id is not announced`。
  - `restore pending re-arms onServiceStopped`：進入待還原後，服務被停止仍會觸發收尾。
  - proxy：`blocked gacha connect calls onGachaBlocked`、`other hosts do not call onGachaBlocked`。
  - platform：`announce sends the text`。
- [ ] **Step 2: 執行，確認失敗**：`fvm flutter test test/services/android/capture/`。Expected：FAIL。
- [ ] **Step 3: 實作**：
  - **提示**：卡池由網址的 `pool_id` 判斷（`gachaTypes` 裡有才提示），用 ticket 去重。
  - **喚醒讀畫面**：`onGachaBlocked` 只喚醒睡眠，沿用既有的 `_halt` 喚醒機制，不另開計時器。
  - **Kotlin `announce`**：
    - `Toast.makeText(applicationContext, text, Toast.LENGTH_SHORT).show()`（Android 11 起背景只能顯示純文字 Toast）。
    - 震動約 80 ms。App 在背景要標成通知類，否則不會震：API 33 以上用 `VibrationAttributes.USAGE_NOTIFICATION`，以下用 `AudioAttributes.USAGE_NOTIFICATION_EVENT`。
    - 失敗只記 log，不影響擷取。
- [ ] **Step 4: 執行，確認通過**：同 Step 2，再跑 `fvm flutter build apk --debug`。Expected：全綠、建置成功。
- [ ] **Step 5: 提交前檢查並 commit**：`feat(capture): wake the monitor on blocked connects and announce read pools`

---

### Task 2: 代理殘留標記與啟動還原

**Files:**
- Create：
  - `lib/services/android/capture/proxy_residue.dart`
  - `lib/state/android_proxy_residue.dart`
  - `lib/widgets/dialogs/proxy_residue_dialog.dart`
- Modify：
  - `android_capture_runner.dart`
  - `capture_service_platform.dart`、`CaptureChannel.kt`、`CaptureService.kt`：把服務結束時直接寫 `Settings.Global` 還原的程式抽成共用函式。
  - `lib/pages/app_shell.dart`
  - 31 個 ARB
- Test：
  - `test/services/android/capture/proxy_residue_test.dart`
  - `test/state/android_proxy_residue_test.dart`
  - `test/widgets/dialogs/proxy_residue_dialog_test.dart`
  - runner 測試

**Interfaces:**
- Produces：
  - 殘留標記與存取：
    - `class ProxyResidue { final int port; final String? original; }`
    - `abstract final class ProxyResidueStore { static Future<ProxyResidue?> load(); static Future<void> save(ProxyResidue r); static Future<void> clear(); }`
    - SharedPreferences key `pref.captureProxyResidue`，值是 JSON。寫法照 `SettingsStorage`。
  - 讀寫全域代理：
    - `CaptureServicePlatform.readGlobalProxy() → Future<String?>`：Kotlin 讀 `Settings.Global.HTTP_PROXY`，讀取不需權限。
    - `CaptureServicePlatform.writeGlobalProxy(String? value) → Future<bool>`：沒有 `WRITE_SECURE_SETTINGS` 時回 false。
  - 啟動檢查：
    - `sealed class ProxyResidueCheck`，有 `NoResidue`、`ResidueCleared`、`ResidueRestored`、`ResidueNeedsShell(ProxyResidue)` 四種。
    - `final proxyResidueCheckProvider`：`FutureProvider` 或 notifier 方法，由實作者擇一。對外入口是 `Future<ProxyResidueCheck> checkProxyResidue(Ref ref)`。
  - `Future<bool> restoreProxyResidueWithShell(Ref ref, ProxyResidue r)`：
    - 用 `logAccessResolverProvider.resolve(...)` 取得 shell，用 `SystemProxyController(ready.exec).restoreIfOurs(r.port, r.original)` 還原，最後 `release()`。
    - 成功才清標記；被擋住或失敗回 false。
  - `Future<void> showProxyResidueDialog(BuildContext context, ProxyResidue r)`。

- [ ] **Step 1: 寫失敗的測試**：
  - store：`save then load round trips`、`clear removes the marker`、`corrupt json loads as null`。
  - runner：
    - `marker is saved before the proxy is applied`。
    - `marker is cleared after a verified restore`。
    - `marker stays while restore is pending`。
  - 檢查：
    - `no marker is no residue`。
    - `residue changed by the player only clears the marker`：現值不是 `127.0.0.1:<port>`，只清標記。
    - `residue still pointing at us is restored with the setting permission`：`writeGlobalProxy` 成功，讀回是原值，清標記。
    - `no permission asks before restoring with a shell`：回 `ResidueNeedsShell`。
  - 對話框：
    - `restore uses a shell and closes on success`。
    - `failed restore shows the hint with retry and close`。
    - `later keeps the marker`。
  - 版面：對話框在 360×640、873×393、1280×800 不溢出。
- [ ] **Step 2: 執行，確認失敗。**
- [ ] **Step 3: 實作**：
  - **runner**：
    - 標記在 `apply` 之前存，這樣設定中途被殺也有標記。
    - 讀回確認還原成功後清標記；`restoreIfOurs` 發現已經不是我們的值時也清。
  - **AppShell**：
    - 只在 Android，於 `initState` 的 `addPostFrameCallback` 呼叫 `checkProxyResidue`。
    - 結果是 `ResidueNeedsShell` 才顯示對話框。
    - log 用 `app.startup`，例如 `proxy residue found port=... action=...`。
  - **對話框文案（`app_zh.arb`）**：
    - `proxyResidueTitle`：上次擷取沒有正常結束
    - `proxyResidueBody`：手機的代理設定還沒還原，其他 App 可能連不上網。按「還原」會用 root 或無線偵錯把它改回原本的值。
    - `proxyResidueRestore`：還原
    - `proxyResidueLater`：稍後
    - `proxyResidueFailed`：無法還原。請打開無線偵錯，或允許本 App 使用 root 權限，再試一次。（2026-12-20 實機驗收後改：原本的 Wi‑Fi 代理建議實測無效）
    - 失敗時的按鈕沿用既有的 `actionRetry`、`actionClose`。
  - **對話框行為**：`AppDialog(size: sm)`。還原進行中 `showCloseButton: false` 並搭配 `PopScope(canPop: false)`。
- [ ] **Step 4: 執行，確認通過**：再跑 `fvm flutter build apk --debug`。
- [ ] **Step 5: commit**：`feat(capture): restore a leftover system proxy on startup`

---

### Task 3: Android 擷取實作與通知

**Files:**
- Modify：
  - `lib/state/android_capture.dart`
  - `lib/state/gacha_capture.dart`
  - `lib/state/gacha_repository.dart`：只改 `start` 的呼叫，多傳 `neededPools`。
  - `test/helpers/capture_fakes.dart`
  - 31 個 ARB
- Test：`test/state/android_capture_test.dart`（新）

**Interfaces:**
- Consumes：Task 1 的 `AndroidCaptureRunner.start(notice, exec)`、`CaptureNotice.poolReadText`、`announce`。
- Produces：
  - `abstract class AndroidCapture { Future<CaptureSession> start(ShellExec exec, {required Set<String> neededPools}); }`
  - `class RunnerAndroidCapture implements AndroidCapture { RunnerAndroidCapture(Ref ref); }`
  - `final androidCaptureRunnerProvider = Provider<AndroidCaptureRunner>`：整個 App 共用一個，因為 `CaptureServicePlatform` 只能有一個 channel handler。建構時：
    - `CaptureServicePlatform()`
    - `IOClient(HttpClient())`：不跟隨系統代理，否則會被自己的代理擋下。
    - `onCancelRequested: () => ref.read(gachaRepositoryProvider.notifier).cancelCapture()`
  - `final androidCaptureProvider = Provider<AndroidCapture>((ref) => RunnerAndroidCapture(ref))`：取代目前會丟 `UnimplementedError` 的預設值。
  - `CaptureSession` 新增兩個可選欄位，電腦版維持 null：
    - `bool Function()? restorePending`
    - `Future<bool> Function()? retryRestore`

- [ ] **Step 1: 寫失敗的測試**（runner 用假的 `CaptureServicePlatform` 與假 shell）：
  - `start passes the exec and a notice in the app language`。
  - `each new needed pool updates the notification count`：
    - 標題依序是「擷取中…已取得 1/2 個卡池」、「已取得全部卡池」。
    - 同一卡池重複送出不重複計算。
  - `notification cancel cancels the update`：服務送出 `cancelRequested` 後，repository 的進度清掉。
  - `asks for notifications before starting when they are off`：
    - `areNotificationsEnabled` 為 false 時先呼叫 `requestNotificationPermission` 一次。
    - 被拒仍然開始擷取。
  - `session exposes restore pending and retry`。
  - `poolReadText names the pool in the app language`。
- [ ] **Step 2: 執行，確認失敗。**
- [ ] **Step 3: 實作**：
  - **文字取得**：依目前 App 語言取得 `AppLocalizations`。沿用專案在 widget 外取字串的既有做法；沒有的話，用 `lookupAppLocalizations` 搭配設定的語言。
  - **文案（`app_zh.arb`）**：
    - `captureNotifyChannel`：擷取
    - `captureNotifyProgress`：擷取中…已取得 {obtained}/{needed} 個卡池
    - `captureNotifyHint`：切到每個卡池後，看到「已取得」的提示再切下一個
    - `captureNotifyAllTitle`：已取得全部卡池
    - `captureNotifyAllBody`：請回到 App
    - `capturePoolRead`：已取得：{pool}，可以切下一個
    - 取消按鈕沿用 `actionCancel`。
  - **進度**：包一層 runner 回來的 `credentials` stream 計算卡池數，不另外監聽 repository。
- [ ] **Step 4: 執行，確認通過。**
- [ ] **Step 5: commit**：`feat(capture): wire the android capture runner with notification progress`

---

### Task 4: repository 的待還原流程與 C2 留下的事項

**Files:**
- Modify：
  - `lib/state/update_progress.dart`
  - `lib/state/gacha_repository.dart`
  - `lib/services/android/log_access_resolver.dart`
- Test：
  - `test/state/gacha_repository_android_test.dart`
  - `test/services/android/log_access_resolver_test.dart`

**Interfaces:**
- Produces：
  - `WaitingForCapture` 新增 `restorePending`、`restoreRetrying`、`restoreRetryFailed`，型別都是 bool，預設 false。
  - `GachaRepository.retryRestore() → Future<void>`。
  - 移除 `LogAccessUnavailable.wirelessPortNotFound`。

- [ ] **Step 1: 寫失敗的測試**：
  - **待還原**：
    - `restore pending keeps the shell and shows the retry state`：
      - `session.stop()` 後 `restorePending()` 為 true。
      - 進度是 `WaitingForCapture(restorePending: true)`，`ready.release()` 還沒呼叫。
    - `retry restore twice runs one attempt`：連按兩次只呼叫一次 `session.retryRestore`，進行中 `restoreRetrying: true`。
    - `failed retry shows the failure and keeps waiting`。
    - `successful retry releases the shell and fetches`：順序是 stop → retryRestore 成功 → release → 抓紀錄。
    - `cancel is ignored while restore is pending`。
  - **判斷讀取方式出錯**：`resolver error saves round one first on android`。電腦版不受影響，由既有測試鎖住。
  - **取消後的無線偵錯提示**：`cancel with round one shows the wireless left on hint once release reports it`。
    - 背景 release 回報 `leftOn` 時，若進度仍是這次的 `UpdateCompleted`，就換成 `wirelessDebuggingLeftOn: true`。
  - **連接埠**：resolver 測試 `no connect port is a connect failure`。
    - 原本回 `wirelessPortNotFound` 的情況改回 `adbConnectFailed`，和原神版相同。
    - 刪掉 C2 為 `wirelessPortNotFound` 寫的測試。
- [ ] **Step 2: 執行，確認失敗。**
- [ ] **Step 3: 實作**：
  - **待還原**：
    - 只在 Android：`session.stop()` 之後若 `restorePending?.call() == true`，就延後 release、送出待還原狀態，等 `retryRestore` 成功。
    - 待還原時 `cancelCapture`、`finishCapture` 不作用。
  - **判斷讀取方式出錯**：先存第一輪的處理用 `isAndroidProvider` 限定，不放寬電腦版的 catch。
- [ ] **Step 4: 執行，確認通過**：`test/state/`、`test/services/android/` 全綠，電腦版測試未修改。
- [ ] **Step 5: commit**：`feat(capture): keep the shell until a pending proxy restore succeeds`

---

### Task 5: Android 等待畫面（移植原神版 `AndroidLogWaitBody`）

**Files:**
- Create：
  - `lib/widgets/android_log_wait_body.dart`
  - `lib/widgets/capture_pool_checklist.dart`：從 `update_progress_dialog.dart` 抽出的卡池清單與首演劇目說明。
- Modify：
  - `lib/widgets/update_progress_dialog.dart`
  - 31 個 ARB
- Test：
  - `test/widgets/android_log_wait_test.dart`（新）
  - `test/widgets/update_progress_dialog_test.dart`：只新增，不改既有案例。

範本：原神版
- `lib/widgets/android_log_wait_body.dart`
- `lib/widgets/update_progress_dialog.dart` 的 `_Body`、`_Title`、`_actions`、完成畫面
- `test/widgets/android_log_wait_test.dart`

**和原神版不同的地方**（使用者以 mockup 確認）：
- **等待中**，依序顯示：
  1. 進度條。
  2. `progressOpenGameHintAndroid`。
  3. 灰字 `progressCaptureNormalPageNote`。
  4. `CapturePoolChecklist`（含首演劇目說明）。
  5. 連線中斷警告。
  6. 「開啟白銀之城」按鈕。
- **動作列**：維持本專案的「取消」＋「完成，開始抓取」，不改成原神版只有取消。
- **擋住時**：沒有手動輸入連結。
- **待還原**：
  - 標題 `progressRestorePendingTitle`，紅色警告 icon。
  - 內文 `progressRestorePendingBody`。
  - 失敗時多一行 `progressRestoreRetryFailed`。
  - 動作列只有 `progressRestoreRetry`，進行中 disabled。
- **Google Play 網址**：`https://play.google.com/store/apps/details?id=$silverPalaceGooglePlayPackage`。

**文案（`app_zh.arb`）**：

| key | 內容 |
| --- | --- |
| `progressCheckingLogAccess` | 正在準備擷取... |
| `progressLogUnavailableTitle` | 無法自動擷取 |
| `progressOpenGameHintAndroid` | 請開啟白銀之城的破幕紀錄，依序切換「破幕類型」下拉選單的每個卡池。切到每個卡池後，看到「已取得」的提示或手機震動一下，再切下一個。 |
| `progressCaptureNormalPageNote` | 遊戲裡會顯示「網頁無法使用」，這是正常的。擷取完成前請不要關閉本 App 的通知。 |
| `progressCredentialReady` | 已取得卡池的連結，準備抓取紀錄... |
| `progressLogConnectionLost` | 與無線偵錯的連線中斷，正在重新連線...如果一直無法恢復，請確認 Wi‑Fi 是否連線。 |
| `progressWirelessLeftOnHint` | 無線偵錯仍是開啟的，可以到系統設定自行關閉。 |
| `progressRestorePendingTitle` | 手機的代理設定還沒還原 |
| `progressRestorePendingBody` | 擷取已經結束，但沒能把手機的代理設定改回原本的值。目前網路仍經過本 App 轉送，其他 App 還能上網，但本 App 被關掉後可能會連不上。\n\n請確認無線偵錯仍然開著（或 root 授權仍有效），再按「重試還原」。 |
| `progressRestoreRetry` | 重試還原 |
| `progressRestoreRetryFailed` | 還是無法還原。請確認無線偵錯仍然開著（或 root 授權仍有效）後再試一次，或按「關閉」。（2026-12-20 實機驗收後補上 root，和內文一致） |
| `logUnavailableNotPaired` | 尚未設定自動擷取。設定一次之後，每次更新都會自動擷取。 |
| `logUnavailableNoWifi` | 無線偵錯只能在連上 Wi‑Fi 時使用。連上 Wi‑Fi 後就會自動繼續。 |
| `logUnavailableAdbFailed` | 連不上無線偵錯。可能是配對已失效，請重新配對。 |
| `logUnavailableWirelessOff` | 你的裝置不允許本 App 自動開啟無線偵錯。請在無線偵錯頁打開開關，再回到本 App，就會自動繼續。 |
| `logUnavailableNetworkNotAllowed` | 照原神版原文 |
| `logUnavailableUnsupported` | 這台裝置無法自動擷取破幕紀錄（需要 Android 11 以上，或已 root）。請在電腦版擷取後，透過雲端同步在手機上查看。 |
| `logUnavailableGameNotInstalled` | 這台裝置上找不到白銀之城，裝好後回到這裡會自動重新偵測。 |
| `logRootDeniedHint` | 偵測到 root，但本 App 沒有取得 root 授權。如果要用 root 擷取，請到 root 工具（例如 Magisk 的「超級使用者」）允許本 App，回到本 App 就會自動重試。 |
| `logSamsungAutoBlockerHint` | 照原神版原文 |
| `actionOpenGame` | 開啟白銀之城 |
| `actionRedetectGame` | 重新偵測 |
| `actionRepair` | 重新配對 |
| `actionSetupLogAccess` | 設定自動擷取 |

- **標題**：Android 等待中用既有的 `progressWaiting`（等待擷取...），不新增原神版的 `progressWaitingLog`。

- [ ] **Step 1: 寫失敗的測試**：
  - **從原神版移植**（名稱照搬，拿掉手動輸入的斷言）：
    - `checking log access offers only cancel`：本專案的完成按鈕維持 disabled。
    - `open game hidden until the game is known`、`game not installed offers check again and the store`、`unsupported explains the requirement`。
    - `desktop wait is unchanged`、`credential ready asks to return to the app`。
    - `root denial explains how to allow it`、`no root denial hint otherwise`、`connection lost shows the warning`。
    - `unavailable ${reason} shows reason without progress bar`、`${reason} ends the update and opens the setup page`。
    - `wireless debugging off offers to open it`、`network not allowed: resume retries only once allowed`。
    - `no wifi retries as soon as wifi connects without a resume`、`resuming the app retries when unavailable`。
    - 版面：`$label fits a landscape phone without overflow`、`long english ${reason} wraps on a narrow phone`。
    - 三星提示：`samsung ${reason} sees the auto blocker hint`、`samsung ${reason} fits a landscape phone without overflow`。
    - 捲軸：`samsung networkNotAllowed in ${locale} shows a scrollbar in landscape`、`portrait phone in ${locale} fits without scrolling, so no scrollbar thumb`。
    - `samsung does not see the auto blocker hint on ${reason}`、`other vendors do not see the auto blocker hint`。
    - `completed shows wireless left on hint`。
  - **本專案特有**：
    - `android wait shows the pool checklist, hints and open game`。
    - `restore pending shows only the retry action`、`retrying disables the retry action`、`failed retry shows the hint`。
    - 版面：待還原與等待中在 360×640、873×393、1280×800 不溢出。
- [ ] **Step 2: 執行，確認失敗。**
- [ ] **Step 3: 照範本實作**：
  - 對話框外殼照原神版：Android 用 `Scrollbar(thumbVisibility: true)` 包 `SingleChildScrollView`。
  - 電腦版的 `WaitingForCapture` 內容改用 `CapturePoolChecklist`，畫面不變。
- [ ] **Step 4: 執行，確認通過**：`test/widgets/` 全綠，既有電腦版案例未修改。
- [ ] **Step 5: commit**：`feat(capture): show the android capture wait screen`

---

### Task 6: 入口、引導頁、設定頁與移除暫時程式

**Files:**
- Modify：
  - `lib/widgets/start_gacha_update.dart`
  - `lib/pages/log_access_setup_page.dart`
  - `lib/widgets/cards/log_access_section.dart`
  - `lib/pages/settings_page.dart`
  - 31 個 ARB
- Delete：
  - `lib/widgets/dialogs/android_update_unavailable_dialog.dart` 與 `androidUpdateUnavailableTitle`、`androidUpdateUnavailableBody` 兩個 key。
  - `lib/pages/debug_capture_check_page.dart` 與設定頁的 `C1_CAPTURE_CHECK` 入口。
  - `lib/state/feature_gates.dart` 與 `test/state/feature_gates_test.dart`。
- Test：
  - `test/widgets/start_gacha_update_test.dart`
  - `test/pages/app_shell_test.dart`
  - `test/pages/log_access_setup_page_test.dart`
  - `test/pages/settings_page_log_access_test.dart`

範本：原神版
- `log_access_setup_page.dart` 的 `_finish`
- `log_access_section.dart` 的 `_openSetup`、`_unpair`
- 原神版的測試 `done pops and starts an update after pairing`、`keeps wireless debugging on when it was on before setup`、`unpair waits for a pending android teardown`、`setup waits for a pending android teardown`

- [ ] **Step 1: 寫失敗的測試**：
  - **更新入口**：
    - `Android: startGachaUpdate starts an update`，取代原本 'shows the unavailable dialog' 的三個 Android 測試。
    - `recapture: true` 在 Android 走 `forceRecaptureAndUpdate`，和電腦版相同。
    - `app_shell_test` 的 'android update button explains that mobile fetch is unavailable' 改成 `android update button starts an update`。
    - 這幾個是 Android 案例，不是電腦版測試，可以改。
  - **引導頁與設定頁**：照原神版移植上面四個範本測試。
  - **設定頁**：
    - `android shows the capture section without a feature gate`。
    - `section title and method row use the capture wording`。
- [ ] **Step 2: 執行，確認失敗。**
- [ ] **Step 3: 實作**：
  - **入口**：`startGachaUpdate` 在 Android 和電腦版走同一條路，只保留 `ui.update` log。
  - **引導頁**：`_finish` 照原神版，`repo.update(afterPairing: !wirelessWasOnAtStart)`。
  - **設定頁**：`_openSetup` 與 `_unpair` 先 `await repo.waitAndroidTeardown()`。
  - **文案（`app_zh.arb`）**：
    - `setupTitle`：自動擷取
    - `settingsLogAccess`：自動擷取
    - `settingsLogAccessMethod`：擷取方式
    - `setupWhyBody`：本 App 會透過系統內建的「無線偵錯」，讀取遊戲破幕紀錄頁上顯示的網址，用來取得你的紀錄。
    - `setupWhatBody`：・擷取時暫時設定手機的代理，只擋下破幕紀錄頁的連線，其他連線照常轉送、不解密\n・擷取結束立刻還原代理並中斷連線；無線偵錯若是本 App 打開的，會一併關閉\n・授權自己開關無線偵錯，之後不用再設定\n・可以隨時在設定頁解除
    - 頁面與區塊 dartdoc 裡的「讀取遊戲 log 檔」一併改掉。
- [ ] **Step 4: 執行，確認通過。** 收尾時用寬鬆 grep 確認 `lib/`、`test/` 沒有殘留：
  - `鳴潮`：`gameNameWuwa` 是姊妹 App 名稱，除外。
  - `喚取`、`log 檔`、`androidUpdateUnavailable`、`C1_CAPTURE_CHECK`、`androidLogAccessEnabledProvider`、`wirelessPortNotFound`。
- [ ] **Step 5: commit**：`feat(capture): start android updates with capture and drop the temporary entry points`

---

### Task 7: 實機驗收（和使用者一起）

不寫程式。debug 版裝到手機 `SBAIOC583904X7L`，照規格〈十六〉逐項帶使用者測。每個動作前都要先問：裝 App、啟動、改設定、強制停止、開模擬器。

1. **無線偵錯路徑**：
   - 先在設定頁解除配對，從頭走配對引導，再更新資料，在遊戲把卡池切一輪。
   - 確認：
     - 每個卡池都有 Toast 與震動。記下從「網頁無法使用」出現到 Toast 跳出的時間，回填遊戲內提示是否需要改。
     - 通知的計數正確。
     - 紀錄與電腦版擷取的一致。
2. **長時間停留**：在遊戲大廳停留超過 3 分鐘再開破幕紀錄，擷取不中斷。
3. **還原**：擷取中分別完成、取消（等待畫面、通知各一次）、強制停止 App，`settings get global http_proxy` 都立刻回到原值。
4. **代理殘留**：擷取中重開機，打開 App 後依權限直接還原，或出現「還原」對話框。
5. **待還原**：擷取中關閉無線偵錯再按完成，出現待還原畫面；重新打開無線偵錯後「重試還原」成功。
6. **root**：模擬器 `wuwa_api33`（Magisk）走一次流程 1。開模擬器前先問。
7. **遊戲模式**：記錄遊戲模式或勿擾模式下 Toast 與震動是否出現，結果寫回規格〈三〉。
8. **電腦版回歸**：Windows 擷取一次。

每項結果與發現寫回規格〈三〉，新增「C3 實機驗收」小節；不通過的項目開修正 task。

---

## 「帶到 C3 的事項」對應

| C2 計畫的事項 | 本計畫 |
| --- | --- |
| 1. 全 App 共用一個 runner、接上 `onCancelRequested`、待還原時重新掛上 `onServiceStopped` | Task 1、3 |
| 2. 等待畫面撐住最壞約 150 秒的還原；待還原時不 release | Task 4、5 |
| 3. 兌換用 `IOClient` | Task 3 |
| 4. `CaptureService` 留在主程序 | 不改（manifest 維持沒有 `android:process`） |
| 5. 通知即時顯示卡池數；卡池不存在時按完成；提醒每個卡池停到取得 | Task 3、5（改成 Toast＋震動，使用者決定） |
| 6. 通知權限 | Task 3 |
| 7. `_readStrict` 保守處理 | 不改 |
| 8. `androidCaptureProvider` 實作、`startGachaUpdate`、`update(afterPairing:)`、`waitAndroidTeardown()`、`installedGames`／`launchGame` 實機確認 | Task 3、6、7 |
| 9. `stop` 在沒人訂閱時也要能完成 | Task 3（`RunnerAndroidCapture` 包裝的 stream 不得依賴訂閱） |
| 9. 判斷讀取方式出錯時存第一輪 | Task 4 |
| 9. 取消後的無線偵錯提示 | Task 4 |
| 9. runner 的 `exec` 在建構時固定 | Task 1 |
| 10. `docs/Android移植筆記.md` | C4 |
| 規格〈九〉保底二：啟動清殘留 | Task 2 |
| C2 自訂的 `wirelessPortNotFound` | Task 4 移除，改回原神版的「連不上」（使用者 2026-12-19 確認） |

## 和原神版不同的地方（需回報使用者）

- **卡池打勾、「完成，開始抓取」**：本專案電腦版既有，Android 沿用。
- **遊戲內提示**：讀到網址時跳 Toast 並震動，原神版沒有（使用者決定）。
- **代理還沒還原的畫面、啟動時的「還原」對話框**：原神版不改代理，所以沒有。
- **擷取通知**：原神版讀 logcat 不需要前景服務，所以沒有。
- **`progressCredentialReady` 的文案**：改成「準備抓取紀錄...」。姊妹專案的同一句由使用者另外決定是否修改。
