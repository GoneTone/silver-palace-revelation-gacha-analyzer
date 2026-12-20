# 子專案 C4：文件與驗收 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 Android 擷取（C1～C3）寫進所有對外與對內文件，並完成規格〈十六〉剩下的實機驗收，讓子專案 C 可以整體合併回 master。

**Architecture:** 這一階段只改文件與一行工具註解，不改程式。對外文件（README ×4、隱私權政策）照實描述「選擇性本機代理＋讀錯誤頁網址」；對內文件（調查文件、移植筆記、發版流程、規格）記錄實作結果與踩雷。驗收只剩〈十六〉第 1 項（從未配對開始走配對引導），其餘項目對到〈三〉既有的實機結果。

**Tech Stack:** Markdown；驗證用 `git grep` 與一支一次性的 Python 交叉引用檢查。

**Spec:** `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`（範圍〈二〉第 8 項、〈八〉的 Play 申報、〈十六〉驗收）。另參考 `2026-12-19-silver-palace-c3-persistent-reader-design.md`（第七、十三節）與 `2026-12-19-silver-palace-c3-overlay-prompt-design.md`。

## Global Constraints

- **語言**：所有給使用者看的文字（回報、進度、工具 description、提問）用繁體中文（台灣）。commit message 用英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- **標點**：CJK 文件一律全形標點；中日文與英數字之間空一格。
- **使用者已決定**：移植筆記「改寫成白銀之城版」（保留仍適用的通用踩雷，取得紀錄的章節改寫成白銀之城的做法，刪掉鳴潮限定的項目與「給原神參考」的定位）；截圖「都留到發布前再拍」：C4 不拍任何截圖，README 的截圖段落（含 alt 文字）與 `tool/capture_store_screenshots.py` 的拍法都不動。
- **隱私**：文件、commit、範例一律不得出現使用者的 UID、email 或個人資料；需要 UID 時用假的 `123456789`。不寫 token、ticket、role_id 或完整網址。
- **照實寫**：每一句對外說明都要能在程式裡找到對應行為。不能寫「不解密」以外的保證，不能把鳴潮版量到的數據寫成白銀之城的實測。
- **裝置操作一律先問**：安裝或啟動 App、解除配對、改 ADB 代理、推檔、強制停止、`pm revoke`、重開機、開模擬器，每一次都要先問使用者，之前的同意不延用。這條**優先於執行技能的「不要停下來」**。每次實機測試後確認 `settings get global http_proxy` 是 `null`。Git Bash 對 `/data/...`、`/sdcard` 路徑加 `MSYS_NO_PATHCONV=1`。
- **不能要求使用者測首演劇目（4001）**：使用者帳號的新手池已消失，「5 個卡池全部讀完」在這個帳號不可能發生。
- **release 版實跑**：依使用者的規則，release 版實機實跑只在正式公開發布後才需要；〈十六〉第 6 項記為發布前再跑，不在 C4 做。
- **提交前檢查**（每次 commit 前依序）：`fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`）。已知偶發：`log_service_test` 的 "clearAll…" 與 `gacha_repository_test`，失敗時重跑。
- **提交方式**：`git add -- <路徑>` 後 `git commit -- <路徑>`，只提交本任務的檔案。不要 push。
- **驗證方式**：這是文件計畫，沒有可先失敗的單元測試。每個任務的「Expected」都是 `git grep` 或檢查腳本的輸出；先跑一次看到殘留（等同 RED），改完再跑一次看到乾淨（GREEN）。

## Review Focus

1. **對外說明和程式不符**：README、隱私權政策的每一句（例如 root 是否需要 Wi‑Fi、`WRITE_SECURE_SETTINGS` 的用途、讀畫面的範圍）都要對到程式。Task 4、5 各有一步逐句對照程式並列出依據。
2. **翻譯裡引號內的 UI 名稱**：en、zh-Hans、ja 的 README 與隱私權政策英文段，引號內的按鈕與頁面名稱要逐字取自該語言的 ARB，不能自己翻。Task 4 有一步用 `git grep` 比對。
3. **移植筆記重新編號後，交叉引用指錯條目**：Task 3 有一支檢查腳本，確認每個「#N」都指到存在的標題，而且內容主題相符。
4. **鳴潮版的實測被讀成白銀之城的**：移植筆記保留的日期、機型、數據與內測玩家事件都要標「鳴潮版」。Task 3 的殘留掃描會抓沒有標記的。
5. **改名的標題錨點斷掉**：隱私權政策改了 Android 段的標題。Task 5 確認 repo 內沒有連到舊錨點的連結（目前沒有）。

---

### Task 1: 調查文件〈手機版〉補上 C2～C3 的結果

**Files:**
- Modify: `docs/白銀之城抽卡紀錄調查.md`（〈手機版（Android）〉約第 276～327 行、〈尚未驗證〉）

