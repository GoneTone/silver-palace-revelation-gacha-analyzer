# 子專案 C 補充：Android 常駐讀取程式

母規格：`docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`。本文件取代母規格〈十〉監看迴圈的「每次 `uiautomator dump`」讀法，改成平常用常駐讀取程式，dump 只做備援。其餘章節（代理、看門狗、兌換、服務、殘留清理）不變。

## 一、目的與原因

C3 實機驗收（2026-12-19）的狀況：

- 玩家在遊戲裡切到一個卡池、出現「網頁無法使用」之後，要等 2 到 4 秒才跳「已取得」。
- 量測結果，這台手機每次 `uiautomator dump` 固定約 2 秒：
  - 約 1 秒花在每次重新啟動 uiautomator 程式（`uiautomator help` 單獨就約 1.0 秒）；
  - 其餘時間推測是在等畫面靜止，這部分沒有單獨量測。
- 縮短讀畫面的間隔（Task 7a 的連續讀）不可能低於一次 dump 的時間。

使用者要的是「一顯示就抓到」。試驗結果（ledger `.superpowers/sdd/2026-12-19-silver-palace-c3-capture-wiring-and-ui/progress.md`）：

- 在手機上常駐一個程式，整段攝取期間只連一次讀畫面功能（`UiAutomation`），遊戲畫面一有事件就讀。
- 被擋下後約 0.08 秒就讀到帶 ticket 的網址，每次讀畫面只要 2 到 5 毫秒。

## 二、目標、非目標、反目標

**目標**

- 常駐讀取正常時，「已取得」在錯誤頁出現後 1 秒內跳出。
- root 與無線偵錯兩條路徑都能用。
- 常駐讀取程式啟動失敗或中途斷線時，自動退回現在的 dump 讀法，玩家不必做任何事。
- 不暫停 TalkBack 這類無障礙服務。現在每次 dump 都會短暫暫停它們，改成常駐後這段期間就不會再被暫停。
- App 被強制停止、被系統殺掉或閃退時，常駐讀取程式跟著結束，不留下佔住讀畫面功能的殘留程序。

**非目標**

- 不改代理、看門狗、兌換、前景服務與等待畫面。
- 電腦版完全不動。
- 不新增玩家要做的設定步驟或權限。

**反目標**（技術上可行也不能接受）

- 解密任何連線，或改簽、改動抽卡網址。
- 讀取或回傳白銀之城以外的 App 畫面內容，或把任何畫面文字寫進 log。
- 推檔案到 `/data/local/tmp`，或依賴已淘汰的 `uiautomator runtest`。

## 三、做法比較（使用者已選 A）

| | A. 讀取程式放在 App 裡（採用） | B. 推 jar 用 `uiautomator runtest` |
|---|---|---|
| 啟動 | `app_process` 以 App 自己的 APK 當 classpath | 每次攝取先把 jar 推到 `/data/local/tmp` |
| 讀畫面連線 | 自己建 `UiAutomation`，`connect(FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)` | 由舊版測試執行器建立，會暫停無障礙服務 |
| 依賴 | Android 未公開介面（`UiAutomation(Looper, IUiAutomationConnection)`、`UiAutomationConnection`、`connect(int)`），scrcpy 這類工具長期使用 | 已淘汰的 uiautomator 1.0 執行器：這台手機已缺 `android.test.RepetitiveTest`，要自己補 |
| 實機試驗 | 成功：連線 3 ms，被擋下後 83 ms 讀到網址 | 成功：被擋下後 76 ms 讀到網址 |

兩種做法都會用到未公開或已淘汰的介面，所以都要保留 dump 當備援。A 少了推檔案，也不會暫停無障礙服務。

**試驗沒涵蓋的部分**：

- A 的試驗是從電腦的 USB adb，用推到手機的 jar 執行的，手機是 Android 16（SDK 36）。
- 以下三點都還沒有實機證據：
  - 以 App 安裝後的 `base.apk` 當 classpath（含 R8 處理過的版本）；
  - 透過 App 自己的無線偵錯 shell 與 `su` 啟動；
  - 讀取程式連回 App 的 loopback 連接埠。
- 計畫的第一個任務是實機可行性驗證（〈十一〉第 0 項），要通過才接著做 Dart 與 Kotlin 的串接。
- 若驗證失敗（我的決定）：停下來回報使用者，不自行改走推檔案或其他傳輸方式。

