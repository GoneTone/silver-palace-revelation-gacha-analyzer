# 子專案 A 階段 5：抓取與 token 重用 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 「更新資料」能用各卡池 token 以 GET 翻頁抓回破幕紀錄、合併保存；token 依卡池存下重用，只有失效或沒存到的卡池才回遊戲重新擷取；抓取中可取消；紀錄的相對時間依伺服器時差換算；最後在 release 版實機驗收。

**Architecture:** `GachaFetcher.fetchPool` 實作 cursor 翻頁、提早停止、`network_busy` 退避重試與錯誤分類（`GachaApiException.tokenRejected`、`GachaHttpStatusException`）。`GachaStorage` 的憑證檔改存「卡池 → `GachaCredential`」對照。`GachaRepository` 把抓取拆成「抓進帳號累計器 `_AccountFetch`」與「合併存檔並顯示結果 `_completeAccount`」兩步，`_runUpdate` 先用已存 token 抓第一輪，缺的卡池再開等待畫面（已抓好的先打勾），擷取到的帳號不同時先存原帳號再改更新新帳號。UI 只改抓取進度（頁數、取消按鈕）與表格的相對時間。

**Tech Stack:** Flutter（FVM 釘版）／Dart、Riverpod、`package:http`（`MockClient` 測試）、ARB／gen-l10n。本階段不動 Rust。

**Spec:** `docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md`（〈九〉第 9 點、〈十〉抓取、〈十一〉token 儲存與重用、〈十四〉log、〈十五〉驗收、〈十七〉階段 5）

## Global Constraints

- 抓取請求 **【規格〈十〉】**：`GET {origin}{listPath}?page=<n>&cursor=<cursor>&t=<毫秒時間戳>`，標頭 `Authorization: Bearer <accessToken>`；第一頁 `cursor` 為空字串，之後帶上一頁的 `next_cursor`。回應 `{"code":0,"desc":"ok","data":{"page_size":5,"total_page":N,"current_page":n,"next_cursor":"…","log_data":[…]}}`，紀錄由新到舊。
- 停止條件 **【規格〈十〉】**：本機該卡池有資料時，翻到「這一頁有一筆時間**嚴格早於**本機最新紀錄」就停（整頁保留）；否則翻到 `next_cursor` 為空或 `current_page >= total_page`。`next_cursor` 與這次送出的 cursor 相同視為回應異常（`FormatException`），避免無限翻頁 **【我的決定】**。
- 間隔與重試 **【規格〈十〉，2026-12-16 定值】**：頁與頁、池與池之間等 `rateLimit`（600 ms）；`desc == network_busy` 時等 `rateLimit × 2^n`（n＝1、2、3，即 1.2、2.4、4.8 秒）重試，3 次後仍 busy 就丟 `GachaApiException`（`tokenRejected == false`）。退避時間由 `rateLimit` 推算，測試用 `Duration.zero` 不會真的睡。
- 錯誤分類 **【規格〈十〉】**：`code != 0` 時 `desc` 為 `network_busy` 以外的任何值（含 `gacha_login_expired`、`invalid_ticket`、`invalid_sign`、`invalid_params`、`invalid_time`、`query_failed`、`invalid_lang` 與未知值）→ token 不能用（`tokenRejected == true`），未知值另記 warning 帶 `desc`。HTTP 非 200 → `GachaHttpStatusException`；逾時 → `TimeoutException`；JSON 或欄位型別錯誤 → `FormatException`；以上與非取消造成的 `http.ClientException` 都只算該卡池失敗 **【2026-12-16 規格補充】**。使用者取消（`_cancelTriggered`）造成的 `http.ClientException` 照舊往上丟，整次更新不存。
- 只在卡池翻完時合併該池；中途失敗丟掉該池這次抓到的部分 **【規格〈十〉】**。全部嘗試的卡池都失敗時顯示 `UpdateFailed(_friendlyError(最後一個錯誤))`：`GachaApiException` → `UpdateErrorGachaFailed`；`http.ClientException`、`TimeoutException`、`GachaHttpStatusException` → `UpdateErrorNetwork`；其他 → `UpdateErrorUnexpected` **【我的決定】**。
- token 儲存 **【規格〈十一〉】**：`<playerId>.cred.json` 內容是 `{"<poolId>": {pool_id, role_id, region, world_id, lang, time_offset_seconds, origin, list_path, access_token, captured_at}}`（`captured_at` 為 UTC ISO-8601）。擷取結束、開始抓取前寫入，只覆寫這次取得的卡池。檔案損毀或格式不符 → 當作沒有 token、記 warning、不刪檔；單筆不合法（缺欄位、`pool_id` 不在 5 池內）→ 略過該筆。
- 重用流程 **【規格〈九〉第 9 點、〈十一〉，2026-12-16 使用者決定】**：
  - 非強制重擷時，用目前帳號（`activeUid`）已存、且在需要清單內的卡池 token 依側欄順序抓第一輪。
  - 需要清單（`_neededPools`，首演規則不變）全部抓到 → 直接完成，不開擷取。
  - 否則開等待畫面：`neededPools` 是需要清單全部，`obtainedPools` 預先放第一輪抓到的；自動結束只等沒打勾的；有任何勾就能按「完成」。
  - 第一個收到的 token 屬於別的帳號 → 打勾清空、依新帳號重算需要清單；擷取結束後先把原帳號第一輪結果合併存檔（不顯示），再抓、存新帳號並顯示新帳號的結果。
  - 取消：第一輪有抓到 → 合併存檔、顯示「更新完成」，第一輪失敗（含 token 被拒）的卡池列在 `failedBanners`；第一輪沒抓到任何池 → 清掉進度。
  - 第二輪只抓這次擷取到、而且第一輪沒抓到的卡池；第二輪仍被拒 → 算失敗，不再擷取。
  - 沒存 token、也沒擷取到的卡池不算失敗。
  - `forceRecaptureAndUpdate`（新增帳號、重新擷取）不讀已存 token，直接開擷取，等於第一次使用。
