# 白銀之城 C3 後續：遊戲內懸浮提示設計

> 子專案 C（Android 擷取）C3 實機驗收的後續。分支 `silver-palace-c-android-capture`。
> 相關文件：`2026-12-18-silver-palace-c-android-capture-design.md`（C 總設計）、`2026-12-19-silver-palace-c3-persistent-reader-design.md`（常駐讀取程式，第十三節記錄了本問題的實機結果）。

## 一、為什麼要做

擷取時玩家停在遊戲裡逐一切換卡池，本 App 讀到一個卡池的網址就用快顯訊息（Toast）在遊戲畫面上提示「已取得：{pool}，可以切下一個」，並短震動一次。

實機驗收（常駐讀取程式文件第十三節第 6 項）發現：連續讀 4 個卡池時，**第 4 則「已取得」沒有出現**，前 3 則都立刻出現。原因是 Android 對**背景 App** 的快顯訊息有數量限制（約 20 秒內 3 則、42 秒內 5 則；AOSP 的實作與歷次調整，確切起始版本未查證）。擷取時遊戲一定在前景、本 App 一定在背景，所以每次讀超過 3 個卡池都會有提示被系統丟掉，玩家看不到「可以切下一個」，只能乾等。

不能只靠震動補救：不是每台手機都會震（勿擾、震動關閉、遊戲模式）。所以改成**本 App 自己畫在遊戲上的懸浮提示**，不受快顯訊息的數量限制。

## 二、目標、非目標、反目標

**目標**

- 每一則「已取得」「已取得全部卡池」「讀取中」都確實顯示在遊戲畫面上，不會因為連續讀很多卡池被吞掉。
- 提示不擋玩家操作遊戲（點得穿過去）、不搶遊戲的焦點。
- 玩家沒開權限、中途關掉權限、或裝置不允許時，擷取照常進行，提示退回現在的快顯訊息＋震動。

**非目標**

- 不改通知列的進度通知、App 內的打勾進度、擷取流程本身。
- 不改電腦版（Windows），不改鳴潮版、原神版（兩者沒有這個步驟）。
- 不做提示的位置／外觀設定選項。

**反目標**（就算功能上能動也算失敗）

- 提示擋住遊戲的點擊，或讓遊戲失去焦點（會讓讀取程式與 `uiautomator dump` 讀不到遊戲畫面，擷取失效）。
- 沒開權限時擷取失敗或卡住。
- 每次擷取都跳出要權限的畫面煩玩家。

## 三、考慮過的做法

| 做法 | 取捨 | 結論 |
| --- | --- | --- |
| A. 懸浮提示（`SYSTEM_ALERT_WINDOW`，系統設定裡的「重疊顯示於其他應用程式上方」） | 要玩家到系統設定開一個權限；不受快顯訊息數量限制，外觀可控 | **採用（使用者選定）** |
| B. 繼續用快顯訊息，但合併或延後 | 數量限制仍在，讀很多卡池時一樣會被吞；延後提示違背「一讀到就提示」 | 不採用 |
| C. 只用通知（抬頭通知） | 遊戲全螢幕時很多裝置不顯示抬頭通知，遊戲模式也常擋 | 不採用 |

## 四、權限名稱（已查證）

權限在系統設定裡的名稱以 AOSP 系統設定 App（`packages/apps/Settings`，`main` 分支）的字串為準：

| 字串 | 英文 | 繁中（`values-zh-rTW`） |
| --- | --- | --- |
| `overlay_settings`（清單頁標題） | Display over other apps | 重疊顯示於其他應用程式上方 |
| `permit_draw_overlay`（單一 App 頁的開關） | Allow display over other apps | 允許重疊顯示於其他應用程式上方 |

