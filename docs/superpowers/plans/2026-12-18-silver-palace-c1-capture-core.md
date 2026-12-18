# 子專案 C 階段 1：Android 擷取核心元件與實機驗證 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 做出 Android 擷取的核心元件（抽卡網域判斷、本機轉送代理、錯誤頁網址讀取、兌換、系統代理控制與看門狗、`specialUse` 前景服務、擷取執行器），並用偵錯版暫時入口在實機驗證規格〈十七〉的三件事。

**Architecture:** 元件都放在 `lib/services/android/capture/`，彼此只透過本計畫 Interfaces 區塊列出的簽名相接；shell 一律抽象成 `ShellExec`（無線偵錯的 `AdbShellClient.exec` 與 root 的 `RootShell.exec` 都符合）。`AndroidCaptureRunner` 把它們串成一個 `CaptureSession`（沿用 `lib/state/gacha_capture.dart`），階段 3 再包成 `GachaCapture` 接進 `GachaRepository`。本階段不改 `GachaRepository`、等待畫面、設定頁與 ARB；實機驗證用 `--dart-define=C1_CAPTURE_CHECK=true` 才出現的暫時頁面，階段 3 移除。

**Tech Stack:** Flutter（FVM）／Dart（`dart:io` socket、`http`、`xml`）、Kotlin 前景服務與 MethodChannel、Riverpod（僅暫時頁面）。

**Spec:** `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`

**C 的階段劃分**（每階段落地後才寫下一份計畫，沿用 A 的慣例）：

| 階段 | 內容 |
| --- | --- |
| **C1（本計畫）** | 核心元件、前景服務、實機驗證〈十七〉 |
| C2 | 讀取方式：救回 `log_access_resolver`、移除 `legacyDirect`、救回等待畫面的讀取方式狀態與 `retryLogAccess` |
| C3 | 串接：Android `GachaCapture`、啟動清殘留與「還原」對話框、通知進度、配對引導頁與設定頁文案、不支援對話框、ARB、移除 C1 暫時入口與 feature gate |
| C4 | 文件與驗收：調查文件、移植筆記、README ×4、隱私權政策、Play 申報說明、〈十六〉實機驗收 |

## Global Constraints

- **分支**：`silver-palace-c-android-capture`（規格已 commit `d0bd958`）。不 push。
- **每個 commit 前**：`fvm dart format lib/ test/`（不要對 `.` 跑）→ `fvm flutter analyze` 輸出 `No issues found!` → `fvm flutter test` 輸出 `All tests passed!`。`log_service_test` 的 "clearAll deletes all .log files and reopens sink" 已知偶發失敗，重跑到全綠。不用 `--no-verify`。
- **commit message**：英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- **反目標【規格〈二〉】**：不解密任何連線；不改動、不重簽 redirect 網址；擷取結束後代理一定還原；不改變 Windows 版行為。
- **抽卡網域【規格〈七〉】**：`*-gacha.silverpalacegame.com`，不分大小寫，前綴非空且不含 `.`（同 Rust `is_gacha_host`）。redirect 路徑 `/gacha/redirect`。
- **套件名**：本 App `tw.reh.silverpalace.gacha`；遊戲以 `com.elementagames.silverpalace` 開頭（已知 `com.elementagames.silverpalace.google`）。
- **隱私【規格〈七〉〈十〉〈十一〉】**：log 不記 ticket、sign、token、role_id 原文（網址經 `sanitizeUrl`、UID 經 `sanitizeUid`）；不記畫面文字；代理不記其他 App 連了哪些網域。測試資料用假 UID `123456789` 與假 ticket。
- **log**：訊息英文；例外寫 `warning('...', e, st)`。Logger：`capture.android`、`capture.proxy`、`capture.monitor`、`capture.redeem`、`capture.system_proxy`。
- **CLAUDE.md**：每個宣告一行 `///` dartdoc（Kotlin 用 KDoc 慣例同既有檔案）；Dialog 用 `AppDialog`；註解與 dartdoc 用中文全形標點。
- **暫時入口**：只在 `const bool.fromEnvironment('C1_CAPTURE_CHECK')` 為 true 時出現，文字可用英文、不進 ARB；階段 3 刪除。
- **實機操作**：任何點按、改手機設定（含 ADB 改代理）、啟動 App，每次先問使用者。測完確認 `settings get global http_proxy` 回到原值。

## Review Focus