- `failedBanners` 的定義：這個帳號這次送出過請求、但最後沒合併成功的卡池（名稱 key，側欄順序）。
- 伺服器時差 **【規格〈十七〉】**：存檔時 `BannerStorage.serverUtcOffset` 取這次用到的憑證中 `capturedAt` 最新那一個的 `timeOffset`；`languageCode` 也取它的。
- 相對時間 **【規格〈十七〉】**：只改 `sortable_table.dart` 兩處 `relativeTime(record.time, l)`（時間軸沒有相對時間）。`serverUtcOffset` 為 null（匯入、雲端同步來的舊資料）時維持現行行為。`RelativeTimeText` 的呼叫端傳的是真正的時間點，不要動。
- 抓取取消 **【規格〈十〉，2026-12-16 使用者決定】**：`FetchingBanner` 加「取消」按鈕，呼叫既有的 `cancelPreparing`（關閉 HTTP client）；這次抓到的全部不存，token 保留。
- 進度文字 **【使用者決定，2026-12-16】**：`progressPoolStatus` 改為 `(index, total, page, count)`。zh「第 {index} / {total} 個卡池，第 {page} 頁，已新增 {count} 筆」；zh_Hans「第 {index} / {total} 个卡池，第 {page} 页，已新增 {count} 笔」；en "Pool {index} / {total}, page {page}, {count} new"；ja「{total} 件中 {index} 件目のカードプール、{page} ページ目、{count} 件追加」；其餘 27 個語言檔寫英文值。
- 每頁筆數 **【規格〈十〉，2026-12-16 使用者決定】**：Task 7 實測，有效才加參數。
- log **【規格〈十四〉】**：logger `gacha.fetcher`、`gacha.repo`、`gacha.capture`、`gacha.storage`。每頁 fine（`pool_id`、page、筆數）；每池 info（`pool_id`、pages、records、`early_stop`）；錯誤 warning（`pool_id`、`code`、`desc` 或 HTTP 狀態碼）；重用決策 info（stored／reused／needed 的卡池 ID 清單、是否改成別的帳號，UID 一律 `sanitizeUid`）。不記 token、URL query 原文。
- 不動 `rust/`、`rust_builder/`、`README*.md`、Kotlin；`docs/` 只動本計畫、設計文件與調查文件。
- 每個任務的檢查（依序、全部通過才 commit）：`fvm dart format lib/ test/` → `fvm flutter analyze`（`No issues found!`）→ `fvm flutter test`（`All tests passed!`，全套約 60 秒，背景執行並把輸出寫到檔案再讀結尾）。動到 ARB 的任務另加 `fvm flutter gen-l10n` 成功。
- 新宣告一行 `///` dartdoc；註解節制；log 英文；例外寫成 `warning('...', e, st)`。
- commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。不 push、不用 `--no-verify`。
- 工作分支：`silver-palace-a5-fetch`（從 `master` 切出），完成後依使用者選擇合併回 `master`。
- 實機任務由我啟動 App、帶使用者操作，遊戲由使用者操作；測完確認系統代理回到原設定（`ProxyEnable=0`、沒有 `ProxyServer`）。

## Review Focus

1. **同一次十連被切在兩頁之間，而且頁尾剛好等於本機最新時間**：要繼續翻下一頁，否則那一組只抓到一半，合併時對不上錨點。Task 2 加 `keeps paging when a page ends exactly at stopBefore`。
2. **整台電腦斷網時按更新**：每個卡池都丟 `http.ClientException`（不是取消），要顯示「網路連線失敗」，不能在 `lastApiError!` 這種地方當掉，也不能被當成取消而靜靜關掉。Task 3 加 `network errors on every pool show the network error`。
3. **在 `network_busy` 退避或頁間等待時按取消**：這次抓到的都不存、進度關閉，已存 token 保留。Task 3 加 `cancel while fetching saves nothing and keeps tokens`。
4. **憑證檔損毀（手動改過、寫到一半、舊格式）**：當作沒有 token、走擷取，App 不能開不起來或更新卡住。Task 1 加 `corrupt cred file loads as no tokens`。
5. **重新擷取時遊戲登入的是另一個帳號**：原帳號第一輪結果要存在原帳號，新帳號的紀錄不能混進原帳號、反之亦然，最後顯示新帳號。Task 4 加 `recapture from another account saves the first account and updates the captured one`。

