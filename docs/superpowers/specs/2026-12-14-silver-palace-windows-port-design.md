# 白銀之城電腦版移植（子專案 A）設計

> 日期：2026-12-14。前置調查：`docs/白銀之城抽卡紀錄調查.md`（以下簡稱「調查文件」）。
> 本專案由《鳴潮》喚取分析器複製而來，要改成《白銀之城》（Silver Palace）的破幕紀錄分析器。整體拆成四個子專案依序進行：**A 電腦版能用 → B 文件與用詞清理 → D 圖示與詳情改接 sp.csxylic.com → C Android 擷取**。本文件只涵蓋 A。
>
> 標記說明：**【使用者決定】** 是使用者在討論中明確拍板的；**【我的決定】** 是設計者代為決定、使用者已整體同意但可再推翻的。尚未驗證的前提集中在〈十六〉。

## 一、目的

讓 Windows 版能完整擷取、抓取、保存並分析白銀之城的破幕紀錄：使用者按「更新資料」，在遊戲裡開破幕紀錄並把五個卡池各切一次，App 就把紀錄抓回來、與本機資料合併，現有的統計、保底、圖表、分享圖、多帳號、匯出匯入與雲端同步照常運作。

成功的樣子：一個從沒用過的玩家照畫面指示操作一次，五個卡池的紀錄都正確出現；之後再按「更新資料」，只要 token 還有效就不必回遊戲；超過 6 個月以前的紀錄永遠不會因為更新而消失。

## 二、目標、非目標、反目標

**目標**

- 身分識別全部換成白銀之城版本（名稱、套件名稱、安裝程式、資料夾、憑證）。
- 電腦版改用系統代理＋MITM 擷取，拿掉 WinDivert helper。
- 卡池換成白銀之城的 5 個，保底依遊戲內規則。
- 資料格式改成白銀之城的紀錄欄位，合併邏輯保證不遺失舊資料。
- 每個階段結束時 `fvm dart format`、`fvm flutter analyze`、`fvm flutter test` 全綠。

**非目標（留給後續子專案或之後再說）**

- README、`docs/` 與所有說明文字的用詞清理（B）。A 只改程式運作必需的字串與新增的 UI 字串。
- 物品圖示、詳情、資料語言轉換（D，改接 sp.csxylic.com）。
- Android 擷取（C）。
- 匯入 silver-palace-exporter 的檔案（A 完成後再看需求）。
- 四星 UP 20 抽進度、固定劇目 200 抽自選進度。（UP 標籤已於 2026-12-15 納入，見〈六〉。）
- 修改原神版或鳴潮版的程式（包括在兩者的「其他遊戲版本」清單加上白銀之城）。

**反目標（就算功能能跑，發生這些也算失敗）**

- 任何情況下更新或匯入導致既有紀錄遺失（特別是超過 6 個月的紀錄）。
- App 結束、當機或被強制結束後，使用者電腦的代理設定沒有還原，而且下次開 App 也沒修好。
- 擷取期間解密 `*-gacha.silverpalacegame.com` 以外的任何連線。
- token、ticket、sign、udid、user_id 等憑證原文寫進 log。
- 架構與原神版、鳴潮版不一致（另立新的分層、命名或流程）。**【使用者決定】**

## 三、做法比較

| 決定點 | 選項 | 取捨 | 結果 |
| --- | --- | --- | --- |
| 程式基底 | 在目前的鳴潮版副本上改／改從原神版重來 | 鳴潮版已有「無 ID 的紀錄」處理、多帳號、雲端同步等最新功能；原神版紀錄有 ID，合併邏輯不適用 | 在鳴潮版副本上改，擷取部分移植原神版 **【我的決定】** |
| 電腦版擷取 | WinDivert 透明重導向（鳴潮版）／系統代理＋MITM（原神版） | WinDivert 不動系統設定、當掉自動還原，但需要 UAC 與核心驅動、易被防毒誤判。鳴潮改用它只因鳴潮 CEF 不吃系統代理，白銀之城的 CEF 會吃（調查文件已實測）。系統代理不需提權，原神版已有還原與殘留清理機制 | 系統代理，拿掉 WinDivert helper **【使用者決定】** |
| 擷取流程 | 先收集 token 再一起抓／攔到就馬上抓 | 前者保留鳴潮版「先取得憑證、再抓取」的兩段式，進度畫面與錯誤處理大多沿用；後者約省 20～30 秒，但擷取與抓取同時進行，流程要重寫 | 先收集再一起抓 **【使用者決定】** |
| token 重用 | 依卡池存下重用／每次重新擷取 | 已證實切換卡池、關閉視窗後持續使用至少 55 分鐘仍有效，更長的有效期未知；重用失敗的代價只是每池一次失敗請求，行為與原神、鳴潮版一致 | 重用 **【使用者決定】** |
| 合併方式 | 移植鳴潮版 PR #180（錨點對齊＋對不上時非破壞性合併＋缺口提示）／改用原神式「同一秒聯集」 | 兩者都不會遺失資料；前者與本專案同一條程式脈絡、改動最小，只需把指紋改成與語言無關；後者要整個改寫 `record_merge.dart` | 移植 PR #180，指紋改 `(time, level)`（見〈七〉）**【我的決定，依使用者提供的參考】** |

## 四、身分識別

**【使用者決定】**（名稱表）＋ **【我的決定】**（其餘衍生字串照同一規則）：

