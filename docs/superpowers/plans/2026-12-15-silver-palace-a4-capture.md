# 子專案 A 階段 4：擷取 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 電腦版「更新資料」能用系統代理加 MITM，只解密白銀之城抽卡網域，攔下每個卡池的破幕紀錄 redirect 頁面，解析出單池 token，等需要的卡池到齊（或使用者按「完成」）後停止擷取、還原代理，再把各卡池憑證交給抓取步驟。真正的網路抓取留給階段 5。

**Architecture:** Rust 端照原神版 PR #225 移植 `sys_proxy.rs`（備份、還原、啟動清理），MITM 改用 `should_intercept_connect` 只解密 `*-gacha.silverpalacegame.com`，在同一份 handler 副本裡把 `GET /gacha/redirect` 的請求和回應對起來，回傳 `CapturedRedirect{url, html, timestamp_ms}`；啟動失敗帶原因代碼送進 stream。Dart 端 `GachaCredential` 改成單池 token，由 redirect 解析；`CaptureSession` 改成「憑證 stream＋停止」，收集規則集中在純 Dart 的 `CaptureCollector`，由 `GachaRepository` 驅動等待畫面、自動結束、完成與取消。抓取器介面改吃單池憑證，實作先放會失敗的空殼。

**Tech Stack:** Rust（hudsucker 0.25、windows 0.62、anyhow、tokio）、flutter_rust_bridge 2.12.0、Flutter（FVM 釘版）／Dart、Riverpod、ARB／gen-l10n、Inno Setup。

**Spec:** `docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md`（〈八〉擷取（Rust）、〈九〉擷取流程與等待畫面、〈十四〉log 與脫敏、〈十五〉驗收、〈十六〉首演規則、〈十七〉階段 4）

## Global Constraints

> **2026-12-15 更新**：執行後依使用者決定改為由系統配發連接埠（不再固定 `18090`，也拿掉「連接埠被佔用」訊息與 `bind_error_code`），以設計文件〈八〉為準；本計畫保留執行當時的內容。

- 階段 4／5 邊界 **【使用者決定，2026-12-15】**：擷取接到抓取介面，抓取先放空殼。`GachaFetcher.fetchPool` 階段 4 一律丟 `UnimplementedError`（加 `shortcut:` 註解），實機按完成後會顯示既有的失敗訊息；合併、保存等流程的測試改用假的抓取器。鳴潮特有的「沿用已存憑證」與「recordId 全池失效自動重攔」本階段拿掉，階段 5 照〈十一〉做「重用 token、只重擷失效卡池」。
- 啟動失敗訊息 **【使用者決定，2026-12-15】**：憑證安裝失敗、連接埠被佔用、系統代理設定失敗各一則，其他原因一則。
- 擷取中途意外中止（Rust 報錯或 stream 在使用者沒按完成／取消時結束）**【使用者決定，2026-12-15】**：顯示「擷取意外中止」的更新失敗；已取得的卡池也不抓，避免只抓一半。
- 連接埠 **【規格〈八〉】**：`127.0.0.1:18090`。
- 只解密 **【規格〈八〉】**：host（不分大小寫）以 `-gacha.silverpalacegame.com` 結尾、前綴非空且不含 `.`。其他 CONNECT 原樣轉送、不解密。
- 攔截目標 **【規格〈八〉】**：`GET` ＋ 上述 host ＋ path 剛好是 `/gacha/redirect`，且回應狀態 200。可以多次命中，Rust 不自動停止。
- Session drop 順序 **【規格〈八〉】**：先停 MITM，再還原代理。`stop_capture` 回傳時代理已還原。MITM 關閉照原神版 watch channel＋`rt.shutdown_timeout(2s)`：這 2 秒只是讓 `stop_capture` 有上限、不會卡死，**不保證**進行中的回應送完（tokio 關閉時會取消還在跑的 task）。
- 停止前的緩衝與逾時 **【我的決定，沿用鳴潮／原神版前例】**：舊 `mitm.rs` 命中後等 500 ms 才停，是為了讓剛命中的回應寫回遊戲。新流程由 Dart 在最後一個卡池到達時立刻結束，所以正式的 stop（`RustGachaCapture` 傳給 `captureSessionFromRedirects` 的 `stopRust`）先等 500 ms 再呼叫 `stopCapture()`，並套 5 秒逾時：逾時記 severe、`unawaited(cleanupStaleProxy())` 盡力還原代理（同原神版 `cancelCapture` 的做法），不讓等待畫面卡住。
- 啟動失敗以 stream 錯誤事件回報，`start_capture` 本身回 Ok **【規格〈八〉】**。錯誤訊息格式 `<code>: <原因>`，code 為 `cert_install_failed`、`port_in_use`、`proxy_apply_failed`、`start_failed` 之一。
- 憑證解析 **【規格〈九〉】**：query 取 `pool_id`、`role_id`、`region`、`world_id`、`lang`、`timeoffset`；HTML 取 `window.GACHA_ACCESS_TOKEN = "…"`、`window.GACHA_LIST_URL = "…"`。`pool_id` 必須是 5 個卡池之一；`role_id`、`lang`、`timeoffset`（整數秒）、token、listPath 缺一或為空即未命中。`region`、`world_id` 缺少時存空字串（只用於 log，不擋）**【我的決定】**。listPath 必須以 `/` 開頭且不是 `//` 開頭，否則未命中（token 只能送回原網域）**【我的決定】**。
- `lang` 對照 **【規格〈六〉】**：`c_zhtw`→`zh-Hant`、`c_zh`→`zh-Hans`、`c_en`→`en`、`c_ja`→`ja`、`c_ko`→`ko`、`c_id`→`id`、`c_th`→`th`、`c_de`→`de`、`c_fr`→`fr`、`c_es`→`es`、`c_pt`→`pt`、`c_ru`→`ru`；對照表以外的值退回 `en` 並記 warning（與 ARB 缺字退回英文的原則一致）**【我的決定】**。`playerId` ＝ `role_id`。
- 收集規則 **【規格〈九〉】**：同一卡池以最新的為準；第一個被接受的 `role_id` 之後，其他 `role_id` 忽略並記 warning；5 個卡池的 token 都收（不在需要清單內的也收、也抓，例如首演已抽滿卻仍切到它，或玩家在多帳號間的情況），需要清單只決定等待畫面列哪些卡池與何時自動結束 **【我的決定】**；需要的都到齊就自動結束；「先結局者勝」：stream 的錯誤、結束、完成、取消只採用第一個，之後的一律忽略；「完成」在一個都沒取得時停用；「取消」停止、不抓取。擷取結束一律先 `stop()`（等代理還原）再抓取。
- 需要的卡池：側欄順序的 5 個；目前帳號本機首演劇目（4001）紀錄數 ≥ 4001 的五星保底門檻（`gachaTypeFor('4001').primaryPity.threshold`，即 50）時排除 4001 **【規格〈十六〉】**。判斷用的是 App 目前選取的帳號（第一次使用沒有帳號時列 5 個）**【我的決定】**。
- 等待畫面文案 **【規格〈九〉〈十六〉】**：「請在遊戲中開啟破幕紀錄，把「破幕類型」下拉選單的每個選項都切換一次。」；首演註記「抽滿 50 抽後遊戲不再顯示，看不到時請按完成」；按鈕 [取消]、[完成，開始抓取]。用 `AppDialog`、進行中不能用 ✕ 關閉（現有對話框已是）。首演註記寫成「{卡池名稱}：抽滿 50 抽…」的獨立一行、標題「等待攔截...」改為規格示意圖的「等待擷取...」**【我的決定】**。
- log **【規格〈十四〉】**：Rust 不印 URL query、HTML、token，只印 host、path、狀態碼、body 長度；代理套用／還原／清理只帶 `enable` 旗標與動作名稱，不帶代理位址。Dart 每個 token 命中記 `pool_id`、`sanitizeUid(role_id)`、region、world_id、lang（logger `gacha.capture`）。Rust log 經 `rust.*` 轉進 Dart，`LogService` 對整行套 `sanitizeLogMessage`，所以 Rust 端不另做脫敏。anyhow `context` 字串會進 log，一律英文（原神版的中文 context 要翻成英文）。
- 英文、日文的破幕用語（Revelation Records、撃幕記録等）是暫定譯名，B 再複核。其餘 27 個語言檔新鍵一律寫英文值。
- 不動 `rust_builder/`、`docs/`（本計畫除外）、`README*.md`、Kotlin。Rust 只在 Windows 建置（`windows/CMakeLists.txt` 的 cargokit），不需要 `cfg` 分支。
- 每個任務的檢查（依序、全部通過才 commit）：
  1. 動到 Rust：`cargo test --manifest-path rust/Cargo.toml` 全綠；改了 `rust/src/api/` 的公開型別或函式就在 repo 根目錄跑 `flutter_rust_bridge_codegen generate`（已裝 2.12.0），連同 `lib/src/rust/**`、`rust/src/frb_generated.rs` 一起 commit。
  2. `fvm dart format lib/ test/`
  3. `fvm flutter analyze` → `No issues found!`
  4. `fvm flutter test` → `All tests passed!`（全套約 70 秒，背景執行並把輸出寫到檔案再讀結尾）
  - 動到 ARB 的任務另加：`fvm flutter gen-l10n` 成功，並以 lib／test 兩邊掃孤立鍵為 0。