1. **代理收到不完整或超大的請求標頭**（連線中途斷掉、標頭超過 64 KiB、沒有 `\r\n\r\n`）：期望只關掉那條連線、代理繼續服務其他連線。由 Task 2 的 `oversized header closes only that connection` 測試鎖住。
2. **系統代理原值含 shell 特殊字元**（例如玩家設了奇怪的值、或值被竄改成 `1.2.3.4:80; rm -rf /`）：期望不把它拼進指令，改為還原成「無代理」並記 warning。由 Task 5 的 `unsafe original value restores to cleared` 測試鎖住。
3. **啟動途中某一步失敗**（服務起不來、`settings put` 失敗）：期望已完成的步驟反向撤銷，代理不會留在我們的連接埠。由 Task 7 的 `start failure after proxy set restores it` 測試鎖住。
4. **同一個錯誤頁被連續讀到、或網址的 ticket 是空的**：期望同一 ticket 只兌換一次、空 ticket 不兌換。由 Task 7 的 `same ticket is redeemed once` 與 `empty ticket is not redeemed` 測試鎖住。
5. **前景服務被系統或使用者停止**（`serviceStopped`）：期望 `CaptureSession.credentials` 送出 `CaptureFailure(interrupted)`，之後呼叫 `stop()` 仍會還原代理。由 Task 7 的 `service stopped emits interrupted` 測試鎖住。

---

## 檔案結構

| 檔案 | 責任 |
| --- | --- |
| `lib/services/gacha_host.dart`（新） | `isGachaHost`、`isGachaRedirectUri`（平台無關） |
| `lib/services/android/capture/shell_exec.dart`（新） | `typedef ShellExec`、`shellText` |
| `lib/services/android/capture/capture_proxy.dart`（新） | 本機轉送代理 |
| `lib/services/android/capture/error_page_reader.dart`（新） | 監看指令、從 dump 取 redirect 網址 |
| `lib/services/android/capture/redirect_redeemer.dart`（新） | 原樣兌換 redirect 網址 |
| `lib/services/android/capture/system_proxy.dart`（新） | `settings` 指令、看門狗指令、`SystemProxyController` |
| `lib/services/android/capture/capture_service_platform.dart`（新） | Kotlin 擷取前景服務的 Dart 包裝 |
| `lib/services/android/capture/android_capture_runner.dart`（新） | 串起上面全部，產生 `CaptureSession` |
| `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureService.kt`（新） | `specialUse` 前景服務、通知、保底還原 |
| `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureChannel.kt`（新） | channel `tw.reh.silverpalace.gacha/capture` |
| `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/MainActivity.kt` | 註冊 `CaptureChannel` |
| `android/app/src/main/AndroidManifest.xml` | 權限、服務、`PROPERTY_SPECIAL_USE_FGS_SUBTYPE` |
| `lib/pages/debug_capture_check_page.dart`（新，暫時） | 實機驗證頁 |
| `lib/pages/settings_page.dart` | 暫時入口（僅 `C1_CAPTURE_CHECK`） |
| `pubspec.yaml` | `xml: ^7.0.1` 改為直接依賴 |

---

### Task 1: 抽卡網域判斷

**Files:**
- Create: `lib/services/gacha_host.dart`
- Test: `test/services/gacha_host_test.dart`

**Interfaces:**
- Produces:
  - `bool isGachaHost(String host)`：規則同 Rust `rust/src/mitm.rs` 的 `is_gacha_host`。
  - `bool isGachaRedirectUri(Uri uri)`：`scheme == 'https'`、`isGachaHost(uri.host)`、`uri.path == '/gacha/redirect'`。

- [ ] **Step 1: 寫失敗的測試**（測資照搬 Rust 測試）

```dart
test('gacha host matches region subdomains', () {
  for (final h in ['pd-release-asia-gacha.silverpalacegame.com', 'PD-Release-Asia-Gacha.SilverPalaceGame.com']) {
    expect(isGachaHost(h), isTrue, reason: h);
  }
});
test('gacha host rejects spoofs', () {
  for (final h in [
    'evil-gacha.silverpalacegame.com.attacker',
    'x-gacha.silverpalacegame.comevil.com',
    'gacha.silverpalacegame.com',
    '-gacha.silverpalacegame.com',
    'a.b-gacha.silverpalacegame.com',
    'silverpalacegame.com',
    'www.google.com',
  ]) {
    expect(isGachaHost(h), isFalse, reason: h);
  }
});
test('redirect uri requires https, gacha host and exact path', () {
  expect(isGachaRedirectUri(Uri.parse('https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?pool_id=1001')), isTrue);
  expect(isGachaRedirectUri(Uri.parse('http://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect')), isFalse);
  expect(isGachaRedirectUri(Uri.parse('https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirectx')), isFalse);
  expect(isGachaRedirectUri(Uri.parse('https://evil.example/gacha/redirect')), isFalse);
});
```

- [ ] **Step 2:** `fvm flutter test test/services/gacha_host_test.dart`，Expected: 編譯失敗（`isGachaHost` 未定義）。
- [ ] **Step 3:** 實作兩個函式；後綴常數 `-gacha.silverpalacegame.com`。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS。
- [ ] **Step 5:** commit `feat(capture): add gacha host matcher for Android capture`。

---

### Task 2: 本機轉送代理

**Files:**
- Create: `lib/services/android/capture/capture_proxy.dart`
- Test: `test/services/android/capture/capture_proxy_test.dart`