## 四、架構

```
App（Dart，主 isolate）                         手機上的 shell（root 或無線偵錯 uid 2000）
──────────────────────────                     ─────────────────────────────────────────
ReaderLink：ServerSocket 綁 127.0.0.1，系統配發連接埠，帶兩個一次性 token
   │  ① 透過既有 ShellExec 下指令，背景啟動（setsid＋trap HUP，與看門狗相同）
   │ ───────────────────────────────────────▶  CLASSPATH=<App 的 base.apk> app_process /system/bin
   │                                             tw.reh.silverpalace.gacha.reader.ScreenReader <port> <token> <appToken> <遊戲套件前綴>
   │  ② 讀取程式連回 127.0.0.1:<port>，先送 token；App 驗過後回 appToken
   │ ◀──────────────────────────────────────▶    收到正確的 appToken 才建 UiAutomation、connect(不暫停無障礙)
   │  ③ 每讀到含抽卡網域的畫面文字就送一行
   │ ◀───────────────────────────────────────    （只看遊戲視窗；文字不寫 log）
AndroidCaptureRunner：解析網址 → 兌換（既有）
```

- **送回結果走本機 socket，不走 `ShellExec`。** `ShellExec` 是「一條指令、拿回全部輸出」，root 與無線偵錯兩條路徑都用鎖讓指令依序執行（`RootShell`、`AdbShellClient`）。常駐程序如果佔住 shell，代理、看門狗和收尾的指令就全部卡住。改成讀取程式反向連回 App 開的 loopback 連接埠，shell 只用來啟動它，指令立刻返回。
- **socket 就是讀取程式的生命線。** App 程序一結束（強制停止、被殺、閃退），kernel 會關掉 socket，讀取程式讀到 EOF 就斷開讀畫面連線並結束。不必另外寫看門狗，也不會留下殘留程序擋住下一次的 dump。
- **token**：每次攝取隨機產生，讀取程式連上後第一行要送出。不符就關掉該連線，避免手機上其他 App 連進來送假網址。讀到的網址仍照舊經過〈七〉的網域判斷，並且只做原樣 GET。
- **appToken（2026-12-20 補，使用者決定）**：另一個每次攝取隨機產生的 token，只放在啟動參數。App 驗過讀取程式的 token 後回 `ack <appToken>`，讀取程式收到正確的才送 `ready` 與畫面文字，等不到（3 秒）或不符就直接結束。App 關掉連接埠後別的 App 搶到同一個埠，也拿不到含 ticket 的網址。App 驗過讀取程式後就關掉 ServerSocket，其餘還沒驗證的連線一併關掉。

## 五、讀取程式（Kotlin／Java，放在 `android/app`）

- **入口**：`static main(String[] args)`，參數依序是連接埠、token、appToken、遊戲套件前綴。由 `app_process` 啟動，不是 Activity 或 Service，不碰 App 的 Context。
- **主執行緒**：先呼叫 `Looper.prepareMainLooper()`，否則 `UiAutomation` 的回呼會拿到 null Looper 而閃退（試驗踩過）。
- **連線**：
  - 用反射呼叫 `new UiAutomationConnection()`、`UiAutomation(Looper, IUiAutomationConnection)` 和 `connect(int)`，旗標是 `UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES`。
  - 連線失敗（反射找不到、讀畫面功能被佔用等）就寫一行錯誤碼到 socket 後結束，Dart 端收到後走備援。錯誤碼：找不到類別、建構子或 `connect` 方法是 `reflect`，`connect` 呼叫失敗是 `connect`，`ready` 前的其他例外是 `fatal`。驗證後、`ready` 前斷線，Dart 端立刻以 `closedBeforeReady` 退回，不等逾時。
- **何時讀**：
  - 收到遊戲套件的無障礙事件就立刻讀一次。
  - 沒有事件時每 500 ms 讀一次，涵蓋事件沒觸發的情況。
  - 兩次讀取之間至少間隔 50 ms（2026-12-20 補，使用者決定），畫面持續變動時才不會一直走訪節點樹；一次讀取只要 2～3 ms。
  - 只在 `getRootInActiveWindow()` 的套件名以遊戲前綴開頭時往下走訪。
