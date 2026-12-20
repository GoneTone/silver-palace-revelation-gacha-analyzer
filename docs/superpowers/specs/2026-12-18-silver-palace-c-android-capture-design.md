# 子專案 C：Android 擷取破幕紀錄

> 母規格：[`2026-12-14-silver-palace-windows-port-design.md`](2026-12-14-silver-palace-windows-port-design.md)。整體順序 **A 電腦版能用 → B 文件與用詞清理 → D 圖示與詳情改接 sp.csxylic.com → C Android 擷取**。A、B、D 已合併（master `d025090`）。本文件只涵蓋 C。
>
> 手機版調查：[`docs/白銀之城抽卡紀錄調查.md`](../../白銀之城抽卡紀錄調查.md)〈手機版（Android）〉。本文件〈三〉補上 2026-12-18 的實機結果，與調查文件不同處以本文件為準。

## 一、目的

A 期間 Android 只能瀏覽，按「更新資料」只會跳說明（`showAndroidUpdateUnavailableDialog`），玩家得到電腦版擷取再用雲端同步。C 讓 Android 自己擷取破幕紀錄，而且拿到的是跟電腦版**同一份 API 資料**（稀有度、UP 都有），不是逐頁讀畫面。

## 二、範圍

**要做**

1. Android 按「更新資料」時，先用已存的 token 抓，被拒或沒存過的卡池才進入擷取，流程與等待畫面沿用電腦版（`GachaRepository._runCapture`）。
2. 擷取：App 在手機上跑只擋抽卡網域的本機代理，透過 root 或自我 ADB（無線偵錯）讀遊戲內錯誤頁上的 redirect 網址，原樣兌換成 token（〈五〉）。
3. 讀取方式依 root → 無線偵錯的順序自動判斷；第一次使用無線偵錯要走配對引導。
4. 擷取期間的 `specialUse` 前景服務與進度通知。
5. 系統代理的備份、還原與啟動時清殘留。
6. 打開設定頁的讀取方式區塊，改寫配對引導頁與相關字串（鳴潮殘留文案）。
7. 不支援的裝置（Android 10 以下且沒有 root）維持說明對話框，改寫內容。
8. 文件：調查文件〈手機版〉、`docs/Android移植筆記.md`、README ×4 的 Android 說明、隱私權政策（若提到 Android 只能瀏覽）。

**不做**

- iOS（沒有自我 ADB，任何做法都不適用）。
- 無障礙服務、VpnService、MITM、PAC（見〈四〉）。
- 不用 ADB 的手動流程（例如手動設 Wi‑Fi 代理再複製錯誤頁網址）：一樣需要 Wi‑Fi，對沒 Wi‑Fi 的人沒有幫助。
- Android 10 以下的「直接讀檔」（`LogAccessMethod.legacyDirect`，鳴潮專屬）：移除。
- 自動點擊遊戲的卡池下拉選單（UE 原生介面，座標隨解析度、語言而變）。卡池由玩家自己切。

**反目標**（做到了也算失敗）

- 解密任何連線，或改動、重簽 redirect 網址（調查文件明載這等於繞過存取控制）。
- 擷取結束（完成、取消、失敗、App 被殺）後系統代理沒還原，造成玩家手機斷網。
- 改變 Windows 版的擷取流程或行為。

## 三、2026-12-18 實機結果

ASUS AI2501（Android 16）、國際服（`pd-release-asia-gacha.silverpalacegame.com`），以拋棄式腳本在電腦上透過 ADB 測試：

| 輪 | 做法 | 結果 |
| --- | --- | --- |
| 1、2 | `settings put global http_proxy 127.0.0.1:1`（全部連線都連不上） | 錯誤頁出現且無障礙樹讀得到網址，但兌換後 token 是空字串 |
| 3 | 同上，兌換時不跟隨跳轉 | 跳轉到 `/c_zhtw/gacha?result=invalid_params`：網址裡的 `ticket` 是空的 |
| 4 | 代理照常轉送所有連線、只拒絕連到抽卡網域的 `CONNECT` | 兌換到 43 字元 token，`get_list` 回 `code=0` |

結論：