- 先前討論用的「顯示在其他應用程式上層」是**簡中**（`values-zh-rCN`：「显示在其他应用的上层」）的寫法，繁中要改用「重疊顯示於其他應用程式上方」。
- 31 個 ARB 語系一律引用**該語系 AOSP 清單頁標題 `overlay_settings`** 的文字（見附錄 A）。ARB 對照：`zh` → `zh-rTW`、`zh_Hans` → `zh-rCN`、`he` → `iw`、`no` → `nb`、`pt` → `pt-rPT`、`pt_BR` → `pt-rBR`，其餘同名。
- **OEM 可能改字**（例如 ASUS、三星、小米的系統設定）。實機驗收時看使用者手機（ASUS）上的實際名稱；若不同，文案不跟著單一品牌改，維持 AOSP 名稱（理由：玩家用什麼品牌都有，AOSP 是最大公約數，Pixel 與多數接近原生的系統一致）。

**Android 11 起的行為**：`Settings.ACTION_MANAGE_OVERLAY_PERMISSION` 帶 `package:` 也會被忽略，一律打開**清單頁**（「重疊顯示於其他應用程式上方」），玩家要在清單裡找到本 App 點進去再打開開關（Android 11 行為變更，「SYSTEM_ALERT_WINDOW 權限的變更」）。所以文案要說「找到本 App 並開啟」，不能假設會直接跳到本 App 的開關。

## 五、使用者決定的設計

### 5.1 懸浮提示的樣子與行為

- **位置**：遊戲畫面**下方置中**（使用者選定）。
- **外觀**：膠囊形，App 深色卡片色 `rgba(20,28,48,.80)`（`#141C30`、80% 不透明），細金色邊框（accent `#D6A268`），文字用 textSecondary `#DDE3EE`。不跟 App 的亮／暗主題走（畫在遊戲上，固定深色比較好讀）。
- **不擋操作**：視窗類型 `TYPE_APPLICATION_OVERLAY`，旗標 `FLAG_NOT_TOUCHABLE | FLAG_NOT_FOCUSABLE`，整體 `alpha = 0.8`。
  - Android 12 起，別的 App 的懸浮視窗只要不透明度超過 0.8，點擊就**不會**穿過去（系統的「最大遮蔽不透明度」0.8），所以 0.8 是上限，不能再調高。
  - 不可取得焦點，遊戲視窗維持作用中，讀取程式與 `uiautomator dump`（只讀作用中視窗）照常讀遊戲。
- **三種提示**（文字全部沿用現有 ARB 字串，不新增）：

  | 提示 | 字串 | 顯示多久 | 震動 |
  | --- | --- | --- | --- |
  | 讀取中（前面有轉圈） | `capturePoolReading`「讀取中，請先別切換卡池」 | 時機沿用現在的規則（被擋後 500 ms 仍沒讀到才顯示）；顯示到讀到網址、或最長 5 秒（`blockedBurst`） | 無 |
  | 已取得 | `capturePoolRead`「已取得：{pool}，可以切下一個」 | 約 2.5 秒 | 短震動（同現在） |
  | 已取得全部 | `capturePoolReadAll`「已取得全部卡池，請回到 App」 | 約 4 秒 | 短震動（同現在） |

- **新提示取代舊提示**：同一時間只有一個膠囊；新提示來了就直接換內容、重新計時，不排隊。
- 擷取結束（完成、取消、出錯、服務被停）時立刻移除提示。

### 5.2 退回快顯訊息

以下情況都退回**現在的快顯訊息＋震動**，擷取照常進行：

- 沒有權限（沒開、跳過）。
- 擷取途中被玩家關掉權限：每次要顯示前檢查 `Settings.canDrawOverlays()`，`addView` 失敗（`WindowManager.BadTokenException` 等）也一樣退回。
- 裝置不允許（見 5.4）。

通知列進度與 App 內的打勾不受影響。

### 5.3 要權限的三個入口

三個入口共用**同一段說明文字、同一組按鈕**（使用者要求一致）：

> 擷取時，本 App 會在遊戲畫面上顯示「已取得」等提示，讓你知道什麼時候可以切下一個卡池。請按「前往設定」，在「重疊顯示於其他應用程式上方」中找到本 App 並開啟，回到本 App 就會繼續。