| 項目 | 舊值 | 新值 |
| --- | --- | --- |
| 英文名稱 | Wuthering Waves Convene Gacha Analyzer | Silver Palace Revelation Gacha Analyzer |
| 繁中名稱 | 鳴潮喚取卡池分析 | 白銀之城破幕卡池分析 |
| 簡中名稱 | 鸣潮唤取卡池分析 | 白银之城破幕卡池分析 |
| 日文名稱 | 鳴潮集音分析ツール | 白銀の城撃幕分析ツール |
| Dart 套件名稱 | `wuthering_waves_convene_gacha_analyzer` | `silver_palace_revelation_gacha_analyzer` |
| Android 套件名稱 | `tw.reh.wuwa.gacha` | `tw.reh.silverpalace.gacha`（Kotlin 目錄同步改為 `tw/reh/silverpalace/gacha/`，A 一併改）|
| 平台 channel 名稱 | `tw.reh.wuwa.gacha/...` | `tw.reh.silverpalace.gacha/...`（Dart 與 Kotlin 兩邊同步）|
| Inno Setup AppId | `{27F3CD23-…}` | 新產生的 GUID |
| 安裝程式檔名與安裝資料夾 | `Wuthering_Waves_Convene_Gacha_Analyzer…` | `Silver_Palace_Revelation_Gacha_Analyzer…` |
| repo 網址 | `GoneTone/wuthering-waves-convene-gacha-analyzer` | `GoneTone/silver-palace-revelation-gacha-analyzer`（`lib/data/app_repo.dart` 等）|
| Crowdin slug | `wuthering-waves-convene-gacha-analyzer` | `silver-palace-revelation-gacha-analyzer`（專案尚未建立，先放預留網址）|
| 雲端同步檔名 | `wuwa_convene_sync.json` | `silver_palace_revelation_sync.json` |
| 備份與分享圖檔名 | `wuwa_convene_backup_*.json`、`wuwa_convene_share_*.png` | `silver_palace_revelation_backup_*.json`、`silver_palace_revelation_share_*.png` |
| 備份 bundle 的 `app` 欄位 | `accountsBundleAppId`（舊套件名）| 新 Dart 套件名稱（鳴潮版備份會被當成外部檔拒絕，符合預期）|
| 根憑證 | CN `Wuthering Waves Convene Gacha Analyzer Root CA`，目錄 `%APPDATA%\wuthering_waves_convene_gacha_analyzer\ca\` | CN `Silver Palace Revelation Gacha Analyzer Root CA`，目錄 `%APPDATA%\silver_palace_revelation_gacha_analyzer\ca\`（`installer.iss` 的 `RemoveCaArtifacts` 同步）|
| Windows 執行檔資訊 | `Runner.rc` ProductName 等、`main.cpp` 視窗標題 | 新名稱；ProductName 決定 path_provider 的資料夾 `%APPDATA%\tw.reh\silver_palace_revelation_gacha_analyzer`（`installer.iss` 解除安裝清理路徑同步）|
| ADB 金鑰名稱、root shell 結束記號 | `wuwa-convene-analyzer`、`__wuwa_end_…` | `silver-palace-revelation-analyzer`、`__sp_end_…` |
| 「其他遊戲版本」清單 | `kGameVersions` 中本 App 是鳴潮那一筆 | 新增白銀之城一筆並設為本 App；鳴潮與原神兩筆保留（App 圖示素材在 B 處理）|

改 Dart 套件名稱時，**只改 `lib/`、`test/`、`tool/`、`pubspec.yaml` 與上表列出的設定檔，不要動 `docs/`**（歷史文件屬於 B）。`rust_builder/` 是自動產生的，不手動改。

新的 App 與鳴潮版的資料夾、憑證、套件名稱完全不同，兩者可以同時安裝，不需要任何資料遷移。

## 五、卡池與保底

依 CLAUDE.md「新增／移除卡池要同步所有對照」的清單，把 12 個卡池換成 5 個。`lib/data/gacha_types.dart` 的 `GachaType.cardPoolType` 改存白銀之城的 `pool_id`（int），`key` 仍是它的字串形式。

側欄與等待畫面的順序 **【使用者決定】**：

| 順序 | 卡池 | pool_id | 五星保底 | 四星保底 |
| --- | --- | --- | --- | --- |
| 1 | 限時劇目 | 2001 | 100 抽，**從上一個 UP 五星起算** | 10 抽 |
| 2 | 限時獨白 | 3001 | 80 抽，**從上一個 UP 五星起算** | 10 抽 |
| 3 | 固定劇目 | 1001 | 80 抽，從上一個五星起算 | 10 抽 |
| 4 | 固定獨白 | 1002 | 80 抽，從上一個五星起算 | 10 抽 |
| 5 | 首演劇目 | 4001 | 50 抽，從上一個五星起算 | 10 抽 |

- 規則來源是遊戲內「查看詳情」（調查文件〈破幕規則〉）。限時池的規則原文是「至多 100（80）次破幕必定獲得當期限定五星，在獲得當期限定五星後重新計算」，所以中途歪到非限定五星不會歸零。
- `PityRule` 需要能表達「只有 UP 才算重置」：例如加一個 `upOnly` 布林。`computePity` 在 `upOnly` 時，重置事件改成「`qualityLevel >= rank` 而且 `isUp`」。平均出貨抽數的語意維持「平均幾抽出一張剛好 rank 星」，不受 `upOnly` 影響。**【我的決定】**
- 限時池的時間軸與歷史表格上，每個五星的「第幾抽出」與對應的運氣顏色，也同樣從上一個 UP 五星起算，與保底進度條一致 **【使用者決定】**。牽涉 `lib/services/timeline_entries.dart` 的 `pullsSincePrev`、`lib/services/gacha_row.dart` 的 `mainPityIndex`（排序在 `gacha_filter.dart`），以及顯示它們的 `timeline_horizontal.dart`／`timeline_vertical.dart`。這些計算應共用 `computePity` 的同一套重置判斷，不要各寫一份。
- **已驗證**（2026-12-17）：「紀錄 `level` 4 代表當期限定五星」。限時劇目抽到的限定角色、限時獨白抽到的限定動機，`level` 都是 4。`level` 0～3 已於 2026-12-15 用限時劇目的實際紀錄確認（四星 UP 是 2、非 UP 四星是 1、限時池歪出的非限定五星是 3，見調查文件〈破幕規則〉）。原本準備的備案（以常駐五星名單判斷）不需要。
- `ARB` 的卡池名稱鍵（全名＋`Short`）、`gacha_type_icons.dart`、`app_shell.dart` 的 `_railIconActive`／`_railLabel`、`banner_colors.dart` 全部改成 5 個卡池；四份主要語言 ARB（en、zh、zh_Hans、ja）補上正確名稱，其餘語言檔寫入英文值（已釋出的語言缺鍵時 gen-l10n 會退回範本 `app_zh.arb` 的繁中，不是英文，所以不能只刪鍵；翻譯等 Crowdin 建好後再補）。英文名稱採官方英文用語，實作時從遊戲英文介面或 `gacha.js` 能確認的就用，確認不到的先用直譯並在 B 複核。

## 六、資料格式

白銀之城的紀錄欄位是 `item_type_name`、`item_name`、`level`、`pool_type_name`、`date`，沒有 ID 與數量（調查文件〈紀錄列表〉）。

**`GachaRecord`** **【我的決定】**：

- 新增 `level`（int 0～4，原樣保存伺服器給的值）。
- `qualityLevel` 改成由 `level` 推算的 getter：0→3、1／2→4、3／4→5；另加 `isUp` getter（`level` 為 2 或 4）。這樣現有依星級運作的統計、顏色、篩選、圖表都不用改。
- `name` ← `item_name`；`resourceType` ← `item_type_name`（隨語言改變，與鳴潮版相同）。
- **存檔不放物品 ID，照原神版** **【使用者決定】**：官方紀錄沒有物品 ID，存檔只存官方給的欄位。`resourceId` 從存檔欄位改成由名稱算出的 getter（`syntheticResourceIdForName(name)`，負數，同名同值），讓五星一覽、圖片索引等依 `resourceId` 運作的程式不必改；`fromJson`／`toStorageJson`／`copyWith` 一併拿掉這個欄位。
  - 原神版的對照：存檔同樣沒有物品 ID，需要辨識物品時才用 `HoYoWikiIndex.lookupId(name, lang)` 當場查，查不到退回名稱（原神版 `five_star_collection.dart` 的 `_mergeKey`）。
  - D 接上 sp.csxylic.com 後比照辦理：以「語言＋名稱」查出真實 ID 用於合併與圖示，查不到退回由名稱算出的值，不需改寫存檔。
  - 已知副作用：D 之前換過遊戲語言，五星一覽可能把同一角色分成兩格，先接受。
- 拿掉 `count`（API 沒有這個欄位，原本只有合併比對與存檔比較用到）**【使用者決定】**。
- `time` ← `date`，沿用 `parseGachaTime`，當作伺服器時區的牆上時間，不換算時區。
- `pool_type_name` 不存，卡池以 `pool_id` 為準。
- `languageCode`：把紀錄頁的 `lang` 對照成現有的語言碼：`c_zhtw`→`zh-Hant`、`c_zh`→`zh-Hans`、`c_en`→`en`、`c_ja`→`ja`、`c_ko`→`ko`、`c_id`→`id`、`c_th`→`th`、`c_de`→`de`、`c_fr`→`fr`、`c_es`→`es`、`c_pt`→`pt`、`c_ru`→`ru`。
- 存檔 schema（`toStorageJson`）加上 `level`、拿掉 `resource_id`；沒有舊資料要遷移，不需要相容舊格式。`gacha_storage.dart` 用「缺 `resource_id`」辨識舊檔的邏輯改成「缺 `level`」。

**UP 標籤** **【使用者決定】**：`isUp` 的紀錄在名稱後面加一個「UP」標籤。
- 位置：歷史紀錄表格與時間軸的物品名稱旁。總覽、物品詳情不加。**【2026-12-23 依使用者決定】**分享圖的時間軸也加，和 App 內一致（原本不加）。
- 樣式：文字「UP」（各語言不翻譯），顏色沿用該筆的稀有度色。不用遊戲裡的箭頭圖示，因為離開遊戲畫面看不出意思。
- 只有限時劇目、限時獨白會出現（其他卡池沒有 UP）。非 UP 的五星不另外標示（例如「歪」），有 UP 標籤就足以分辨。
- 在階段 3 與 `isUp` 一起實作，手機與電腦版面都要有測試鎖住，標籤不能讓名稱欄溢出。

**帳號**：以紀錄頁網址的 `role_id` 作為 `playerId`（就是遊戲畫面左下角的 UID）。**【我的決定】**

**物品類型（類型篩選與類型圓餅圖）**：現有 `itemTypeKeyOf` 依 encore 索引判斷，索引沒有資料時退回原始 `resourceType` 字串。A 階段不抓任何物品資料，所以一律顯示紀錄的原始類型字串（例如「角色」「動機」），換過遊戲語言的帳號可能同時出現兩種語言的類型。D 會改用 sp.csxylic.com 的 `typeKey` 統一。**【我的決定】**

## 七、合併

**問題**：鳴潮版的 `mergeOrderedRecords` 用「舊資料最新 1～3 筆」當錨點，在新資料裡找對齊點。官方只回傳約 6 個月內的紀錄，玩家超過 6 個月沒更新時一定找不到錨點，舊版會整池取代、遺失 6 個月以前的紀錄。鳴潮版已在 [PR #180](https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer/pull/180)（merge commit `9606e437`）修正。另外，錨點指紋 `recordsEqual` 比對物品 ID，而 A 階段的 ID 由名稱產生，換遊戲語言後會對不上。

**做法：移植鳴潮版 PR #180，並把對齊指紋改成與語言無關** **【我的決定，依使用者指定參考 PR #180】**

1. 把 PR #180 對 `record_merge.dart`、`gacha_repository.dart`、`update_progress.dart`、`update_progress_dialog.dart` 的改動移植進來：
   - 錨點對不上時改走非破壞性雙向合併 `mergeBackupRecords`，不再整池取代。
   - `hasRetentionGap` 與 `kOfficialRecordRetention`（180 天）：上次同步早於可查範圍起點、且新舊兩段不重疊時，在「更新完成」視窗提示該卡池可能有缺口。
   - 提示字串 `progressRetentionGapHint` 採用鳴潮版後續 [PR #182](https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer/pull/182)（merge commit `d4fa1d4e`）改過的寫法：講清楚是「沒有抓取紀錄」，避免被誤會成「沒有更新 App」。遊戲用語換成白銀之城的，名詞依本專案「名詞用紀錄、動詞用記錄」的約定，例如繁中「⚠ {names}超過 6 個月沒有抓取破幕紀錄。官方只保留 6 個月內的紀錄，中間這段期間可能缺少紀錄。」。四大語言的確切文字在階段 3 計畫定稿，其餘 27 種語言先放英文。
   - PR #180 中只與 WuWa Tracker 匯入有關的部分（`kWuwaServerUtcOffset` 從匯入器搬到紀錄模型）改為：伺服器時區用擷取到的 `timeoffset`（秒）換算，不寫死 UTC+8。存檔時把 `timeoffset` 存在帳號層級（`BannerStorage.serverUtcOffset`，JSON 鍵 `server_utc_offset_seconds`，單位秒，沒有值時不寫入），供紀錄時間與「現在」比較時換算（例如「幾小時前」的相對時間）；階段 3 只加欄位與讀取，階段 5 才由擷取結果寫入。`hasRetentionGap` 不用它：缺口比的兩筆都是同一台伺服器的牆上時間，扣同一個時差不影響先後（2026-12-15 最終審查後【使用者決定】）。
2. **`recordsEqual` 改比對 `(time, level)`**，不再比對 `resourceId` 與 `count`。理由：白銀之城在 A 階段沒有與語言無關的 ID，只有時間與稀有度跨語言不變；錨點本來就是「連續多筆」比對，且同十連重複的處理（多重數封頂）以指紋計數，改用較粗的指紋不會漏也不會重複。
3. 鳴潮版「合成 ID 被官方 ID 取代」的合併邏輯，在白銀之城因為存檔沒有 ID、`resourceId` 一律由名稱算出而不會觸發，移植時可以直接拿掉，以減少無用分支。

這也讓合併與原神版的精神一致：原神版 `mergeBannerRecords` 以同一秒為單位做聯集，沒有官方 ID 的那一秒取筆數較多的一組，本來就不會遺失資料。

測試：沿用 PR #180 的測試，並補上白銀之城的情境：換遊戲語言重抓（名稱全變）不重複、不遺失；翻頁提早停止後的部分新資料可以正確對齊；同一十連有重複物品。

## 八、擷取（Rust）

以原神版 `rust/src/sys_proxy.rs` 與 `rust/src/api/capture.rs` 為範本，調整如下：

- **移除** `rust/src/helper.rs`、`rust/src/log_relay.rs`、`rust_capture_helper/`、`tool/windivert_poc/`，以及 `lib.rs` 的對應 `mod`。`rust/src/api/logging.rs` 保留（它是所有 Rust tracing 送到 Dart 的通道），只拿掉 `capture.helper` 相關部分。
- **新增** `sys_proxy.rs`，**以原神版合併 [PR #225](https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/225)（merge commit `b7837fc2`）之後的版本為準** **【使用者決定】**：
  - 改代理之前先把「我們寫進代理的位址」與原設定寫進備份檔 `%APPDATA%\silver_palace_revelation_gacha_analyzer\proxy_backup.txt`，正常結束且還原成功才刪除備份；還原失敗就保留備份，交給下次啟動處理。備份檔寫不進去時不改代理、擷取以「代理設定失敗」結束（連接埠由系統配發，沒有備份就認不出殘留的位址）。**【使用者決定，2026-12-15】**
  - `cleanup_stale_proxy` 在 App 啟動時依「系統代理是否仍指向備份記下的位址」決定：仍指向且有備份 → 照備份還原（備份的原設定也指向該位址時改為關閉代理）；已不指向 → 保留現況、刪除備份；沒有備份（或備份檔損毀）→ 不動代理。先讀備份再讀系統代理；開始擷取時若代理仍指向上次殘留的位址，沿用那份備份的原設定；只有要寫備份時才建立資料夾。
  - `lib/main.dart` 在 Windows 啟動時呼叫它，照原神版 `main.dart` 的寫法並記 log。解除安裝時一併刪除備份檔（`installer.iss`）。
  - 與原神版相同，**不在範圍內**：偵測自動設定腳本（PAC）並提示、擷取期間轉接使用者原本的代理。
- **連接埠** 不用固定值，每次擷取 bind `127.0.0.1:0`，由系統配發空閒的連接埠，再把這個位址寫進系統代理。原因：固定埠會被其他程式佔用，或落在 Windows 為 Hyper-V、WSL、Docker 保留的連接埠範圍（通常一次保留約 100 個連續號碼），使用者無從排除；系統配發的埠落在動態範圍，也不會和原神版固定的 `18080` 撞在一起，原神版啟動清理不會誤清我們的代理。**【使用者決定，2026-12-15】**
- **開始擷取前先清殘留**：`apply` 一開始先跑一次 `cleanup_stale`。上次還原失敗時 registry 仍指向舊位址、備份也還記著它，要先照備份還原，否則改寫備份後就再也認不出舊位址；清不掉就不擷取。備份檔先寫暫存檔再改名；清理只刪自己讀到的那份備份，期間被新的擷取改寫過就保留。
- **取消正在啟動的擷取**：Windows 憑證確認視窗開著時 `start_capture` 會卡在安裝憑證。每次啟動取一個遞增的世代編號，`stop_capture` 先記下「目前為止發出的世代都已取消」再等鎖；啟動流程在改代理前發現自己的世代已被取消就中止，不改代理。
- **Session drop 順序** 照原神版：先停 MITM（讓進行中的回應送完），再還原代理。
- **`start_capture` 的錯誤** 維持本專案寫法：啟動失敗以 stream 錯誤事件回報、函式本身回 Ok（FRB 以 unawaited 呼叫，直接回 Err 呼叫端收不到）。
- **只解密抽卡網域**：實作 hudsucker 0.25 的 `should_intercept_tls`（或 `should_intercept_connect`），只有 host 符合 `*-gacha.silverpalacegame.com`（精確比對字尾與點，不可被 `evil-gacha.silverpalacegame.com.attacker` 之類繞過）才解密；其他 CONNECT 一律原樣轉送、不解密。原神版沒有這一層，擷取期間會解密所有連線，這裡不沿用。
- **攔截目標** 從「POST 請求 body」改成「`GET /gacha/redirect` 的回應 HTML」：
  - 在 `handle_request` 記下符合目標的請求 URL，在 `handle_response` 取回。實作前要確認 hudsucker 在 HTTP/2 同一連線多個請求並行時，handler 的請求與回應怎麼對應（例如每個請求一個 handler 副本，或改用 header 帶 key）。
  - 回應可能壓縮，用 hudsucker 的 `decode_response`（已啟用 `decoder` feature）解壓後讀 body，再把原內容放行給遊戲。讀取失敗時原樣放行、不送事件。
  - 送給 Dart 的事件帶「完整請求 URL」與「回應 HTML 原文」，由 Dart 解析。Rust 端不印 URL query 與 body 原文，只印 host、path、狀態碼、body 長度。
- **可以多次命中**：拿掉 `fired`（只取第一筆）與命中後 500 ms 自動停止。何時停止由 Dart 決定。
- `CapturedRequest` 改名為反映「redirect 回應」的名稱（例如 `CapturedRedirect`），欄位 `url`、`html`、`timestamp_ms`。改完重跑 frb codegen。

## 九、擷取流程與等待畫面（Dart）

**憑證模型**：`GachaCredential` 改為「單一卡池的 token」，欄位：`poolId`、`roleId`、`region`、`worldId`、`lang`、`timeOffset`、`origin`（redirect 網址的 scheme＋host，例如 `https://pd-release-asia-gacha.silverpalacegame.com`）、`listPath`（HTML 的 `GACHA_LIST_URL`）、`accessToken`（HTML 的 `GACHA_ACCESS_TOKEN`）、`capturedAt`。