- 遊戲向 `login.elementagames.com`（okhttp，會照系統代理走）申請 ticket。這個請求失敗時遊戲轉圈約一分鐘，最後拿空 ticket 組網址，所以**不能把整台手機的連線都擋掉**。
- 只有遊戲內嵌的 Android WebView 會連抽卡網域。擋掉它時 WebView 顯示預設錯誤頁「網頁無法使用」，帶完整 redirect 網址與 `net::ERR_TUNNEL_CONNECTION_FAILED`。`uiautomator dump` 讀得到，網址沒有被改動（`sign` 32 碼、沒有 `%`、`+`、空白或非 ASCII）。
- 錯誤頁出現後約 4 秒兌換，token 有效。
- 兌換失敗時伺服器回 302 跳轉到 `/c_zhtw/gacha?lang=…&result=<錯誤碼>`，成功時回 200 HTML（`window.GACHA_ACCESS_TOKEN`）。
- 遊戲本身在代理設定期間沒有斷線。
- 只測了限時劇目（2001），其他卡池見下方 C1 驗證。

### C1 實機驗證（2026-12-18）

以 C1 的程式（`AndroidCaptureRunner` 加上暫時的檢查頁）驗證。手機同上；root 路徑用模擬器 `wuwa_api33`（Android 13、Magisk）。

| 項目 | 結果 |
| --- | --- |
| 背景網路 | 擷取開始後在遊戲裡停留約 4 分鐘再開破幕紀錄，代理持續轉送、遊戲沒有斷線；`CaptureService` 維持前景（`specialUse`） |
| 各卡池 | 1001、1002、2001、3001 都兌換成功（200），每個卡池從擋下到兌換約 2–4 秒；4001（新手池）在這個帳號已經消失、切不到 |
| 看門狗（無線偵錯） | 第一版只用 `setsid`，看門狗一啟動就被 adbd 收掉；改成外層先 `trap '' HUP` 後，強制停止 App 1 秒內還原。拔掉 USB、關閉無線偵錯、再從系統設定強制停止 App，同樣還原 |
| 看門狗（root） | 模擬器上強制停止 App 後 1 秒內還原；`su` 的 shell 被系統收掉，看門狗仍先完成還原 |
| Android 13 前景服務 | 不帶類型的 `startForeground` 正常進入前景 |
| 正常停止 | 代理立刻回到原值，看門狗自行結束 |

發現：

- App 走 ADB 舊版 `shell:` 服務（沒有 shell protocol），指令結束時 adbd 會對背景行程送 SIGHUP。`setsid`、`nohup`、雙層 fork、`setsid -f`、只在迴圈內 `trap` 都活不下來，外層先 `trap '' HUP` 才行。電腦端 `adb shell` 預設走 shell protocol，重現不出這個問題。
- 剛進遊戲就快速連切卡池時，只取得最後停住的那一個；每個卡池停留到取得再切下一個就都拿得到。等待畫面與通知要引導玩家這樣做（見〈十二〉）。
- 配對成功後，App 以 mDNS 找不到 `_adb-tls-connect` 的連接埠，電腦端 `adb mdns services` 也是空的；玩家把無線偵錯關掉再打開後立刻正常。連不上時要提示這一步（見〈十四〉）。

### C1 最終審查修正後補測（2026-12-18）

最終審查後補了「還原失敗時保留本機代理」（使用者決定）、讀不到代理值視為還原失敗、讀畫面失敗分辨、滑掉 App 時結束行程等修正，再以同一支手機（無線偵錯路徑）補測：

| 項目 | 結果 |
| --- | --- |
| 讀畫面指令 | 遊戲不在前景時沒有輸出、不記警告；遊戲在前景時讀到錯誤頁並兌換成功；暫存檔 `/data/local/tmp/sp_capture.xml` 每輪都刪掉 |
| 自訂代理 | 原本設為 `[::1]:8080` 時，按「停止擷取」由 App 寫回原值；強制停止 App 時由看門狗寫回原值（還原指令有加引號） |
| 滑掉 App（有 `WRITE_SECURE_SETTINGS`） | Kotlin 在服務結束時直接還原，不需要結束行程 |
| 滑掉 App（收回權限後） | Kotlin 偵測到代理仍指向本機代理卻沒有權限，結束行程，看門狗隨即還原 |
| 通知的「取消」 | `cancelRequested` 經 runner 交給呼叫端；檢查頁接上「停止擷取」後，代理還原、服務結束、通知消失 |
| 還原失敗 | 擷取中關閉無線偵錯後按停止：進入待還原，本機代理與服務保留，手機經本機代理仍可上網（`generate_204` 回 204）；重新連線後「重試還原」成功。C3 實機驗收（2026-12-20）補充：App 有設定權限時會自己重開無線偵錯連回去，直接還原、不進待還原；這樣重開的無線偵錯用完會關回去（使用者決定），待還原只在沒有權限時出現 |
| 待還原時滑掉 App | Kotlin 在服務結束時直接還原 |
| 沒有代理時的讀值 | 這支手機的 `settings get global http_proxy` 印 `null`，不是空字串 |