- 新宣告一行 `///` dartdoc（Rust 用 `///` 中文說明）；註解節制；log 訊息英文；例外寫成 `warning('...', e, st)`。
- commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。不 push、不用 `--no-verify`。
- 工作分支：`silver-palace-a4-capture`（從 `master` 切出），完成後依使用者選擇合併回 `master`。

## Review Focus

1. **連接埠 18090 已被佔用**：使用者會預期看到「連接埠被佔用」，系統代理不能被改。現行 `mitm::start` 在背景執行緒裡 bind，失敗只記 log，代理照樣指向一個沒人聽的埠，使用者整台電腦上不了網、等待畫面卡住。Task 2 改成先同步 bind 再套代理，並加 `bind_listener_reports_port_in_use`。
2. **遊戲的紀錄視窗還開著就按取消或自動結束**：CEF 會保持連線，graceful shutdown 可能一直等不到，`stop_capture` 卡住、代理遲遲不還原。Task 2 移植原神版 watch channel＋`shutdown_timeout(2s)`；單元測試測不到，收尾檢查 3-5 實機量測。
3. **使用者擷取中途換帳號**：第二個帳號的 token 不能混進第一個帳號的存檔。Task 4 加 `ignores tokens from a second role_id`。
4. **擷取中途 Rust 報錯或 stream 結束，已取得部分卡池**：要顯示「擷取意外中止」、不抓任何卡池、代理已還原（`stop()` 被呼叫）。Task 4 加 `interrupted capture fails without fetching and stops the session`。
5. **頁面把 `GACHA_LIST_URL` 寫成完整網址或 `//` 開頭**：token 會在階段 5 被送到別的網域。Task 3 加 `rejects list URLs that leave the origin`。

---

### Task 1: 系統代理備份、還原與啟動清理