- 解析：query 取 `pool_id`、`role_id`、`region`、`world_id`、`lang`、`timeoffset`；HTML 用正則取 `window.GACHA_ACCESS_TOKEN = "…"` 與 `window.GACHA_LIST_URL = "…"`。token 為空字串（頁面載入失敗）、`pool_id` 不在 5 個卡池內、缺必要欄位時視為未命中並記 warning。
- 抓取網址用擷取到的 `origin + listPath`，不自行拼網域，所以其他區服理論上也能用（未實測）。

**流程** **【使用者決定】先收集再一起抓**：

1. 按「更新資料」→ 先試已存的 token（見〈十一〉）。全部可用就直接抓，不開擷取。
2. 需要擷取時：啟動 Rust 擷取，進入等待畫面。
3. 每收到一個有效的 redirect，就把該卡池標成已取得。同一卡池收到多次時以最新的為準。
4. **需要的卡池都到齊時自動結束擷取**，進入抓取。「需要的卡池」是第一次擷取時的 5 個，或重用時 token 失效的那幾個。
5. 使用者可以隨時按「完成」：用已取得的卡池繼續，沒取得的卡池保留原資料。一個都沒取得時「完成」按鈕停用。
6. 按「取消」：停止擷取、不抓取。
7. 擷取結束一律先停止 Rust 擷取、等代理還原，再開始抓取。
8. 收到的 token 屬於不同 `role_id` 時（使用者中途換帳號）：只保留第一個帳號的，其他忽略並記 warning。**【我的決定】**
9. **重用後的重新擷取**（見〈十一〉）**【使用者決定，2026-12-16】**：等待畫面列出這次需要的全部卡池，已用舊 token 抓好的先打勾；剩下的到齊就自動結束。因為已經有勾，「完成」可以直接按（例如首演劇目已抽滿、遊戲不再顯示時，不必回遊戲）。第一個收到的 token 若屬於另一個帳號，改成更新那個帳號：先把原帳號已抓到的合併存檔，再依新帳號重新決定要列的卡池（打勾清空），之後照第一次擷取處理。

