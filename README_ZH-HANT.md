![破幕卡池分析 for 白銀之城](docs/images/play-store/feature-graphic-zh-TW.png)

# 白銀之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer

[English](README.md) | 繁體中文 | [简体中文](README_ZH-HANS.md) | [日本語](README_JA-JP.md)

[![Crowdin](https://badges.crowdin.net/silver-palace-revelation-gacha-analyzer/localized.svg)](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)

一套用來分析《白銀之城》破幕歷史紀錄的軟體，支援 Windows 與 Android，一開啟各種數據清清楚楚，不用再手動計算啦！

Windows 版的原理是按下「更新資料」後，會在本機啟動一個只跑在您電腦上的擷取程式，並暫時把 Windows 的系統代理指向它。第一次使用時會產生一張只存在您電腦上的根憑證，安裝到目前使用者的憑證存放區（Windows 會跳出確認視窗，請按「是」），不需要系統管理員權限。擷取程式只解密白銀之城抽卡網域（`*-gacha.silverpalacegame.com`）的連線，從遊戲開啟破幕紀錄時送出的請求中取出查詢破幕紀錄所需的參數，這些參數會用於官方破幕紀錄的 API；其他連線原樣轉送、不解密。所以要在按下更新後再到遊戲內開啟破幕紀錄才能擷取到。全部卡池都擷取到、按下「完成，開始抓取」或取消後，會立即停止擷取並還原系統代理。

Android 版的原理是按下「更新資料」後，App 會在手機上啟動一個本機轉送代理，並透過 root 或系統內建的「無線偵錯」暫時把手機的系統代理指向它。這個代理只擋下白銀之城抽卡網域（`*-gacha.silverpalacegame.com`）的連線，其他連線原樣轉送、不解密。連線被擋下後，遊戲會顯示「網頁無法使用」的錯誤頁，上面帶著查詢破幕紀錄用的網址；App 只讀取遊戲畫面上的這個網址，不改動它，直接用來取得查詢參數。擷取結束後會立即還原系統代理並中斷連線，如果無線偵錯是本 App 打開的，也會一併關閉。

第一次按下「更新資料」會加載您完整的破幕紀錄，這可能需要一些時間，完成後會將資料存放在您的裝置內，這樣下次開啟軟體就不用再花時間等待資料加載。之後想取得新資料按一下「更新資料」即可，軟體會記住先前取得的查詢參數，能用就直接用、不用每次重新取得；如果查詢參數過期，軟體會請您再到遊戲開一次破幕紀錄以重新取得。

請放心：本軟體不會竄改任何遊戲檔案，也不會讀取或竄改遊戲記憶體，不影響遊戲本身的運作。Windows 版只會在擷取期間解密白銀之城抽卡網域的連線以取得查詢參數（其餘所有流量原樣轉送、不解密）；Android 版只會擋下白銀之城抽卡網域的連線、讀取遊戲錯誤頁上的網址，不解密任何連線。所以不會有被封鎖帳號的風險。如果有被封號，請思考您是不是其他原因被封鎖，不要怪罪我們。

## 多國語言

請協助我們將軟體翻譯成各國語言！

<https://crowdin.com/project/silver-palace-revelation-gacha-analyzer>

## 下載軟體

<a href="https://play.google.com/store/apps/details?id=tw.reh.silverpalace.gacha"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/zh-tw_badge_web_generic.png" alt="立即下載 Google Play" height="80"></a> <a href="https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/releases/latest"><img src="docs/images/zh-Hant/download-windows.svg" alt="立即下載 Windows 版" height="80"></a>

Windows 版在安裝或執行時有可能會被防毒軟體阻擋。原因是本軟體會自行產生並安裝一張本機根憑證，並在按下更新時暫時更改系統代理、解密白銀之城抽卡網域的 HTTPS 連線──這類行為（安裝根憑證、更改系統代理、解密 HTTPS 連線）與惡意程式相似，特別容易被防毒誤判。但本軟體只解密白銀之城抽卡網域、擷取結束就還原代理、憑證只留在您的電腦，且為開源可自行檢視原始碼。如果無法正常執行，請嘗試關閉防毒軟體後再執行看看，本軟體保證無毒。

<sub>Google Play 和 Google Play 標誌是 Google LLC 的商標。</sub>

### 也有支援其他遊戲的版本

- 鳴潮：<https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer>
- 原神：<https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer>
- 未來可能新增支援更多遊戲...

## 使用方式

### Windows

1. 啟動白銀之城，先別開啟破幕紀錄。
2. 開啟本軟體並按下「更新資料」，軟體會啟動本機擷取程式並暫時更改系統代理（第一次使用時 Windows 會跳出安裝根憑證的確認視窗，請按「是」）。
3. 切回遊戲開啟破幕紀錄，把「破幕類型」下拉選單的每個選項都切換一次；軟體畫面會勾選已擷取到的卡池。
4. 全部卡池都勾選後，軟體會自動停止擷取、還原系統代理並開始抓取資料；有卡池在遊戲裡看不到時（例如首演劇目抽滿 50 抽後遊戲就不再顯示），按下「完成，開始抓取」。之後想再更新只要重複步驟 2，先前取得且仍有效的查詢參數會直接沿用。

### Android

1. 第一次按下「更新資料」時，有 root 的裝置會直接使用 root；其他裝置 App 會引導您設定系統內建的「無線偵錯」，依畫面指示配對一次（需要 Android 11 以上、連上 Wi‑Fi、允許通知），之後 App 會自己開關無線偵錯（少數裝置不允許 App 取得這項權限，會請您自己開關）。需要 Android 8 以上；Android 10 以下的裝置必須有 root。第一次使用時 App 也會請您開啟「遊戲內提示」，擷取時會在遊戲畫面上顯示「已取得」等提示；略過的話就以手機震動判斷。
2. 按下「更新資料」後切到遊戲開啟破幕紀錄，依序切換「破幕類型」下拉選單的每個卡池。遊戲裡會顯示「網頁無法使用」，這是正常的。切到每個卡池後，看到「已取得」的提示或手機震動一下，再切下一個。
3. 全部卡池都取得後，回到 App 就會自動開始抓取資料。有卡池在遊戲裡看不到時（例如首演劇目抽滿 50 抽後遊戲就不再顯示），回到 App 按「完成，開始抓取」。

## 功能與特色

- 支援 Windows 與 Android
- 自動取得查詢參數，不需手動貼網址：Windows 版透過系統代理與本機根憑證，只解密白銀之城抽卡網域的連線；Android 版透過 root 或無線偵錯暫時設定系統代理，只擋下白銀之城抽卡網域的連線、讀取遊戲錯誤頁上的網址
- 支援國際服 （暫不支援中國服）
- 涵蓋所有卡池：限時劇目、限時獨白、固定劇目、固定獨白、首演劇目
- 多帳號（UID）管理：自訂別名、拖曳排序、一鍵切換
- 自動合併新舊資料，不覆蓋過去紀錄，不會因為官方歷史紀錄過時而消失
- 總抽數及 5★ / 4★ / 3★ 件數與占比統計
- 5★ 與 4★ 雙保底進度條，並顯示距離保底剩餘抽數
- 5★ / 4★ 平均出貨抽數統計（各卡池與整體）
- 各卡池 5★ 時間軸
- 限時卡池的 UP 統計：保底進度從上一個 UP 起算，另外顯示距上一個 5★（含歪）的抽數與 UP 平均出貨抽數；稀有度分布另列 UP 與非 UP 的件數及占比（只計限時卡池），各卡池頁、綜合數據頁與分享圖皆會顯示
- 5★ 一覽：橫向陳列抽到過的所有不重複 5★，每個附累計次數徽章、可點開詳情；各卡池頁、綜合數據頁與分享圖皆會顯示
- 各卡池最高稀有度件數比較長條圖
- 稀有度分布圓餅圖
- 類型分布圓餅圖
- 歷史紀錄表格：多欄排序、關鍵字搜尋（依名稱）、稀有度與物品類型篩選、分頁
- 自動補上物品圖示（來源：[sp.csxylic.com](https://sp.csxylic.com/)，非官方粉絲站）：角色與動機皆有圖示，表格、時間軸與 5★ 一覽皆顯示對應圖示
- 點擊物品開啟詳情：角色顯示稱號、屬性、身份、定位、介紹與各套時裝的立繪；動機顯示適用身份、主屬性、故事，以及初始與心謎揭示的圖；圖片可複製或另存（Android 版也能直接分享），並可一鍵前往白銀之城 Wiki 查看
- 一鍵生成分享圖（可選深色 / 淺色主題、UID 全顯或只留前三碼遮罩），可複製到剪貼簿或另存為 PNG 檔，Android 版也能直接透過系統分享
- 帳號資料匯出 / 匯入 JSON
- 雲端同步：連結您自己的 Google 帳號後，破幕紀錄自動備份到您的 Google 雲端硬碟，並在多台裝置間雙向同步；刪除帳號時可勾選一併從雲端移除
- 深色 / 淺色主題切換
- 多國語言（[協助翻譯](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)）
- 可在設定開啟介面 UID 遮罩（只顯示前三碼），保護隱私
- 啟動時自動檢查新版本，也可在設定頁手動觸發（Android 版透過 Google Play 更新）
- 所有資料預設留在本機、不上傳；雲端同步為選擇性功能，啟用後也只會備份到您自己的 Google 雲端硬碟
- Android 版會顯示 AdMob 原生廣告（需要同意的地區會先徵求同意）；Windows 版沒有廣告

## 截圖

### Windows

![綜合數據頁](docs/images/zh-Hant/windows/1.png)
![限時劇目頁](docs/images/zh-Hant/windows/2.png)
![限時獨白頁](docs/images/zh-Hant/windows/3.png)
![物品詳情顯示](docs/images/zh-Hant/windows/4.png)
![分享圖生成設定](docs/images/zh-Hant/windows/5.png)
![分享圖](docs/images/zh-Hant/windows/6.png)
![等待在遊戲中開啟破幕紀錄](docs/images/zh-Hant/windows/7.png)
![設定頁](docs/images/zh-Hant/windows/8.png)

### Android 手機

<p>
<img src="docs/images/play-store/screenshots/zh-TW/phone/1.png" alt="綜合數據頁" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/2.png" alt="限時劇目頁" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/3.png" alt="5★ 時間軸與 5★ 一覽" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/4.png" alt="限時獨白頁" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/5.png" alt="物品詳情顯示" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/6.png" alt="分享圖生成設定" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/7.png" alt="等待在遊戲中開啟破幕紀錄" width="24%">
<img src="docs/images/play-store/screenshots/zh-TW/phone/8.png" alt="設定頁" width="24%">
</p>

### Android 平板

<p>
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/1.png" alt="綜合數據頁" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/2.png" alt="限時劇目頁" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/3.png" alt="5★ 時間軸與 5★ 一覽" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/4.png" alt="限時獨白頁" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/5.png" alt="物品詳情顯示" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/6.png" alt="分享圖生成設定" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/7.png" alt="等待在遊戲中開啟破幕紀錄" width="49%">
<img src="docs/images/play-store/screenshots/zh-TW/tablet-10/8.png" alt="設定頁" width="49%">
</p>

## 開發

### 前置需求

- Windows 版要在 Windows 上建置；Android 版另需 [Android Studio](https://developer.android.com/studio)（Android SDK）
- [Flutter SDK](https://docs.flutter.dev/install)（版本見 `.fvmrc`，建議用 [FVM](https://fvm.app/) 安裝）
- [Rust toolchain](https://rustup.rs/)（stable）
- 執行 `flutter doctor`，依提示補齊缺少的工具

### 取得原始碼並安裝依賴

```bash
git clone https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer.git
cd silver-palace-revelation-gacha-analyzer
flutter pub get
```

Rust 會在 `flutter run` / `flutter build` 時由 `rust_builder/` 的 cargokit 自動編譯，不需手動 `cargo build`（但需先安裝 Rust toolchain）。

### 開發模式執行

```bash
flutter run -d windows        # Windows
flutter run -d <device id>    # Android 實機或模擬器（ID 用 flutter devices 查）
```

### 雲端同步憑證（選用）

雲端同步（Google 雲端硬碟備份）需要 Google OAuth 憑證。未設定時其他功能完全不受影響，僅設定頁的雲端同步區塊顯示未設定提示。

要在自己的建置啟用：

1. 到 [Google Cloud Console](https://console.cloud.google.com/) 建立專案，啟用 **Google Drive API**，設定 OAuth 同意畫面（scopes：`.../auth/drive.appdata` 與 `email`），建立「**電腦版應用程式**」類型的 OAuth 用戶端。
2. 在專案根目錄建立 `secrets/cloud_sync_defines.json`（已被 git 忽略）：

   ```json
   {
     "CLOUD_SYNC_CLIENT_ID": "您的 client id",
     "CLOUD_SYNC_CLIENT_SECRET": "您的 client secret"
   }
   ```

3. 執行時帶入該檔（JetBrains IDE 可直接選內建的「main.dart (cloud sync + ads)」執行設定（會一併帶入下方的 `secrets/ads_defines.json`，兩個檔都要存在）；`build_release.ps1` 打包時會自動偵測）：

   ```bash
   flutter run -d windows --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

4. Android 沿用同一個 `secrets/cloud_sync_defines.json`，但要在**同一個** Google Cloud 專案再建立一個「**Android**」類型的 OAuth 用戶端：套件名稱填 `tw.reh.silverpalace.gacha`，SHA-1 填簽署 APK 那把金鑰的指紋（開發用 debug 金鑰可用 `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android` 查）。這個用戶端的 ID 不需要放進設定檔，Google 會用套件名稱和簽章比對。必須和電腦版用戶端在同一個專案，兩邊才會讀寫同一份同步檔。

   ```bash
   flutter run -d <裝置 ID> --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

### 廣告 ID（選用，Android）

Android 原生廣告的 AdMob ID 同樣在建置時注入，不寫進原始碼。要在自己的建置播正式廣告，在專案根目錄建立 `secrets/ads_defines.json`（已被 git 忽略），並和雲端同步設定檔一起帶入：

```json
{
  "ADMOB_APP_ID": "ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy",
  "ADMOB_NATIVE_UNIT_ID": "ca-app-pub-xxxxxxxxxxxxxxxx/wwwwwwwwww"
}
```

```bash
flutter run -d <device id> --dart-define-from-file=secrets/cloud_sync_defines.json --dart-define-from-file=secrets/ads_defines.json
```

沒有這個檔案、或非 release 建置時，一律使用 Google 官方測試廣告 ID，只會顯示測試廣告。

### Rust ↔ Dart 橋接程式碼產生

修改 `rust/src/api/` 內的 Rust 函式後，重新產生橋接程式碼。第一次使用前先安裝 codegen 工具：

```bash
cargo install flutter_rust_bridge_codegen --version 2.12.0
```

之後每次修改 API 都執行：

```bash
flutter_rust_bridge_codegen generate
```

產生的檔案位於 `lib/src/rust/`。

### 編譯生產版

Windows：

```bash
flutter build windows --release
```

輸出：`build\windows\x64\runner\Release\`

Android：

```bash
flutter build apk --release        # 直接安裝用的 APK
flutter build appbundle --release  # 上傳 Google Play 用的 AAB
```

輸出：`build/app/outputs/flutter-apk/app-release.apk`、`build/app/outputs/bundle/release/app-release.aab`

要用自己的金鑰簽署，在 `android/key.properties`（已被 git 忽略）填入 `storeFile`、`storePassword`、`keyAlias`、`keyPassword`；沒有這個檔案時會用 debug 金鑰簽署。

### 執行測試

```bash
flutter test
cargo test --manifest-path rust/Cargo.toml
```