**Interfaces:**
- Consumes: `isGachaHost`（Task 1）。
- Produces:
  - `typedef UpstreamConnector = Future<Socket> Function(String host, int port);`
  - `class CaptureProxy`：
    - `static Future<CaptureProxy> start({UpstreamConnector? connect, Duration upstreamTimeout = const Duration(seconds: 10)})`：綁 `InternetAddress.loopbackIPv4`、連接埠 0。`connect` 預設 `Socket.connect(host, port, timeout: upstreamTimeout)`。
    - `int get port`
    - `int get blockedCount`：擋下抽卡網域 `CONNECT` 的次數。
    - `Future<void> close()`：停止接受新連線並關閉所有進行中的連線。

行為（規格〈七〉）：讀到 `\r\n\r\n` 為止（上限 64 KiB，超過或連線先斷就只關這條）。`CONNECT host:port` 且 `isGachaHost(host)` → 回 `HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n` 並關閉、`blockedCount++`、log `info('blocked gacha CONNECT count=$blockedCount')`（不記 host 以外的東西，也不記其他網域）。其他 `CONNECT` → 連上游成功後回 `HTTP/1.1 200 Connection Established\r\n\r\n`，把標頭之後已讀到的位元組先送上游，再雙向轉送。一般 HTTP（請求行是絕對網址）→ 依 `Host` 標頭（沒有時用網址的 host，預設埠 80）連上游，把請求行的絕對網址改成 path＋query 後轉送整段標頭與後續位元組，再雙向轉送。上游連不上 → 回 `502` 並關閉、log warning（不帶 host）。

- [ ] **Step 1: 寫失敗的測試**。測試用 `connect` 注入：把任何 host 導向測試內開的 loopback `ServerSocket`（記下收到的 host 與內容）。測試名稱與斷言：
  - `connect to gacha host is refused with 502`：送 `CONNECT pd-release-asia-gacha.silverpalacegame.com:443 HTTP/1.1\r\nHost: x\r\n\r\n`，回應以 `HTTP/1.1 502` 開頭、連線關閉、`blockedCount == 1`、注入的 `connect` 沒被呼叫。
  - `connect to other host is tunnelled`：`CONNECT login.example.com:443`，回應 `HTTP/1.1 200 Connection Established\r\n\r\n`，之後雙向送出的位元組原樣到達對方；`connect` 收到 `('login.example.com', 443)`。
  - `spoofed gacha host is tunnelled`：`CONNECT evil-gacha.silverpalacegame.com.attacker:443` 走轉送、`blockedCount == 0`。
  - `plain http request is rewritten to origin form`：送 `GET http://example.com/a?b=1 HTTP/1.1\r\nHost: example.com\r\n\r\n`，上游收到的第一行是 `GET /a?b=1 HTTP/1.1`、`connect` 收到 `('example.com', 80)`。
  - `oversized header closes only that connection`：一條連線送 70 KiB 不含 `\r\n\r\n` 的資料後被關閉；之後另一條正常 `CONNECT` 仍成功。
  - `upstream failure returns 502`：`connect` 丟 `SocketException`，回應以 `HTTP/1.1 502` 開頭。
  - `close stops accepting and drops tunnels`：`close()` 後新連線被拒、既有隧道被關閉。
- [ ] **Step 2:** `fvm flutter test test/services/android/capture/capture_proxy_test.dart`，Expected: 編譯失敗。
- [ ] **Step 3:** 實作 `CaptureProxy`（`ServerSocket.bind`、每條連線一個 handler；連線錯誤一律只關該連線並 `warning`）。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS。
- [ ] **Step 5:** commit `feat(capture): add local tunnelling proxy that refuses the gacha host`。

---

### Task 3: 錯誤頁網址讀取

**Files:**
- Modify: `pubspec.yaml`（`xml: ^7.0.1` 加進 `dependencies`，`pubspec.lock` 隨 `fvm flutter pub get` 更新為 direct）
- Create: `lib/services/android/capture/shell_exec.dart`、`lib/services/android/capture/error_page_reader.dart`
- Test: `test/services/android/capture/error_page_reader_test.dart`

**Interfaces:**
- Consumes: `isGachaRedirectUri`（Task 1）。
- Produces（`shell_exec.dart`）：
  - `typedef ShellExec = Future<Uint8List> Function(String command);`
  - `String shellText(Uint8List bytes)`：`utf8.decode(bytes, allowMalformed: true)`。