**Interfaces:**
- Consumes: 規格〈三〉「C3 實機驗收」表、常駐讀取器規格第七、十三節、懸浮提示規格。
- Produces: 無（之後的任務不依賴它）。

- [ ] **Step 1: 看殘留**

Run: `git grep -n "uiautomator dump" -- docs/白銀之城抽卡紀錄調查.md`
Expected: 第 304 行附近的「`uiautomator dump` 讀得到」與「先前評估、未採用」那段各有命中。

- [ ] **Step 2: 改寫〈可行方向〉之後的內容**

- 第 304 行保留「`uiautomator dump` 讀得到」這個 2026-12-18 的實驗結果（它是當時的工具），句末補一句：正式實作改用常駐讀取程式讀錯誤頁，見下方 C3。
- 在「C1 實機驗證結果」清單之後新增一小段 **C3 的結果**（約 5～7 行），內容只摘要並指向規格，不重抄表格：
  - `uiautomator dump` 每次要 2～3 秒，改成用 `app_process` 啟動的常駐讀取程式（UiAutomation）。從擋下到跳出提示 0.05～0.15 秒（規格〈三〉C3 表「擷取一輪」）。
  - 讀取程式只走訪遊戲套件的視窗，只送出含抽卡網域的文字，畫面文字不寫 log。App 和讀取程式連線時互相驗證 token（常駐讀取器規格第七節）。
  - 遊戲內的進度提示從 Toast 改成懸浮提示，因為背景 App 的 Toast 有次數上限，第 4 個卡池的提示會被丟掉（懸浮提示規格第一節）。
  - 在遊戲大廳停留 3 分 29 秒後擷取仍不中斷；完成、取消、強制停止後代理都在 1 秒內還原；擷取中重開機，下次開 App 會還原（〈三〉C3 表）。
- 結尾的「詳細設計見」改成列出三份規格：C 規格、常駐讀取器規格、懸浮提示規格。

- [ ] **Step 3: 更新〈尚未驗證〉**

只改「防作弊系統」這一條：補上 Android 的選擇性代理在 C1～C3 實測（最長約 4 分鐘）沒有觀察到異常，長期影響仍未驗證。其他條目不變。

- [ ] **Step 4: 驗證**

Run: `git grep -n -E "persistent-reader|overlay-prompt" -- docs/白銀之城抽卡紀錄調查.md`
Expected: 至少兩行命中（兩份規格的引用）。

Run: `git grep -n "Toast" -- docs/白銀之城抽卡紀錄調查.md`
Expected: 只出現在說明「改成懸浮提示」的那一句。

- [ ] **Step 5: 提交前檢查並提交**

```bash
git add -- docs/白銀之城抽卡紀錄調查.md
git commit -m "docs(investigation): record the C3 reader and overlay results for Android" -- docs/白銀之城抽卡紀錄調查.md
```

---

### Task 2: 移植筆記：開頭與取得紀錄的章節改成白銀之城

**Files:**
- Modify: `docs/Android移植筆記.md`（開頭第 1～9 行、〈一〉#1～#3、〈六〉#19～#21、〈十五〉#51～#53）

**Interfaces:**
- Consumes: C 規格〈三〉〈四〉〈六〉〈九〉、常駐讀取器規格、懸浮提示規格。
- Produces: Task 3 依賴的兩件事。(1) 新的〈十五〉標題叫「擷取的實作細節」，條目暫時編成 #51 起。(2) 開頭定義的「鳴潮版」標記寫法：`（鳴潮版實測，YYYY-MM-DD）`。

- [ ] **Step 1: 看殘留**

Run: `git grep -c -E "Client\.log|喚取|手動輸入|READ_EXTERNAL|直接讀|飛航模式|WuWa Tracker|原神" -- docs/Android移植筆記.md`
Expected: 數字大於 0（記下來，Step 6 對照）。

- [ ] **Step 2: 開頭（第 1～9 行）改寫**

- 標題維持「Android 移植筆記（踩雷與處理方式）」。
- 第一段改成：這是白銀之城破幕卡池分析 Android 版的踩雷與處理方式。本專案從鳴潮版複製而來，建置、版面、雲端同步、Play、廣告等章節沿自鳴潮版移植 Android 時的紀錄；取得紀錄的章節（一、六、十五）是白銀之城自己的做法。
- 拿掉「給原神版參考」、總體設計連結，以及「**通用**／**鳴潮限定**」的標示說明。
- 改成兩行說明：
  - 沿自鳴潮版的日期、機型與數據，標成 `（鳴潮版實測，YYYY-MM-DD）`。
  - 鳴潮版的設計文件只在鳴潮版 repo（`wuthering-waves-convene-gacha-analyzer` 的 `docs/superpowers/`），本 repo 沒有。