發現：

- 監看指令的 `grep -m1` 提早結束時，`dumpsys` 會在 stderr 印 `Broken pipe`。ADB 舊版 `shell:` 服務把 stderr 混進輸出，讓每一輪都被當成讀畫面失敗；遊戲在前景時這行字還會接在 XML 前面，使錯誤頁永遠解析不了。已改成把 `dumpsys` 的 stderr 丟掉。
- `Socket.done` 與 `Socket.close()` 實際是 `Future<Socket>`，錯誤處理回 null 會變成未捕捉錯誤。連線被對方重設（errno=104）時就會出現，已改用 `ignore()`。
- 這支手機（ASUS）從「設定 → 開發人員選項 → 執行中的服務」停止服務，實際上是對整個 App 強制停止，走看門狗還原。`adb shell am stopservice` 也被拒絕（服務沒有對外開放），所以「只有服務被停掉、App 還活著」這條路徑在實機上觸發不了，由單元測試涵蓋。

### C3 實機驗收（2026-12-19～20）

手機 SBAIOC583904X7L（ASUS，Android 16），無線偵錯路徑，國際服。讀取速度與遊戲內提示的驗收另見 `2026-12-19-silver-palace-c3-persistent-reader-design.md` 第十三節與 `2026-12-19-silver-palace-c3-overlay-prompt-design.md` 第八節。

| 項目 | 結果 |
| --- | --- |
| 擷取一輪 | 4 個卡池都讀到；被擋下到跳出懸浮提示 0.05～0.15 秒；勿擾模式下懸浮提示照常出現、不震動（勿擾擋掉震動，符合預期） |
| 長時間停留 | 開始擷取後在遊戲大廳停 3 分 29 秒再開破幕紀錄，擷取不中斷 |
| 還原 | 按完成 0.7 秒內、等待畫面取消 0.3 秒、通知取消 0.65 秒內還原；強制停止 App 約 1 秒內由看門狗還原 |
| 通知計數 | 用舊憑證抓好 4 個卡池時通知原本顯示 0/1、等待畫面是 4/5；已改成和等待畫面一致（4/5），斜線改半形 |
| 擷取中重開機（有權限） | 開 App 約 2 秒自動還原；原本完全沒有提示，已加還原提示（使用者決定） |
| 擷取中重開機（沒權限） | 跳出還原對話框；無線偵錯關著時按「還原」顯示失敗提示，打開後「重試」成功並顯示還原提示，用完把無線偵錯關回去。注意：每次擷取開始時 App 都會用無線偵錯補授權，所以實際上只有手機不允許授權時才會走到對話框；測試時收回權限後要等約 3 秒再重開機，否則收回不會被保存 |
| Wi‑Fi 代理建議 | 殘留期間 Wi‑Fi 代理本來就是「無」、網頁打不開，證實「到 Wi‑Fi 設定把代理改成無」無效（`http_proxy` 是全域代理），已從失敗提示拿掉，改成請玩家打開無線偵錯或允許 root |
| 擷取中關掉無線偵錯（有權限） | App 自己重開無線偵錯連回去，約 25 秒後還原，不進待還原；原本用完沒關回去，已修正並記 log |
| 待還原（沒權限） | 按完成約 28 秒後出現待還原畫面；重試失敗出現「關閉」；打開無線偵錯後重試成功、繼續抓取。按「關閉」則繼續抓取，本機代理與服務保留（手機仍能上網），通知顯示「手機的代理設定還沒還原／請回到 App」；App 被停掉後由看門狗還原（關掉無線偵錯後看門狗仍在），下次開 App 只清標記 |
| 電腦版回歸 | 擷取 4 個卡池、按完成後系統代理還原；各卡池筆數和手機一致（80／73／61／0，共 214）；擷取中強制結束 App 留下代理，重開時清掉並顯示同一則還原提示 |
| root（模擬器） | 模擬器 `wuwa_api33`（Android 13＋Magisk），裝只有啟動畫面的假遊戲套件：走 root 路徑（142 ms），讀取器以 root 身分連上，通知「擷取中…已取得 0/5 個卡池」，取消後約 0.2 秒還原、`su` 關閉。沒有遊戲畫面，讀網址與懸浮提示不在此驗 |
| root 擷取中重開機 | root 路徑不補授權 `WRITE_SECURE_SETTINGS`（〈六〉只在無線偵錯補），所以一定跳還原對話框；按「還原」用 root 還原並顯示還原提示 |
| 遊戲內提示權限名稱 | 模擬器（Google 版系統設定）叫「顯示在其他應用程式上層」，ASUS 叫「重疊顯示於其他應用程式上方」；說明文字改成不寫名稱（使用者決定，見 overlay 規格第四節） |