- Produces（`error_page_reader.dart`）：
  - `const gamePackagePrefix = 'com.elementagames.silverpalace';`
  - `const dumpPath = '/data/local/tmp/sp_capture.xml';`
  - `const monitorCommand`：遊戲在前景時才 dump 並印出 XML，否則沒有輸出（規格〈十〉）。內容固定為：

    ```
    dumpsys activity activities | grep -m1 -E 'topResumedActivity|mResumedActivity' | grep -q com.elementagames.silverpalace && uiautomator dump /data/local/tmp/sp_capture.xml >/dev/null && cat /data/local/tmp/sp_capture.xml
    ```
  - `List<String> redirectUrlsFromDump(String xml)`：解析失敗回空清單；從每個 `node` 的 `text`、`content-desc` 屬性用 `https://[^\s"'<>]+` 找網址，先還原錯誤頁的實體顯示（`®`→`&reg`、`×`→`&times`），只留 `isGachaRedirectUri` 為真者，依出現順序去重。
  - `String? ticketOf(String url)`：`Uri.parse(url).queryParameters['ticket']`；空字串照實回傳。

- [ ] **Step 1: 寫失敗的測試**。fixture 寫在測試檔內：仿實測的節點結構（`TextView` 「網頁無法使用」、「無法載入位於 」、`View` 的 text 是網址、`TextView` `net::ERR_TUNNEL_CONNECTION_FAILED`），網址用假值 `https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?inapp=1&lang=c_zhtw&packtype=release&pool_id=2001®ion=asia&role_id=123456789&ticket=faketicket0001&timeoffset=28800×tamp=1700000000&udid=0000000000000000&user_id=1&world_id=976&sign=0123456789abcdef0123456789abcdef`。
  - `extracts redirect url and restores entities`：結果一筆，`Uri.parse(it).queryParameters` 含 `region == 'asia'`、`timestamp == '1700000000'`、`pool_id == '2001'`。
  - `ignores non gacha urls`：只有 `https://example.com/x` 時回空。
  - `ignores spoofed hosts and wrong paths`：`https://evil-gacha.silverpalacegame.com.attacker/gacha/redirect?...` 與 `https://pd-release-asia-gacha.silverpalacegame.com/gacha/other?...` 都不算。
  - `deduplicates the same url across nodes`：`text` 與 `content-desc` 同網址只回一筆。
  - `malformed xml returns empty`：`'<hierarchy><node'` 回空、不丟例外。
  - `empty dump returns empty`：`''` 回空。
  - `ticketOf returns empty string for blank ticket`：`...&ticket=&...` 回 `''`；沒有 `ticket` 參數回 `null`。
- [ ] **Step 2:** `fvm flutter test test/services/android/capture/error_page_reader_test.dart`，Expected: 編譯失敗。
- [ ] **Step 3:** 實作（`package:xml` 的 `XmlDocument.parse`，`XmlException` 回空）。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS。
- [ ] **Step 5:** commit `feat(capture): read gacha redirect urls from the WebView error page dump`。

---

### Task 4: 兌換 redirect 網址

**Files:**
- Create: `lib/services/android/capture/redirect_redeemer.dart`
- Test: `test/services/android/capture/redirect_redeemer_test.dart`

**Interfaces:**
- Consumes: `GachaCredential.fromRedirect({required String url, required String html, required DateTime capturedAt})`（既有）、`sanitizeUrl`（既有）。
- Produces:
  - `sealed class RedeemResult`；`final class Redeemed extends RedeemResult { final GachaCredential credential; }`；`final class RedeemRejected extends RedeemResult { final int status; final String? resultCode; }`；`final class RedeemFailed extends RedeemResult { final Object error; }`。
  - `Future<RedeemResult> redeemRedirect(http.Client client, String url, {required DateTime capturedAt})`：建 `http.Request('GET', Uri.parse(url))..followRedirects = false`，`client.send`，不改網址。200 → `fromRedirect` 成功為 `Redeemed`，回 null 為 `RedeemRejected(200, null)`。3xx → 從 `location`（相對於請求網址解析）取 `result` 為 `RedeemRejected(status, result)`。其他狀態 → `RedeemRejected(status, null)`。`http.ClientException`／`SocketException`／逾時（15 秒）→ `RedeemFailed`。log（`capture.redeem`）只記 status、`result`、`pool_id`，網址經 `sanitizeUrl`。

- [ ] **Step 1: 寫失敗的測試**（`MockClient.streaming` 或 `MockClient`，HTML 用 `<script>window.GACHA_ACCESS_TOKEN = "fake-token-0123456789012345678901234567890";window.GACHA_LIST_URL = "/server/index.php/gacha/get_list";</script>`，網址同 Task 3 的假網址但已還原實體）：
  - `200 with token yields credential`：`Redeemed`，`credential.poolId == '2001'`、`credential.accessToken` 等於假 token、`credential.roleId == '123456789'`。
  - `request url is sent unchanged and redirects are not followed`：MockClient 收到的 `request.url.toString()` 與輸入完全相同，`request.followRedirects == false`。
  - `200 with empty token is rejected`：`window.GACHA_ACCESS_TOKEN = ""` → `RedeemRejected(status: 200, resultCode: null)`。
  - `302 exposes result code`：`location: /c_zhtw/gacha?lang=c_zhtw&result=invalid_ticket&t=1` → `RedeemRejected(status: 302, resultCode: 'invalid_ticket')`。
  - `network error is failed`：handler 丟 `http.ClientException('x')` → `RedeemFailed`。