- **送什麼**：
  - 走訪節點的 `text` 與 `contentDescription`，含抽卡網域字串（`silverpalacegame.com` 且帶 `gacha`）的整段文字才送，一段一行。
  - 換行字元要跳脫，例如先轉成 JSON 字串。
  - 不在讀取程式裡解析或去重；同一段文字連續出現時，讀取程式只在內容改變時重送，避免每 500 ms 灌一次。
- **結束條件**：socket 讀到 EOF 或寫入失敗、收到 Dart 送來的 `stop` 行、或程序收到 SIGTERM。任何一種都要先 `disconnect()` 讀畫面連線再結束。
- **log**：
  - 讀取程式本身不寫檔。必要時用 `android.util.Log` 記英文狀態，例如 connected、error code、exit reason。
  - 不記任何畫面文字。
- **R8**：加 keep 規則保住入口類別與它用到的成員，release 版也要能用 `app_process` 找到它。

## 六、Dart 端（`lib/services/android/capture/`）

**`ReaderLink`（新檔）**

- 開 `ServerSocket`、產生 token。
- 組出啟動指令，透過 `ShellExec` 執行：
  - `trap '' HUP; setsid sh -c '…' &`，理由同看門狗；
  - APK 路徑由平台通道取 `applicationInfo.sourceDir`，不靠 `pm path`。
- 等讀取程式連回。
- 以 stream 送出「畫面文字」事件。
- 提供 `stop()`：送 `stop` 行、關 socket、關 server。

**URL 解析**

- 把 `error_page_reader.dart` 裡「從純文字找網址並還原錯誤頁的 `&reg`／`&times` 顯示」的部分，從 `redirectUrlsFromDump` 抽出來共用。
- 讀取程式送的是原始節點文字，不是 XML，所以不做 XML 實體還原。
- 但錯誤頁把 `&region` 顯示成 `®ion` 的問題在節點文字裡一樣存在，要照舊還原。

**`AndroidCaptureRunner`**

- 開始攝取時先嘗試常駐讀取：在連線等待上限內，收到讀取程式「已連上讀畫面功能」的回報，就進入常駐模式。
- 常駐模式不跑 dump 迴圈。收到的文字交給同一套「找網址 → ticket 去重 → `_announce` → 兌換」流程，與 dump 路徑共用，不複製。
- 以下任一情況就退回 dump 迴圈，log 記原因：
  - 讀取程式沒在上限內連回；
  - 回報錯誤；
  - 中途斷線。
- 退回前先確定讀取程式已結束（關 socket 後它會自行結束；保險起見再下一次 `pkill -f` 讀取程式的類別名），否則 dump 會拿到 `dump-failed`。
- 一次攝取只退回一次，不在兩種模式之間來回切換。
- 「讀取中」快顯訊息（Task 7b，被擋下後 0.5 秒還沒讀到才顯示）兩種模式都適用，不用改。
- Task 7a 的 dump 連續讀在常駐模式下不會發生，保留給備援模式。

**殘留清理**

- 開始攝取前（取得 shell 之後），先下一次 `pkill -f <讀取程式類別名>`。
- 這是給 socket 生命線失效的極端情況用的保底，例如 kernel 沒關 socket 之類，理論上不會發生。

## 七、隱私與安全

- 讀取程式只走訪遊戲套件的視窗，只送含抽卡網域的文字。其他 App 的畫面內容不離開讀取程式，也不寫入任何 log。
- socket 只綁 `127.0.0.1`，雙向驗證（token 與 appToken，見〈四〉）。讀到的網址照舊經過〈七〉網域判斷，且只做原樣 GET，不改參數、不重簽。
- log（Dart）只記：模式（常駐／備援）、連線耗時、退回原因、讀到網址的 pool_id。照既有規則經 `sanitizeUrl`／`sanitizeUid`。

## 八、log 命名

- Dart：`capture.reader`。例如 `reader connected ms=…`、`reader fallback reason=timeout|closedBeforeReady|launchFailed|noApkPath|error:<code>|disconnected`（`<code>` 為 `reflect`、`connect` 或 `fatal`）、`reader text received` 只計數，不記內容。
- Kotlin：`android.util.Log` tag `SpReader`。

## 九、錯誤與邊界