### C4 實機驗收（2026-12-20）

同一支手機（ASUS，Android 16），debug 版，國際服。先在 App 設定頁「解除配對」、到系統「無線偵錯 → 已配對的裝置」刪掉本 App 那筆，確認 `WRITE_SECURE_SETTINGS` 已收回、無線偵錯關、`http_proxy` 為 `null`，再從「更新資料」開始。

| 項目 | 結果 |
| --- | --- |
| 未配對時按更新資料 | 先用已存的憑證抓好 4 個卡池，再判定未配對（49 ms）進入配對引導 |
| 配對 | 引導開始後約 18 秒配對成功（含使用者操作）；2.4 秒後補授權 `WRITE_SECURE_SETTINGS` 成功（`granted=true`） |
| 開始擷取 | 連上無線偵錯並決定讀取方式 2.1 秒；讀取程式連上 0.77 秒；懸浮提示權限已開 |
| 擷取一輪 | 4 個卡池都讀到並兌換成功（status 200）；被擋下到懸浮提示 0.08～0.16 秒。首演劇目在遊戲已消失，使用者按「完成，開始抓取」 |
| 結束 | 按完成 0.67 秒後還原系統代理；`http_proxy` 為 `null`；`adb_wifi_enabled` 回到配對前的 0；抓取完成（已是最新，新增 0 筆） |

## 四、做法比較

| 決策 | 選項 | 取捨 | 決定 |
| --- | --- | --- | --- |
| 資料從哪來 | 逐頁讀紀錄頁的無障礙樹 | 1000 抽約 200 頁、稀有度要靠查表或顏色、讀不到 UP | 不採用 |
| | **讀錯誤頁上的 redirect 網址，自己兌換 token** | 拿到完整 API 資料；需要讓抽卡網域連不上 | **採用** |
| 讀網址的權限 | **root（常駐 `su`）／自我 ADB（無線偵錯）** | 既有骨架；無線偵錯第一次要配對且需要 Wi‑Fi | **採用，兩者都支援（使用者決定）** |
| | 無障礙服務 | 不用配對，但 Google Play 審查嚴、有被拒風險 | 不採用（使用者決定） |
| 擷取期間的前景服務 | `shortService` | 不用申報，但上限約 3 分鐘；遊戲開啟時若要更新，很容易超過 | 不採用 |
| | 使用者發起的資料傳輸工作（UIDT） | 文件沒寫要申報，但系統可能判定等待太久而停止，未驗證 | 不採用 |
| | **`specialUse`** | 沒有時間上限；上架要在 Play Console 申報並附示範影片 | **採用（使用者決定）** |
| 擋抽卡網域的方法 | **App 內 Dart 寫的轉送代理** | 實測可行；App 被殺時要另外還原代理 | **採用** |
| | PAC 自動設定 | App 不用轉送流量；但 Android 要從網址下載 PAC 檔，WebView 是否採用未驗證 | 不採用 |
| | 沿用 Rust（hudsucker） | Rust 目前在 Android 編不過（`windows` crate、`APPDATA`），也沒接進 Gradle 建置；不解密的轉送不需要它 | 不採用 |
| App 被殺時還原代理 | 只靠下次開 App 清殘留 | 簡單；但到重開 App 前其他 App 都連不上網 | 只當保底 |
| | **shell 端的看門狗**（〈九〉） | App 被強制停止也能立刻還原；拿不到 `WRITE_SECURE_SETTINGS` 也能用；要實測背景程序能否在斷線後存活 | **採用（使用者決定）** |
| 讀取方式的各種狀況怎麼呈現 | 按更新前跳對話框 | 要另外做接續流程 | 不採用 |
| | **等待畫面裡顯示說明與「前往設定」，回到 App 自動接續**（鳴潮版做法） | 救回 `7d86b27` 刪掉的畫面與狀態；要動共用的 `WaitingForCapture` | **採用（我的決定）** |

## 五、擷取流程

```
玩家按「更新資料」
  → 用已存 token 抓各卡池（既有）
  → 有卡池需要擷取：
      1. 決定讀取方式（〈六〉），取得 shell
      2. 啟動擷取前景服務（〈八〉），在服務裡開本機轉送代理（〈七〉）
      3. 備份目前的 http_proxy，設成 127.0.0.1:<代理連接埠>，啟動看門狗（〈九〉）
      4. 顯示等待畫面：「到遊戲開破幕紀錄，依序切換卡池；遊戲裡會顯示『網頁無法使用』，這是正常的」
      5. 監看迴圈（〈十〉）：讀到新的 redirect 網址 → 兌換（〈十一〉）→ 送出 GachaCredential
      6. 進度同步到等待畫面與通知
  → 需要的卡池到齊、玩家按完成或取消、或發生錯誤：
      還原 http_proxy（看門狗看到後自行結束）→ 停代理 → 停服務 → 釋放 shell（〈六〉的收尾規則）
  → 用新 token 抓剩下的卡池、合併、存檔（既有）
```