- [ ] **Step 2:** `fvm flutter test test/services/android/capture/redirect_redeemer_test.dart`，Expected: 編譯失敗。
- [ ] **Step 3:** 實作。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS。
- [ ] **Step 5:** commit `feat(capture): redeem gacha redirect urls without following redirects`。

---

### Task 5: 系統代理控制與看門狗

**Files:**
- Create: `lib/services/android/capture/system_proxy.dart`
- Test: `test/services/android/capture/system_proxy_test.dart`

**Interfaces:**
- Consumes: `ShellExec`、`shellText`（Task 3）。
- Produces:
  - `const getProxyCommand = 'settings get global http_proxy';`
  - `String? parseProxyValue(String output)`：trim 後 `''`、`'null'`、`':0'` 都回 `null`；其他原樣回傳。
  - `bool isSafeProxyValue(String value)`：符合 `^[A-Za-z0-9.\-\[\]:]{1,255}$`。
  - `String setProxyCommand(int port)` → `settings put global http_proxy 127.0.0.1:$port`
  - `String restoreProxyCommand(String? original)`：`original == null` 或不安全 → `settings put global http_proxy :0 && settings delete global http_proxy`；否則 `settings put global http_proxy $original`。
  - `String watchdogCommand({required int port, required String appPackage, required String? original})`：產生下面的指令，`RESTORE` 換成 `restoreProxyCommand(original)`（原值已驗證只含安全字元，可直接嵌入單引號字串）：

    ```
    setsid sh -c 'while :; do p=$(settings get global http_proxy); [ "$p" = "127.0.0.1:PORT" ] || exit 0; pidof PKG >/dev/null || { RESTORE; exit 0; }; sleep 2; done' </dev/null >/dev/null 2>&1 &
    ```
  - `class SystemProxyController`：`SystemProxyController(ShellExec exec)`；`Future<String?> readCurrent()`；`Future<void> apply(int port)`（執行後再 `readCurrent`，不是 `127.0.0.1:$port` 就丟 `SystemProxyException('apply not effective')`）；`Future<void> restore(String? original)`；`Future<void> startWatchdog({required int port, required String appPackage, required String? original})`。log（`capture.system_proxy`）記原值是否為空、連接埠、還原結果，不記玩家代理的完整值（只記「有自訂值」）。
  - `class SystemProxyException implements Exception { final String message; }`

- [ ] **Step 1: 寫失敗的測試**（假 `ShellExec` 記錄指令並依指令回傳預設輸出）：
  - `parseProxyValue treats null, empty and :0 as no proxy`：`'null\n'`、`''`、`':0'` → `null`；`'10.0.0.2:8080\n'` → `'10.0.0.2:8080'`。
  - `restore of no proxy clears then deletes`：`restoreProxyCommand(null) == 'settings put global http_proxy :0 && settings delete global http_proxy'`。
  - `restore of custom proxy puts it back`：`restoreProxyCommand('10.0.0.2:8080') == 'settings put global http_proxy 10.0.0.2:8080'`。
  - `unsafe original value restores to cleared`：`restoreProxyCommand("1.2.3.4:80; rm -rf /")` 等於清除指令。
  - `watchdog command embeds port, package and restore`：`watchdogCommand(port: 41234, appPackage: 'tw.reh.silverpalace.gacha', original: null)` 等於上面範本代入後的完整字串（測試寫出完整期望字串）。
  - `apply verifies the setting took effect`：假 shell 在 `settings get` 回 `127.0.0.1:41234` → 成功；回 `null` → 丟 `SystemProxyException`。
- [ ] **Step 2:** `fvm flutter test test/services/android/capture/system_proxy_test.dart`，Expected: 編譯失敗。
- [ ] **Step 3:** 實作。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS。
- [ ] **Step 5:** commit `feat(capture): control the system proxy and start a restore watchdog via shell`。

---

### Task 6: 擷取前景服務（Kotlin）與 Dart 包裝

**Files:**
- Create: `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureService.kt`、`android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureChannel.kt`、`lib/services/android/capture/capture_service_platform.dart`
- Modify: `MainActivity.kt`（註冊、`cleanUpFlutterEngine` 時 detach）、`AndroidManifest.xml`、`test/services/android/channel_names_test.dart`（Dart 檔案清單加 `capture_service_platform.dart`、`hasLength(5)`）
- Test: `test/services/android/capture/capture_service_platform_test.dart`

