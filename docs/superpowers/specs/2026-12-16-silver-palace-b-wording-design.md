# 子專案 B：文件與用詞清理 設計文件

> 母規格：[`2026-12-14-silver-palace-windows-port-design.md`](2026-12-14-silver-palace-windows-port-design.md)。整體順序 **A 電腦版能用 → B 文件與用詞清理 → D 圖示與詳情改接 sp.csxylic.com → C Android 擷取**。A 已全部合併（master `3a32e49`）。本文件只涵蓋 B。

## 一、目的

本專案由《鳴潮》喚取分析器複製而來。A 只改了程式運作必需的字串，App 畫面、README、文件、程式註解、圖示與商店素材仍大量使用鳴潮的用語與素材（例如側欄的「喚取」「喚取綜合」、英文的 "Convene"、"Resonator"）。B 要把這些全部換成《白銀之城》的用語與素材，讓使用者與後續維護者看到的一律是白銀之城的版本。使用者原話：「整個專案非白銀之城的文件和用詞（包括但不限於）都要改」。

## 二、目標、非目標、反目標

**目標**

- 31 份 ARB 的遊戲用語換成白銀之城的官方用語（第五節），A 留下的暫定卡池名稱改成官方名稱。
- 繁中的名詞「記錄」改成「紀錄」（第六節）。
- 程式註解、dartdoc、測試描述裡的鳴潮用語換掉（第七節）。
- App 圖示換成使用者提供的新圖，啟動畫面與商店宣傳圖的文字換成白銀之城（第八節）。
- README × 4、`docs/`、CLAUDE.md／AGENTS.md、發版說明 skill 改寫（第九～十一節）。
- 新增一個測試，鎖住 ARB 不再出現鳴潮用語（第六節）。

**非目標（留給其他子專案）**

- **D**：物品圖示、物品詳情、物品類型的資料來源。程式內部與 encore 綁定的識別名稱（`kItemKindWeapon`、`kind:weapon`、`weaponTypeName`、`kItemKindItem`、Luckdraw 立繪等）及其註解都不改，D 換資料來源時一起重做。README 截圖也等 D 完成、有物品圖示之後再重截；README 功能列表裡物品圖示、物品詳情、資料語言轉換的說明同樣等 D 再改。
- **C**：所有 Android 擷取相關內容維持原樣，C 完成前仍會出現鳴潮字樣：
  - README 的 Android 段落（原理說明、無線偵錯等）。
  - ARB 的 Android 設定流程說明（`setupWhyBody`、`setupWhatBody` 等提到讀取鳴潮 log 的字串）。
  - `docs/Android移植筆記.md` 整份。
  - `tool/capture_store_screenshots.py`、`docs/images/play-store/screenshots/`。
  - `lib/services/android/` 底下的註解（例如 `root_shell.dart`）。
  - `docs/privacy-policy.md` 裡只講 Android 讀 log 的段落。
- 不新增或移除任何功能，不改任何行為。

**反目標**

- 把合法的鳴潮字樣也改掉。下列必須保留：
  - 姊妹作清單：`kGameVersions` 的鳴潮一筆、`gameNameWuwa`、`SisterAppsChannel.kt` 與 `AndroidManifest.xml` 的 `tw.reh.wuwa.gacha`、`.github/release-footer.md` 的鳴潮版連結、對應測試。
  - 文件裡說明「本專案從鳴潮版複製而來」或引用鳴潮版 PR 的歷史敘述（例如母規格、A 的 plans、`docs/白銀之城抽卡紀錄調查.md` 的比較段落）。
- 在 ARB 說明或術語表註明「未經官方確認」。使用者明確說不用註明。
- 把使用者的 UID、email 等個人資料寫進文件、截圖、測試資料。

## 三、做法比較

1. **一個計畫、一條分支，依範圍分批 commit**（採用，**【使用者決定】**）
   - 依序：ARB 與掃殘留測試 → 程式註解與測試描述 → 圖示與素材 → README × 4 → docs 與 CLAUDE.md／AGENTS.md → 發版說明 skill → 刪除鳴潮時期 specs／plans。
   - 改動彼此沒有依賴，一次審查、一次合併最省事。分支大，但都是文字，審查可以照 commit 分段看。