- [ ] **Step 3: 〈一〉改寫成白銀之城的取得方式**

- #1 標題改成「攔截在 Android 上不可行」，內容保留，句末補：白銀之城也不行，見調查文件〈手機版〉。
- #2 改寫成「選擇性代理＋讀錯誤頁網址」，用表格列出 root 與無線偵錯兩種讀取方式。每列都要寫：怎麼拿到 shell、怎麼設定與還原代理（shell 的 `settings put global http_proxy`；結束時 Kotlin 以 `WRITE_SECURE_SETTINGS` 還原，看門狗作為後援）、讀取程式用什麼身分執行。
  - 刪掉「直接讀」「手動輸入」兩列，以及 `logAccessMethod`／`ClientLogSource` 那句。改成：依 root → 無線偵錯的順序判斷（C 規格〈六〉）；Android 10 以下且沒有 root 的裝置不支援。
  - 「無線偵錯的實測重點」那串保留，只把「鳴潮」字樣與「讀 log」改成擷取。
  - 「Google Play 的風險」段改寫：`specialUse` 前景服務要申報並附示範影片（見 `docs/release.md`），懸浮提示要「顯示在其他應用程式上層」權限，自我配對 ADB 的揭露照舊。
- #3「鳴潮的 log 位置和格式」整條刪除。`<queries>` 的提醒移到〈十五〉的遊戲套件那條。

- [ ] **Step 4: 〈六〉只保留仍適用的配對與 shell 內容**

- 章節標題改成「六、無線偵錯與 shell 的實作細節」，設計連結依開頭的規則標成鳴潮版。
- #19 刪除以下三處：`Client.log` 大小與讀取速度那一點（第 219 行）、「飛航模式取得網址」整段、「WuWa Tracker 的其他方式」整段。「讀不到長度不能當成 0」那一點（第 220 行）是讀 log 專用，也刪除。
- #20 刪除以下三處：儲存權限「不要再詢問」那點（Android 10 以下直接讀檔）、「輸入法的自動校正會改網址」那點（手動輸入）、「流程」那段「判斷完讀取方式前不要顯示開啟鳴潮」。
  - 最後這段要先確認 `checkingLogAccess` 在 `lib/` 仍存在（目前有 4 個檔案）。存在的話保留，把「開啟鳴潮」改成「開啟白銀之城」，「讀取遊戲 log 檔」改成目前 ARB 的對應字串；不存在就刪除。
  - 其餘各點把「鳴潮」改成「遊戲」或「白銀之城」，「喚取記錄」改成「破幕紀錄」，配對名稱 `wuwa-*` 改成程式裡實際用的名稱（`git grep -n "pairing name\|serviceName\|kPairingName" -- lib android` 查）。
- #21 刪除「假的 `Client.log`」那點；其他測試技巧保留。

- [ ] **Step 5: 〈十五〉換成「擷取的實作細節」**

刪掉 #51 與 #52（舊的鳴潮版內容）、#53 的症狀描述裡「等待喚取記錄」的寫法。改成以下條目，每條 3～8 行，結論要寫進來，細節指向規格：

1. **只擋抽卡網域的 `CONNECT`**：整台斷網拿不到 ticket，因為 `login.elementagames.com` 也走系統代理。見 C 規格〈三〉表第 4 輪、〈七〉。
2. **看門狗要 `trap '' HUP`**：ADB 舊版 `shell:` 服務結束時會 SIGHUP 背景行程。見 C 規格〈三〉C1、〈九〉。
3. **`dumpsys` 的 stderr 要丟掉**：`grep -m1` 提早結束會印 `Broken pipe`，混進輸出（調查文件 C1 結果）。
4. **常駐讀取程式取代 `uiautomator dump`**：
   - 內容：`app_process` 啟動、只走訪遊戲視窗、雙向驗證 token、`MIN_REREAD_MS` 50 ms、退化原因、速度數據。
   - 依據：常駐讀取器規格第五、七、十三節。
5. **遊戲內提示用懸浮視窗，不用 Toast**：
   - 內容：背景 Toast 的次數上限，以及權限名稱各廠牌不同所以不寫名稱。勿擾模式下提示照常出現、只是不震動。
   - 依據：懸浮提示規格、C 規格〈三〉C3 表。
6. **遊戲套件用開頭比對**：
   - 內容：`silver_palace_game_package.dart` 是單一來源，開頭 `com.elementagames.silverpalace`，已知版本 `.google`；套件名稱會組進 shell 指令，只接受正規表示式那種寫法；manifest `<queries>` 的處理。
   - 依據：程式本身。要先讀過 `lib/services/android/silver_palace_game_package.dart` 與 `LogAccessChannel.kt` 再寫。