**Interfaces:**
- Produces（Dart）：

  ```dart
  class CaptureServicePlatform {
    static const channelName = 'tw.reh.silverpalace.gacha/capture';
    Future<bool> start({required String channelName, required String title, required String text,
        required String cancelLabel, required int proxyPort, required String? originalProxy});
    Future<void> update({required String title, required String text});
    Future<void> stop();
    void Function()? onCancelRequested;   // Kotlin 呼叫 'cancelRequested'
    void Function()? onServiceStopped;    // Kotlin 呼叫 'serviceStopped'（被系統或使用者停止，不含 Dart 呼叫 stop）
  }
  ```
  方法失敗（`PlatformException`、`MissingPluginException`）記 warning（`capture.android`），`start` 回 false，其他吞掉。channel 參數名稱：`start` 帶 `channelName`、`title`、`text`、`cancelLabel`、`proxyPort`、`originalProxy`；`update` 帶 `title`、`text`。
- Produces（Kotlin）：
  - `CaptureService`：`foregroundServiceType="specialUse"`；`ACTION_START`（建立通知頻道 `capture`、名稱用 Dart 傳來的 `channelName`；API 34 以上 `startForeground(id, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)`，以下不帶類型）、`ACTION_UPDATE`、`ACTION_STOP`（Dart 要求停止：`stopForeground` + `stopSelf`，不通知 Dart）、`ACTION_CANCEL`（通知上的「取消」：經 channel 呼叫 `cancelRequested`）。點通知開回 `MainActivity`。
  - `onDestroy`：若不是 Dart 要求的停止，經 channel 呼叫 `serviceStopped`。不論何種停止，若 `Settings.Global` 的 `http_proxy` 仍是 `127.0.0.1:<proxyPort>` 且有 `WRITE_SECURE_SETTINGS`，就寫回 `originalProxy`（null 時先寫 `:0` 再刪除），記 `Log.i`（規格〈九〉保底一）。`onTimeout` 不需要（`specialUse` 無上限）。
  - `CaptureChannel`：處理 `start`、`update`、`stop`，並把自己的 `MethodChannel` 存進 `CaptureService.channel`（同 `AdbPairingService.channel` 的做法）。
- Manifest：`<uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE"/>`；

  ```xml
  <service android:name=".CaptureService" android:exported="false" android:foregroundServiceType="specialUse">
      <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
          android:value="Runs only after the user taps Update: forwards this device's connections through a local proxy without decrypting them, so the app can read the user's own in-game gacha history page address, then stops and restores the proxy."/>
  </service>
  ```

- [ ] **Step 1: 寫失敗的 Dart 測試**（`TestDefaultBinaryMessengerBinding` mock channel）：
  - `start sends arguments and returns true`：handler 收到 `start` 與六個參數（`originalProxy` 可為 null），回 null → `start` 回 true。
  - `start returns false on platform exception`。
  - `cancelRequested and serviceStopped invoke callbacks`：從 mock 端送這兩個方法，對應 callback 各被呼叫一次。
- [ ] **Step 2:** `fvm flutter test test/services/android/capture/capture_service_platform_test.dart test/services/android/channel_names_test.dart`，Expected: 前者編譯失敗、後者在加 Kotlin 前失敗於 `expect(dart, kotlin)`。
- [ ] **Step 3:** 實作 Dart 包裝、Kotlin 兩個類別、`MainActivity` 註冊、manifest。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS；另跑 `fvm flutter build apk --release`，Expected: `Built build\app\outputs\flutter-apk\app-release.apk`。
- [ ] **Step 5:** commit `feat(capture): add specialUse capture foreground service`。

---

### Task 7: 擷取執行器

**Files:**
- Create: `lib/services/android/capture/android_capture_runner.dart`
- Modify: `lib/services/android/adb_connection.dart`
- Test: `test/services/android/capture/android_capture_runner_test.dart`