2. **拆成 B1（App 內文字）與 B2（文件）兩個計畫**（不採用）
   - README 與術語表要引用 B1 定案的用詞，B2 得等 B1 合併後才能開始，沒有平行的好處，還多一輪計畫、審查、合併。

掃殘留測試一併加入（**【使用者決定】**）：31 種語言很容易漏，把 CLAUDE.md「用寬鬆 grep 掃殘留」的規則變成自動檢查。

## 四、官方用語來源

- 遊戲紀錄頁的 `gacha.js`（公開）：`https://pd-release-asia-gacha.silverpalacegame.com/static/gacha/gacha.js`，內含 12 種語言的字典（`c_zh`、`c_zhtw`、`c_en`、`c_ja`、`c_ko`、`c_id`、`c_th`、`c_de`、`c_fr`、`c_es`、`c_pt`、`c_ru`）。
- sp.csxylic.com 的物品資料 `typeName`：角色／動機在 12 種語言的名稱。
- 使用者在遊戲內切換 10 種語言的卡池下拉選單截圖（卡池名稱）。
- 官方網站韓文公告（首演卡池的韓文名稱，公告 id 180）。

紀錄清單 API 會忽略 `lang` 參數，語言綁在擷取當時的 token 上，所以 App 內的卡池名稱、類型名稱一律由 ARB 提供，不依 API 回傳。

## 五、術語對照

### 5.1 語言分組

App 有 31 份 ARB：af ar ca cs da de el en es fi fr he hu it ja ko nl no pl pt pt_BR ro ru sr sv th tr uk vi zh zh_Hans。

- **主要 4 種**：zh（繁中，範本）、zh_Hans、en、ja。
- **遊戲有支援的其他 7 種**：ko、de、fr、es、pt、pt_BR、ru、th（pt 與 pt_BR 都用遊戲的葡文，共 8 份檔）。用該語言的官方用語。
- **遊戲不支援的 19 種**：af ar ca cs da el fi he hu it nl no pl ro sr sv tr uk vi。句子維持該語言，遊戲用語嵌入英文官方用語（例如 "Revelation"、"Character"、"Motive"、"Limited-Time Repertoire"）。**【使用者決定】**，比照鳴潮版的做法。
- 印尼文 App 沒有，不處理。

非主要語言的句子由實作者直接改寫（**【使用者決定】**），不留英文整句。

A 新增的字串在 27 份非主要 ARB 裡仍是英文原句（母規格當時寫「等 Crowdin 建好再補」，但 Crowdin 專案尚未建立），B 一併翻譯（**【使用者決定】**）。判斷方式：非主要 ARB 中值與 `app_en.arb` 完全相同、且不是專有名詞或第 5.4 節規定用英文的卡池名稱的鍵。已知包括 `progressOpenGameHint`、`progressCapturePremiereNote`、`progressPoolStatus`、`progressRetentionGapHint`、`errorCaptureCertInstall`、`errorCaptureProxy`、`errorCaptureStart`，實作者以實際比對結果為準。例外：`androidUpdateUnavailableTitle`、`androidUpdateUnavailableBody` 是 Android 暫時無法更新的說明，C 會改掉，維持英文。

### 5.2 抽卡相關用語