---

### Task 1: 憑證檔改存各卡池 token

**Files:**
- Modify: `lib/services/gacha_credential.dart`、`lib/services/gacha_storage.dart`
- Test: `test/services/gacha_credential_test.dart`、`test/services/gacha_storage_test.dart`

**Interfaces:**
- Produces:
  - `Map<String, Object> GachaCredential.toJson()`
  - `static GachaCredential? GachaCredential.fromJson(Map<String, dynamic> json)`：缺欄位、型別不對或 `pool_id` 不在 `gachaTypes` 時回 null。
  - `Future<Map<String, GachaCredential>> GachaStorage.loadPoolCredentials(String playerId)`：沒有檔案回空 map；整份解析失敗回空 map 並記 warning（`sanitizeUid`）、不刪檔；不合法的單筆略過。
  - `Future<void> GachaStorage.putPoolCredentials(String playerId, Map<String, GachaCredential> creds)`：讀現有檔、以 `poolId` 覆寫後用既有 `_atomicWrite` 寫回；記 fine（卡池 ID 清單）。
  - 拿掉沒有呼叫端的 `loadCapturedCredential`、`saveCapturedCredential`；`deleteCapturedCredential` 保留（`delete` 在用）。

- [ ] **Step 1: 寫失敗的測試**

`gacha_credential_test.dart`：
- `toJson and fromJson round-trip every field`：`fromJson(testCredential(...).toJson())` 各欄位相等，`timeOffset` 為 `Duration(hours: 8)`、`capturedAt` 為 UTC 同一時間點。
- `fromJson returns null for an unknown pool or a missing token`：`pool_id: '9999'` → null；拿掉 `access_token` → null。

`gacha_storage_test.dart`（取代原本 `saveCapturedCredential / loadCapturedCredential / deleteCapturedCredential` 那組，以及後面兩處用到舊 API 的測試改用新 API）：
- `putPoolCredentials merges by pool`：先 put `{2001, 1001}`，再 put 新的 `2001`（token 不同）→ load 得到兩筆，`2001` 是新 token、`1001` 不變。
- `corrupt cred file loads as no tokens`：直接把 `123456789.cred.json` 寫成 `'{"2001": '` → `loadPoolCredentials` 回空 map，檔案仍存在。
- `invalid entries are skipped`：檔案內容 `{"2001": <合法>, "9999": {...}, "1001": "x"}` → 只回 `2001`。
- `deleteCapturedCredential removes the file`：put 後 delete → load 回空 map。

UID 一律用假值 `123456789`。

- [ ] **Step 2: 執行，確認失敗**

Run: `fvm flutter test test/services/gacha_credential_test.dart test/services/gacha_storage_test.dart`
Expected: FAIL（`toJson`、`loadPoolCredentials` 未定義）

- [ ] **Step 3: 實作上面 Interfaces 列的方法**

JSON 鍵照 Global Constraints。`GachaStorage` 匯入 `gacha_credential.dart`。

- [ ] **Step 4: 執行，確認通過**

Run: 同 Step 2
Expected: PASS

- [ ] **Step 5: 全套檢查後 commit**

```bash
git add lib/services/gacha_credential.dart lib/services/gacha_storage.dart test/services/gacha_credential_test.dart test/services/gacha_storage_test.dart
git commit -m "feat(storage): store capture tokens per pool"
```

---

### Task 2: GET 翻頁抓取

**Files:**
- Modify: `lib/services/gacha_fetcher.dart`、`test/helpers/fake_gacha_fetcher.dart`
- Test: `test/services/gacha_fetcher_test.dart`（整份改寫，拿掉 `fetchPool is not implemented until phase 5`）、`test/services/gacha_api_exception_test.dart`

**Interfaces:**
- Produces:
  - `GachaApiException(int code, String desc)`（欄位 `message` 改名 `desc`），`bool get tokenRejected => desc != 'network_busy'`。
  - `class GachaHttpStatusException implements Exception { const GachaHttpStatusException(this.statusCode); final int statusCode; }`
  - `Future<FetchedPoolResult> fetchPool({required GachaCredential cred, required http.Client client, DateTime? stopBefore, void Function(int page)? onPage})`：`onPage` 在送出每一頁請求前以 1 起算的頁碼呼叫；回傳紀錄由新到舊、`cardPoolType` 為 `cred.poolId`、`languageCode` 為 `cred.languageCode`。
  - `static const maxBusyRetries = 3;`
  - `FakeGachaFetcher` 覆寫新簽名：記下 `stopBeforeByPool[poolId]`，呼叫 `onPage?.call(1)` 後交給原本的 `onFetch(cred)`；`onFetch` 型別不變，既有呼叫端不用改。