**等待畫面**（`WaitingForCapture` 與 `update_progress_dialog.dart` 的電腦版分支）：

```
┌ 等待擷取 ─────────────────────────────────┐
│ 請在遊戲中開啟破幕紀錄，                      │
│ 把「破幕類型」下拉選單的每個選項都切換一次。     │
│                                            │
│  ✓ 限時劇目   ✓ 限時獨白   ✓ 固定劇目          │
│  … 固定獨白   … 首演劇目                       │
│                                            │
│                    [取消]  [完成，開始抓取]    │
└────────────────────────────────────────────┘
```

- 只列出這次需要的卡池，順序同側欄。
- 移除鳴潮版的 `captureUnavailable`、`gameDirMissing`、手動輸入與選資料夾的分支。
- 用 `AppDialog`（現有對話框已是），進行中不能用 ✕ 關閉的規則照舊。
- 版面要在窄視窗不溢出（勾選清單自動換行）。

`CaptureSession` 目前被 Client.log 監看與 Android 等待共用，A 移除這兩者後改成只服務電腦版擷取：提供「已取得卡池的 stream」、「結束並回傳結果」與「取消」。具體介面留給實作者。

## 十、抓取

- `GET {origin}{listPath}?page=<n>&cursor=<cursor>&t=<毫秒時間戳>`，標頭 `Authorization: Bearer <accessToken>`；第一頁 `cursor` 為空，之後帶上一頁的 `next_cursor`。
- **每頁之間間隔 600 ms**（沿用鳴潮版 `rateLimit`），遇到 `desc == network_busy` 時等待時間加倍重試（1.2、2.4、4.8 秒，最多 3 次），仍失敗就視為該卡池失敗。**【我的決定】****【2026-12-21 依實測更新】**改為「每個請求送出時間至少相隔 550 ms」（不受回應快慢影響，池與池之間同樣適用）；伺服器限流回 HTTP 429 時依 `Retry-After` 等待（沒帶時 3 秒、上限 10 秒）後重試，與 `network_busy` 共用最多 3 次；`network_busy` 的退避隨之變成 1.1、2.2、4.4 秒。實測數據見 `docs/白銀之城抽卡紀錄調查.md`〈紀錄列表〉。
- **每頁筆數**：官方前端只送 `page`、`cursor`、`t`，伺服器回 `page_size: 5`。能保存 token 後實測伺服器是否接受調整筆數的參數（`page_size`、`size`、`limit` 等），有效就加上，無效就維持 5 筆，結果補進調查文件。**【使用者決定，2026-12-16】**2026-12-16 實測：伺服器忽略 `page_size`、`size`、`limit`、`per_page`、`pageSize`、`count`，維持每頁 5 筆。
- **提早停止**：本機已有該卡池資料時，翻到「這一頁出現比本機最新紀錄更早的時間」就停；否則翻到最後一頁（`current_page` 達到**第 1 頁回傳的** `total_page`，或 `next_cursor` 為空；第 2 頁起伺服器回的 `total_page` 固定是 1，不能採信，2026-12-16 實測）。這樣本機最新那一組一定被完整抓到，合併規則可以安全運作。**【我的決定】**
- **只在翻完（達到停止條件）時才合併、保存該卡池**；中途失敗就丟掉該卡池這次抓到的部分，保留原資料，避免留下空洞。
- 錯誤分類（`code != 0` 時看 `desc`）：
  - `gacha_login_expired`、`invalid_ticket`、`invalid_sign`、`invalid_params`、`invalid_time`、`query_failed`：該卡池 token 不能用 → 標記需要重新擷取。
  - `network_busy`：重試（如上）。
  - HTTP 錯誤、逾時、JSON 錯誤：該卡池失敗，保留原資料。
  - 其他未知 `desc`：同 token 不能用處理，並記 warning 帶上 `desc`。