| 語言 | 抽卡（取代「喚取／Convene」） | 紀錄頁標題 | 時間欄 | 類型欄 |
|---|---|---|---|---|
| zh | 破幕 | 破幕紀錄 | 破幕時間 | 類型 |
| zh_Hans | 破幕 | 破幕记录 | 破幕时间 | 类型 |
| en | Revelation | Revelation Records | Revelation Time | Type |
| ja | 撃幕 | 撃幕履歴 | 撃幕時刻 | タイプ |
| ko | 개막 | 개막 기록 | 개막 시간 | 유형 |
| de | Enthüllung | Enthüllungsprotokoll | Enthüllungsdatum | Typ |
| fr | révélation | Historique des révélations | Heure de révélation | Type |
| es | Revelación | Registros de Revelaciones | Hora de Revelación | Tipo |
| pt／pt_BR | Revelação | Histórico de Revelações | Hora da Revelação | Tipo |
| ru | откровение | История откровений | Время откровения | Тип |
| th | เปิดม่านความจริง | ประวัติเปิดม่านความจริง | เวลาที่เปิดม่านความจริง | ประเภท |
| 其他 19 種 | Revelation | Revelation Records | Revelation Time | （該語言的「類型」） |

- 以上取自 `gacha.js`。韓文標題在原始檔有 `$$` 前綴的筆誤，不照抄。
- 「沒有紀錄」類的訊息可參考 `gacha.js` 的 `no_data`（例如繁中「沒有破幕數據」、英文 "No Revelation records found."），但句子以 App 原本的語意為準，不必逐字照搬。
- 依各語言的文法變化（大小寫、單複數、格位）調整，例如德文複合詞、俄文變格。
- A 的暫定標題要修正：ja「撃幕記録」→「撃幕履歴」。

### 5.3 物品類型

| 語言 | 角色（取代「共鳴者／Resonator」） | 動機（取代「武器／Weapon」） |
|---|---|---|
| zh | 角色 | 動機 |
| zh_Hans | 角色 | 动机 |
| en | Character | Motive |
| ja | キャラクター | モーティヴ |
| ko | 캐릭터 | 동기 |
| de | Charaktere | Motiv |
| fr | Personnage | Mobiles |
| es | Personaje | Motivo |
| pt／pt_BR | Personagem | Motivo |
| ru | Персонаж | Мотив |
| th | ตัวละคร | แรงจูงใจ |
| 其他 19 種 | Character | Motive |

- 取自 sp.csxylic.com 的 `typeName`。德文 "Charaktere"、法文 "Mobiles" 是官方用的複數形，單筆標籤（`kindCharacter`、`kindWeapon`）照官方原樣使用；句子裡依文法調整。
- 只改 ARB 的**值**，鍵名 `kindWeapon` 不改。**【我的決定】** 理由見第二節非目標的 D 部分。
- `kindItem`（道具）在白銀之城的紀錄裡不會出現（紀錄只有角色與動機兩類），值維持原樣，D 重做類型時再決定去留。**【我的決定】**

### 5.4 卡池名稱

全名與 `Short` 兩組鍵都要改，`Short` 與全名相同（沿用 A 的做法）。

| 語言 | 2001 限時劇目 | 3001 限時獨白 | 1001 固定劇目 | 1002 固定獨白 | 4001 首演 |
|---|---|---|---|---|---|
| zh | 限時劇目 | 限時獨白 | 固定劇目 | 固定獨白 | 首演劇目 |
| zh_Hans | 限时剧目 | 限时独白 | 固定剧目 | 固定独白 | 首演剧目 |
| en | Limited-Time Repertoire | Limited-Time Monologue | Standard Repertoire | Standard Monologue | Debut Performance |
| ja | 期間限定演目 | 期間限定モノローグ | 常設演目 | 常設モノローグ | Debut Performance |
| ko | 기간 한정 공연 | 기간 한정 독백 | 상설 공연 | 상설 독백 | 데뷔 공연 |
| de | Zeitlich begrenztes Repertoire | Zeitlich begrenzter Monolog | Standard-Repertoire | Standard-Monolog | Debut Performance |
| fr | Répertoire à durée limitée | Monologue à durée limitée | Répertoire standard | Monologue standard | Debut Performance |
| es | Repertorio de tiempo limitado | Monólogo de tiempo limitado | Repertorio estándar | Monólogo estándar | Debut Performance |
| pt／pt_BR | Repertório por Tempo Limitado | Monólogo por Tempo Limitado | Repertório Padrão | Monólogo Padrão | Debut Performance |
| ru | Временный репертуар | Временный монолог | Стандартный репертуар | Стандартный монолог | Debut Performance |
| th | บทละครจำกัดเวลา | บทเดี่ยวจำกัดเวลา | บทละครถาวร | บทเดี่ยวถาวร | Debut Performance |
| 其他 19 種 | Limited-Time Repertoire | Limited-Time Monologue | Standard Repertoire | Standard Monologue | Debut Performance |