- Consumes: Task 1 無。

- [ ] **Step 1: 寫失敗的測試**

用 `MockClient` 依 `request.url.queryParameters['cursor']` 回應頁面；輔助函式 `page({required List<Map> logs, required String next, int current, int total})` 組出 Global Constraints 的回應格式；`GachaFetcher(rateLimit: Duration.zero)`。

- `fetches every page following next_cursor until it is empty`：三頁各 5、5、2 筆 → 回 12 筆且順序不變；送出的 cursor 依序 `['', 'c2', 'c3']`、page `['1','2','3']`；每個請求的 `Authorization == 'Bearer tok'`、host 與 path 等於 `testCredential()` 的 origin＋listPath、`t` 可被 `int.parse`。
- `stops when current_page reaches total_page`：第 1 頁 `total_page: 1` 但 `next_cursor: 'c2'` → 只送 1 個請求。
- `stops after the page holding a record older than stopBefore`：三頁，`stopBefore` 落在第 2 頁中間 → 送 2 個請求，回 10 筆（第 2 頁整頁保留）。
- `keeps paging when a page ends exactly at stopBefore`：第 1 頁最後一筆時間等於 `stopBefore`、沒有更早的 → 會送第 2 頁。
- `returns no records for an empty first page`：`log_data: []`、`next_cursor: ''` → 空清單、1 個請求。
- `retries network_busy and then succeeds`：前 2 次回 `{"code":-1,"desc":"network_busy"}`、第 3 次正常 → 回該頁紀錄、共 3 個請求。
- `gives up after three network_busy retries`：一直 busy → 丟 `GachaApiException`，`desc == 'network_busy'`、`tokenRejected` 為 false、共 4 個請求。
- `token errors are rejected without retry`：對 `gacha_login_expired`、`invalid_ticket`、`invalid_sign`、`invalid_params`、`invalid_time`、`query_failed`、`invalid_lang`、`something_new` 逐一 → 丟 `GachaApiException`、`tokenRejected` 為 true、1 個請求。
- `non-200 status throws GachaHttpStatusException`：503 → `statusCode == 503`。
- `malformed bodies throw FormatException`：`'not json'`、`'{"code":0,"data":{"log_data":"x"}}'` 都丟 `FormatException`。
- `a cursor that does not advance throws FormatException`：第 2 頁回的 `next_cursor` 等於送出的 `'c2'`、`total_page: 99` → `FormatException`。
- `reports each page to onPage`：三頁 → 收到 `[1, 2, 3]`。
- `records carry the pool and language of the credential`：`testCredential(poolId: '3001', lang: 'c_ja')` → 每筆 `cardPoolType == '3001'`、`languageCode == 'ja'`。

`gacha_api_exception_test.dart` 改成 `GachaApiException carries code and desc`，並驗 `tokenRejected`（`network_busy` false、`invalid_ticket` true）。

- [ ] **Step 2: 執行，確認失敗**

Run: `fvm flutter test test/services/gacha_fetcher_test.dart test/services/gacha_api_exception_test.dart`
Expected: FAIL（`stopBefore`、`desc`、`GachaHttpStatusException` 未定義）

- [ ] **Step 3: 實作 `fetchPool`**

用 `client.get(uri, headers: ...).timeout(timeout)`；`uri` 由 `Uri.parse('${cred.origin}${cred.listPath}').replace(queryParameters: {...})` 組出。`total_page`、`current_page` 以 `int.tryParse('${v}')` 讀（前端也是用 `Number(...)` 讀），`next_cursor` 以 `'${v ?? ''}'` 讀；解析時的 `TypeError` 轉成 `FormatException`。頁與頁之間等 `rateLimit`。log 照 Global Constraints，丟例外前記 warning。移除 `shortcut:` 註解與 `UnimplementedError`，dartdoc 改寫成實際行為。

- [ ] **Step 4: 執行，確認通過**

Run: 同 Step 2
Expected: PASS

- [ ] **Step 5: 修好受影響的呼叫端後跑全套、commit**

`GachaApiException(..).message` 的呼叫端（`gacha_repository.dart`、測試）改用 `desc`；`UpdateErrorGachaFailed` 照舊接 `(code, desc)`，dartdoc 改成「API 回傳的 `desc` 錯誤碼」。

```bash
git add lib/services/gacha_fetcher.dart lib/state/gacha_repository.dart lib/state/update_error.dart test/
git commit -m "feat(fetch): page through the record list with early stop and retries"
```

---

### Task 3: 單輪抓取、存 token 與伺服器時差