**Interfaces:**
- Consumes: Task 2 `CaptureProxy`、Task 3 `ShellExec`／`shellText`／`monitorCommand`／`redirectUrlsFromDump`／`ticketOf`、Task 4 `redeemRedirect`／`RedeemResult`、Task 5 `SystemProxyController`、Task 6 `CaptureServicePlatform`、既有 `CaptureSession`／`CaptureFailure`／`CaptureFailureKind`（`lib/state/gacha_capture.dart`）。
- Modify: `lib/services/android/adb_connection.dart` 的私有常數 `_appPackage` 改成公開的 `appPackageName`（同檔既有用法一併改名），不要另寫一份套件名常數。
- Produces:

  ```dart
  class CaptureNotice { const CaptureNotice({required this.channelName, required this.title, required this.text, required this.cancelLabel}); final String channelName, title, text, cancelLabel; }

  class AndroidCaptureRunner {
    AndroidCaptureRunner({
      required ShellExec exec,
      required CaptureServicePlatform service,
      required http.Client httpClient,
      this.appPackage = appPackageName,
      this.pollInterval = const Duration(seconds: 1),
      Future<CaptureProxy> Function()? startProxy,   // 預設 CaptureProxy.start
      DateTime Function()? now,                       // 預設 DateTime.now().toUtc()
      this.maxShellFailures = 3,
      this.onCancelRequested,
    });
    Future<CaptureSession> start(CaptureNotice notice);
    Future<void> notify({required String title, required String text}); // 轉給 service.update
  }
  ```

  `start` 依序（規格〈五〉〈九〉）：`readCurrent` 記原值 → 啟動代理 → `service.start(...)`（回 false 丟 `CaptureFailure(startFailed)`）→ `apply(port)`（失敗丟 `CaptureFailure(proxyApply)`）→ `startWatchdog`（失敗只記 warning，不中止）→ 開始監看迴圈並回傳 `CaptureSession`。任何一步失敗都反向撤銷已完成的步驟（已設代理就 `restore`、關代理、`service.stop()`）後再丟。

  監看迴圈：每 `pollInterval`（從上一輪結束起算）執行 `monitorCommand`，`redirectUrlsFromDump` 取網址。ticket 為空 → log `warning('redirect without ticket pool_id=…')`，不兌換；已兌換過的 ticket 略過；其餘 `redeemRedirect`：`Redeemed` → `credentials` 送出；`RedeemRejected`／`RedeemFailed` → 記 log，繼續。shell 丟例外連續達 `maxShellFailures` 次 → 送 `CaptureFailure(interrupted)` 並停止監看（成功一次就歸零）。`service.onServiceStopped` → 送 `CaptureFailure(interrupted)` 並停止監看；`service.onCancelRequested` → 呼叫建構子的 `onCancelRequested`。每個 `CaptureSession` 最多送一個錯誤。

  `CaptureSession.stop`：停止監看並等目前這輪結束 → `restore(original)` → 關代理 → `service.stop()` → 關閉 stream。每步各自 try／catch 記 warning，前一步失敗不影響後一步。可重複呼叫，第二次起不做事。

- [ ] **Step 1: 寫失敗的測試**（假 `ShellExec` 依指令前綴回傳：`settings get` 回可設定的值、`monitorCommand` 依序回傳 dump 清單、`setsid` 記錄；假 `CaptureServicePlatform`（繼承並覆寫，或抽一個 test double）；`MockClient`；`fake_async` 控制時間；`startProxy` 注入綁定在 0 埠的真 `CaptureProxy` 或假物件）：
  - `start sets proxy, starts watchdog and service in order`：指令順序含 `settings get global http_proxy` → `settings put global http_proxy 127.0.0.1:<port>` → `setsid sh -c '…'`；`service.start` 收到 `proxyPort` 與 `originalProxy`。
  - `redeemed redirect is emitted as credential`：dump 含一個有效網址、MockClient 回帶 token 的 HTML → `credentials` 送出一筆 `poolId == '2001'`。
  - `same ticket is redeemed once`：連續三輪 dump 都是同一網址 → MockClient 只被呼叫一次。
  - `empty ticket is not redeemed`：網址 `ticket=` → MockClient 沒被呼叫。
  - `rejected redeem keeps monitoring`：第一個網址 302 `invalid_ticket`，下一輪換新 ticket 的網址成功 → 最後送出一筆憑證、沒有錯誤。
  - `start failure after proxy set restores it`：`service.start` 成功、`settings get`（apply 驗證）回 `null` → `start` 丟 `CaptureFailure(proxyApply)`，且之後執行過 `restoreProxyCommand(original)`、`service.stop()` 被呼叫。
  - `service start failure undoes proxy`：`service.start` 回 false → 丟 `CaptureFailure(startFailed)`，沒有執行任何 `settings put`。
  - `service stopped emits interrupted`：觸發 `onServiceStopped` → `credentials` 收到 `CaptureFailure(interrupted)`；之後 `stop()` 仍執行還原指令。
  - `consecutive shell failures interrupt`：`monitorCommand` 連丟 3 次 → `CaptureFailure(interrupted)`；只丟 2 次後成功則沒有錯誤。
  - `stop restores proxy, closes proxy and stops service once`：呼叫 `stop()` 兩次，還原指令與 `service.stop()` 各只出現一次。
- [ ] **Step 2:** `fvm flutter test test/services/android/capture/android_capture_runner_test.dart`，Expected: 編譯失敗。
- [ ] **Step 3:** 實作。
- [ ] **Step 4:** 同指令，Expected: 全部 PASS。
- [ ] **Step 5:** commit `feat(capture): orchestrate Android capture into a CaptureSession`。

---

### Task 8: 實機驗證用的暫時頁面

**Files:**
- Create: `lib/pages/debug_capture_check_page.dart`
- Modify: `lib/pages/settings_page.dart`

**Interfaces:**
- Consumes: Task 7 `AndroidCaptureRunner`、`CaptureNotice`；既有 `openLogAccessSetup`（配對引導）、`AdbConnection`／`connectWithRetry`／`discoverConnectPorts`／`AdbShellClient`（`lib/services/android/adb_connection.dart`、`adb_shell_client.dart`）、`RootShell`、`LogAccessPlatform.setAdbWifiEnabled`。
- Produces: `class DebugCaptureCheckPage extends ConsumerStatefulWidget`（階段 3 刪除，不被其他程式依賴）。