7. **flutter_adb 斷線後的 `Broken pipe` 與取消卡住**：原 #53 內容保留（`guardAdbZone` 仍在 `flutter_adb_session.dart`），把「等待喚取記錄時」「切換版本」改成擷取中與取消；「順帶發現」那段保留。

- [ ] **Step 6: 驗證**

Run: `git grep -n -E "Client\.log|喚取|手動輸入|READ_EXTERNAL|飛航模式|WuWa Tracker|原神|開啟鳴潮" -- docs/Android移植筆記.md`
Expected: 命中只剩〈一〉～〈六〉、〈十五〉以外的章節（那些留給 Task 3）。用 `awk` 對行號確認：命中行都不在這三個章節的範圍內。

- [ ] **Step 7: 提交前檢查並提交**

```bash
git add -- docs/Android移植筆記.md
git commit -m "docs(android): rewrite the port notes' capture sections for Silver Palace" -- docs/Android移植筆記.md
```

---

### Task 3: 移植筆記：其餘章節逐條處理、重新編號

**Files:**
- Modify: `docs/Android移植筆記.md`
- Modify: `tool/capture_store_screenshots.py`（只改第 6 行對 #54 的引用編號）

**Interfaces:**
- Consumes: Task 2 定義的鳴潮版標記與〈十五〉新條目。
- Produces: 編號連續的筆記，所有內部引用統一寫成「#N」。

- [ ] **Step 1: 逐條處理**

共通規則（表格沒寫到的地方也照這幾條）：

- 標題的「（通用…）」標示拿掉「通用」兩字，保留其餘註記（例如「（看磁碟配置）」）。
- 「（子專案 N）」改成「（鳴潮版子專案 N）」或直接刪掉。
- 設計連結照開頭的規則處理。
- 每條保留的內容，提到的程式識別字、檔案、設定都要先 `git grep` 確認本 repo 還有。沒有的就刪掉那一句，或依下表處理。
- 描述本專案現況的名稱換成白銀之城的：資料夾 `silver_palace_revelation_gacha_analyzer`、破幕紀錄、卡池名稱。
- 鳴潮版的事件與數據照實保留，標上鳴潮版標記，不可改成白銀之城的實測。

| 條目 | 處理 | 理由 |
|---|---|---|
| #4、#6、#8、#10～#13、#15 | 保留，只套共通規則 | 本 repo 仍適用 |
| #5 | 保留；「依 `isAndroidProvider` 把 Android 分到讀 log 的流程」改成分到 Android 擷取流程 | 讀 log 已移除 |
| #7 | 保留 | `super_clipboard`、`cargokit_gradle9_shim.gradle` 仍在 |
| #9 | 刪掉 `flutter_inappwebview_windows` 那段；保留 `subst` 與 CI `D:\s` worktree（`super_native_extensions` LNK1104） | inappwebview 已在 D 移除；`release.yml` 仍有 `D:\s` |
| #14 | 保留，原神那句刪掉 | 歷史仍有參考價值 |
| 〈四〉#16、#17 | 整節刪除 | `flutter_inappwebview` 與立繪擷取已移除，CMP0175 與 `_SILENCE_…` workaround 也不在了 |
| #18 | 改寫成「下載圖片一律用檔頭檢查」：保留檔頭檢查與 `.non_image_purged_v1` 一次性清理（說明來自鳴潮版 encore 事件），刪掉 encore 網址細節 | 標記檔仍在 `item_image_index.dart` |
| 〈七〉#22～#25 | 保留；#24 的原神版實機那句改成鳴潮版標記，「手動輸入對話框溢出」改寫成一般對話框輸入框 | 本 repo 沒有手動輸入 |
| 〈八〉#26～#28 | 保留 | 套件仍在 |
| 〈九〉#29～#33 | 保留；#33 整條標鳴潮版實測 | 帳號數、圖片數是鳴潮版的 |
| 〈十〉#34～#39 | 保留；#35 的「鳴潮玩家遍及全球」改成「玩家遍及全球」，匯出格式範例的 `app` 值改成本 repo 實際的值（`git grep -n "\"app\"" -- lib/services/accounts_export.dart` 查） | |
| #40 | 保留；私鑰路徑改成 `%APPDATA%\silver_palace_revelation_gacha_analyzer\ca`（與隱私權政策一致）；原神那句刪掉 | |
| 〈十一〉#41～#43、#45 | 保留；量測表格與數字標鳴潮版實測，「武器活動」等鳴潮頁名保留原文並在標記中說明 | 是鳴潮版量的 |
| #44 | 刪掉「等待擷取：每秒輪詢 Client.log」那點，以及處理裡的 `PollingClientLogWatch` 那點；「量法」的「喚取記錄頁」改成「破幕紀錄頁」 | 讀 log 已移除 |
| 〈十二〉#46～#48 | 保留；#46 的 claude.ai 示意圖與鳴潮版計畫連結標鳴潮版 | |
| #49 | 刪掉「怎麼找官方翻譯」整段（鳴潮的 aki 網址）與「原神」那點，改成一句：白銀之城的官方用語來源見 `docs/術語表.md`〈來源〉。刪掉「手動輸入對話框」「Client.log 叫什麼」兩點；其餘保留，「12 個卡池」改成「卡池名稱」 | 本 repo 的用語來源已寫在術語表 |
| 〈十四〉#50 | 保留 | `google_mobile_ads` 仍在 |
| 〈十六〉#54 | 內容不動。節首加一行：本節與 `tool/capture_store_screenshots.py` 仍是鳴潮版的拍法，發布前重拍截圖時一起改成白銀之城 | 使用者決定截圖留到發布前 |
| 〈十七〉#55 | 保留；「WinDivert」整段刪除，「Rust crate（`rust/`、`rust_capture_helper/`）」改成只寫 `rust/` | `rust_capture_helper/` 已不存在 |
| 〈十八〉#56 | 改寫「請放心」「原理段」兩點：Android 版改成只擋抽卡網域、讀錯誤頁網址；刪掉「三種讀取方式」。其餘保留 | 對應 Task 4 的新 README |