**Files:**
- Modify: `lib/state/gacha_repository.dart`、`lib/state/update_progress.dart`
- Test: `test/state/gacha_repository_update_test.dart`、`test/state/gacha_repository_capture_test.dart`（必要時調整）

**Interfaces:**
- Consumes: Task 1 `loadPoolCredentials`／`putPoolCredentials`；Task 2 `fetchPool(stopBefore:, onPage:)`、`tokenRejected`、`GachaHttpStatusException`。
- Produces:
  - `FetchingBanner` 新增必填 `final int page;`（目前抓到第幾頁，1 起算）。
  - 私有累計器（Task 4 沿用）：

    ```dart
    /// 一個帳號這次更新的累計結果。
    class _AccountFetch {
      _AccountFetch(this.existing);
      final BannerStorage existing;
      final merged = <String, List<GachaRecord>>{};   // 已翻完並合併的卡池
      final attempted = <String>{};                    // 這次送出過請求的卡池
      final rejected = <String>{};                     // 最近一次結果是 token 被拒
      final retentionGaps = <String>{};                // 有缺口提示的卡池 ID
      int newRecords = 0;
      Object? lastError;
      GachaCredential? latestCred;                     // capturedAt 最新的憑證
      Set<String> get failed => attempted.difference(merged.keys.toSet());
    }
    ```

  - `Future<void> _fetchInto(_AccountFetch acc, Map<String, GachaCredential> creds, {required GachaFetcher fetcher, required http.Client client})`：依側欄順序抓 `creds` 的卡池；基準清單 `base = acc.merged[pool] ?? acc.existing.banners[pool] ?? []`，`stopBefore = base.firstOrNull?.time`；成功 → `mergeOrderedRecords(fresh, base)`、`hasRetentionGap`（`lastSynced: acc.existing.lastUpdated`）、累加 `newRecords`、從 `rejected` 移除；失敗依 Global Constraints 分類記入 `lastError`／`rejected`。每頁以 `onPage` 更新 `FetchingBanner`。
  - `Future<void> _completeAccount(_AccountFetch acc, {required bool showResult})`：
    - 沒有任何卡池合併成功、但有失敗 → `showResult` 時 `UpdateFailed(_friendlyError(acc.lastError))`，不存檔。
    - 沒有失敗、合併結果全空、既有資料也全空 → `showResult` 時丟 `_NoRecordsException`。
    - 其餘 → 以 `existing.banners` 覆上 `merged` 存檔（`languageCode`、`serverUtcOffset` 取自 `latestCred`），更新 `byUid`、`activeUid`、`setLastActiveUid`、`seedDataLanguageIfUnset`；`showResult` 時跑既有的補圖階段並發 `UpdateCompleted(totalNewRecords: acc.newRecords, failedBanners: <acc.failed 的名稱 key，側欄順序>, retentionGapBanners: ...)`。
  - `_fetchAllBanners` 由這兩個取代並刪除；`_friendlyError` 補上 `TimeoutException`、`GachaHttpStatusException` → `UpdateErrorNetwork`。

本任務的 `_runUpdate`：擷取（照現行 `_runCapture`）→ `putPoolCredentials(roleId, creds)`（失敗記 warning、繼續抓）→ `_fetchInto` → `_completeAccount(showResult: true)`。重用留給 Task 4。

- [ ] **Step 1: 寫失敗的測試**（`gacha_repository_update_test.dart`，沿用 `ScriptedCapture`、`FakeGachaFetcher`、`updateWithCapture`）

- `passes the newest local time of each pool as stopBefore`：本機 `2001` 最新一筆 `2026-12-10 12:00:00`、`3001` 沒資料 → `fetcher.stopBeforeByPool['2001'] == DateTime(2026,12,10,12)`、`['3001'] == null`。
- `saves captured tokens before fetching`：`onFetch` 裡讀 `storage.loadPoolCredentials('123456789')` 已含該卡池。
- `writes the captured timeoffset to serverUtcOffset`：憑證 `timeOffset: Duration(hours: -5)` → 存檔與 `state.byUid` 的 `serverUtcOffset == Duration(hours: -5)`。
- `a network error on one pool fails only that pool`：`3001` 丟 `http.ClientException('down')`，其他成功 → `UpdateCompleted.failedBanners` 只有 3001 的名稱 key，其他池有存。
- `network errors on every pool show the network error`：全部丟 `http.ClientException` → `UpdateFailed(UpdateErrorNetwork)`，存檔不變。
- `rejected tokens on every pool show the gacha error`：全部丟 `GachaApiException(-1, 'invalid_ticket')` → `UpdateFailed(UpdateErrorGachaFailed)`。
- `cancel while fetching saves nothing and keeps tokens`：`onFetch` 等一個 `Completer`；期間呼叫 `repo.cancelPreparing()`，再讓 fetcher 丟 `http.ClientException` → `progress == null`、記錄檔不變、`loadPoolCredentials` 仍有 token。
- `FetchingBanner shows the page reported by the fetcher`：`onFetch` 裡 `state.progress` 是 `FetchingBanner` 且 `page == 1`。
- 既有的 `a failing pool keeps its old records and is reported` 改用 `GachaApiException(-1, 'query_failed')`，期望不變。