- 進度畫面（`FetchingBanner`）沿用，`poolCount` 改為這次要抓的卡池數；另顯示已抓頁數，讓使用者知道還在進行。文字為「第 {index} / {total} 個卡池，第 {page} 頁，已新增 {count} 筆」。
- **抓取中可以取消** **【使用者決定，2026-12-16】**：進度畫面加「取消」按鈕。取消後這次抓到的全部不存、保留原資料；已存的 token 照樣保留，下次更新不必回遊戲。按下後到進行中的請求或等待結束前（`network_busy` 退避最多 4.8 秒），取消按鈕停用、畫面不變（同階段 4 擷取停止中的做法）。換帳號時原帳號第一輪的結果已在擷取結束時存檔（〈十一〉），之後抓新帳號時取消不影響它。**【我的決定】**
- 5 個卡池依序抓，不並行（每頁只有 5 筆，請求數多，避免被擋）。
- 連線失敗（不是使用者取消造成的，含 TLS 交握失敗）、HTTP 錯誤、逾時、JSON 錯誤都只算該卡池失敗。單一卡池最多翻 2000 頁，超過視為回應異常（JSON 錯誤）。全部卡池都失敗時，依最後一個錯誤顯示網路失敗或「重新擷取後仍無法取得記錄」。**【我的決定】**