接點：新增 `GachaCapture` 的 Android 實作（`lib/state/gacha_capture.dart` 的 `abstract class GachaCapture { CaptureSession start(); }`），依平台覆寫 `gachaCaptureProvider`。`CaptureSession` 的 `credentials` stream 送出 `GachaCredential`，`stop()` 負責整個收尾。`CaptureCollector`、token 重用、`_fetchInto`、合併與存檔都不改。

讀取方式的判斷與各種「擋住」狀況（〈六〉）沿用鳴潮版的呈現：在等待畫面裡顯示，玩家處理完回到 App 自動重試。這些在 `7d86b27` 刪除，從 git 歷史救回並改寫，**不要重寫**：

- `WaitingForCapture` 上的 `checkingLogAccess`、`logAccessUnavailable`、`rootDenied`、`logConnectionLost` 等欄位（名稱可改成不帶 log 的用語）。
- `GachaRepository.retryLogAccess` 與 Android 分支。
- `android_log_wait_body.dart`（等待畫面的 Android 內容）。
- 完成畫面的 `UpdateCompleted.wirelessDebuggingLeftOn`（手動開關模式提醒玩家自己關無線偵錯）。

`GachaCapture.start()` 目前是同步的、`CaptureFailureKind` 也沒有這些原因；實作者可依救回的結構調整介面（例如先在 repository 判斷讀取方式、拿到 shell 再呼叫 `start()`），但電腦版的行為與測試不得改變。

## 六、讀取方式

從 git 歷史救回刪除前的 `lib/services/android/log_access_resolver.dart`（`7d86b27^`），改寫成 C 用的版本，**不要重寫**：

- 順序 root → 無線偵錯。拿掉 `legacyDirect`（連同 `LogAccessMethod.legacyDirect`、相關字串與測試），也拿掉鳴潮的「找遊戲、選版本」邏輯。
- 白銀之城套件名：`com.elementagames.silverpalace.google`（目前只知道 Google Play 版）。沒裝就直接告知，不跳 root 授權、不開無線偵錯。
- root：`RootShell.isSuPresent` → `verify`；被拒時沿用 `rootDenied` 的說明。
- 無線偵錯：沿用舊版的完整規則（Android 11 以上、有金鑰、有 Wi‑Fi、原本開著就不關、未允許的網路提示、`WRITE_SECURE_SETTINGS` 補授權、連不上的處理）。
- 都不能用（Android 10 以下且沒有 root，或玩家取消設定）：維持說明對話框，改寫成「這台裝置無法擷取，請用電腦版擷取後以雲端同步」並附前往配對引導的按鈕（Android 11 以上時）。
- 收尾規則沿用舊版：等監看結束再釋放，已關閉的 shell 與 `su` 不得重連。

## 七、本機轉送代理

Dart `ServerSocket` 綁 `127.0.0.1`，連接埠由系統配發。

- 讀到第一行與標頭（`\r\n\r\n`）為止。
- `CONNECT host:port`：host 符合抽卡網域就回 `502` 並關閉；其他連到上游、回 `200 Connection Established`、雙向轉送。
- 一般 HTTP（絕對網址的請求行）：改成相對路徑後轉送到 host:80，再雙向轉送。
- 抽卡網域判斷搬 Rust `mitm.rs` 的 `is_gacha_host` 規則與防偽造測試：`*-gacha.silverpalacegame.com` 精確後綴比對，`evil-gacha.silverpalacegame.com.attacker.com` 之類不算。
- 不解密、不讀內容；log 只記「擋下了一次抽卡網域連線」與錯誤，不記其他 App 連了哪些網域（隱私）。
- 上游連線逾時 10 秒；單一連線出錯只關那條，不影響其他連線。

## 八、擷取前景服務

Kotlin `Service`，`foregroundServiceType="specialUse"`，manifest 加 `FOREGROUND_SERVICE_SPECIAL_USE` 與 `android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE`（英文說明：本機轉送連線以讀取使用者自己的抽卡紀錄、僅在使用者按下更新後執行、完成即停止）。