- 前四池取自使用者的遊戲截圖，與 `gacha.js` 的 `pool_type_name` 一致。
- 首演：繁中取自遊戲內、韓文取自官方公告、簡中由繁中轉換、英文採社群一致的寫法；其他語言查不到官方名稱，用英文。**不加任何「未經確認」的註記。**【使用者決定】
- 遊戲沒有的語言一律用英文名稱，不自行翻譯（比照 A 的做法）。
- 同步 `test/` 裡斷言卡池名稱的期望值。

### 5.5 名稱維持不變

- `appName`、`gameNameSilverPalace`：主要 4 種維持 A 的名稱（繁中「白銀之城破幕卡池分析」、簡中「白银之城破幕卡池分析」、英文 "Silver Palace Revelation Gacha Analyzer"、日文「白銀の城撃幕分析ツール」）。其他 27 種維持英文名稱，不另譯。**【我的決定】**
- 日文的遊戲名一律「白銀の城」，與 App 日文名稱一致。

## 六、App 字串（ARB）

### 6.1 要改的範圍

所有 31 份 ARB 中，值或 `@key.description` 含鳴潮用語的鍵都要改。已知的包括（實作者要以第 6.3 節的掃描結果為準，不只改這份清單）：

- 側欄與頁面：`navSectionGacha`（「喚取」→「破幕」）、`pageOverviewGachaSection`（「喚取綜合」→「破幕綜合」）。
- 表格與篩選：`tableTime`（「喚取時間」→「破幕時間」）、`kindCharacter`、`kindWeapon`。
- 訊息：`emptyNoGachaRecords`、`errorNoRecords`、`confirmClearActiveBody`、`confirmClearAllBody`、`cloudSyncIntro`。
- 設定頁：`settingsDataLanguageDesc`、`settingsRefetchItemImagesEmpty`、`confirmRefetchItemImagesBody`（提到共鳴者圖示）、`settingsRefreshItemDataEmpty`。
- 卡池名稱：第 5.4 節的 10 個鍵。
- 不改：Android 設定流程字串（`setupWhyBody`、`setupWhatBody` 等，留給 C）、`gameNameWuwa`、`gameNameGenshin`。

改完後跑 `fvm flutter gen-l10n` 重新產生 `lib/l10n/generated/`。

### 6.2 記錄 → 紀錄

繁中的名詞「記錄」一律改成「紀錄」（**【使用者決定】**）。依母規格已採用的約定「名詞用紀錄、動詞用記錄」，當動詞用的「記錄」（例如「記錄下來」「記錄 log」）維持原樣。**【我的決定】**

範圍：`app_zh.arb`、`README_ZH-HANT.md`、`docs/` 底下的繁中文件、程式註解與 dartdoc、測試描述。日文的「記録」是日文正字，不動；簡中「记录」不動。

### 6.3 掃殘留測試

新增 `test/l10n/arb_terms_test.dart`：

- 讀取 `lib/l10n/` 底下所有 `app_*.arb`，逐一檢查每個鍵的值與 `@key.description`。
- 禁用詞清單：
  - 通用：鳴潮、鸣潮、喚取、唤取、Wuthering、WuWa、Convene、Resonator、共鳴者、共鸣者、集音。
  - 各語言版的鳴潮用語：實作者在改動前，先從目前的 31 份 ARB 收集 `navSectionGacha`、`tableTime`、`kindCharacter`、`kindWeapon` 等鍵的現有翻譯，把鳴潮特有的詞（例如德文 "Zusammenrufen"、法文 "Convier"、泰文「การอัญเชิญ」、日文「共鳴者」）加入清單。只收鳴潮特有的詞，不收「Weapon」「武器」這類一般詞，以免誤判。
  - `app_zh.arb` 另禁「記錄」。若有當動詞用的合法字串，用白名單列出鍵名。