（使用者原本核可的版本是「開啟本 App 的「顯示在其他應用程式上層」」；依第四節查證的名稱與 Android 11 的清單頁行為改成上面這句，交付時請使用者確認。）

按鈕：〔前往設定〕FilledButton ＋〔略過〕OutlinedButton。

1. **首次設定頁（無線偵錯玩家）**：在「2. 允許通知」與「配對」之間新增一步「3. 開啟遊戲內提示」，原本的「3. 配對」改成「4. 配對」。
   - 按〔前往設定〕打開清單頁；回到本 App 時重新檢查，有權限就自動打勾（標題「3. 已開啟遊戲內提示」），進到下一步。
   - 按〔略過〕：標題變成「3. 已略過遊戲內提示」，進到下一步。
   - 回到 App 時仍沒權限：停在這一步，說明與兩個按鈕都還在。
   - 裝置不允許時整步不顯示，「配對」維持「3. 配對」。
   - root 玩家不會看到首次設定頁，所以有入口 2。
2. **root 玩家第一次擷取時**：在等待擷取的視窗裡問一次，畫面類型同「找不到無線偵錯連線」那種（說明＋按鈕，取代平常的等待內容）。
   - 按〔前往設定〕，回到本 App 後不論有沒有開，都繼續擷取（沒開就用快顯訊息）。
   - 按〔略過〕就繼續擷取，並**記住**，之後不再問。
   - 已經有權限、或裝置不允許時不問。
3. **設定頁「自動擷取」區塊**：新增一列「遊戲內提示」，值為「已開啟」（成功色 `#46B07A`）或「未開啟」（警告色）；未開啟時下方多一個 OutlinedButton「開啟遊戲內提示」，按了打開清單頁，回到設定頁時重新整理狀態。裝置不允許時整列不顯示。

### 5.4 裝置不允許

部分低記憶體（Android Go，`ActivityManager.isLowRamDevice()`）裝置不提供這個權限，清單頁打不開或沒有開關。判斷為不允許時：三個入口都隱藏，提示一律用快顯訊息。

## 六、邊界情況

- **權限在擷取途中被關掉**：下一則提示改用快顯訊息（見 5.2），已顯示的膠囊照計時消失或在擷取結束時移除；系統若直接移除我們的視窗，不能讓服務當掉。
- **本 App 的提示文字被讀取程式讀到**：讀取程式會看到所有視窗的文字，包含我們的膠囊；膠囊文字不含破幕紀錄網址，`redirectUrlsFromText` 只認抽卡網域，不會誤判。
- **橫向與直向**：遊戲多為橫向。膠囊寬度上限約為螢幕寬度減左右邊距，長字串（德文等）最多兩行，不可超出螢幕。
- **瀏海、手勢列**：下方邊距要避開系統手勢列（用 window insets 或固定安全邊距）。
- **App 在前景**：玩家切回本 App 時，App 內本來就有進度畫面；膠囊仍照常顯示或移除，不另外處理。
- **重開首次設定頁**：已開權限的玩家再走設定時，第 3 步直接顯示已打勾。
- **「記住略過」的範圍**：入口 1 按略過也算「問過了」，之後 root／無線偵錯都不在擷取時再問；設定頁的入口 3 一直都在，玩家隨時可以再開。

## 七、log（英文）

- 擷取開始：`overlay permission granted=<bool> supported=<bool>`。
- 每則提示：`announce via=overlay|toast reason=<noPermission|revoked|unsupported|addViewFailed>`（toast 時才帶 reason）；不寫提示文字內容。
- 入口回到 App 後：`overlay permission after settings granted=<bool> source=setup|capture|settings`。
- 略過：`overlay prompt skipped source=setup|capture`。
- 原生端例外照既有慣例只記型別，不帶可能含畫面文字的訊息。

## 八、測試與驗收

**自動測試**