- 由 App 在前景時啟動（按「更新資料」當下），擷取結束就停止。沒有時間上限。
- 代理與監看迴圈跑在 Dart（主 isolate），服務只負責讓行程維持前景狀態（不被凍結、背景網路不被擋）與顯示通知。服務與 Dart 之間用 MethodChannel（啟動、更新進度、停止，以及服務被系統或使用者停止時通知 Dart 收尾）。
- 通知：
  - 擷取中：「擷取中…已取得 X／Y 個卡池，請在遊戲中切換卡池」，附「取消」動作。
  - 全部取得：「已取得全部卡池，請回到 App」，點擊回到 App。
- 通知權限：配對引導已經要求過；root 路徑沒有的話，在開始擷取前要求一次，被拒仍可擷取（只是看不到通知）。
- 遊戲內懸浮提示的權限見 `2026-12-19-silver-palace-c3-overlay-prompt-design.md`。
- 上架時要在 Play Console 的「應用程式內容 → 前景服務權限」申報 `specialUse`，附說明與示範影片。這是使用者發布時的手動步驟，README 的發布說明或 release checklist 要記上。

## 九、系統代理控制

- 擷取期間一定有 shell（root 或無線偵錯），所以**設定與正常還原都用 shell 下 `settings`**，不依賴 `WRITE_SECURE_SETTINGS`。拿不到這個權限的手機（手動開關模式、ROM 擋 `pm grant`）也能擷取。
- 設定前先讀出原本的值（可能是 `null`、`:0` 或玩家自己的代理）存進 App 設定，連同「代理指向我們的連接埠」一起記成殘留標記。
- **看門狗**（使用者決定）：設好代理後，透過同一個 shell 在背景啟動一個脫離 session 的小迴圈（`trap '' HUP; setsid sh -c '…' &`，root 路徑在 `su` 內），每約 2 秒檢查：
  - `http_proxy` 已經不是 `127.0.0.1:<我們的連接埠>`：代表正常結束或玩家自己改掉了，迴圈結束。
  - App 的程序不在了（`pidof <套件名>`）：把代理還原成原值（原值以參數帶入），迴圈結束。
  - 這讓 App 被強制停止或被系統殺掉時也能立刻還原，不必等玩家重開 App。
  - 實測結果（〈三〉C1 實機驗證）：兩條路徑都能存活並還原，都不需要退回「清殘留保底＋提醒」。指令外層的 `trap '' HUP` 不可省：ADB 舊版 `shell:` 服務會對背景行程送 SIGHUP。
- 還原：寫回原值；原值是空的就先寫 `:0`（讓系統真正取消代理）再刪除，與實測做法相同。還原後清掉殘留標記。
- 保底一：服務的 `onDestroy` 與工作被移除時，Kotlin 端若有 `WRITE_SECURE_SETTINGS` 就直接寫 `Settings.Global` 還原（不依賴 Dart 還活著）。
- 保底二，啟動時清殘留：`main.dart` 在 Android 啟動時檢查殘留標記，若 `http_proxy` 仍指向 `127.0.0.1:<記錄的連接埠>` 就還原；玩家已經自己改掉就只清標記。對應 Windows 的 `cleanup_stale_proxy`。主要情境是擷取中途手機重開機（看門狗跟著消失）。
  - 有 `WRITE_SECURE_SETTINGS`：直接寫 `Settings.Global`。
  - 沒有（我的決定）：用 `AppDialog` 說明「上次擷取沒有正常結束，手機的代理設定還沒還原，其他 App 可能連不上網」，按「還原」時依〈六〉取得 shell 還原。
- 玩家原本設了自己的全域代理：擷取期間會被我們暫時取代（轉送代理直連上游），結束後還原。等待畫面不另外說明。

## 十、監看迴圈

- 每約 1 秒（扣掉指令本身的時間）執行一次 `uiautomator dump`，寫到 `/data/local/tmp/sp_capture.xml` 再 `cat`（C1 採用；其他 ROM 待驗證），用 `xml` 套件解析 `text`、`content-desc`。
- 前景不是白銀之城時跳過 dump（`dumpsys activity activities` 的 `topResumedActivity`），省電也避免讀到其他 App 的畫面內容。
- 在文字中找 `https://*-gacha.silverpalacegame.com/gacha/redirect?…` 且 host 通過〈七〉的判斷，還原錯誤頁的 HTML 實體顯示（`®`→`&reg`、`×`→`&times`）。
- 以 `ticket` 去重：同一個網址只兌換一次（錯誤頁會停留，連續 dump 會重複讀到）。`ticket` 為空的網址不兌換，記 log（表示遊戲沒拿到 ticket，通常是代理沒照設計運作）。
- dump 失敗（例如 `could not get idle state`）：跳過這一輪，連續失敗超過一定次數記 warning，但不中止擷取。
- 讀到的畫面文字只用來找網址，不寫進 log。