**Files:**
- Create: `rust/src/sys_proxy.rs`（以 `E:\IdeaProjects\genshin_impact_wish_gacha_analyzer\rust\src\sys_proxy.rs` 為範本整份移植，含 tests）
- Modify: `rust/src/lib.rs`（`pub(crate) mod sys_proxy;`）、`rust/src/ca.rs`（新增 `data_dir()`，`ca_dir()` 改用它，doc 照原神版說明裡面放 `ca\` 與 `proxy_backup.txt`）、`rust/Cargo.toml`（`windows` features 加 `Win32_Networking_WinInet`）、`rust/src/api/capture.rs`、`lib/main.dart`、`scripts/build_installer/installer.iss`
- Create: `test/main_test.dart`（以原神版 PR #227 的同名檔為範本）
- Regenerate: `lib/src/rust/**`、`rust/src/frb_generated.rs`

**Interfaces:**
- Produces（Rust）：`sys_proxy::apply(addr: &str) -> Result<SysProxyGuard>`、`sys_proxy::cleanup_stale(target: &str) -> Result<bool>`；`api::capture::PROXY_ADDR = "127.0.0.1:18090"`；`pub fn cleanup_stale_proxy() -> Result<bool>`；`Session { _mitm: mitm::MitmServerGuard, _proxy: sys_proxy::SysProxyGuard }`（欄位順序即 drop 順序）。
- Produces（Dart，codegen）：`Future<bool> cleanupStaleProxy()`（`lib/src/rust/api/capture.dart`）。
- Produces（Dart，`lib/main.dart`）：`@visibleForTesting Future<void> restoreProxyBeforeClose({void Function()? allowClose, Future<bool> Function() cleanup = rust_capture.cleanupStaleProxy})`。

- [ ] **Step 1: 寫失敗測試**：把原神版 `sys_proxy.rs` 的 `#[cfg(test)] mod tests` 整段放進新檔（實作先只留 `todo!()` 也可），常數改 `const T: &str = "127.0.0.1:18090";`。測試清單照原神版：`backup_roundtrip_enabled`、`backup_roundtrip_no_server`、`backup_roundtrip_disabled_with_server`、`backup_roundtrip_server_with_equals`、`decode_accepts_crlf`、`decode_rejects_malformed`、`backup_file_write_read_remove`、`read_backup_malformed_file_is_none`、`state_to_save_keeps_foreign_state`、`state_to_save_reuses_existing_backup_when_already_ours`、`state_to_save_falls_back_to_disabled_when_already_ours`、`stale_ours_with_backup_restores`、`stale_backup_but_not_ours_drops_backup_only`、`stale_ours_without_backup_disables`、`stale_backup_pointing_at_us_disables`、`write_backup_creates_missing_parent_dir`、`stale_nothing`。
  另把原神版 PR #227 的 `test/main_test.dart` 搬過來（import 改本專案套件名）：`restores the proxy before allowing the close`（呼叫順序 `['cleanup', 'allowClose']`，log 含 `cleanup_stale_proxy: stale proxy detected and reset`）、`still allows the close when cleanup fails`（`allowClose` 仍被呼叫，WARNING log 含 `cleanup_stale_proxy failed`）。

- [ ] **Step 2: 跑測試確認失敗**

Run: `cargo test --manifest-path rust/Cargo.toml sys_proxy`
Expected: FAIL（編譯錯誤或 `todo!()` panic）

Run: `fvm flutter test test/main_test.dart`
Expected: FAIL（`restoreProxyBeforeClose` 未定義）

- [ ] **Step 3: 實作**：照原神版移植 `sys_proxy.rs` 本體，差異只有：
  - 所有 `.context("…")` 中文改成英文（例如 `"failed to read current proxy settings"`）。
  - 加 info log（target `"proxy"`）：`apply` 成功後 `"proxy applied, previous enable={}"`；guard drop 還原成功後 `"proxy restored, enable={}"`；`cleanup_stale` 記 `"stale proxy cleanup action={}"`，動作名稱用 `restore`／`disable`／`drop_backup_only`／`nothing`（給 `StaleAction` 一個回傳 `&'static str` 的 `label()`，不要用 `{:?}`，那會印出代理位址）。
  - `capture.rs`：`PROXY_ADDR` 改 18090；`Session` 加 `_proxy`；`start_session` 在 `mitm::start` 成功後呼叫 `sys_proxy::apply(PROXY_ADDR)`；新增 `pub fn cleanup_stale_proxy() -> Result<bool>`（內含 `crate::api::logging::init_tracing_once()` 後呼叫 `sys_proxy::cleanup_stale(PROXY_ADDR)`）。
  - `lib/main.dart`：在 Windows 分支、`RustLib.init()` 與 Rust log stream 接上之後，照原神版 `lib/main.dart` 第 91–102 行的寫法呼叫 `rust_capture.cleanupStaleProxy()`，成功清理記 `Logger('app.startup').info('cleanup_stale_proxy: stale proxy detected and reset')`，失敗 `warning('cleanup_stale_proxy failed', e, st)`。
  - `lib/main.dart` 關窗還原（照原神版 PR #227）：啟動清理抽成 `_cleanupStaleProxy(Logger log, {cleanup})`，啟動與關窗共用；Windows 分支在啟動清理後呼叫 `_restoreProxyOnWindowClose()`，它對 `WindowStateKeeper.mainWindow` 加 listener，收到 `WindowCloseRequestedEvent` 時 `request.defer()`，再 `await restoreProxyBeforeClose(allowClose: decision?.accept)`；`restoreProxyBeforeClose` 記 `Logger('app.exit').info('window close requested')`、呼叫 `_cleanupStaleProxy`，失敗也照樣放行。關窗時不呼叫 `stopCapture()`（會等 MITM 最多約 2 秒，程序本來就要結束）。不要改用 `AppLifecycleListener.onExitRequested`：Windows 引擎只在最後一個頂層視窗關閉時才問 Dart，外掛的隱藏 GDI+ 視窗讓它永遠不觸發（PR #227 說明）。
  - `installer.iss` 的 `RemoveCaArtifacts`：`DelTree` 之後加 `DeleteFile(CaParentDir + '\proxy_backup.txt');`（前面一行註解說明來源是 `rust/src/sys_proxy.rs` 的 `BACKUP_FILE_NAME`），並把「上層資料夾只放 ca」的註解改成「只放 ca 與 proxy_backup.txt」。

- [ ] **Step 4: 跑測試確認通過**

Run: `cargo test --manifest-path rust/Cargo.toml`
Expected: PASS（含既有 `ca`、`cert_store`、`mitm` 測試）

- [ ] **Step 5: codegen 與三項檢查**：`flutter_rust_bridge_codegen generate` → `lib/src/rust/api/capture.dart` 出現 `cleanupStaleProxy`；然後 format／analyze／test。

- [ ] **Step 6: Commit**

```bash
git add rust/ lib/main.dart lib/src/rust test/main_test.dart scripts/build_installer/installer.iss
git commit -m "feat(capture): back up and restore the system proxy around capture"
```

---

### Task 2: MITM 只解密抽卡網域並攔截 redirect 頁面

**Files:**
- Modify: `rust/src/mitm.rs`（判斷函式、handler、同步 bind、有界關閉；刪掉鳴潮的 `is_target`、`read_body_string` 與其測試）、`rust/src/api/capture.rs`
- Regenerate: `lib/src/rust/**`、`rust/src/frb_generated.rs`

**Interfaces:**
- Consumes: Task 1 的 `Session`、`sys_proxy::apply`。
- Produces（Rust）：
  - `pub struct CapturedRedirect { pub url: String, pub html: String, pub timestamp_ms: i64 }`（取代 `CapturedRequest`）；`start_capture(sink: StreamSink<CapturedRedirect>) -> Result<()>`。
  - `mitm.rs`：`fn is_gacha_host(host: &str) -> bool`、`fn is_redirect_request(method: &Method, uri: &Uri) -> bool`、`pub(crate) fn bind_listener(addr: SocketAddr) -> std::io::Result<std::net::TcpListener>`（bind 後 `set_nonblocking(true)`）、`async fn read_redirect_html(status: StatusCode, headers: &HeaderMap, raw: Bytes) -> Result<String>`、`pub fn start(listener: std::net::TcpListener, cert_pem: &str, key_pem: &str, sink: StreamSink<CapturedRedirect>) -> Result<MitmServerGuard>`。
  - `capture.rs`（兩個都 `pub(crate)`，不要 `pub`，免得 frb 匯出到 Dart）：`fn tag(code: &str, e: anyhow::Error) -> anyhow::Error`（訊息 `"{code}: {e:#}"`）、`fn bind_error_code(e: &std::io::Error) -> &'static str`（`AddrInUse` → `"port_in_use"`，其他 → `"start_failed"`）。
- Produces（Dart，codegen）：`class CapturedRedirect { String url; String html; PlatformInt64 timestampMs; }`、`Stream<CapturedRedirect> startCapture()`、`Future<void> stopCapture()`。

- [ ] **Step 1: 寫失敗測試**（`mitm.rs` 與 `capture.rs` 的 tests module）

```rust
#[test]
fn gacha_host_matches_region_subdomains() {
    for h in ["pd-release-asia-gacha.silverpalacegame.com", "PD-Release-Asia-Gacha.SilverPalaceGame.com"] {
        assert!(is_gacha_host(h), "{h}");
    }
}

#[test]
fn gacha_host_rejects_spoofs() {
    for h in [
        "evil-gacha.silverpalacegame.com.attacker",
        "x-gacha.silverpalacegame.comevil.com",
        "gacha.silverpalacegame.com",
        "-gacha.silverpalacegame.com",
        "a.b-gacha.silverpalacegame.com",
        "silverpalacegame.com",
        "www.google.com",
    ] {
        assert!(!is_gacha_host(h), "{h}");
    }
}

#[test]
fn redirect_request_requires_get_and_exact_path() {
    let ok: Uri = "https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?pool_id=1001".parse().unwrap();
    assert!(is_redirect_request(&Method::GET, &ok));
    assert!(!is_redirect_request(&Method::POST, &ok));
    // HTTP/1.1 經 CONNECT 進來時，hudsucker 用 CONNECT 的 authority 改寫 URI，會帶 :443。
    let with_port: Uri = "https://pd-release-asia-gacha.silverpalacegame.com:443/gacha/redirect?pool_id=1001".parse().unwrap();
    assert!(is_redirect_request(&Method::GET, &with_port));
    for url in [
        "https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect/x",
        "https://pd-release-asia-gacha.silverpalacegame.com/server/index.php/gacha/get_list",
        "https://evil-gacha.silverpalacegame.com.attacker/gacha/redirect",
    ] {
        assert!(!is_redirect_request(&Method::GET, &url.parse().unwrap()), "{url}");
    }
}

#[test]
fn connect_authority_host_is_matched() {
    let uri: Uri = "pd-release-asia-gacha.silverpalacegame.com:443".parse().unwrap();
    assert!(uri.host().is_some_and(is_gacha_host));
}

#[test]
fn bind_listener_reports_port_in_use() {
    let taken = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let err = bind_listener(taken.local_addr().unwrap()).unwrap_err();
    assert_eq!(crate::api::capture::bind_error_code(&err), "port_in_use");
}

#[tokio::test]
async fn read_redirect_html_passes_identity_body() {
    let html = r#"<script>window.GACHA_ACCESS_TOKEN = "t";</script>"#;
    let got = read_redirect_html(StatusCode::OK, &HeaderMap::new(), Bytes::from(html)).await.unwrap();
    assert_eq!(got, html);
}

#[tokio::test]
async fn read_redirect_html_errors_on_unknown_encoding() {
    let mut headers = HeaderMap::new();
    headers.insert(CONTENT_ENCODING, HeaderValue::from_static("x-unknown"));
    assert!(read_redirect_html(StatusCode::OK, &headers, Bytes::from_static(b"abc")).await.is_err());
}
```

`capture.rs`：

```rust
#[test]
fn tag_prefixes_code() {
    assert_eq!(tag("cert_install_failed", anyhow!("boom")).to_string(), "cert_install_failed: boom");
}
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `cargo test --manifest-path rust/Cargo.toml`
Expected: FAIL（`is_gacha_host` 等未定義）

- [ ] **Step 3: 實作**
  - `is_gacha_host`：轉小寫後 `strip_suffix("-gacha.silverpalacegame.com")`，剩下的前綴非空且不含 `.`。
  - `LogHandler { sink: StreamSink<CapturedRedirect>, redirect_url: Option<String> }`（`#[derive(Clone)]`，不用 `Arc`）。hudsucker 0.25 對每個請求 `self.clone().proxy(req)`，同一份副本先 `handle_request` 再 `handle_response`，所以普通欄位就能在 HTTP/1.1 keep-alive 與 HTTP/2 並行下把請求和回應對上（`hudsucker-0.25.0/src/proxy/internal.rs` 的 `serve_stream` 與 `proxy`）。在 `mitm.rs` 用一行註解寫明這個依據。
  - `should_intercept_connect`：`req.uri().host().is_some_and(is_gacha_host)`；`false` 時 hudsucker 直接轉送 TCP、不解密。
  - `handle_request`：`is_redirect_request` 成立就記下 `uri.to_string()`，請求原樣放行。
  - `handle_response`：`redirect_url.take()` 有值時：狀態不是 200 → info log（host、path、status）後原樣回傳；是 200 → 先 `collect` 原始 bytes（失敗記 warning，回傳原 parts＋空 body），用 status、headers 的副本加原始 bytes 組一份 response 給 `read_redirect_html`（內部用 `hudsucker::decode_response` 解壓再 collect，`String::from_utf8_lossy`），成功才 `sink.add(CapturedRedirect{…})` 並 info log `"redirect captured host={} path={} status={} body_len={}"`；解壓失敗記 warning、不送事件。不論成敗都回傳「原 parts＋原始 bytes」給遊戲。
  - 移除 `fired`、`pending_stop` 與命中後 500 ms 自動停止。
  - `MitmServerGuard` 與 `start` 照原神版 `rust/src/mitm.rs` 第 18–35、141–190 行：`watch` channel 一次觸發 graceful shutdown 與 thread 的 `block_on`，收到後 `rt.shutdown_timeout(Duration::from_secs(2))`。差別是 `start` 收已 bind 好的 `std::net::TcpListener`，在 runtime 內（`rt.enter()` 或 `block_on` 中）用 `tokio::net::TcpListener::from_std` 轉換，`Proxy::builder().with_listener(…)`。
  - `capture.rs` 的 `start_session` 依序：`ca::load_or_generate()`（錯誤 `tag("start_failed", e)`）→ `cert_store::install_to_current_user_root`（`tag("cert_install_failed", e)`）→ `mitm::bind_listener(addr)`（`tag(bind_error_code(&e), e.into())`）→ `mitm::start`（`tag("start_failed", e)`）→ `sys_proxy::apply`（`tag("proxy_apply_failed", e)`）。`start_capture` 照舊把錯誤 `sink.add_error` 後回 Ok。
  - `CapturedRequest` 改名 `CapturedRedirect`，欄位 `url`、`html`、`timestamp_ms`，dartdoc 註明 HTML 含 token、Rust 不印原文。

- [ ] **Step 4: 跑測試確認通過**

Run: `cargo test --manifest-path rust/Cargo.toml`
Expected: PASS

- [ ] **Step 5: codegen 與三項檢查**：`flutter_rust_bridge_codegen generate`；`RustGachaCapture` 仍是空殼、沒有引用 `CapturedRequest`，Dart 應該直接編譯通過（`lib/src/rust/api/capture.dart` 裡舊的 `CapturedRequest` 文件註解會跟著消失）。然後 format／analyze／test。

- [ ] **Step 6: Commit**

```bash
git add rust/ lib/src/rust
git commit -m "feat(capture): decrypt only gacha hosts and capture redirect pages"
```

---

### Task 3: 單池憑證解析、抓取介面與脫敏

**Files:**
- Modify: `lib/services/gacha_credential.dart`（整份改寫）、`lib/services/gacha_fetcher.dart`、`lib/state/gacha_repository.dart`（`_runUpdate`、`_runMitm`、`_fetchAllBanners`）、`lib/state/gacha_capture.dart`（只改 dartdoc）、`lib/services/log_sanitize.dart`
- Create: `test/helpers/fake_gacha_fetcher.dart`
- Test: `test/services/gacha_credential_test.dart`（改寫）、`test/services/gacha_fetcher_test.dart`（改寫）、`test/services/log_sanitize_test.dart`、`test/state/gacha_repository_update_test.dart`、`test/state/feature_gates_test.dart`、`test/state/gacha_repository_test.dart`（約第 1685 行）、`test/state/update_converts_data_language_test.dart`、`test/state/gacha_capture_test.dart`

**Interfaces:**
- Produces:
  - `class GachaCredential { const GachaCredential({required String poolId, required String roleId, required String region, required String worldId, required String lang, required Duration timeOffset, required String origin, required String listPath, required String accessToken, required DateTime capturedAt}); String get playerId; String get languageCode; static GachaCredential? fromRedirect({required String url, required String html, required DateTime capturedAt}); }`
  - `String languageCodeForGachaLang(String lang)`（top-level，同檔）。
  - `GachaFetcher.fetchPool({required GachaCredential cred, required http.Client client}) -> Future<FetchedPoolResult>`（`endpoint`、`cardPoolType` 參數拿掉，卡池以 `cred.poolId` 為準）。
  - `test/helpers/fake_gacha_fetcher.dart`：`class FakeGachaFetcher extends GachaFetcher { FakeGachaFetcher(this.onFetch); final Future<FetchedPoolResult> Function(GachaCredential cred) onFetch; final List<String> fetchedPools; }`（`super(rateLimit: Duration.zero)`，每次 `fetchPool` 先記 `cred.poolId`）、`GachaCredential testCredential({String poolId = '2001', String roleId = '123456789', String lang = 'c_zhtw'})`。
  - `_fetchAllBanners({required Map<String, GachaCredential> creds, …})`。
- 本任務 `CaptureSession` 介面不變（`result: Future<GachaCredential?>`），`_runMitm` 暫時把單一結果包成 `{cred.poolId: cred}`，Task 4 改掉。

- [ ] **Step 1: 寫失敗測試**

`test/services/gacha_credential_test.dart`（測試用 UID 一律假值 `123456789`）：

```dart
const _url =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect'
    '?inapp=1&lang=c_zhtw&packtype=release&pool_id=1001&region=asia'
    '&role_id=123456789&ticket=T&timeoffset=28800&timestamp=1765700000'
    '&udid=U&user_id=9&world_id=976&sign=S';

String _html({String token = 'tok', String list = '/server/index.php/gacha/get_list'}) =>
    '<script>window.GACHA_LANG = "c_zhtw";\n'
    'window.GACHA_LIST_URL = "$list";\n'
    'window.GACHA_ACCESS_TOKEN = "$token";</script>';

final _at = DateTime.utc(2026, 12, 15);

test('parses a redirect page into a single-pool credential', () {
  final c = GachaCredential.fromRedirect(url: _url, html: _html(), capturedAt: _at)!;
  expect(c.poolId, '1001');
  expect(c.playerId, '123456789');
  expect(c.region, 'asia');
  expect(c.worldId, '976');
  expect(c.timeOffset, const Duration(hours: 8));
  expect(c.origin, 'https://pd-release-asia-gacha.silverpalacegame.com');
  expect(c.listPath, '/server/index.php/gacha/get_list');
  expect(c.accessToken, 'tok');
  expect(c.languageCode, 'zh-Hant');
  expect(c.capturedAt, _at);
});
```

另加：
- `maps every gacha lang code`：12 組對照逐一 `expect(languageCodeForGachaLang(k), v)`；`c_xx` → `'en'`。
- `ignores a page whose token is empty`：`_html(token: '')` → `null`。
- `ignores unknown pools`：`pool_id=9999` → `null`。
- `ignores pages missing role_id, lang or timeoffset`：各移除一個參數、以及 `timeoffset=abc` → 皆 `null`。
- `ignores pages missing GACHA_LIST_URL`：HTML 沒有那一行 → `null`。
- `rejects list URLs that leave the origin`：`list: 'https://evil.example/x'`、`list: '//evil.example/x'` → `null`。
- `keeps region and world_id optional`：移除兩者 → 非 null，兩欄為 `''`。
- `drops the default port from origin`：網址主機寫成 `pd-release-asia-gacha.silverpalacegame.com:443`（Rust 實際送來的形式）→ `origin == 'https://pd-release-asia-gacha.silverpalacegame.com'`。

`test/services/gacha_fetcher_test.dart` 改成只剩：`fetchPool is not implemented until phase 5` → `expect(GachaFetcher().fetchPool(cred: testCredential(), client: MockClient(...)), throwsUnimplementedError)`。

`test/services/log_sanitize_test.dart`：
- `sanitizeUrl masks redirect secrets`：對 `_url` 同樣的網址，結果含 `ticket=***`、`sign=***`、`udid=***`、`user_id=***`、`role_id=***`，保留 `pool_id=1001`、`lang=c_zhtw`。
- `sanitizeUrl masks access_token`：`?access_token=abc` → `access_token=***`。
- `sanitizeLogMessage masks bearer tokens`：`'Authorization: Bearer abc.DEF-123_x'` → `'Authorization: Bearer ***'`。
- 刪掉 `sanitizeCredential` 的 group。

`test/state/gacha_repository_update_test.dart`（改用 `FakeGachaFetcher`，不再用 `MockClient` 回假 JSON；`cancellableHttpClientFactoryProvider` 仍要覆寫）：
- 保留並改寫：happy path（捕獲回 `testCredential(poolId: '2001')` 的單池結果 → 只抓 2001，其他卡池維持原資料）、`超過官方保留期未更新` group、`UpdateCompleted.fromRecordUpdate defaults to false`、`partial pool failure`（改名 `a failing pool keeps its old records and is reported`）、`all pools empty → UpdateErrorNoRecords`、`capture error fails the update…`。
- 刪除鳴潮語意的測試：`pool 0 fails → round 1 aborts…`、`all pools fail → recapture → success…`、`recapture round 2…`、`all pools fail → recapture → still all fail…`、`all pools fail → recapture cancelled…`、`all pools fail → recapture throws…`、`cached credential reused…`、`forceRecapture cancelled → existing cached credential preserved`。
- 新增 `every fetched pool failing → UpdateFailed(UpdateErrorGachaFailed)`（`FakeGachaFetcher` 丟 `GachaApiException(-1, 'x')`，捕獲不會被再次呼叫）。
- 新增 `uncaptured pools are neither fetched nor cleared`（本機已有 1001 紀錄，只捕獲 2001 → `fetchedPools == ['2001']`、1001 紀錄還在）。

其餘列在 Files 的測試檔：把舊 `GachaCredential(...)` 換成 `testCredential(...)`，把 `GachaFetcher(rateLimit: Duration.zero)`＋`MockClient` 假 JSON 換成 `FakeGachaFetcher`（回傳的紀錄用 `test/helpers/gacha_record_helpers.dart` 既有 helper 建立），斷言不變。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/services/gacha_credential_test.dart test/services/log_sanitize_test.dart`
Expected: FAIL（`fromRedirect` 未定義、遮蔽不符）

- [ ] **Step 3: 實作**
  - `gacha_credential.dart`：`fromRedirect` 用 `Uri.parse(url)`、`uri.queryParameters`、`uri.origin`；HTML 用 `RegExp(r'window\.GACHA_ACCESS_TOKEN\s*=\s*"([^"]*)"')` 與 `GACHA_LIST_URL` 的同型正則。未命中記 `Logger('gacha.capture').warning('redirect ignored: <reason> pool_id=<值或 ->')`，reason 用英文短語（`empty access token`、`unknown pool_id`、`missing role_id` 等）；命中記 info `'token captured pool_id=… role_id=${sanitizeUid(roleId)} region=… world_id=… lang=…'`；未知 `lang` 另記 warning。不印 URL、HTML、token。刪掉 `fromCapturedBody`、`toRequestBody`、`toJsonString`（存檔格式是階段 5 的事）。
  - `gacha_fetcher.dart`：`fetchPool` 改簽名，本體記 `_log.warning('fetch not implemented until phase 5 pool_id=${cred.poolId}')` 後 `throw UnimplementedError('Silver Palace fetching lands in phase 5')`，上方加 `// shortcut: 階段 4 只接上介面，階段 5 改成 GET 翻頁抓取。`；刪掉因此用不到的 private 成員與 import。`GachaApiException`、`FetchedPoolResult`、`rateLimit`、`timeout` 保留。
  - `gacha_repository.dart`：
    - `_runUpdate`：拿掉讀取已存憑證、`_AllPoolsFailedException` 重攔分支；流程為 `creds = await _runMitm()` → `null` 清進度 → `_fetchAllBanners(creds: creds, …)`。`forceRecapture` 參數保留（只記 log，階段 5 重用 token 時才有差別）。
    - `_fetchAllBanners`：`playerId`、`languageCode` 取 `creds.values.first`；只走訪 `gachaTypes` 中 `creds` 有的卡池（順序照側欄），沒有的卡池沿用 `existing.banners[t.key]`；`FetchingBanner.poolCount` = `creds.length`、`poolIndex` 為第幾個要抓的卡池；`GachaApiException` 時保留舊資料並記入 `failed`；要抓的卡池全部失敗 → `state = UpdateFailed(UpdateErrorGachaFailed(code, message))` 後 return（不重攔）。刪掉 `abortOnFirstPoolFailure`、`_AllPoolsFailedException`、`saveCapturedCredential` 呼叫與寫死的鳴潮 endpoint。`storage` 的 `loadCapturedCredential`／`saveCapturedCredential` 方法本身保留給階段 5。
  - `log_sanitize.dart`：`sanitizeUrl` 的 `redactKeys` 加入 `ticket`、`sign`、`udid`、`user_id`、`role_id`、`access_token`（既有鍵保留）；`sanitizeLogMessage` 加一個 `RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+')` → `'Bearer ***'`；刪除 `sanitizeCredential` 與 `_maskHash`（只剩測試在用）。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/services test/state`
Expected: PASS

- [ ] **Step 5: 三項檢查**（format／analyze／全套 test）

- [ ] **Step 6: Commit**

```bash
git add lib/ test/
git commit -m "feat(capture): parse per-pool tokens from redirect pages"
```

---

### Task 4: 收集卡池 token 的擷取流程

**Files:**
- Create: `lib/state/capture_collector.dart`、`test/helpers/capture_fakes.dart`
- Modify: `lib/state/gacha_capture.dart`、`lib/state/update_progress.dart`、`lib/state/update_error.dart`、`lib/state/gacha_repository.dart`、`lib/widgets/update_progress_dialog.dart`（只改到能編譯：`WaitingForCapture` 新欄位、`_resolveError` 新分支，等待畫面版面留給 Task 5）、`lib/l10n/app_*.arb`（31 檔）
- Test: `test/state/capture_collector_test.dart`（新）、`test/state/gacha_capture_test.dart`（改寫）、`test/state/gacha_repository_capture_test.dart`（新）、`test/widgets/update_progress_dialog_test.dart`，以及 20 個 `implements GachaCapture` 的測試替身（`grep -rln "implements GachaCapture" test`）

**Interfaces:**
- Consumes: Task 1 的 `cleanupStaleProxy()`；Task 2 的 `CapturedRedirect`、`startCapture()`、`stopCapture()`；Task 3 的 `GachaCredential.fromRedirect`、`_fetchAllBanners(creds:)`、`FakeGachaFetcher`、`testCredential`。
- Produces:
  - `gacha_capture.dart`：
    - `class CaptureSession { CaptureSession({required Stream<GachaCredential> credentials, required Future<void> Function() stop}); }`：`credentials` 每個有效 redirect 送一個憑證，失敗以 `CaptureFailure` 錯誤事件送出；`stop` 停止 Rust 擷取並等代理還原。
    - `enum CaptureFailureKind { certInstall, portInUse, proxyApply, startFailed, interrupted }`、`class CaptureFailure implements Exception { const CaptureFailure(this.kind); final CaptureFailureKind kind; }`。
    - `CaptureFailureKind captureFailureKindOf(Object error)`：`AnyhowException` 的 `message` trim 後以 `cert_install_failed:`／`port_in_use:`／`proxy_apply_failed:` 開頭對應前三種，其他（含非 `AnyhowException`）→ `startFailed`。
    - `CaptureSession captureSessionFromRedirects(Stream<CapturedRedirect> redirects, Future<void> Function() stopRust)`；`RustGachaCapture.start()` ＝ `captureSessionFromRedirects(startCapture(), stopCapture)`。
  - `capture_collector.dart`：`class CaptureCollector { CaptureCollector(List<String> neededPools); List<String> get neededPools; String? get roleId; Map<String, GachaCredential> get obtained; bool add(GachaCredential cred); bool get isComplete; }`（`add` 回傳狀態是否改變）。
  - `WaitingForCapture({required List<String> neededPools, Set<String> obtainedPools = const {}})`（拿掉 `isFallback`）。
  - `UpdateErrorCapture(CaptureFailureKind kind)`。
  - `GachaRepository`：`void finishCapture()`（一個都沒取得時忽略）、`Future<void> cancelCapture()`（沿用名稱）。
  - ARB：`errorCaptureCertInstall`、`errorCapturePortInUse`、`errorCaptureProxy`、`errorCaptureStart`、`errorCaptureInterrupted`。

- [ ] **Step 1: 寫失敗測試**

`test/state/capture_collector_test.dart`：
- `latest token for the same pool wins`：同 2001 先後兩個 token，`obtained['2001']!.accessToken` 是後者。
- `ignores tokens from a second role_id`：先收 `roleId: '123456789'`，再收 `roleId: '987654321'` 的 3001 → `add` 回 `false`、`obtained` 沒有 3001、`roleId` 仍為第一個。
- `keeps tokens for pools outside the checklist`：needed 不含 4001 時收 4001 → `add` 回 `true`、`obtained` 有 4001，但 `isComplete` 只看 needed。
- `is complete once every needed pool arrived`：needed `['2001','3001']`，收到兩個後 `isComplete` 為 true，只收一個時為 false。

`test/state/gacha_capture_test.dart`（用 `StreamController<CapturedRedirect>` 與計數的 `stopRust`）：
- `emits a credential for a valid redirect page`；`skips invalid redirect pages`（空 token）。
- `maps Rust start errors to failure kinds`：`AnyhowException('cert_install_failed: x')` → `certInstall`；`port_in_use: x` → `portInUse`；`proxy_apply_failed: x` → `proxyApply`；`start_failed: x` 與 `StateError('x')` → `startFailed`（`captureFailureKindOf` 直接測，另測一次經 stream 送出時 `emitsError(isA<CaptureFailure>())`）。
- `reports interrupted when Rust closes the stream unasked`：關掉 controller → `emitsError(predicate((e) => e is CaptureFailure && e.kind == CaptureFailureKind.interrupted))`。
- `stop closes quietly and stops Rust`：`await session.stop()` 後 stream 正常結束、無錯誤、`stopRust` 被呼叫一次。
- `start error followed by stream close emits exactly one failure`：controller 先 `addError(AnyhowException('port_in_use: x'))` 再 `close()`（Rust 送錯誤後 sink 被 drop 的實際順序）→ 收到的錯誤只有一個且 `kind == portInUse`，沒有 `interrupted`。

`test/state/gacha_repository_capture_test.dart`（假擷取 `_ScriptedCapture`：`start()` 回傳由測試控制的 `StreamController<GachaCredential>` 與計數 `stop`；抓取用 `FakeGachaFetcher`，在 `onFetch` 裡記下當下 `stops` 次數）：
- `first capture waits for all five pools in rail order`：`progress` 是 `WaitingForCapture(neededPools: ['2001','3001','1001','1002','4001'])`。
- `skips the debut pool once 50 of its records are stored`：本機目前帳號 4001 有 50 筆 → needed 不含 `'4001'`；49 筆時仍含。
- `marks each arriving pool as obtained`：送 3001 → `obtainedPools == {'3001'}`。
- `auto-finishes when every needed pool arrived and stops before fetching`：送齊 5 個 → `fetchedPools` 依側欄順序為 5 個、第一次 `onFetch` 時 `stops == 1`。
- `finish fetches only the pools obtained so far`：送 2001、1001 後 `finishCapture()` → `fetchedPools == ['2001','1001']`。
- `finish with no pools does nothing`：立刻 `finishCapture()` → 仍是 `WaitingForCapture`、`stops == 0`。
- `cancel clears progress without fetching`：`cancelCapture()` → `progress == null`、`fetchedPools` 為空、`stops == 1`。
- `start failure shows its specific error`：stream 送 `CaptureFailure(CaptureFailureKind.portInUse)` → `UpdateFailed`，其 `error` 為 `UpdateErrorCapture` 且 `kind == CaptureFailureKind.portInUse`；`stops == 1`，且再呼叫 `update()` 會重新 `start()`。
- `interrupted capture fails without fetching and stops the session`：送 2001 後 controller 送 `CaptureFailure(interrupted)` → `UpdateFailed`，`kind == CaptureFailureKind.interrupted`；`fetchedPools` 為空、`stops == 1`。
- `cancel after auto-finish is ignored`：送齊後立刻 `cancelCapture()` → 照樣進入抓取，沒有 `StateError`，`stops == 1`。
- `capture start throwing synchronously fails the update`：`start()` 直接丟例外 → `UpdateFailed`，`kind == CaptureFailureKind.startFailed`。

`test/widgets/update_progress_dialog_test.dart`：`shows the specific capture error for each failure kind`，5 種 kind 各 pump 一次 `UpdateFailed(UpdateErrorCapture(kind))`，找到對應 `l.errorCapture…` 文字。既有 `const WaitingForCapture()` 改成帶 `neededPools`。

共用替身放在新檔 `test/helpers/capture_fakes.dart`：`class ScriptedCapture implements GachaCapture`（每次 `start()` 建新的 `StreamController<GachaCredential>`，公開 `controller`、`starts`、`stops`）與 `Future<void> captureAndFinish(GachaRepository repo, ScriptedCapture capture, List<GachaCredential> creds)`：逐一 `capture.controller.add`、`await pumpEventQueue()`、再 `repo.finishCapture()`（`finishCapture` 在憑證送達前呼叫會被忽略，所以一定要先 pump）。用法：`final run = repo.update(); await pumpEventQueue(); await captureAndFinish(repo, capture, [...]); await run;`。`gacha_repository_update_test.dart` 原本的 `_FakeCapture(cred)` 全改用這個 helper；`gacha_repository_capture_test.dart` 也用同一個 `ScriptedCapture`。

其他 `implements GachaCapture` 的替身：`CaptureSession(result: Future.value(null), cancel: () async {})` 一律換成 `CaptureSession(credentials: const Stream.empty(), stop: () async {})`。若某個既有測試呼叫了 `update()` 並依賴「捕獲回 null ＝ 取消、清掉進度」，改用 `ScriptedCapture` 並在測試裡 `cancelCapture()`，斷言不變。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/state/capture_collector_test.dart test/state/gacha_capture_test.dart test/state/gacha_repository_capture_test.dart`
Expected: FAIL（`CaptureCollector`、`captureSessionFromRedirects` 等未定義）

- [ ] **Step 3: 實作**
  - `captureSessionFromRedirects`：建一個 `StreamController<GachaCredential>`，訂閱 `redirects`：資料用 `GachaCredential.fromRedirect(url:, html:, capturedAt: DateTime.fromMillisecondsSinceEpoch(r.timestampMs.toInt(), isUtc: true))`，非 null 才送；錯誤記 `warning('capture stream error', e, st)` 後送 `CaptureFailure(captureFailureKindOf(e))`；`onDone` 在 `stop` 沒被呼叫過、而且還沒送過任何失敗時才送 `CaptureFailure(interrupted)`，再關閉（最多送一個失敗）。`stop`：設旗標 → `await stopRust()`（丟例外就記 warning，不往外丟）→ 取消訂閱 → 關閉 controller。刪掉 `RustGachaCapture` 的 `shortcut:` 空殼；`RustGachaCapture` 傳入的 `stopRust` 照 Global Constraints 的「停止前的緩衝與逾時」實作。
  - `gacha_repository.dart`：`_runMitm` 改名 `_runCapture(List<String> needed) -> Future<Map<String, GachaCredential>?>`：
    1. `state = WaitingForCapture(neededPools: needed)`，`session = ref.read(gachaCaptureProvider).start()`（同步丟例外 → 轉成 `CaptureFailure(startFailed)` 的處理）。
    2. 以 `Completer` 等三種結局（每次 complete 前檢查 `isCompleted`，先結局者勝）：`finished`（`collector.isComplete` 或 `finishCapture()` 且 `obtained` 非空）、`cancelled`（`cancelCapture()`）、`failed(kind)`（stream 錯誤或結束）。每次 `collector.add` 回 true 就更新 `WaitingForCapture(obtainedPools: …)`。
    3. 結局出來後一律 `await sub.cancel()`、`await session.stop()`，再依結局回傳 `collector.obtained`／`null`／丟 `_CaptureFailedException(kind)`。
    4. log（`gacha.capture`）：開始帶 `needed`、每個卡池到達、結局與已取得卡池數。
  - `_neededPools()`：`gachaTypes` 的 key，若 `state.byUid[state.activeUid]?.banners['4001']?.length` ≥ `gachaTypeFor('4001').primaryPity.threshold` 就排除 `'4001'`。
  - `_runUpdate` 捕捉 `_CaptureFailedException` → `UpdateFailed(UpdateErrorCapture(kind))`（warning log 帶 kind）。現有的「擷取出錯包成 `_friendlyError`」外層 catch 改成 `UpdateErrorCapture(startFailed)`。拿掉 `_activeCancel`、`_captureCancelRequested`。
  - `update_progress_dialog.dart`：`_resolveError` 加 `UpdateErrorCapture(:final kind) => switch (kind) {…}` 對應 5 個 ARB 鍵；`WaitingForCapture` 分支拿掉 `isFallback` 與 `progressFallbackHint`。
  - ARB：新增 5 鍵（下表），刪除 `progressFallbackHint`（31 檔都刪）。其餘 27 檔寫英文值。`errorCaptureInterrupted` 裡的按鈕名稱照各語言檔自己的 `actionUpdate` 值。

  | 鍵 | zh | zh_Hans | en | ja |
  | --- | --- | --- | --- | --- |
  | `errorCaptureCertInstall` | 需要安裝根憑證才能擷取，請重試並在 Windows 的確認視窗按「是」。 | 需要安装根证书才能捕获，请重试并在 Windows 的确认窗口中点击「是」。 | A root certificate is required to capture. Try again and choose "Yes" in the Windows prompt. | キャプチャにはルート証明書のインストールが必要です。もう一度試し、Windows の確認画面で「はい」を選んでください。 |
  | `errorCapturePortInUse` | 連接埠 18090 被其他程式佔用，請關閉佔用的程式後重試。 | 端口 18090 被其他程序占用，请关闭占用的程序后重试。 | Port 18090 is in use by another program. Close that program and try again. | ポート 18090 が他のプログラムに使用されています。そのプログラムを閉じてからもう一度お試しください。 |
  | `errorCaptureProxy` | 無法設定系統代理，詳細原因請匯出 log 查看。 | 无法设置系统代理，详细原因请导出 log 查看。 | Could not set the system proxy. Export the log for details. | システムプロキシを設定できませんでした。詳細はログをエクスポートして確認してください。 |
  | `errorCaptureStart` | 無法啟動擷取，詳細原因請匯出 log 查看。 | 无法启动捕获，详细原因请导出 log 查看。 | Could not start capturing. Export the log for details. | キャプチャを開始できませんでした。詳細はログをエクスポートして確認してください。 |
  | `errorCaptureInterrupted` | 擷取意外中止，請重新按「更新資料」再試一次。 | 捕获意外中止，请重新点击「更新数据」再试一次。 | Capturing stopped unexpectedly. Press "Update" to try again. | キャプチャが予期せず中断されました。「データ更新」をもう一度押してください。 |

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/state test/widgets/update_progress_dialog_test.dart`
Expected: PASS

- [ ] **Step 5: gen-l10n、孤立鍵掃描、三項檢查**

- [ ] **Step 6: Commit**

```bash
git add lib/ test/
git commit -m "feat(capture): collect pool tokens until all needed pools arrive"
```

---

### Task 5: 等待畫面列出需要的卡池

**Files:**
- Modify: `lib/widgets/update_progress_dialog.dart`（`WaitingForCapture` 的 `_Body` 與 `_actions`）、`lib/l10n/app_*.arb`（31 檔）
- Test: `test/widgets/update_progress_dialog_test.dart`

**Interfaces:**
- Consumes: Task 4 的 `WaitingForCapture(neededPools, obtainedPools)`、`GachaRepository.finishCapture()`／`cancelCapture()`。
- Produces: ARB `progressCaptureFinish`、`progressCapturePremiereNote`（placeholder `pool`，String）；`progressOpenGameHint`、`progressWaiting` 改值。

- [ ] **Step 1: 寫失敗測試**
- `waiting screen lists only the needed pools in rail order`：`WaitingForCapture(neededPools: ['2001','1001'], obtainedPools: {'1001'})` → 找得到兩個卡池名稱、找不到其他三個；`find.byIcon(Icons.check_circle)` 1 個、`find.byIcon(Icons.more_horiz)` 1 個；限時劇目名稱的位置在固定劇目之前（比較 `tester.getTopLeft` 的 x 或 y）。
- `waiting screen shows the capture hint`：找得到 `l.progressOpenGameHint`。
- `debut note appears only while the debut pool is needed`：needed 含 4001 → 找得到 `l.progressCapturePremiereNote(<首演名稱>)`；不含 → 找不到。
- `finish is disabled until a pool arrives`：`obtainedPools` 為空時 `[完成，開始抓取]` 按鈕 `onPressed == null`；非空時點擊會呼叫 `finishCapture`（覆寫 repository 或從 container 讀 notifier 驗證狀態變化，照該測試檔既有的 `_pumpDialog` 寫法擴充）。
- `waiting screen does not overflow`：5 個卡池＋首演註記，分別在 360×640 與 1280×800 pump，`tester.takeException()` 為 null。
- 刪除或改寫既有 `desktop wait shows only the open-game hint`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/update_progress_dialog_test.dart`
Expected: FAIL

- [ ] **Step 3: 實作**
  - `_Body` 的 `WaitingForCapture` 分支：`LinearProgressIndicator` → 提示文字 → `Wrap(spacing: AppSpacing.l, runSpacing: AppSpacing.s)`，每個需要的卡池一個 `Row(mainAxisSize: MainAxisSize.min)`：已取得用 `Icons.check_circle`（`tokens.stateSuccess`），未取得用 `Icons.more_horiz`（`tokens.textMuted`），後接 `resolveName` 的卡池名稱；needed 含 `'4001'` 時在 Wrap 下方加一行 `bodySmall` 的 `progressCapturePremiereNote(首演名稱)`。
  - `_actions` 的 `WaitingForCapture`：`[取消]`（沿用）＋ `FilledButton.icon(icon: Icons.check, label: l.progressCaptureFinish, onPressed: obtainedPools.isEmpty ? null : r.finishCapture)`。
  - ARB：

  | 鍵 | zh | zh_Hans | en | ja |
  | --- | --- | --- | --- | --- |
  | `progressOpenGameHint`（改值） | 請在遊戲中開啟破幕紀錄，把「破幕類型」下拉選單的每個選項都切換一次。 | 请在游戏中打开破幕记录，把「破幕类型」下拉菜单的每个选项都切换一次。 | In the game, open Revelation Records and switch through every option in the "Revelation Type" dropdown once. | ゲーム内で撃幕記録を開き、「撃幕タイプ」のプルダウンの各項目を一度ずつ切り替えてください。 |
  | `progressCaptureFinish` | 完成，開始抓取 | 完成，开始抓取 | Done, start fetching | 完了して取得開始 |
  | `progressCapturePremiereNote` | {pool}：抽滿 50 抽後遊戲不再顯示，看不到時請按完成 | {pool}：抽满 50 抽后游戏不再显示，看不到时请点击完成 | {pool}: hidden in the game after 50 pulls. If you can't see it, press Done. | {pool}：50 回引くとゲームに表示されなくなります。見当たらない場合は「完了」を押してください。 |
  | `progressWaiting`（只改 zh、zh_Hans） | 等待擷取... | 等待捕获... | （不變） | （不變） |

  其餘 27 檔：`progressOpenGameHint` 改成上表英文值（舊值是鳴潮的翻譯），兩個新鍵寫英文值。`zh_Hans` 檔沿用「」引號（該檔既有風格）。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/widgets/update_progress_dialog_test.dart`
Expected: PASS

- [ ] **Step 5: gen-l10n、孤立鍵掃描、三項檢查**

- [ ] **Step 6: Commit**

```bash
git add lib/ test/
git commit -m "feat(capture): list needed pools on the waiting screen"
```

---

## 收尾檢查

1. 全套：`cargo test --manifest-path rust/Cargo.toml`、format／analyze／test 全綠，孤立 ARB 鍵 0；`grep -rn "CapturedRequest\|sanitizeCredential\|isFallback\|progressFallbackHint\|18080\|aki-game" lib rust/src test` 沒有殘留。
2. Android 仍能建置：`fvm flutter build apk --debug` 成功（Rust 不參與 Android 建置）。
3. Windows 建置並實跑（`fvm flutter build windows --release` 後執行 `build\windows\x64\runner\Release\` 的 exe）。以下需要使用者操作遊戲，先請使用者記下目前的系統代理設定，測完照原樣還原：
   1. **殘留清理**（規格〈十五〉3）：系統代理設成 `127.0.0.1:7890` 並啟用 → 按「更新資料」，確認 `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings` 的 `ProxyServer` 變成 `127.0.0.1:18090`、`%APPDATA%\silver_palace_revelation_gacha_analyzer\proxy_backup.txt` 存在 → `taskkill /F` 結束 App → 重開：代理回到 `127.0.0.1:7890`、備份檔已刪除、log 有 `cleanup_stale_proxy`。
   2. **關窗還原**（原神版 PR #227）：擷取中分別按標題列 ✕ 與 Alt+F4，App 正常關閉、代理立刻回到原本設定、備份檔已刪除，log 有 `[app.exit] window close requested` 與 `cleanup_stale_proxy: stale proxy detected and reset`。
   3. **不解密其他網站**（規格〈十五〉4）：擷取中用瀏覽器開一般 HTTPS 網站，憑證簽發者是原網站的 CA，不是 `Silver Palace Revelation Gacha Analyzer Root CA`。
   4. **遊戲擷取**：在遊戲開破幕紀錄、依序切換卡池，等待畫面逐一打勾；遊戲內紀錄頁照常顯示，**特別是觸發自動結束的最後一個卡池頁面也要正常顯示紀錄**（驗證 500 ms 緩衝夠用）；首演不在選單時按「完成」繼續；到齊或按完成後代理已還原，畫面顯示抓取空殼的失敗訊息，log 有 5（或 4）筆 `token captured` 與 `fetch not implemented until phase 5`，log 裡沒有 token、ticket、sign 原文。
   5. **紀錄視窗還開著就結束**：遊戲紀錄視窗不關，按「取消」與另一次「完成」，各自在約 2 秒內關閉等待畫面、代理已還原（Review Focus 2）。
   6. **連接埠被佔用**：PowerShell 執行 `$l=[System.Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,18090);$l.Start()` 佔住埠 → 按「更新資料」→ 顯示連接埠被佔用的訊息、系統代理沒有被改 → `$l.Stop()`。
4. 實機看等待畫面：一般視窗與縮到最窄的視窗都不溢出。

## 留給後續階段

- 階段 5：`GachaFetcher.fetchPool` 的 GET 翻頁、`network_busy` 重試、提早停止、錯誤分類；`<playerId>.cred.json` 改存 `poolId` → 憑證並重用（〈十一〉），只重擷失效卡池（需要時再決定是否加回類似 `progressFallbackHint` 的提示）；`forceRecapture` 重新有區別；`timeoffset` 寫入 `serverUtcOffset` 與 `relativeTime` 換算；實機驗收。
- B：英文、日文「破幕」相關暫定譯名（Revelation Records、撃幕記録、Revelation Type 等）複核。