設定頁：在 `SectionCard(title: l.settingsDataManagement …)` 之後，`if (const bool.fromEnvironment('C1_CAPTURE_CHECK') && ref.watch(isAndroidProvider))` 加一個 `OutlinedButton('C1 capture check')` 開啟這頁。頁面（英文文字、不進 ARB）：

- 按鈕：`Pair (setup page)`（`openLogAccessSetup`）、`Connect wireless`（照舊版 resolver 的步驟：必要時 `setAdbWifiEnabled(true)`、`connectWithRetry`；連上後若沒有 `WRITE_SECURE_SETTINGS` 就 `exec(grantWriteSecureSettingsCommand)`）、`Connect root`（`RootShell.verify`）、`Start capture`、`Stop capture`、`Disconnect shell`（關閉 ADB 連線並在原本關著時關掉無線偵錯；root 則 `close()`）。
- 狀態區：目前 shell 種類、代理連接埠、`blockedCount`、已取得的卡池 ID 清單（只顯示 pool_id 與 token 長度）、最後一個錯誤種類、`settings get global http_proxy` 的結果（`Refresh` 按鈕）。
- 不記、不顯示 ticket、token、role_id、完整網址。

- [ ] **Step 1:** 實作頁面與入口。這是暫時的驗證工具，不寫 widget 測試；`fvm flutter analyze` 必須通過，且既有 `settings_page` 測試全數通過（沒有 `C1_CAPTURE_CHECK` 時入口不出現）。
- [ ] **Step 2:** `fvm flutter test test/pages/`，Expected: `All tests passed!`。
- [ ] **Step 3:** commit `chore(capture): add a temporary debug page to verify Android capture on device`。

---

### Task 9: 實機驗證（規格〈十七〉）並記錄結果

**Files:**
- Modify: `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`（〈三〉加一段 C1 實機結果、〈九〉看門狗依結果定案）
- Modify: `docs/白銀之城抽卡紀錄調查.md`（〈手機版（Android）〉補 2026-12-18 實測與 C1 結果，改寫「可行方向」段落）

每一個會動到手機或遊戲的步驟都先問使用者；遊戲內操作由使用者自己做。啟動方式：`fvm flutter run -d <手機 id> --dart-define=C1_CAPTURE_CHECK=true`（背景執行，等出現 "Flutter run key commands"，再呼叫 `t3_background_wait`，`needsUserAction: true`）。每項結束後用電腦 `adb shell settings get global http_proxy` 確認回到原值（實測前先記下原值）。

- [ ] **Step 1: 背景網路**：使用者配對（若尚未）→ `Connect wireless` → `Start capture` → 切到遊戲開破幕紀錄、停在遊戲裡至少 3 分鐘再切換卡池。Expected: 遊戲沒有轉圈卡住、狀態頁顯示取得該卡池、通知持續存在。
- [ ] **Step 2: 其他卡池**：同一次擷取把 5 個卡池切一輪。Expected: 5 個 pool_id 都取得（1001、1002、2001、3001、4001）。
- [ ] **Step 3: 看門狗（無線偵錯）**：`Start capture` → `Disconnect shell`（連同關閉無線偵錯）→ 電腦端 `adb shell am force-stop tw.reh.silverpalace.gacha`（先問）→ 約 3 秒後讀 `http_proxy`。Expected: 已回到原值。另測只 force-stop 不斷線的情況。
- [ ] **Step 4: 看門狗（root）**：在模擬器 `wuwa_api33`（Android 13，系統映像已用 rootAVD 修補 Magisk，`ramdisk.img.backup` 為原檔）上 `Connect root`（Magisk 授權提示約 10 秒倒數，請使用者按允許）→ `Start capture`（遊戲不必開；也順便驗證 Android 14 以下不帶類型的 `startForeground`）→ `Disconnect shell` → force-stop。Expected: `http_proxy` 回到原值。
- [ ] **Step 5: 正常停止**：`Stop capture`。Expected: 代理立刻回到原值、看門狗自行結束（`adb shell ps -A | grep -c "sh -c while"` 為 0，或用 `ps -ef` 確認沒有殘留迴圈）。
- [ ] **Step 6: 記錄結果**：把 Step 1–5 的結果寫進規格與調查文件。看門狗任一路徑失效時，依規格〈九〉該路徑改用「清殘留保底＋等待畫面提醒」，在規格裡寫明，並告知使用者。
- [ ] **Step 7:** commit `docs(capture): record Android capture core verification results`。

---

## 完成後

依 superpowers:executing-plans 做整個分支的最終審查（只審 C1 的 commit 範圍）。C1 不合併回 master：C2 在同一分支接著做，整個 C 完成後才合併。