## 十一、兌換

- 對讀到的網址原樣 `GET`（不改參數、不重簽），**不跟隨跳轉**。
- 200：把 body 當 HTML，呼叫既有的 `GachaCredential.fromRedirect(url:, html:, capturedAt:)`；token 為空視同失敗。
- 302：從 `Location` 取 `result` 錯誤碼，記 log（`invalid_ticket`、`invalid_params` 等），不中止擷取，等玩家下一次切換卡池。
- 網路錯誤：記 log，下一輪同一網址再試，同一 ticket 最多試 3 次（C1 的決定）。
- log 一律經 `sanitizeUrl`／`sanitizeUid`，不記 ticket、sign、token、role_id 原文。

## 十二、畫面與文案

- 等待畫面（`lib/widgets/update_progress_dialog.dart`，Android 內容用救回的 `android_log_wait_body.dart` 改寫）：讀取方式的狀況與「前往設定」照〈五〉；擷取中的說明改成「到遊戲開破幕紀錄，依序切換卡池」並註明「遊戲裡會顯示『網頁無法使用』，這是正常的，擷取完成前請不要關閉本 App 的通知」，並提醒「每個卡池停留到通知顯示已取得，再切下一個」（〈三〉C1：快速連切會漏掉卡池）。卡池打勾、完成、取消沿用。版面要過手機直向、橫向與電腦版的既有版面測試。
- 配對引導頁（`lib/pages/log_access_setup_page.dart`）：流程不變，把鳴潮的文案（讀 log 檔、喚取等）改成白銀之城：為什麼需要（讀遊戲內紀錄頁的網址）、會做什麼（擷取時暫時設定代理、結束還原）、需要什麼（Wi‑Fi、開發人員選項、通知）。
- 設定頁：移除 `androidLogAccessEnabledProvider` 這個 feature gate，打開讀取方式區塊；區塊標題與項目改成白銀之城用語（不再是「讀取遊戲 log 檔」）。
- 不支援時的對話框：見〈六〉。
- 31 個 ARB 都要補，CJK 用全形標點。

## 十三、log

Logger 沿用既有樹：`capture.android`（流程、讀取方式、服務啟停）、`capture.proxy`（代理啟停、擋下次數、上游錯誤）、`capture.monitor`（dump 失敗、讀到網址、去重、空 ticket）、`capture.redeem`（HTTP 狀態、`result` 錯誤碼）、`capture.system_proxy`（備份、設定、還原、清殘留）。訊息用英文、帶足夠 context（pool_id、方式、錯誤碼、連接埠），例外用 `warning('...', e, st)`。

## 十四、錯誤與邊界

| 情況 | 行為 |
| --- | --- |
| 遊戲沒裝 | 不跳授權、不開無線偵錯，說明對話框 |
| root 被拒 | 沿用 `rootDenied` 說明，改試無線偵錯 |
| 沒配對、沒 Wi‑Fi、網路未允許無線偵錯 | 沿用舊版各自的說明與「前往設定」 |
| 擷取中 shell 斷線 | 沿用 `AdbShellClient` 的重連；重連失敗視為擷取失敗並收尾 |
| 擷取中玩家從通知按取消 | 等同在等待畫面按取消 |
| 還原代理失敗（例如 shell 已斷） | 保留本機代理與前景服務，記 severe，提供「重試還原」；App 結束時由 Kotlin 或看門狗還原（使用者決定） |
| 服務被系統或玩家停止 | 通知 Dart 收尾；Kotlin 端有權限時先還原代理 |
| App 被強制停止或被系統殺掉 | 看門狗立刻還原；看門狗不可用時下次啟動清殘留 |
| 擷取中手機重開機 | 下次啟動清殘留（有權限直接還原，沒有則對話框按「還原」）；還原後畫面下方提示「上次擷取沒有正常結束，已把代理設定改回原本的值。」，電腦版啟動時清掉殘留也一樣提示（使用者 2026-12-20 實機驗收後決定）。對話框還原失敗時請玩家打開無線偵錯或允許 root；原本「到 Wi‑Fi 設定把代理改成無」的建議已實測無效（`http_proxy` 是全域代理，會蓋過 Wi‑Fi 自己的代理設定），已拿掉。對話框請玩家打開無線偵錯、之後重試成功時，用完照擷取的規則關回去 |
| 拿不到 `WRITE_SECURE_SETTINGS` | 照常擷取（設定與還原走 shell） |
| 讀到的帳號跟目前選的不同 | 沿用 `_runCapture` 的處理 |
| 同一卡池重複讀到 | `CaptureCollector` 取最新，監看以 ticket 去重 |
| 兌換失敗 | 記 log、繼續等，玩家可再切一次該卡池 |
| 配對後找不到無線偵錯連接埠（mDNS 沒有結果） | 提示玩家到開發人員選項把無線偵錯關掉再打開，再重試（〈三〉C1 實測） |
| 卡池已不存在（例如新手池結束） | 玩家按「完成」結束擷取，不會一直等該卡池 |
| shell 指令卡住 | 每個指令 15 秒逾時，監看逾時計入連續失敗；收尾仍會還原代理（C1 的決定） |