- [ ] **Step 2: 重新編號並統一引用寫法**

刪掉的條目讓編號出現空缺，全部改成從 #1 連續編號，章節順序不變。內文所有「第 N 節」「第 N 條」「#N」「見 N」一律改寫成新的「#N」。同時把 `tool/capture_store_screenshots.py` 第 6 行的 `#54` 改成截圖條目的新編號。

- [ ] **Step 3: 交叉引用檢查**

Run（在 scratchpad 寫一次性腳本，不進 repo）：

```bash
python - docs/Android移植筆記.md <<'EOF'
import re, sys
t = open(sys.argv[1], encoding='utf-8').read()
heads = {int(n) for n in re.findall(r'^### (\d+)\. ', t, re.M)}
assert sorted(heads) == list(range(1, max(heads) + 1)), 'numbering has gaps'
refs = {int(n) for n in re.findall(r'#(\d+)', t)}
bad = sorted(refs - heads)
old = re.findall(r'第 ?\d+ ?[節條]', t)
print('items', max(heads), 'dangling', bad, 'old-style', old)
EOF
```

Expected: `dangling []`、`old-style []`，沒有 assert 錯誤。接著逐一打開每個「#N」引用，確認指到的條目主題相符。

Run: `git grep -n "移植筆記" -- tool/capture_store_screenshots.py`
Expected: 引用的編號等於「Play 商店截圖」那條的新編號。

- [ ] **Step 4: 殘留掃描**

Run: `git grep -n -E "鳴潮|喚取|kuro|wuwa|wuthering|encore|原神|Client\.log" -- docs/Android移植筆記.md`
Expected: 每一行命中都屬於以下三種之一：鳴潮版標記或出處說明、#54 原封不動的內容、#18 說明清理標記來源的那句。其他命中就修掉。

- [ ] **Step 5: 提交前檢查並提交**

```bash
git add -- docs/Android移植筆記.md tool/capture_store_screenshots.py
git commit -m "docs(android): prune the inherited port notes and renumber them" -- docs/Android移植筆記.md tool/capture_store_screenshots.py
```

---

### Task 4: README ×4 的 Android 說明

**Files:**
- Modify: `README_ZH-HANT.md`、`README.md`、`README_ZH-HANS.md`、`README_JA-JP.md`

**Interfaces:**
- Consumes: 各語言 ARB 的 `progressCaptureFinish`、`progressOpenGameHintAndroid`、`capturePoolRead`、`setupStart`、`logAccessMethodWireless`、`gachaTypeDebutPerformance`。
- Produces: 無。

**下面的繁中文案要先給使用者確認，確認後才翻譯其他三語。** 截圖段落與 alt 文字不動。

- [ ] **Step 1: 繁中第 13 行（Android 原理段）換成**

> Android 版的原理是按下「更新資料」後，App 會在手機上啟動一個本機轉送代理，並透過 root 或系統內建的「無線偵錯」暫時把手機的系統代理指向它。這個代理只擋下白銀之城抽卡網域（`*-gacha.silverpalacegame.com`）的連線，其他連線原樣轉送、不解密。連線被擋下後，遊戲會顯示「網頁無法使用」的錯誤頁，上面帶著查詢破幕紀錄用的網址；App 只讀取遊戲畫面上的這個網址，不改動它，直接用來取得查詢參數。擷取結束後會立即還原系統代理並中斷連線，如果無線偵錯是本 App 打開的，也會一併關閉。

- [ ] **Step 2: 繁中第 17 行「請放心」段，把 Android 那半句換成**

> Android 版只會擋下白銀之城抽卡網域的連線、讀取遊戲錯誤頁上的網址，不解密任何連線。