## 十一、token 儲存與重用

**【使用者決定】重用**：

- 每個帳號的憑證檔（`<playerId>.cred.json`）改存「`poolId` → 憑證」的對照，每次擷取成功就覆寫該卡池。
- 「更新資料」時：用目前帳號已存的各卡池 token 依序抓取；被判定「token 不能用」的卡池收集起來，抓完其他卡池後，若有需要重新擷取的卡池，就進入等待畫面、只列出那幾個；擷取完再抓那幾個。
- 第一次使用（沒有任何已存 token）或使用者還沒有帳號時，直接進入等待畫面、列出全部 5 個。
- 只有 token 被拒或從沒存過 token 的卡池需要回遊戲重新擷取；HTTP 錯誤、逾時、連線失敗的卡池重新擷取也沒用，只列為該池失敗，不開等待畫面。第一輪送出請求的卡池全部因連線類錯誤失敗、而且沒有任何卡池被拒時（例如整台電腦斷網），即使有從沒存過 token 的卡池也不開擷取，直接顯示網路失敗。**【我的決定，2026-12-16 最終審查】**
- 沒有存到的卡池（例如當時沒切到）視同需要重新擷取。重新擷取的等待畫面照〈九〉第 9 點列出全部、已抓好的先打勾，所以只缺這種卡池時直接按「完成」即可，不必回遊戲；這種卡池沒取得時不算失敗。**【使用者決定，2026-12-16】**
- token 在擷取結束、開始抓取之前就存檔（只覆寫這次取得的卡池）。重新擷取後的 token 仍被拒絕時，該卡池算失敗，不再擷取第二次。**【我的決定】**
- 重新擷取時按「取消」或按「完成」但有失效的卡池沒取得：第一輪抓到的照樣合併存檔、顯示「更新完成」，失效（或第一輪失敗）而沒重新抓到的卡池列在「部分失敗」。第一輪一個都沒抓到時，「取消」照第一次擷取的規則直接關閉。**【使用者決定，2026-12-16】**
- 重新擷取時擷取失敗（啟動失敗、中途中斷）：第一輪抓到的先合併存檔，再照階段 4 的規則顯示擷取失敗的原因。**【我的決定，2026-12-16 最終審查】**
- 重新擷取時換成另一個帳號（〈九〉第 9 點）：原帳號第一輪的結果只存檔、不另外顯示，「更新完成」視窗顯示新帳號的結果；原帳號失效的卡池只記 log。**【我的決定】**

## 十二、移除與隱藏

依據為「只對鳴潮有意義的移除；共用骨架保留、入口隱藏」**【使用者決定】**，並維持與原神、鳴潮版一致的分層與命名 **【使用者決定】**。

**移除**

