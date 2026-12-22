# 隱私權政策 Privacy Policy

適用於「白銀之城破幕卡池分析」（套件名稱 `tw.reh.silverpalace.gacha`）的 Android 版與 Windows 版。

最後更新：2026-12-22

[繁體中文](#繁體中文) | [English](#english)

## 繁體中文

本 App 是玩家自製的非官方工具，與《白銀之城》的開發商、營運商無關。開發者沒有架設任何伺服器，也不會收到你的任何資料。

### 存在你裝置上的資料

- 破幕紀錄、帳號 UID 與你設定的別名。
- 查詢破幕紀錄用的參數（Windows 版從遊戲開啟破幕紀錄時送出的請求取得；Android 版從遊戲破幕紀錄頁的連線被擋下時，錯誤頁上顯示的網址取得）。
- App 設定與執行紀錄（log）。
- Android 版：你在 Google 廣告同意視窗的選擇。

以上資料存在你的裝置上，在 App 內刪除帳號會一併刪除該帳號的資料。

- **Android 版**：解除安裝 App 會刪除裝置上的資料。Android 的系統備份可能會把 App 資料（破幕紀錄、上述查詢參數、設定與執行紀錄）備份到你自己的 Google 帳號，是否備份由你裝置上的備份設定決定；重新安裝或換新裝置時，系統可能會還原這份備份。加密保存的憑證（例如無線偵錯的配對金鑰）不會備份，還原後需要重新配對。
- **Windows 版**：資料存在 `%APPDATA%\tw.reh\silver_palace_revelation_gacha_analyzer`。解除安裝時會詢問是否一併刪除，預設保留；保留的話可以之後自行刪除這個資料夾。解除安裝時一定會嘗試移除本機產生的根憑證（Windows 會跳出一次確認視窗，按「是」才會刪除）並刪除它的私密金鑰資料夾 `%APPDATA%\silver_palace_revelation_gacha_analyzer\ca`，不受上述「是否刪除資料」的選擇影響。

### 會連線的對象

- **白銀之城官方伺服器**：用上述查詢參數取得你的破幕紀錄。這和你在遊戲內開啟「破幕紀錄」時送出的請求相同。
- **sp.csxylic.com**（非官方粉絲站）：下載物品清單、詳情頁與圖片，不傳送任何使用者資料。
- **GitHub**：檢查有沒有新版本、取得更新說明；Windows 版也從這裡下載更新安裝檔。
- **Google Play**（只限 Android 版）：檢查有沒有新版本、下載更新，以及顯示 Google Play 的評分視窗。
- **Google AdMob**（只限 Android 版）：在部分頁面的內容之間顯示原生廣告，見下方「廣告」。
- **Google 雲端硬碟**（只在你自己開啟雲端同步時）：把破幕紀錄、帳號 UID 與別名寫入你自己的 Google 雲端硬碟中、只有本 App 能存取的隱藏資料夾（appDataFolder）。App 只會取得你的 Google 帳號 email 用來顯示「已連結哪個帳號」，以及存取這個資料夾的權限。你可以隨時在設定頁中斷連結，並到 Google 帳號的安全性設定移除授權。

### Android 版取得查詢參數的方式

按下「更新資料」後，App 會在你的手機上啟動一個本機轉送代理，並透過系統內建的「無線偵錯」（或你授權的 root）暫時把手機的系統代理指向它。這個代理只擋下白銀之城抽卡網域（`*-gacha.silverpalacegame.com`）的連線，遊戲因此顯示錯誤頁，頁面上有查詢破幕紀錄用的網址；App 讀取這個網址，不改動它，直接用來取得查詢參數。

- 不解密任何連線；其他連線原樣轉送。
- 讀取畫面時只看遊戲的視窗，只取出含抽卡網域的網址；其他 App 的畫面內容不會被取出，畫面文字也不會寫進執行紀錄。
- 擷取只在更新期間進行。全部卡池都取得，或你按下完成或取消後，App 會立即停止擷取、還原系統代理並中斷連線；無線偵錯若是本 App 打開的，或是你為了配對剛打開的，會一併關閉（沒有權限關閉時，會提示你自己關），你原本就開著的會維持開啟。App 在擷取中被關閉時也會自動還原；萬一沒有還原（例如擷取中手機重新開機），下次開啟 App 時會還原（沒有 `WRITE_SECURE_SETTINGS` 權限時，例如使用 root，會先請你按「還原」）。
- 擷取期間會顯示一則通知，讓 App 在你切到遊戲時繼續運作。
- `WRITE_SECURE_SETTINGS` 權限只用在兩件事：開關無線偵錯，以及還原系統代理（擷取結束時，或下次開啟 App 時）。你可以隨時在設定頁解除。
- 「顯示在其他應用程式上層」權限只用來在遊戲畫面上顯示「已取得」等提示，不讀取任何內容；不開啟也能擷取。

### 廣告（只限 Android 版）

Android 版會在部分有內容的頁面中，於內容之間穿插 Google AdMob 原生廣告。Windows 版沒有廣告。

- 依 Google 公布的說明，Google Mobile Ads SDK 會自動收集並傳送以下資料給 Google，用於廣告、分析與防止詐騙：裝置的 IP 位址（可能用來推估大致位置）、與廣告的互動（例如 App 啟動、點擊、影片觀看）、效能診斷資訊，以及 Android 廣告 ID、應用程式集 ID 等裝置識別碼。所有資料在傳輸時都經過 TLS 加密。
- 這些資料由 Google 收集與處理，開發者收不到個人資料。詳見 [Google 如何使用合作夥伴網站或應用程式的資訊](https://policies.google.com/technologies/partner-sites)。
- 歐洲經濟區、英國與瑞士的使用者，第一次開啟 App 時會看到 Google 的同意視窗，之後可以在設定頁的「廣告隱私權選項」變更選擇；美國部分州的使用者可以在設定頁的「廣告隱私權選項」選擇退出個人化廣告。拒絕個人化廣告時，仍會顯示非個人化廣告。
- 你可以在 Android 系統設定重設或刪除廣告 ID。
- 廣告內容分級上限為「青少年（T）」。

### Windows 版取得查詢參數的方式

按下「更新資料」後，App 會在你的電腦上啟動一個本機擷取程式，並暫時把 Windows 的系統代理指向它。第一次使用時會產生一張根憑證，安裝到目前使用者的憑證存放區（Windows 會跳出一次確認視窗），不需要系統管理員權限。擷取程式只解密白銀之城抽卡網域（`*-gacha.silverpalacegame.com`）的連線，從遊戲開啟破幕紀錄時送出的請求中取出查詢參數。

- 不讀取、不修改任何遊戲檔案，也不讀取遊戲記憶體；其他網路連線原樣轉送、不解密。
- 擷取只在更新期間進行，你按下完成或取消後立即停止並還原系統代理。

### 不會做的事

- 除了 Android 版的廣告（見上方「廣告」），沒有其他分析或追蹤工具；開發者不會販售你的資料。
- 執行紀錄（log）只有在你自己匯出或分享時才會離開裝置。

### 刪除你的資料

「白銀之城破幕卡池分析」（Silver Palace Revelation Gacha Analyzer）的開發者沒有伺服器，不保存你的任何資料；你的資料只在你的裝置與你自己的 Google 雲端硬碟裡，可以照以下步驟自行刪除：

1. **刪除單一帳號的資料**：在 App 的「設定」→「帳號管理」，點該 UID 右邊的 ⋮ →「移除」，輸入 UID 確認後按「刪除」。有開雲端同步的話，勾選「同時從雲端同步資料移除此帳號」會在下次同步時一併刪除雲端硬碟中這個帳號的資料。
2. **刪除裝置上的所有資料**：解除安裝 App（Windows 版解除安裝時選擇一併刪除資料）。
3. **刪除雲端硬碟上的所有同步資料**：在電腦上開啟 Google 雲端硬碟網頁版 →「設定」→「管理應用程式」，找到本 App →「選項」→「刪除隱藏的應用程式資料」。之後可以到 Google 帳號的「安全性」→「第三方應用程式和服務」移除本 App 的存取權。
4. **廣告資料（只限 Android 版）**：AdMob 收集的資料由 Google 依其隱私權政策處理與保留，開發者無法刪除；你可以在 Android 系統設定重設或刪除廣告 ID。

以上步驟會刪除對應資料，開發者沒有另外保留任何副本。Android 系統備份到你 Google 帳號中的副本，由你在 Google 帳號中自行管理。

### 兒童

本 App 不以兒童為對象。

### 聯絡方式

https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/issues

## English

This app is an unofficial fan-made tool and is not affiliated with the developers or publishers of Silver Palace. The developer runs no server and receives none of your data.

### Data stored on your device

- Revelation history, account UIDs and the aliases you set.
- The parameters used to query your revelation history (on Windows, taken from the request the game sends when you open Revelation Records; on Android, taken from the URL shown on the error page when the connection from the game's Revelation Records page is blocked).
- App settings and logs.
- Android: your choices in Google's ad consent form.

This data is stored on your device. Deleting an account in the app removes that account's data.

- **Android**: uninstalling the app removes the data on the device. Android's system backup may back up the app data (revelation history, the query parameters above, settings and logs) to your own Google account, depending on your device's backup setting, and may restore it when you reinstall or set up a new device. Encrypted credentials (such as the wireless debugging pairing key) are not backed up; after a restore you need to pair again.
- **Windows**: the data is stored in `%APPDATA%\tw.reh\silver_palace_revelation_gacha_analyzer`. The uninstaller asks whether to delete it and keeps it by default; you can delete that folder yourself later. Uninstalling always tries to remove the locally generated root certificate (Windows asks you to confirm once; it is deleted only if you choose Yes) and deletes its private key folder `%APPDATA%\silver_palace_revelation_gacha_analyzer\ca`, whatever you choose about the data.

### Services the app connects to

- **Silver Palace official servers**: to fetch your revelation history with the parameters above. This is the same request the game sends when you open Revelation Records.
- **sp.csxylic.com** (an unofficial fan site): to download the item lists, item pages, and images. No user data is sent.
- **GitHub**: to check for new versions and fetch release notes; the Windows version also downloads update installers from here.
- **Google Play** (Android only): to check for and download updates, and to show the Google Play review prompt.
- **Google AdMob** (Android only): to show native ads between the content of some pages; see "Ads" below.
- **Google Drive** (only if you turn on cloud sync yourself): the app writes your revelation history, account UIDs and aliases to a hidden folder in your own Google Drive that only this app can access (appDataFolder). The app only gets your Google account email, to show which account is linked, and access to that folder. You can unlink at any time in Settings and remove the access in your Google Account security settings.

### How the Android version gets the query parameters

When you tap "Update", the app starts a local forwarding proxy on your phone and temporarily points the phone's system proxy at it through Android's built-in Wireless debugging (or root, if you grant it). The proxy blocks only connections to the Silver Palace gacha domains (`*-gacha.silverpalacegame.com`), so the game shows an error page that carries the URL for querying your revelation history. The app reads this URL and uses it as-is, without changing it, to get the query parameters.

- No connection is decrypted; all other connections are forwarded as-is.
- When reading the screen, it looks only at the game's window and takes out only URLs on the gacha domains. Nothing on other apps' screens is taken out, and screen text is never written to the logs.
- Capturing runs only during an update. Once every pool has been obtained, or you tap Done or Cancel, the app stops capturing right away, restores the system proxy and disconnects; it turns wireless debugging off again if the app turned it on or you just turned it on to pair (if it has no permission to turn it off, it asks you to; if you already had it on, it stays on). If the app is closed while capturing, the proxy is still restored automatically; if that ever fails (for example, the phone restarts while capturing), it is restored the next time you open the app (without the `WRITE_SECURE_SETTINGS` permission, for example when using root, the app first asks you to tap "Restore").
- A notification is shown while capturing, so the app keeps working while you switch to the game.
- The `WRITE_SECURE_SETTINGS` permission is used for two things only: turning wireless debugging on and off, and restoring the system proxy (when capturing ends, or the next time you open the app). You can remove it at any time in Settings.
- The "Display over other apps" permission is used only to show prompts such as "Obtained" over the game screen and reads nothing; capturing works without it.

### Ads (Android only)

The Android version shows Google AdMob native ads between the content of some pages that have content. The Windows version has no ads.

- According to Google's disclosure, the Google Mobile Ads SDK automatically collects and sends the following data to Google for advertising, analytics and fraud prevention: the device's IP address (which may be used to estimate its general location), interactions with ads (such as app launches, taps and video views), performance diagnostics, and device identifiers such as the Android advertising ID and app set ID. All of it is encrypted in transit with TLS.
- This data is collected and processed by Google; the developer does not receive personal data. See [How Google uses information from sites or apps that use our services](https://policies.google.com/technologies/partner-sites).
- Users in the European Economic Area, the UK and Switzerland see Google's consent form the first time they open the app, and can change their choice later under "Ad privacy options" in Settings. Users in some US states can opt out of personalized ads under "Ad privacy options" in Settings. If you decline personalized ads, non-personalized ads are still shown.
- You can reset or delete your advertising ID in Android's system settings.
- Ad content is limited to the "Teen (T)" rating.

### How the Windows version gets the query parameters

When you click "Update", the app starts a local capture helper on your computer and temporarily points the Windows system proxy at it. The first time, it generates a root certificate and installs it into the current user's certificate store (Windows asks you to confirm once); no administrator rights are needed. The helper decrypts only connections to the Silver Palace gacha domains (`*-gacha.silverpalacegame.com`) and reads the query parameters from the request the game sends when you open Revelation Records.

- It never reads or modifies game files or reads game memory; all other network connections are forwarded as-is without decryption.
- Capturing runs only during an update; it stops and restores the system proxy as soon as you click Done or Cancel.

### What the app does not do

- Apart from the ads in the Android version (see "Ads" above), no analytics or tracking tools; the developer never sells your data.
- Logs leave your device only when you export or share them yourself.

### Deleting your data

The developer of Silver Palace Revelation Gacha Analyzer (白銀之城破幕卡池分析) runs no server and keeps none of your data. Your data is only on your device and in your own Google Drive, and you can delete it yourself:

1. **Delete one account's data**: in the app, go to Settings → Account management, tap ⋮ next to the UID → Remove, type the UID to confirm and tap Delete. If cloud sync is on, checking "Also remove this account from cloud sync data" also deletes that account's data from your Google Drive at the next sync.
2. **Delete all data on the device**: uninstall the app (on Windows, choose to delete the data when uninstalling).
3. **Delete all synced data in Google Drive**: open Google Drive on the web on a computer → Settings → Manage apps, find this app → Options → Delete hidden app data. You can then remove the app's access under Security → Third-party apps & services in your Google Account.
4. **Ad data (Android only)**: data collected by AdMob is processed and retained by Google under its own privacy policy; the developer cannot delete it. You can reset or delete your advertising ID in Android's system settings.

These steps delete the data; the developer keeps no other copy. Copies backed up to your Google account by Android's system backup are managed by you in your Google account.

### Children

This app is not directed at children.

### Contact

https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/issues