| 狀況 | 處理 |
|---|---|
| 反射找不到建構子或方法（Android 版本改了） | 讀取程式回報錯誤碼後結束 → 退回 dump |
| 讀畫面功能被其他程式佔用（例如玩家開著自動化工具） | 同上；dump 也可能失敗，沿用既有的 dump 失敗處理 |
| 無線偵錯在攝取中斷線 | socket 不受影響（讀取程式已脫離 adb session），常駐讀取繼續；shell 斷線照既有 `healthChanges` 處理 |
| root 被撤銷或 `su` 結束 | 同上，讀取程式已經在跑；之後的收尾指令走既有規則 |
| App 被強制停止 | kernel 關 socket → 讀取程式結束；代理由看門狗還原（既有） |
| 手機重開機 | 讀取程式隨之消失；代理殘留走既有的啟動時清理 |
| 遊戲顯示錯誤頁時不是前景視窗（分割畫面等） | `getRootInActiveWindow()` 讀不到；退化成玩家點一下遊戲視窗後才讀到。驗收時記錄，不另外處理 |

## 十、測試

- **Dart 單元測試**（用 fake `ShellExec` 與真的 loopback socket，或可注入的連線層）：
  - 啟動指令的組成：含 token、連接埠、`trap '' HUP`、`setsid`。
  - token 錯誤的連線被拒絕。
  - 常駐模式收到文字後走既有的 ticket 去重、announce、兌換流程。
  - 以下情況會退回 dump 且只退一次：沒連回、回報錯誤、中途斷線。
  - 退回前會下 `pkill`。
  - `stop()` 會送 `stop`、關 socket。
- **共用的網址解析**：既有 dump 測試全數保留；另加「純節點文字」的案例，包括 `®ion` 還原、無 ticket 的網址。
- **Kotlin 讀取程式**：邏輯保持很薄，不另寫 JVM 單元測試，以實機驗收為準。
- 桌面版的測試不得修改。

## 十一、驗收（實機）

0. **可行性（計畫第一個任務，先於其他串接）**：
   - 用最小的讀取程式入口（連上讀畫面功能後回報、收到 stop 就結束），從 App 內實際啟動，手機與模擬器各一次：
     - 手機（ASUS，Android 16）走無線偵錯；
     - 模擬器 `wuwa_api33` 走 root。
   - 確認三件事：
     - `CLASSPATH=<base.apk>` 找得到類別；
     - 連得回 App 的 loopback 連接埠；
     - 結束後 `ps` 看不到殘留程序。
   - debug 版通過即可往下做；release 版的 R8 keep 規則在第 7 項確認。
1. **手機（ASUS，Android 16），無線偵錯路徑**：
   - 5 個卡池依序切換，每個卡池「已取得」都在錯誤頁出現後 1 秒內跳出。
   - log 有 `reader connected`。
2. **模擬器 `wuwa_api33`，root 路徑**：同上。也順便驗證 Android 13 上的反射介面。
3. **備援**（我的決定：不加任何強制退回的測試開關）：
   - 實機：攝取進行中由電腦 `kill` 掉讀取程式，確認走 `disconnected` 退回 dump，之後切的卡池照常取得。
   - 「沒在上限內連回」與「回報錯誤碼」兩條退回路徑由 Dart 單元測試涵蓋。
   - 原因：用其他程式佔住讀畫面功能時，dump 本身也會失敗，無法證明攝取能完成。
4. **App 強制停止後**：
   - `ps -A | grep app_process` 看不到讀取程式；
   - 再次攝取能正常進入常駐模式；
   - 代理照舊還原。
5. **無障礙服務**：開著 TalkBack 攝取時，TalkBack 不中斷。沒有開 TalkBack 的環境記為「未驗證」。
6. **快顯訊息數量**：快速切 5 個卡池，在 logcat 搜尋 `toast quota`。常駐模式下每個卡池只有一則「已取得」。
7. **release 版**：依 CLAUDE.md，公開發布後才適用 release 版實跑；發布前至少確認 R8 keep 規則有效。debug 與 release 都要能啟動讀取程式。
8. 每次實測後確認 `settings get global http_proxy` 回到原值。

## 十二、留給實作者決定