- WinDivert helper 全套：見〈八〉，加上 `windows/CMakeLists.txt` 的 `capture_helper` 目標與安裝項目、`installer.iss` 的 `ReleaseWinDivertLock` 與相關呼叫、`.gitignore` 的對應行、相關測試。
- Client.log 憑證路徑全套：`client_log_credential.dart`、`client_log_source.dart`、`state/client_log_watch.dart`、`game_dir_locator.dart`、`widgets/game_dir_picker.dart`、`dialogs/game_dir_help_dialog.dart`、`dialogs/manual_credential_dialog.dart`、設定頁的遊戲資料夾區塊、`pref.gameDir`、`repository` 裡與 Client.log 競速、`submitManualCredential` 相關的程式，以及只屬於它們的 ARB 鍵與測試。
- 喚取立繪：`luckdraw_capture_service.dart` 與其 state、`utils/encore_entry_text.dart`。`flutter_inappwebview` 只有喚取立繪在用，一併移除，安裝程式的 WebView2 bootstrapper（`build_release.ps1` 與 `installer.iss` 對應段落）也移除。
- encore.moe 網路用戶端與抓圖管線（`ItemImageFetcher`、`GachaRepository._fetchItemImages`、語言轉換）**改為切斷呼叫、程式先留著**：盤點後發現它和更新、匯入、雲端同步、重抓圖示、統一資料語言都綁在一起，D 時把用戶端換成 sp.csxylic.com 即可沿用管線。A 期間由功能閘門擋下所有觸發點。**【使用者決定，2026-12-15】**
- WuWa Tracker 匯入：`importers/wuwa_tracker_importer.dart`、`assets/platforms/wuwa_tracker.png`。`platform_import.dart` 與平台選擇對話框是「匯入其他平台」的骨架，保留給之後的 exporter 匯入，設定頁入口隱藏。
- Android 的鳴潮專屬部分：`wuwa_game_package.dart`、`log_access_resolver.dart` 中組出 Client.log 來源與選遊戲版本的部分、`android_log_wait_body.dart`、`repository` 的 `_runAndroidWait`／`selectGame`／`switchGameVersion`、`AndroidManifest.xml` 對 `com.kurogame.*` 的 `<queries>`、`LogAccessChannel.kt` 中鳴潮套件與遊戲啟動相關的方法。
- `win32_registry` 只有 `game_dir_locator` 在用，一併移除。
- 移除後孤立的 ARB 鍵，依 inventory 一併刪除（31 個語言檔都要刪）。

**保留、只隱藏入口**

- 圖片與詳情骨架：`item_image_index.dart`（索引與快取檔命名）、`item_image_lookup.dart`、`item_image_save.dart`、`gacha_item_icon.dart`（沒有圖時顯示既有的預設樣式）、`gacha_item_detail_dialog.dart`、`zoomable_image_overlay.dart`（分享預覽也在用）、`lang_catalog_*`、`gacha_language_converter.dart`、`data_language.dart`。依賴 encore 型別的地方，保留最小的型別讓它能編譯，D 時改接 sp.csxylic.com；A 期間這些服務不會被呼叫（不抓圖、不轉換語言、點物品不開詳情）。
- 自我 ADB 骨架：`adb_shell_client.dart`、`flutter_adb_session.dart`、`root_shell.dart`、`wireless_blocker_vendor.dart`、`log_access_platform.dart`、`state/adb_pairing.dart`、`log_access_setup_page.dart`、`log_access_section.dart`、Kotlin 的 `AdbPairingService` 與 `LogAccessChannel` 的通用方法、`flutter_adb` 套件。原本寄放在 `log_access_resolver.dart` 的通用連線與授權輔助函式（`connectWithRetry`、`discoverConnectPorts`、授權指令）搬到通用的位置，讓 resolver 的 Client.log 部分可以刪掉。
- 設定頁：資料語言、物品資料、圖片快取、記錄讀取方式（Android）、匯入其他平台這幾個區塊在 A 期間隱藏 **【使用者決定】**。

## 十三、Android 在 A 期間的行為

A 只保證 Android 版能編譯、能開啟、能瀏覽由雲端同步或匯入取得的資料。A 不重新上架 Google Play。

「更新資料」按鈕保留，按下後用 `AppDialog` 說明目前無法在手機上取得紀錄 **【使用者決定】**。說明要講清楚是技術限制，而不是功能被拿掉，意思如下（確切文字由實作者撰寫，四份主要語言 ARB 都要有）：

> 因為技術限制，Android 版目前無法自動取得破幕紀錄：遊戲在手機上不會留下紀錄頁的網址，紀錄頁的連結也只能使用一次。請在電腦版取得紀錄後，透過雲端同步在手機上查看。

## 十四、log 與脫敏

- Logger 命名沿用既有樹：`gacha.capture`、`gacha.fetcher`、`gacha.merge`、`gacha.storage`、`rust.*`。
- 關鍵節點要有 log：代理套用／還原／殘留清理（帶原設定是否啟用，不帶代理位址以外的資訊）、每個卡池 token 命中（`pool_id`、`sanitizeUid(role_id)`、region、world_id、lang）、每頁抓取（`pool_id`、page、筆數，fine 等級）、每池結果（新增筆數、是否提早停止）、錯誤（`desc`、HTTP 狀態碼）。
- `sanitizeUrl`／`sanitizeLogMessage` 擴充遮蔽 `ticket`、`sign`、`udid`、`user_id`、`role_id`、`access_token`、`Bearer <token>`。Rust 端同步（現有 Rust log 脫敏若只針對鳴潮欄位，一併擴充）。
- 所有 log 訊息用英文。

## 十五、驗收

- 每階段：`fvm dart format lib/ test/`、`fvm flutter analyze`（No issues found!）、`fvm flutter test`（All tests passed!）。
- 新邏輯有單元測試：redirect／HTML 解析、`level` 換算、`upOnly` 保底、合併（〈七〉列的情境）、翻頁停止條件與「中途失敗不保存」、錯誤分類、token 重用與只重擷失效卡池、`should_intercept` 網域比對（含偽冒網域）、代理殘留清理。
- 實機（release 版）：
  1. 第一次擷取：遊戲下拉選單裡有的卡池都取得並正確抓回，筆數與遊戲內紀錄頁一致（含限時劇目、固定劇目的紀錄）。開發者的帳號首演劇目已抽滿、選單裡沒有它，要確認可以按「完成」用其他四個卡池繼續。
  2. 再按一次「更新資料」：token 有效時不需回遊戲；記下 token 實際有效多久，補進調查文件。需要的卡池（含首演規則）都已存有 token 時直接抓完、不開等待畫面；有卡池從沒存過 token（例如選單裡沒有的首演）時，仍開等待畫面、其他卡池先打勾，按「完成」即可（2026-12-16 使用者確認維持此行為，避免使用者漏切新開放的卡池）。
  3. 先把系統代理設成假的 `127.0.0.1:7890`，擷取中強制結束 App：重開後代理回到 `127.0.0.1:7890`、備份檔已刪除，log 有清理紀錄（同原神版 PR #225 的驗證方式）。
  4. 擷取期間用瀏覽器開一般 HTTPS 網站：憑證是原網站的（沒有被解密）。
  5. 換遊戲語言後再擷取：紀錄不重複、不遺失。