- 白名單：`gameNameWuwa` 與第 6.1 節列出留給 C 的 Android 設定流程鍵。白名單上的鍵每一個都要有註解說明原因（例如「留給子專案 C」），C 完成時要從白名單移除。
- 比對不分大小寫。測試失敗訊息要列出檔名、鍵名與命中的詞。

## 七、程式註解、dartdoc 與測試描述

- `lib/` 與 `test/` 裡提到「喚取」「鳴潮」等用語的註解、dartdoc、測試描述與測試資料，改成白銀之城的用語（「喚取紀錄」→「破幕紀錄」等）。已知的位置包括 `accounts_bundle.dart`、`app_shell.dart`、`overview_page.dart`、`gacha_filter.dart`、`gacha_row.dart`、`gacha_stats.dart`、`gacha_storage.dart`、`play_review.dart`、`record_merge.dart`、`gacha_repository.dart`、`review_prompt.dart`、`update_error.dart`、`update_progress.dart`、`windows_update.dart`、`account_management.dart`、`banner_top_rarity_bars.dart`、`search_filter_bar.dart`、`sortable_table.dart`、`accounts_picker_dialog.dart`、`share_card.dart`、`update_progress_dialog.dart`、`rank_palette.dart`、`item_type_pie.dart`。
- 描述遊戲事實的註解要改成白銀之城的事實，不是只換詞。例如：
  - `accounts_import.dart:43`「沒有 app 的舊格式只會來自鳴潮舊版」：白銀之城沒有舊版匯出檔，改寫成正確的說明。只改註解，不改行為。
  - `share_card.dart:507`、`rank_palette.dart`、`item_type_pie.dart` 等描述鳴潮卡池結構或稀有度的註解，對照白銀之城的實際情況改寫；查不到事實時，改成不提遊戲的中性說明。
- 不改：第二節列給 D 的 encore／物品資料相關檔案（`item_image_fetcher.dart`、`item_image_index.dart`、`item_type_kind.dart`、`gacha_item_icon.dart`、`gacha_item_detail_dialog.dart` 裡與物品資料來源有關的註解），以及給 C 的 `lib/services/android/`。
- 測試裡的英文期望值（例如 `'Resonator'`、`'Weapon'`）隨 ARB 改動同步更新。

## 八、圖示與圖片素材

### 8.1 App 圖示

使用者提供的新圖示：`C:\Users\p2902\.t3\userdata\attachments\e3ac8c0e-e33f-4393-8918-ac7ae8f4c9b7-74f30b32-2ad9-40ae-a8a0-7042438cdb34.jpg`（2000×2000 JPEG，深藍底，四角是圓角外的白色）。

1. 把四角的白色填成圖示的深藍底色（取樣約 `#10182B`，實作者從邊緣取平均值），縮成 1024×1024 PNG，覆蓋 `tool/app_icon_source.png`。結果必須是滿版正方形，沒有圓角、沒有透明。
2. 執行 `fvm dart run tool/generate_app_icons.dart`，產生 `assets/icons/`、`windows/runner/resources/app_icon.ico`、Android mipmap（含自適應前景層）、`assets/splash/icon.png`、`docs/images/play-store/icon-512.png`。
3. `android/app/src/main/res/values/ic_launcher_background.xml` 的顏色改成新的邊緣平均色，註解同步。
4. `assets/game_versions/silver_palace.png`（姊妹作清單用）不由工具產生，從新圖示產生同尺寸的檔案取代（尺寸照現有檔）。
5. 產出後實作者要目視檢查：Windows 圖示在 16×16 時仍可辨識；Android 自適應圖示被裁成圓形時主體沒有被切掉。發現問題就停下來回報，不要自行修改圖案。

### 8.2 啟動畫面