## 十五、測試

- 轉送代理：CONNECT 抽卡網域被拒、其他網域轉送、一般 HTTP 轉送、偽造網域不被當成抽卡網域（用本機假上游）。
- 監看解析：從 dump XML 取網址（含實體還原、多節點、沒有網址、非抽卡網域、空 ticket、ticket 去重）。測試資料用假 UID（如 `123456789`）與假 ticket。
- 兌換：200 成功、200 但 token 為空、302 帶 `result`、網路錯誤（假 HTTP client）。
- 系統代理控制：備份與還原各種原值（`null`、`:0`、玩家自己的代理）、清殘留的情況（仍指向我們、玩家已改、沒有標記、沒有權限時走對話框）。
- 看門狗：產生的 shell 指令內容（連接埠、套件名、原值的跳脫）用單元測試鎖住；存活行為靠實機驗收。
- 讀取方式：救回的 resolver 測試一併救回並改寫（root、無線偵錯各狀態、不支援）。
- Android `GachaCapture`：收尾順序（還原代理 → 停代理 → 停服務 → 釋放 shell），取消、錯誤、完成三種結局都會收尾。
- 等待畫面：Android 文案與既有版面測試（手機直向、橫向、電腦版）。
- Windows 的擷取測試全部維持原樣通過（共用的 `GachaRepository` 不改行為）。

## 十六、驗收（實機）

1. 無線偵錯路徑：從未配對開始走配對引導 → 更新資料 → 在遊戲把 5 個卡池切一輪 → 5 個卡池都取得、紀錄與電腦版擷取的一致（稀有度、UP）。→ 見〈三〉C4 實機驗收：通過。只能驗 4 個卡池：使用者帳號的首演劇目已消失；與電腦版一致的部分見〈三〉C3「電腦版回歸」，只比對了各卡池筆數，稀有度與 UP 沒有逐筆比對。
2. 遊戲開啟時需要更新的情況（或刻意在遊戲大廳停留超過 3 分鐘）：擷取不中斷。→ 見〈三〉C3「長時間停留」：通過。
3. 擷取中完成、取消、強制停止 App 三種情況後，`settings get global http_proxy` 都**立刻**回到原值（強制停止靠看門狗），其他 App 能正常上網；擷取中重開機後，打開 App 會還原。→ 見〈三〉C3「還原」「擷取中重開機」兩列：通過。
4. 有 root 的裝置或模擬器（Magisk）：只跳一次授權，流程同 1。→ 見〈三〉C3「root（模擬器）」「root 擷取中重開機」。只用假遊戲套件驗了授權、讀取程式與還原；沒有裝了真遊戲的 root 裝置，root 的完整擷取一輪未驗。
5. Windows 版擷取照常（回歸）。→ 見〈三〉C3「電腦版回歸」：通過。
6. release 版實跑一次（改到 manifest 與 Kotlin）。→ 依使用者規則，release 版實跑在正式公開發布前再做，C4 不做。

## 十七、計畫第一步的實測

正式實作前先用最小程式在實機驗證，結果寫回本文件與調查文件：

1. `specialUse` 前景服務開著、App 在背景時，Dart 轉送代理能正常轉送遊戲連線、兌換請求不被背景網路限制擋下。
2. 看門狗在無線偵錯與 root 兩種路徑下，App 斷開連線、關閉無線偵錯、被強制停止後是否仍存活並正確還原。
3. 其他 4 個卡池同樣能讀到網址並兌換。

結果見〈三〉C1 實機驗證：三項都通過。看門狗的指令外層需要 `trap '' HUP`。

## 十八、留給實作者決定

- 監看間隔、連續失敗的門檻、上游逾時的精確數值。
- `uiautomator dump` 輸出到 `/dev/tty` 還是暫存檔。
- 計畫的階段切分與每個階段的測試細節。