- 設定頁第 3 步的狀態：未開→已開自動打勾、略過、裝置不允許時隱藏、編號在有／無第 3 步時正確。
- root 首次擷取詢問：只問一次、略過被記住、已有權限或不允許時不問、按前往設定回來後一定繼續擷取。
- 設定頁「遊戲內提示」列的三種狀態。
- 提示路由：有權限走懸浮、沒權限或失敗退回快顯訊息（Dart 端以假平台驗證呼叫）。
- 版面：設定頁與首次設定頁在 360×640、873×393 下不溢出；電腦版 1280×800 不出現這些元件。
- 電腦版既有測試不改。

**實機驗收（每一步動手前先問使用者）**

1. 使用者手機（無線偵錯）：首次設定第 3 步開權限→自動打勾；連讀 4 個以上卡池，每則「已取得」都出現，最後一則是「已取得全部卡池」。
2. 膠囊顯示時點它下面的遊戲按鈕，點得到（Android 12 穿透規則）。
3. 膠囊顯示時讀取程式仍讀到網址（不搶焦點）。
4. 擷取途中到設定關掉權限：後續提示改用快顯訊息，擷取完成。
5. 模擬器（root，假遊戲套件）：第一次擷取時問一次，略過後第二次不再問。
6. 設定頁「遊戲內提示」列的狀態與按鈕。
7. 記下 ASUS 系統設定上權限的實際名稱，與 AOSP 名稱比對。
8. 每次測完確認 `http_proxy` 為 `null`。

## 九、留給實作者決定

- 原生端用 `View` 還是 Compose 畫膠囊、轉圈元件、淡入淡出動畫與時間。
- 「記住略過」存在哪個偏好設定鍵、`PairingPhase` 要新增階段還是用旗標表示第 3 步。
- 入口 2 在 `WaitingForCapture` 上用新欄位還是新狀態。
- 膠囊的確切邊距、圓角、字級（照 App 的 tokens）。
- TalkBack：膠囊不可聚焦，但要讓 TalkBack 唸出提示（例如 live region 或 `announceForAccessibility`），做法由實作者選。

## 附錄 A：各語系引用的系統名稱（AOSP `overlay_settings`）

| ARB | AOSP 資料夾 | 名稱 |
| --- | --- | --- |
| af | values-af | Wys bo-oor ander apps |
| ar | values-ar | إظهار فوق التطبيقات الأخرى |
| ca | values-ca | Mostra sobre altres aplicacions |
| cs | values-cs | Zobrazení přes ostatní aplikace |
| da | values-da | Vis oven på andre apps |
| de | values-de | Über anderen Apps einblenden |
| el | values-el | Εμφάνιση πάνω σε άλλες εφαρμογές |
| en | values | Display over other apps |
| es | values-es | Mostrar sobre otras aplicaciones |
| fi | values-fi | Näkyminen muiden päällä |
| fr | values-fr | Superposition sur d'autres applis |
| he | values-iw | הצגה מעל אפליקציות אחרות |
| hu | values-hu | A többi alkalmazás fölött |
| it | values-it | Mostra sopra altre app |
| ja | values-ja | 他のアプリの上に重ねて表示 |
| ko | values-ko | 다른 앱 위에 표시 |
| nl | values-nl | Weergeven vóór andere apps |
| no | values-nb | Vis over andre apper |
| pl | values-pl | Wyświetlanie nad innymi aplikacjami |
| pt | values-pt-rPT | Sobrepor a outras apps |
| pt_BR | values-pt-rBR | Sobrepor a outros apps |
| ro | values-ro | Afișare peste alte aplicații |
| ru | values-ru | Поверх других приложений |
| sr | values-sr | Приказ преко других апликација |
| sv | values-sv | Visa ovanpå andra appar |
| th | values-th | แสดงทับบนแอปอื่นๆ |
| tr | values-tr | Diğer uyg. üzerinde göster |
| uk | values-uk | Показувати поверх додатків |
| vi | values-vi | Hiện trên các ứng dụng khác |
| zh | values-zh-rTW | 重疊顯示於其他應用程式上方 |
| zh_Hans | values-zh-rCN | 显示在其他应用的上层 |