- 讀取程式用 Kotlin 或 Java。建議 Java，避免 Kotlin 標準庫在 `app_process` 下的初始化問題；若用 Kotlin 要實測。
- Dart 端連線等待上限的確切值。建議 3 秒：遊戲錯誤頁通常在攝取開始數秒後才會出現，等待期間 dump 不跑也無妨。
- 畫面文字的行格式（JSON 字串或其他跳脫方式）與錯誤碼的命名。
- `pkill` 的比對字串。要夠獨特，不能誤殺其他程序。

## 十三、實機驗收結果（2026-12-19）

| 項目 | 結果 |
| --- | --- |
| 0. 可行性 | 通過。手機從 `base.apk`（路徑含 `~~`、`==`）以 shell 身分啟動，`hello`→`ready` 9 ms，兩次攝取從擋下 CONNECT 到收到網址文字 112 ms、84 ms；模擬器經 App 的 Magisk 授權以 root（`u:r:magisk:s0`）啟動，`su` 結束後仍存活。兩邊收到 `stop` 都立刻結束，沒有殘留。 |
| 1. 手機，無線偵錯 | 通過（卡池部分）。`reader connected ms=765`；4 個卡池（2001、3001、1001、1002；新手池已消失）從擋下到「已取得」83、72、75、77 ms，全部兌換成功。 |
| 2. 模擬器，root | 通過（啟動部分）。模擬器沒有遊戲，改裝只有啟動圖示的假套件 `com.elementagames.silverpalace.google` 通過遊戲檢查（姊妹專案也這樣驗）。App 以 root shell 啟動讀取程式，`reader connected ms=355`；取消後讀取程式結束、代理還原。沒有遊戲畫面，讀網址未驗；Android 13 的反射介面可用。驗完已移除假套件。 |
| 3. 備援 | 通過。第一個卡池由讀取程式取得後，從電腦結束讀取程式，約 1 秒內記 `reader fallback reason=disconnected`；其餘 3 個卡池改由 dump 取得（2.4、3.1、1.9 秒），沒有重複兌換。 |
| 4. 強制停止 | 通過。讀取程式在 155 ms 內因 socket 中斷自行結束，1 秒內代理回到 `null`、沒有殘留；下一次攝取 `reader connected ms=751`。 |
| 5. 無障礙服務 | 未驗證（測試環境沒有使用 TalkBack）。 |
| 6. 快顯訊息數量 | **未通過**。第 4 則「已取得」被系統丟棄（`above allowed toast quota ... blocked and discarded`）。Android 12 起，背景 App 的快顯訊息有數量上限（AOSP 原始碼為 20 秒內 3 則、42 秒內 5 則），遊戲在前景時本 App 一定是背景；退回 dump 時「讀取中」也會佔額度。使用者決定改用懸浮提示（「顯示在其他應用程式上層」權限），另行設計，先出 HTML 樣稿。 |
| 7. release 版 | R8 規則有效：release apk 的 dex 保留 `tw.reh.silverpalace.gacha.reader.ScreenReader` 與 `main(String[])`。實機跑 release 版依 CLAUDE.md 待公開發布後。 |
| 8. 代理還原 | 每次實測後手機與模擬器的 `http_proxy` 都是 `null`。 |

實作過程的決定（使用者可推翻）：

- `pkill` 的比對字串寫成 `'[t]w.reh.silverpalace.gacha.reader.ScreenReader'`。無線偵錯時 adbd 用 `sh -c "<指令>"` 執行，那個 shell 的命令列含有原字串，直接比對會連自己一起殺掉。
- 啟動指令把 stdin、stdout、stderr 導到 `/dev/null`（與看門狗相同），否則背景程序會佔住 adb 的輸出，指令不會返回。
- 讀取程式仍在執行時，App 的 `uiautomator dump` 會失敗（`already registered`），所以每條退回路徑都先 `stop` 再 `pkill`，之後才跑 dump。
- `ReaderLink.open` 丟出任何例外都退回 dump（不只 `ReaderUnavailable`），攝取不會因讀取程式啟動失敗而中斷。
- 常駐模式下兌換失敗會照 dump 的規則重試：隔一個輪詢間隔用同一個網址再試，上限 3 次；讀取程式結束或攝取停止時，待重試的工作一併丟棄，不會和 dump 同時兌換同一張 ticket。