- [ ] **Step 3: 繁中「### Android」使用步驟（第 48～52 行）換成**

> 1. 第一次按下「更新資料」時，有 root 的裝置會直接使用 root；其他裝置 App 會引導你設定系統內建的「無線偵錯」，依畫面指示配對一次（需要 Android 11 以上、連上 Wi‑Fi、允許通知），之後 App 會自己開關無線偵錯。Android 10 以下且沒有 root 的裝置不支援。
> 2. 按下「更新資料」後切到遊戲開啟破幕紀錄，依序切換「破幕類型」下拉選單的每個卡池。遊戲裡會顯示「網頁無法使用」，這是正常的。切到每個卡池後，看到「已取得」的提示或手機震動一下，再切下一個。
> 3. 全部卡池都取得後，回到 App 就會自動開始抓取資料。有卡池在遊戲裡看不到時（例如首演劇目抽滿 30 抽後遊戲就不再顯示），回到 App 按「完成，開始抓取」。

`30` 要先確認：`git grep -n "'4001'" -- lib/data/gacha_types.dart` 看 4001 的 `primaryPity` 門檻。不是 30 就改成實際數字。

- [ ] **Step 4: 繁中功能列表第 58 行的 Android 半句換成**

> Android 版透過 root 或無線偵錯暫時設定系統代理，只擋下白銀之城抽卡網域的連線、讀取遊戲錯誤頁上的網址

- [ ] **Step 5: 逐句對照程式**

在任務報告列出每個說法的程式依據（檔案:行）：
- 只擋 `CONNECT` 到抽卡網域：`capture_proxy.dart`。
- 讀遊戲視窗：`ScreenReader.java`。
- 原樣兌換：`redirect_redeemer.dart`。
- 結束還原並關回無線偵錯：`android_capture_runner.dart`。
- 全部取得後自動結束擷取：`gacha_repository.dart` 的 `collector.isComplete`。
- 回到 App 才抓取：`app_foreground.dart`。
- 不支援 Android 10 以下無 root：`log_access_resolver.dart`。

**特別確認**：Step 3 第 1 點沒有寫「root 不需要 Wi‑Fi」。若程式顯示 root 路徑不需要 Wi‑Fi，也不加，維持現在的寫法。

- [ ] **Step 6: 翻譯到 en、zh-Hans、ja**

各檔對應段落照繁中改，句構照該檔原本的語氣。引號內的 UI 名稱逐字取自該語言 ARB（`app_en.arb`、`app_zh_CN.arb`、`app_ja.arb`）：「更新資料」用 `actionUpdate`，「完成，開始抓取」用 `progressCaptureFinish`，「無線偵錯」用 `logAccessMethodWireless`，「已取得」用 `capturePoolRead` 的開頭，卡池名用 `gachaTypeDebutPerformance`。「網頁無法使用」是系統 WebView 的字樣，各語言寫該語言 Android 的實際字樣，查不到時用英文 "Webpage not available" 並加引號。

- [ ] **Step 7: 驗證**

Run: `git grep -n -i -E "log 檔|log file|log 文件|ログファイル|喚取|convene|手動輸入|manual|手动|手動で|直接讀取|Android 10 以下.*直接" -- README*.md`
Expected: 沒有命中，或只命中與 Android 擷取無關的行（逐行說明）。

Run: `git grep -n -E "鳴潮|鸣潮|Wuthering" -- README*.md`
Expected: 只剩「也有支援其他遊戲的版本」的連結行，以及截圖 alt 文字（使用者決定不動）。

- [ ] **Step 8: 提交前檢查並提交**

```bash
git add -- README.md README_ZH-HANT.md README_ZH-HANS.md README_JA-JP.md
git commit -m "docs(readme): describe the Android selective-proxy capture" -- README.md README_ZH-HANT.md README_ZH-HANS.md README_JA-JP.md
```

---

### Task 5: 隱私權政策（中、英）

**Files:**
- Modify: `docs/privacy-policy.md`

**Interfaces:**
- Consumes: `CaptureService.kt`（用 `WRITE_SECURE_SETTINGS` 寫 `http_proxy`）、manifest 的 `SYSTEM_ALERT_WINDOW` 與 `specialUse`、常駐讀取器規格第七節。
- Produces: 無。

**下面的繁中文案要先給使用者確認，確認後才寫英文段。**

- [ ] **Step 1: 第 16 行的括號改成**

> （Windows 版從遊戲開啟破幕紀錄時送出的請求取得；Android 版從遊戲破幕紀錄頁的連線被擋下時，錯誤頁上顯示的網址取得）

- [ ] **Step 2: 「### Android 版讀取 log 檔的方式」整節換成**