`tool/generate_splash_branding.py` 的 `LINES` 改成兩行：「Silver Palace」、「Revelation Gacha Analyzer」（**【使用者決定】**，字型與大小沿用）。重新產生 `assets/splash/branding.png`、`branding_dark.png`，再執行 `fvm dart run flutter_native_splash:create`。

### 8.3 商店宣傳圖

`tool/generate_feature_graphic.py` 的 `VARIANTS` 改成（**【使用者決定】**，字型沿用）：

| 語言 | 名稱 | 遊戲名 | 標語 |
|---|---|---|---|
| zh-TW | 破幕卡池分析 | for 白銀之城 | 破幕紀錄統計・保底進度・5★ 時間軸 |
| zh-CN | 破幕卡池分析 | for 白银之城 | 破幕记录统计・保底进度・5★ 时间轴 |
| en | Revelation Analyzer | for Silver Palace | Revelation stats · Pity tracking · 5★ timeline |
| ja | 撃幕分析 | for 白銀の城 | 撃幕履歴の統計・天井の進捗・★5 タイムライン |

先跑圖示工具，再執行 `python tool/generate_feature_graphic.py` 重新產生 `docs/images/play-store/feature-graphic-*.png`。腳本說明裡提到的 `private/play-store/listing.md` 不在 repo 內，不處理。

## 九、README × 4

`README.md`、`README_ZH-HANT.md`、`README_ZH-HANS.md`、`README_JA-JP.md` 四份同步改：

- **標題與最上方圖片**：標題改成「白銀之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer」（與 `pubspec.yaml` 的 description 一致），圖片換成新的商店宣傳圖，alt 文字跟著改。
- **Crowdin 徽章**：改指向 `silver-palace-revelation-gacha-analyzer` 專案，與 `.github/release-footer.md` 一致。**【我的決定】**
- **電腦版原理說明與防毒說明**：鳴潮版描述的是 WinDivert 攔截與 UAC，白銀之城已改成「系統代理＋本機根憑證、只解密 `*-gacha.silverpalacegame.com`」（母規格第八、九節）。依目前程式的實際行為改寫，包括要不要 UAC、憑證確認視窗、在遊戲內要開哪個頁面、何時還原代理。不得提 WinDivert。
- **下載連結**：
  - Google Play 按鈕改連 `tw.reh.silverpalace.gacha`，Google Play 商標聲明保留。上架前會是 404，使用者已接受。**【使用者決定】**
  - Windows 下載按鈕改連本專案的 releases：`https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/releases/latest`。**【我的決定】**
- **「也有支援其他遊戲的版本」**：加入鳴潮版（`https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer`），與原神版並列。**【我的決定】**
- **使用步驟與功能列表**：遊戲名、頁面名稱、卡池清單與卡池數（5 種）、電腦版取得紀錄的方式改成白銀之城。CLAUDE.md 提醒的卡池數衍生寫法都要掃。
- **與 D 有關的功能說明不動**：物品圖示（encore.moe）、物品詳情與立繪、資料語言轉換這幾行維持原樣，D 完成後再一起更新。專案還沒公開發布，不做之後會重做的過渡修改。**【使用者決定】** 伺服器支援那一行也不動。
- **「支援匯入的第三方平台」整段刪除**：WuWa Tracker 匯入器在 A 已移除，設定頁在沒有匯入器時不顯示該按鈕。**【我的決定】**
- **截圖段落的 Windows 部分刪除**，並刪除 `docs/images/{en,ja-JP,zh-Hans,zh-Hant}/windows/` 的圖檔。D 完成後再重截。**【使用者決定】** Android 手機與平板的截圖連的是 `docs/images/play-store/screenshots/`，屬於 C，連同段落標題保留不動。**【我的決定】**
- **開發說明**：`git clone` 網址改成本專案。Android OAuth 用戶端的套件名稱 `tw.reh.wuwa.gacha` 改成 `tw.reh.silverpalace.gacha`（事實修正）。**【我的決定】**
- **Android 段落不動**，留給 C。**【使用者決定】**
- 參考資料、致謝等其他段落裡的鳴潮網站或工具，與白銀之城無關的刪除；說明本專案源自鳴潮版的敘述可以保留。