- [ ] **Step 2: 執行，確認失敗**

Run: `fvm flutter test test/state/gacha_repository_update_test.dart`
Expected: FAIL

- [ ] **Step 3: 實作 Interfaces 列的變更**

- [ ] **Step 4: 執行，確認通過**

Run: `fvm flutter test test/state/`
Expected: PASS

- [ ] **Step 5: 全套檢查後 commit**

```bash
git add lib/state/gacha_repository.dart lib/state/update_progress.dart test/
git commit -m "feat(update): fetch captured pools, save tokens and the server offset"
```

---

### Task 4: 重用 token、只重擷缺的卡池

**Files:**
- Modify: `lib/state/gacha_repository.dart`
- Create: `test/state/gacha_repository_reuse_test.dart`

**Interfaces:**
- Consumes: Task 3 `_AccountFetch`、`_fetchInto`、`_completeAccount`；Task 1 `loadPoolCredentials`、`putPoolCredentials`。
- Produces:
  - `_runCapture({required String? uid, Set<String> prefetched = const {}})` 回 `Future<Map<String, GachaCredential>?>`：
    - 等待畫面 `neededPools = _neededPools(uid)`，`obtainedPools = prefetched ∪ 已取得`；收集器的自動結束清單是 `neededPools − prefetched`。
    - 第一個 token 的 `roleId != uid` 時改依該帳號重算 `neededPools`，並清空 `prefetched`。
    - 回傳已取得的憑證（可能是空 map：只靠 `prefetched` 按完成）；取消回 null。
  - 新欄位 `Set<String> _prefetched`；`finishCapture` 改成已取得或 `_prefetched` 任一非空就接受。
  - `_runUpdate` 依 Global Constraints「重用流程」實作，順序：
    1. 讀已存 token，抓第一輪。
    2. 需要的都抓到就直接完成；否則開擷取。
    3. 擷取結束後存 token。
    4. 換了帳號就先 `_completeAccount(原帳號, showResult: false)`（原帳號有合併結果時才存）。
    5. 第二輪只抓「擷取到但還沒合併」的卡池。
    6. `_completeAccount(showResult: true)`。
  - `forceRecaptureAndUpdate` 的 dartdoc 改成「不讀已存 token，直接擷取」。

- [ ] **Step 1: 寫失敗的測試**

輔助：`seedTokens(storage, uid, pools)` 以 `putPoolCredentials` 存 `testCredential(poolId: p)`；`FakeGachaFetcher` 依卡池回紀錄或丟 `GachaApiException(-1, 'invalid_ticket')`。帳號 `123456789`（A）、`987654321`（B）。

- `valid stored tokens update without opening capture`：A 存 5 池、都有效 → `capture.starts == 0`，`fetchedPools` 依側欄順序 `['2001','3001','1001','1002','4001']`，`UpdateCompleted.failedBanners` 為空。
- `debut is not requested once 50 local debut records exist`：A 本機首演 50 筆、存了其餘 4 池 → `capture.starts == 0`，沒抓 4001。
- `rejected stored tokens open capture with fetched pools pre-ticked`：A 存 5 池、`3001` 被拒 → 等待畫面 `neededPools` 5 個、`obtainedPools == {2001,1001,1002,4001}`；送 A 的 3001 新 token（fake 改為成功）→ 自動結束、只再抓 3001、`failedBanners` 為空、憑證檔的 3001 是新 token。
- `Finish without new tokens completes with the stored pools`：A 存 4 池（缺 4001）、都有效 → 等待畫面 `obtainedPools` 4 個；`repo.finishCapture()` → `UpdateCompleted.failedBanners` 為空，沒抓 4001。
- `cancel during recapture keeps round one and lists rejected pools as failed`：A 存 5 池、`3001` 被拒 → `cancelCapture()` → 存檔有其餘 4 池的新紀錄，`failedBanners == [3001 的名稱 key]`。
- `cancel during recapture with nothing fetched clears progress`：A 存 5 池全被拒 → `cancelCapture()` → `progress == null`、記錄檔不變。
- `a pool rejected again after recapture fails without a second capture`：`3001` 一律被拒 → 送新 token 後 → `capture.starts == 1`、`failedBanners == [3001]`。
- `recapture from another account saves the first account and updates the captured one`：A 存 5 池、`3001` 被拒 → 送 B 的 `2001` token → 等待畫面打勾清空、`neededPools` 依 B 重算；按完成 → A 的記錄檔有第一輪 4 池的紀錄，B 的記錄檔只有 2001，`activeUid == B`，`UpdateCompleted` 是 B 的結果（`totalNewRecords` 只算 B）。A 的紀錄都不在 B，B 的也不在 A。
- `forceRecapture ignores stored tokens`：A 存 5 池 → `forceRecaptureAndUpdate()` 期間在擷取開始前 `fetchedPools` 為空、`capture.starts == 1`。
- `no stored tokens opens capture for every needed pool`：A 沒有憑證檔 → 等待畫面 `obtainedPools` 為空、`neededPools` 5 個。