> ### Android 版取得查詢參數的方式
>
> 按下「更新資料」後，App 會在你的手機上啟動一個本機轉送代理，並透過系統內建的「無線偵錯」（或你授權的 root）暫時把手機的系統代理指向它。這個代理只擋下白銀之城抽卡網域（`*-gacha.silverpalacegame.com`）的連線，遊戲因此顯示錯誤頁，頁面上有查詢破幕紀錄用的網址；App 讀取這個網址，不改動它，直接用來取得查詢參數。
>
> - 不解密任何連線；其他連線原樣轉送。
> - 讀取畫面時只看遊戲的視窗，只取出含抽卡網域的網址；其他 App 的畫面內容不會被取出，畫面文字也不會寫進執行紀錄。
> - 擷取只在更新期間進行。你按下完成或取消後，App 會立即停止擷取、還原系統代理並中斷連線；無線偵錯若是本 App 打開的，會一併關閉（你原本就開著的會維持開啟）。App 在擷取中被關閉時也會自動還原；萬一沒有還原（例如擷取中手機重新開機），下次開啟 App 時會還原。
> - 擷取期間會顯示一則通知，讓 App 在你切到遊戲時繼續運作。
> - `WRITE_SECURE_SETTINGS` 權限只用來開關無線偵錯，以及在擷取結束時還原系統代理。你可以隨時在設定頁解除。
> - 「顯示在其他應用程式上層」權限只用來在遊戲畫面上顯示「已取得」等提示，不讀取任何內容；不開啟也能擷取。

- [ ] **Step 3: 逐句對照程式**

在任務報告列出每個說法的依據（檔案:行）。重點確認以下三句：
- 「不開啟也能擷取」：overlay 規格的權限拒絕退路。
- 「App 在擷取中被關閉時也會自動還原」：看門狗與 `CaptureService` 的還原。
- 「下次開啟 App 時會還原」：`proxy_residue.dart`。

任一句對不上，就改文案並在報告說明。

- [ ] **Step 4: 英文段**

照中文改英文段：第 16 行對應句、「How the Android version reads the game's log」整節（標題改成 "How the Android version gets the query parameters"，和 Windows 段的英文標題句型一致）。刪掉 "convene history URL"。

- [ ] **Step 5: 最後更新與錨點**

- 「最後更新」改成提交當天的日期。
- 檢查錨點：`git grep -n "privacy-policy.md#" ` 與 `git grep -n "](#" -- docs/privacy-policy.md`。
  - Expected: 沒有連到舊的 Android 段標題。

- [ ] **Step 6: 驗證**

Run: `git grep -n -i -E "log 檔|log file|convene|鳴潮|手動輸入|manually|只用來開關無線偵錯|only to turn wireless" -- docs/privacy-policy.md`
Expected: 沒有命中。

- [ ] **Step 7: 提交前檢查並提交**

```bash
git add -- docs/privacy-policy.md
git commit -m "docs(privacy): describe the Android capture, its permissions and proxy restore" -- docs/privacy-policy.md
```

---

### Task 6: 發版流程加上 Play 的 `specialUse` 申報

**Files:**
- Modify: `docs/release.md`

**Interfaces:**
- Consumes: manifest `CaptureService` 的 `PROPERTY_SPECIAL_USE_FGS_SUBTYPE` 說明文字。
- Produces: 無。

- [ ] **Step 1: 在「## 步驟」之前新增一節**

> ## Play Console 一次性申報
>
> target Android 14 以上的 App 用到哪些前景服務類型都要申報。配對用的 `shortService`（`AdbPairingService`）沒有自己的權限，鳴潮版、原神版也沒申報過；擷取用的 `specialUse`（`CaptureService`，權限 `FOREGROUND_SERVICE_SPECIAL_USE`）要申報。
>
> 第一次上傳含 Android 擷取功能的版本前，到 Play Console「監控與改善 → 應用程式內容」（新版介面是「監控與改善 → 政策和計畫 → 應用程式內容」）的「前景服務權限」申報 `specialUse`，要填：
>
> 1. 功能說明：照 manifest 的 `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`（只在玩家按「更新資料」後執行，在本機轉送連線、不解密，讀取玩家自己的遊戲內破幕紀錄頁網址，結束後還原代理）。
> 2. 工作被系統延後或中斷時對使用者的影響：擷取中斷時，玩家切到遊戲期間讀不到網址、抓不到紀錄，手機的系統代理也要等 App 還原。
> 3. 示範影片連結：從按「更新資料」、切到遊戲依序切換卡池，到回到 App 抓取完成，全程錄影。影片不可露出 UID。
> 4. 用途分類：選單裡沒有合適的就自己填。
>
> Play 會審查申報內容，影片或說明和實際行為對不上會被退回。

- [ ] **Step 2: 驗證**

Run: `git grep -n "specialUse" -- docs/release.md`
Expected: 至少一行命中。

- [ ] **Step 3: 提交前檢查並提交**