## 十、docs

| 檔案 | 處理 |
|---|---|
| `docs/鳴潮相關資料.md` | 刪除。白銀之城的對應文件是 `docs/白銀之城抽卡紀錄調查.md`。 |
| `docs/術語表.md` | 整份改寫成白銀之城術語表：第五節的對照表（11 種遊戲語言＋其他語言規則），以及來源說明。 |
| `docs/privacy-policy.md` | 遊戲名、用語改成白銀之城；電腦版擷取方式改成系統代理＋本機根憑證的實際行為。只講 Android 讀 log 的段落留給 C。 |
| `docs/release.md` | 只改名稱、路徑、網址。 |
| `docs/白銀之城抽卡紀錄調查.md` | 保留。只套用第 6.2 節的「記錄 → 紀錄」，與鳴潮比較的段落不動。 |
| `docs/Android移植筆記.md` | 不動，留給 C。 |
| `docs/superpowers/specs/`、`plans/` | 刪除鳴潮時期的所有檔案，只留檔名含 `silver-palace` 的 6 份與本文件。舊檔仍在 git 歷史裡。**【使用者決定】** |

## 十一、其他檔案

- **CLAUDE.md、AGENTS.md**（兩份內容同步）：
  - 卡池規則裡的 `docs/鳴潮相關資料.md` 改成 `docs/白銀之城抽卡紀錄調查.md`。
  - 「完整改動面前例」原本指向已刪除的 reverb-convene spec，改指向 `docs/superpowers/plans/2026-12-15-silver-palace-a3-pools-and-records.md`。
  - 卡池數衍生寫法的範例（「10 個卡池」「10 種類の集音」等）改成白銀之城 5 個卡池的寫法。
  - 其他提到鳴潮的地方一併檢查。
- **`.claude/skills/writing-release-notes/SKILL.md`**：產品名稱、遊戲名、用語、Play 套件名稱改成白銀之城。
- **`tool/generate_feature_graphic.py`、`tool/generate_splash_branding.py`**：見第八節。
- **`pubspec.yaml` 的 description**：A 已改好，確認一致即可。

## 十二、驗收

1. `fvm dart format lib/ test/` 無變動；`fvm flutter analyze` 輸出 `No issues found!`；`fvm flutter test` 輸出 `All tests passed!`（含新的掃殘留測試）。
2. 寬鬆掃描殘留：`git grep -n -i -E "鳴潮|鸣潮|喚取|唤取|wuthering|wuwa|convene|resonator|共鳴者|集音"`，剩下的每一筆都屬於第二節列的合法保留、D 或 C 範圍。實作者把剩餘清單與分類附在最終報告。
3. 繁中「記錄」掃描：剩下的每一筆都是動詞用法，或屬於 D／C 範圍。
4. 卡池數掃描：README × 4、docs、CLAUDE.md／AGENTS.md 沒有殘留 10 池等鳴潮的卡池數寫法。
5. 實機目視（Windows release 或 debug 版）：側欄、總覽、紀錄表格、篩選、設定頁在繁中、英文、日文三種語言下沒有鳴潮用語；App 圖示、工作列圖示、標題列圖示是新圖。啟動 App 與切換語言由 Claude 操作前要先問使用者（不得未經同意移動滑鼠或送出按鍵）。
6. 產生的圖檔目視檢查：新圖示各尺寸、啟動畫面兩張、商店宣傳圖四張。

## 十三、留給實作者

- 各語言句子的實際改寫：依第五節的用語與 5.1 的規則直接改，語氣與句型沿用原句。
- 第 6.3 節禁用詞清單中「各語言版的鳴潮用語」的收集。
- README 電腦版原理說明的確切文字：以目前程式的實際行為為準，不確定的地方讀程式確認，不要照鳴潮版的描述猜。
- commit 分批方式與順序（第三節為建議順序）。