- [ ] **Step 2: 執行，確認失敗**

Run: `fvm flutter test test/state/gacha_repository_reuse_test.dart`
Expected: FAIL（現行流程一律先擷取）

- [ ] **Step 3: 實作 Interfaces 列的變更**

- [ ] **Step 4: 執行，確認通過**

Run: `fvm flutter test test/state/`
Expected: PASS（含 `gacha_repository_capture_test.dart` 的既有擷取行為）

- [ ] **Step 5: 全套檢查後 commit**

```bash
git add lib/state/gacha_repository.dart test/state/gacha_repository_reuse_test.dart
git commit -m "feat(update): reuse stored tokens and recapture only missing pools"
```

---

### Task 5: 抓取進度的頁數與取消按鈕

**Files:**
- Modify: `lib/widgets/update_progress_dialog.dart`、`lib/state/gacha_repository.dart`（`cancelPreparing` dartdoc 改成「取消準備或抓取中的 HTTP 請求」）、`lib/l10n/app_*.arb`（31 個）
- Test: `test/widgets/update_progress_dialog_test.dart`

**Interfaces:**
- Consumes: Task 3 `FetchingBanner.page`。
- Produces: `l.progressPoolStatus(index, total, page, count)`。

- [ ] **Step 1: 寫失敗的測試**

- `fetching shows the page and a cancel button`：`FetchingBanner(displayName: <2001 的 nameKey>, poolIndex: 1, poolCount: 5, newRecordsSoFar: 3, page: 12)` → 找得到 `l.progressPoolStatus(1, 5, 12, 3)` 的文字；點 `l.actionCancel` → fake repo 的 `cancelPreparing` 被呼叫 1 次（測試檔的 fake 加計數）。
- `fetching dialog does not overflow`：360×640 與 1280×800、`textScaler` 1.0 與 2.0，`tester.takeException()` 為 null。

- [ ] **Step 2: 執行，確認失敗**

Run: `fvm flutter test test/widgets/update_progress_dialog_test.dart`
Expected: FAIL

- [ ] **Step 3: 改 ARB 與對話框**

31 個 ARB 的 `progressPoolStatus` 與 `@progressPoolStatus` placeholders 依 Global Constraints 改寫（加 `page` int）。`FetchingBanner` 的 actions 改成一個 `TextButton.icon(Icons.close, l.actionCancel)` 呼叫 `r.cancelPreparing`，樣式同 `Preparing`。跑 `fvm flutter gen-l10n`。

- [ ] **Step 4: 執行，確認通過**

Run: 同 Step 2
Expected: PASS

- [ ] **Step 5: 全套檢查後 commit**

```bash
git add lib/ test/widgets/update_progress_dialog_test.dart
git commit -m "feat(update): show the fetched page and allow cancelling a fetch"
```

---

### Task 6: 紀錄相對時間依伺服器時差換算

**Files:**
- Modify: `lib/models/gacha_record.dart`、`lib/widgets/data/sortable_table.dart`、`lib/pages/banner_page.dart`
- Test: `test/models/gacha_record_test.dart`、`test/widgets/data/sortable_table_test.dart`

**Interfaces:**
- Produces:
  - `DateTime serverWallTimeToUtc(DateTime wall, Duration offset)`（放在 `parseGachaTime` 旁）：把伺服器牆上時間的各欄位當成 UTC 再減 `offset`。
  - `SortableTable` 新增 `final Duration? serverUtcOffset;`（可選，預設 null）。兩處相對時間改用 `offset == null ? record.time : serverWallTimeToUtc(record.time, offset)`；絕對時間照舊顯示牆上時間。
  - `banner_page.dart` 傳 `serverUtcOffset: activeData.serverUtcOffset`。

- [ ] **Step 1: 寫失敗的測試**

- `serverWallTimeToUtc subtracts the server offset`：`serverWallTimeToUtc(DateTime(2026,12,16,7), Duration(hours: -5)) == DateTime.utc(2026,12,16,12)`；`Duration(hours: 8)` 時 `DateTime(2026,12,16,20)` → `DateTime.utc(2026,12,16,12)`。
- `relative time uses the server offset`（sortable_table_test，桌面與手機寬度各一）：`offset = Duration(hours: -5)`、紀錄時間設成「此刻的伺服器牆上時間」（`DateTime.now().toUtc().add(offset)` 的各欄位組成非 UTC 的 `DateTime`）→ 畫面有 `l.relativeNow` 的文字。