```bash
git add -- docs/release.md
git commit -m "docs(release): add the one-time Play specialUse declaration" -- docs/release.md
```

---

### Task 7: 〈十六〉實機驗收：從未配對開始走配對引導，並寫回規格

**這個任務由主對話自己做，不交給子代理**：每一個裝置動作都要先問使用者，子代理沒辦法問。

**Files:**
- Modify: `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`（〈三〉新增「C4 實機驗收」、〈十六〉每項後面標結果）

**Interfaces:**
- Consumes: 分支目前的 debug APK（`fvm flutter build apk --debug`）。
- Produces: 無。

- [ ] **Step 1: 建 debug APK**

Run: `fvm flutter build apk --debug`
Expected: `Built build\app\outputs\flutter-apk\app-debug.apk`。

- [ ] **Step 2: 問使用者，得到同意後才做**

依序取得同意後執行（每一項各問一次）：
1. 把 APK 裝到手機並啟動（`adb install -r --user 0`）。
2. 由使用者在 App 設定頁按「解除配對」，並到系統「無線偵錯 → 已配對的裝置」刪掉本 App 那筆。
3. 由使用者從「更新資料」開始走配對引導，配對完成後到遊戲切換卡池。

**不要請使用者測首演劇目。**

- [ ] **Step 3: 觀察與記錄**

用 `adb logcat` 與 App log（`capture.*`、`adb.*`）記下以下項目，log 摘要不能有 token 或完整網址：
- 配對成功的時間。
- `WRITE_SECURE_SETTINGS` 是否重新授權：`dumpsys package tw.reh.silverpalace.gacha | grep WRITE_SECURE`，Expected `granted=true`。
- 讀取程式連上的耗時。
- 4 個卡池都取得、回到 App 後抓取完成。
- 結束後 `settings get global http_proxy`，Expected `null`。
- `adb_wifi_enabled` 回到配對前的值。

- [ ] **Step 4: 寫回規格**

在〈三〉「C3 實機驗收」之後新增「### C4 實機驗收（日期）」小表，記錄本次結果（不寫機型序號以外的個人資料）。〈十六〉六項逐項在句末加「→ 結果」：
1. 本次結果。只能驗 4 個卡池：使用者帳號的首演劇目已消失；與電腦版一致的部分見〈三〉C3「電腦版回歸」。
2. 見〈三〉C3「長時間停留」。
3. 見〈三〉C3「還原」「擷取中重開機」兩列。
4. 見〈三〉C3「root（模擬器）」「root 擷取中重開機」。只用假遊戲套件驗了授權、讀取程式與還原；沒有裝了真遊戲的 root 裝置，root 的完整擷取一輪未驗。
5. 見〈三〉C3「電腦版回歸」。
6. 依使用者規則，release 版實跑在正式公開發布前再做，C4 不做。

- [ ] **Step 5: 收尾確認**

Run: `adb shell settings get global http_proxy`
Expected: `null`。

- [ ] **Step 6: 提交前檢查並提交**

```bash
git add -- docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md
git commit -m "docs(spec): record the C4 pairing acceptance and map the acceptance list" -- docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md
```

---

### Task 8: 全 repo 殘留掃描

**Files:**
- Modify: 掃描找到的檔案（預期很少）

**Interfaces:**
- Consumes: Task 1～7 的結果。
- Produces: 無。

- [ ] **Step 1: 掃描**

Run:

```bash
git grep -n -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|convene|kurogame|Client\.log|READ_EXTERNAL|legacyDirect|手動輸入" -- . ':!docs/superpowers' ':!lib/l10n/generated' ':!rust_builder'
```

Expected: 每行命中都在以下允許清單內，其他的修掉：

- 姊妹 App：README 的「也有支援其他遊戲的版本」；ARB 的 `gameNameWuwa`；`lib/data/game_versions.dart`；`SisterAppsChannel` 與 manifest `<queries>` 的 `tw.reh.wuwa.gacha`。
- 移植筆記：鳴潮版標記與出處說明，以及 #54（截圖那條）的原文。
- `tool/capture_store_screenshots.py` 的鳴潮內容：發布前與截圖一起改（使用者決定）。
- README 截圖 alt 文字：使用者決定不動。
- 調查文件裡拿鳴潮版當對照的句子。

- [ ] **Step 2: 修掉不在清單內的命中**

修正之後，若有改到 `lib/` 或 ARB，要跑 `fvm flutter gen-l10n`，並補齊 31 個 ARB。

- [ ] **Step 3: 再掃一次**

Run: 同 Step 1。
Expected: 只剩允許清單內的命中。

- [ ] **Step 4: 提交前檢查並提交（有修改才提交）**

```bash
git add -- <改到的檔案>
git commit -m "docs: clear the remaining Wuthering Waves wording" -- <改到的檔案>
```