- 版面：等待畫面與進度畫面在一般視窗與窄視窗都不溢出。

## 十六、已確認與待驗證事項

已確認 **【使用者決定】**：

- Android 版「更新資料」：保留按鈕，按下後說明技術限制（〈十三〉）。
- 設定頁在 A 期間隱藏：資料語言、物品資料、圖片快取、記錄讀取方式（Android）、匯入其他平台。
- 既有代理：照原神版 PR #225 的備份與還原做法（〈八〉）。
- 限時池的時間軸與歷史表格上，每個五星的「第幾抽出」與對應顏色也改成從上一個 UP 五星起算，與保底進度條一致（〈五〉）。
- 首演劇目抽滿 50 抽後，下拉選單不再顯示它（2026-12-15 實測）。規則：本機首演劇目已有 50 筆時不再要求擷取；否則仍列在等待清單，旁邊註明「抽滿 50 抽後遊戲不再顯示，看不到時請按完成」，讓在使用 App 前就抽滿的玩家知道可以直接按「完成」。
- 雲端同步需要新的 Google OAuth 用戶端（Android 套件名稱改變後舊的不能用），由使用者之後建立；A 的驗收不含雲端同步實機測試。

- 階段 5 實機驗收（2026-12-16，release 版）**已驗證**：〈十五〉實機 1～5 與版面全部通過。首次擷取四池筆數與遊戲一致、首演不在選單時可按「完成」；重用 token 不必回遊戲；失效 token（`gacha_login_expired`）只重擷該池；抓取中取消不存檔、token 保留；強制結束後代理由殘留清理還原；只有抽卡網域拿到 App 的 CA 憑證；換英文後紀錄不重複不遺失；一般與最窄視窗（360×450）的抓取與等待畫面都不溢出。驗收中發現並修正兩個問題：`total_page` 只有第 1 頁可信（原本只抓到前 2 頁），以及頁間等待時取消會顯示「發生錯誤」。最終審查修正（只重擷被拒或沒存過的卡池、斷網直接顯示網路錯誤等）後，以新的 release 版重測：重用 token 更新（含抓到新抽的 10 筆）、模擬斷網（憑證網址指向連不上的位址）直接顯示「網路連線失敗」且沒有開擷取、失效 token 只重擷該池，皆通過。

待驗證（有結果後更新本文件）：

- ~~切換卡池或關閉紀錄視窗後，先前卡池的 token 是否仍有效~~：**已驗證有效**（2026-12-14，5 個 token 切換後與關窗後持續每 60 秒查詢，55 分鐘內全部成功，見調查文件〈實測紀錄〉），「先收集再一起抓」成立。
- token 閒置時的有效期：2026-12-17 實測，前一天中午存下的 4 個 token 約 21 小時後仍全部可用（不必回遊戲擷取）。確切上限與關閉遊戲後的情形仍未知，影響「重用 token」能省下多少次擷取，不影響流程設計（失效時只重擷那幾池）。
- ~~紀錄 `level` 4 是否代表當期限定五星（〈五〉）~~：**已驗證**（2026-12-17），見〈五〉。

## 十七、分階段

每個階段結束都要三項檢查全綠，並各自 commit：

1. **改名與身分識別**（〈四〉）：純機械替換，行為不變，現有測試全綠。
2. **移除**（〈十二〉的移除清單）：先拿掉 Android 與 Client.log 流程、WuWa Tracker、喚取立繪，再拿掉 WinDivert helper（這時電腦版擷取暫時沒有實作，`RustGachaCapture` 先回「不支援」的錯誤）。
3. **卡池與資料格式**（〈五〉〈六〉〈七〉）：卡池換成 5 個、`GachaRecord` 改格式、合併改寫、UP 標籤。
4. **擷取**（〈八〉〈九〉）：Rust 系統代理與 MITM、Dart 擷取流程與等待畫面；紀錄頁 `lang`→語言碼、`role_id`→`playerId` 的對照與憑證解析一起在這裡實作（階段 3 還沒有呼叫端）。階段 2 留下兩個要在這裡一併處理的問題：
   - 暫時的空殼 `RustGachaCapture` 會丟 `UnsupportedError`，畫面顯示籠統的「未預期的錯誤」，而且每次都記 severe。換成正式實作後，啟動代理或 MITM 失敗要有具體的錯誤訊息。
   - `GachaRepository._runMitm` 遇到「擷取結束、沒取得任何卡池、使用者也沒取消」時，會像取消一樣直接清掉進度。新流程要改成顯示更新失敗。
5. **抓取與 token 重用**（〈十〉〈十一〉），以及實機驗收。另外：
   - 擷取到的 `timeoffset` 寫入 `BannerStorage.serverUtcOffset`，並讓紀錄的相對時間（`relativeTime`，歷史表格的「幾小時前」；時間軸只顯示日期，沒有相對時間）依伺服器時差換算。現在是直接用電腦的「現在」減伺服器牆上時間，玩家與伺服器不同時區時會差好幾小時（例如台灣玩家玩 UTC-5 的伺服器，剛抽的會顯示成 13 小時前）。

## 十八、留給實作者

- hudsucker 在 HTTP/2 下請求與回應的對應方式、`should_intercept_*` 的確切掛點。
- `CaptureSession` 新介面、`WaitingForCapture` 新欄位的具體形狀。
- `PityRule` 表達「只算 UP」的確切寫法。
- 依賴 encore 型別的保留骨架，怎麼用最少的改動維持編譯。
- 英文與日文卡池名稱：能從遊戲英文／日文介面或官方素材確認的就用官方名稱。