- [ ] **Step 2: 執行，確認失敗**

Run: `fvm flutter test test/models/gacha_record_test.dart test/widgets/data/sortable_table_test.dart`
Expected: FAIL

- [ ] **Step 3: 實作 Interfaces 列的變更**

- [ ] **Step 4: 執行，確認通過**

Run: 同 Step 2
Expected: PASS

- [ ] **Step 5: 全套檢查後 commit**

```bash
git add lib/models/gacha_record.dart lib/widgets/data/sortable_table.dart lib/pages/banner_page.dart test/
git commit -m "feat(records): compute relative times in the server time zone"
```

---

### Task 7: 實測每頁筆數參數（實機，使用者操作遊戲）

**Files:**
- Create（不 commit）：`<scratchpad>/probe_page_size.dart`
- Modify: `docs/白銀之城抽卡紀錄調查.md`（〈紀錄列表〉）；有效時另改 `lib/services/gacha_fetcher.dart`、`test/services/gacha_fetcher_test.dart`

- [ ] **Step 1: 啟動 App 取得 token**

`fvm flutter run -d windows`，帶使用者按「更新資料」、在遊戲裡開破幕紀錄切一個卡池後按完成。確認 `%APPDATA%\tw.reh\silver_palace_revelation_gacha_analyzer\gacha_data\` 下有 `*.cred.json`，結束 App，確認代理已還原。

- [ ] **Step 2: 寫探測腳本並執行**

用 `dart:io` 的 `HttpClient`。參數：憑證檔路徑、卡池 ID。對 `page_size`、`size`、`limit`、`per_page`、`pageSize`、`count` 各帶值 `20` 只請求第 1 頁，每次間隔 1 秒。每行只印 `param code desc page_size log_count total_page`，**不印 token、role_id、完整網址**。

Run: `fvm dart run <scratchpad>/probe_page_size.dart "<cred 檔>" 2001`
Expected: 6 行結果

- [ ] **Step 3: 依結果處理**

- 有參數讓 `log_count > 5`：再試 50、100 找出上限，`fetchPool` 加上該參數與上限值（常數，dartdoc 註明實測日期）；`fetches every page following next_cursor until it is empty` 加斷言 query 帶該參數。調查文件記結果，再跑全套後 commit `feat(fetch): request larger pages`。
- 都無效：只在調查文件記「2026-12-16 實測以下參數皆被忽略」，commit `docs: record that the record list ignores page size parameters`。

---

### Task 8: release 版實機驗收（使用者操作遊戲）

**Files:**
- Modify: `docs/白銀之城抽卡紀錄調查.md`（token 有效期）、設計文件〈十六〉（已驗證事項）

- [ ] **Step 1: 建置並啟動 release 版**

Run: `fvm flutter build windows --release`，啟動 `build\windows\x64\runner\Release\` 下的執行檔。
Expected: 建置成功、App 開啟。

- [ ] **Step 2: 依序驗收，每項記下結果**

1. 第一次擷取（〈十五〉1）：先用「新增帳號」強制重擷，遊戲裡有的卡池都取得並抓回。由使用者比對各池筆數與遊戲內紀錄頁一致，首演不在選單時按「完成」繼續。若帳號有限定五星，順便確認 `level` 4 的假設（〈五〉）。
2. 再按「更新資料」（〈十五〉2）：不開等待畫面，直接抓完、新增 0 筆、很快結束（提早停止）。記下 token 取得時間，之後每次測試都看是否仍有效，補進調查文件。
3. 讓一個 token 失效：結束 App，把憑證檔裡一個卡池的 `access_token` 改成 `x`，重開按更新。等待畫面列全部、其餘打勾；在遊戲切到那個卡池後自動結束並抓完；憑證檔換成新 token。
4. 抓取中取消：用「新增帳號」重擷後在抓取時按取消。進度關閉、紀錄數不變；再按「更新資料」不必回遊戲。
5. 代理殘留（〈十五〉3）：系統代理設成假的 `127.0.0.1:7890`（啟用），開始擷取後用工作管理員結束 App。重開後代理回到 `127.0.0.1:7890`、備份檔已刪除、log 有清理紀錄，最後還原成使用者原設定。
6. 只解密抽卡網域（〈十五〉4）：擷取中用瀏覽器開一般 HTTPS 網站，憑證是原網站的。
7. 換遊戲語言（〈十五〉5）：遊戲改成英文後重擷並抓取，紀錄不重複、不遺失（筆數與換語言前相同，加上新抽的）。之後改回原語言。
8. 版面：抓取畫面在一般視窗與縮到最窄時都不溢出。

- [ ] **Step 3: 更新文件並 commit**

調查文件補 token 有效期觀察；設計文件〈十六〉把驗證過的項目改成已驗證（附日期）。

```bash
git add "docs/白銀之城抽卡紀錄調查.md" docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md
git commit -m "docs: record phase 5 real-machine results"
```
