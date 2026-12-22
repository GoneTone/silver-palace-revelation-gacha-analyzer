![Revelation Analyzer for Silver Palace](docs/images/play-store/feature-graphic-en.png)

# 白銀之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer

English | [繁體中文](README_ZH-HANT.md) | [简体中文](README_ZH-HANS.md) | [日本語](README_JA-JP.md)

[![Crowdin](https://badges.crowdin.net/silver-palace-revelation-gacha-analyzer/localized.svg)](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)

A Silver Palace revelation history analyzer for Windows and Android, with all data and numbers well-organized in a convenient manner.

On Windows, when you press *Update*, the utility starts a local capture helper that runs only on your computer and temporarily points the Windows system proxy at it. The first time, it generates a root certificate that exists only on your computer and installs it into the current user's certificate store (Windows shows a confirmation prompt — click Yes); no administrator privileges are needed. The helper decrypts only connections to the Silver Palace gacha domains (`*-gacha.silverpalacegame.com`) and takes the parameters needed to query your revelation records from the request the game sends when you open Revelation Records; these parameters are then used to call the official revelation record API. All other connections are forwarded as-is without decryption. You therefore need to open Revelation Records in the game *after* pressing *Update*. As soon as every pool has been captured, or you press *Done, start fetching* or cancel, capturing stops and the system proxy is restored.

On Android, when you press *Update*, the app starts a local forwarding proxy on your phone and, through root or the system's built-in *Wireless debugging*, temporarily points the phone's system proxy at it. The proxy blocks only connections to the Silver Palace gacha domains (`*-gacha.silverpalacegame.com`); all other connections are forwarded as-is without decryption. When the connection is blocked, the game shows a "Webpage not available" error page that carries the URL for querying your revelation records; the app only reads this URL from the game screen and uses it as-is, without changing it, to get the query parameters. As soon as capturing ends, the system proxy is restored and the connection is closed, and if the app turned Wireless debugging on, it turns it back off.

The first time you press *Update*, the utility loads your full revelation history, which may take a while. The data is then stored locally so you don't have to wait again on the next launch. To pull new records, just press *Update*: the utility remembers the previously obtained parameters and reuses them as long as they're still valid, so you don't have to obtain them again every time. If the captured parameters have expired, the utility will ask you to open Revelation Records in the game again to get new ones.

Rest assured: this utility does not modify any game file, does not read or modify game memory, and does not affect how the game runs. On Windows it only decrypts connections to the Silver Palace gacha domains while capturing, to obtain the query parameters (all other traffic is forwarded without decryption); on Android it only blocks connections to the Silver Palace gacha domains and reads the URL on the game's error page, without decrypting any connection. So there is no risk of being banned for using it. If you have been banned, it was likely for a different reason. Please do not blame us, thanks.

## Multiple Language

Please help us translate this software.

<https://crowdin.com/project/silver-palace-revelation-gacha-analyzer>

## Download Software

<a href="https://play.google.com/store/apps/details?id=tw.reh.silverpalace.gacha"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="80"></a> <a href="https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/releases/latest"><img src="docs/images/en/download-windows.svg" alt="Download for Windows" height="80"></a>

The Windows version may trigger anti-virus software during installation and execution. This is because it generates and installs a local root certificate, and when you press *Update* it temporarily changes the system proxy and decrypts HTTPS connections to the Silver Palace gacha domains — behavior (installing a root certificate, changing the system proxy, decrypting HTTPS traffic) that resembles malware and is especially prone to false positives. However, the utility only decrypts the Silver Palace gacha domains, restores the proxy as soon as capturing ends, keeps the certificate on your computer, and the source code is open for inspection. If the utility doesn't function correctly, please try disabling any anti-virus software you have installed. We guarantee this utility is safe and virus-free.

<sub>Google Play and the Google Play logo are trademarks of Google LLC.</sub>

### Versions for Other Games

- Wuthering Waves: <https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer>
- Genshin Impact: <https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer>
- More games may be supported in the future...

## How to Use

### Windows

1. Launch Silver Palace (don't open Revelation Records yet).
2. Open this utility and press *Update*. The utility starts a local capture helper and temporarily changes the system proxy (the first time, Windows asks you to confirm installing the root certificate — click Yes).
3. Switch back to the game, open Revelation Records, and switch through every option in the *Revelation Type* dropdown once; the utility ticks each pool once it's captured.
4. Once every pool is ticked, the utility stops capturing, restores the system proxy, and starts fetching your data automatically. If a pool isn't shown in the game (for example, Debut Performance disappears after you've made 50 pulls on it), press *Done, start fetching*. To update again later, just repeat step 2 — previously captured parameters that are still valid are reused.

### Android

1. The first time you press *Update*, rooted devices use root directly; on other devices the app walks you through setting up the system's built-in *Wireless debugging*: pair once by following the on-screen steps (requires Android 11 or later, Wi‑Fi, and notifications allowed), and from then on the app turns Wireless debugging on and off by itself (a few devices don't let the app get this permission; the app then asks you to turn it on and off yourself). Android 8 or later is required, and devices on Android 10 or earlier must be rooted. The first time, the app also asks you to turn on *In-game prompts*, which show prompts such as "Obtained" over the game while capturing; if you skip it, watch for the vibration instead.
2. After pressing *Update*, switch to the game, open Revelation Records, and switch through every pool in the "Revelation Type" dropdown, one at a time. The game will show "Webpage not available" — this is normal. After each switch, wait for the "Obtained" prompt or a short vibration before switching to the next.
3. Once every pool has been obtained, the app starts fetching your data automatically when you return to it. If a pool isn't shown in the game (for example, Debut Performance disappears after you've made 50 pulls on it), return to the app and press *Done, start fetching*.

## Features

- Runs on Windows and Android
- Gets the query parameters automatically — no need to paste URLs by hand: on Windows it decrypts only connections to the Silver Palace gacha domains via the system proxy and a local root certificate; on Android it temporarily sets the system proxy via root or Wireless debugging, blocks only connections to the Silver Palace gacha domains, and reads the URL on the game's error page
- Supports the Global server (CN server not supported yet)
- Covers all revelation types: Limited-Time Repertoire, Limited-Time Monologue, Standard Repertoire, Standard Monologue, Debut Performance
- Multi-account (UID) management: custom aliases, drag-to-reorder, one-click switching
- Incremental updates merge new records without overwriting old ones, so entries that fall off the official history won't disappear
- Total pulls and 5★ / 4★ / 3★ counts with their share of the total
- Dual pity progress (5★ and 4★) showing remaining pulls until pity
- Average pulls per 5★ / 4★ hit (per-banner and overall)
- Per-banner 5★ timeline
- UP stats for limited-time banners: pity counts from your last UP item, alongside the pulls since your last 5★ (including non-UP) and the average pulls per UP item; the rarity distribution also breaks out UP and non-UP counts and shares (limited-time banners only), on each banner page, the overview page, and the share image
- 5★ overview: every distinct 5★ you've pulled laid out in a row, each with a cumulative count badge and clickable for details — shown on each banner page, the overview page, and the share image
- Bar chart comparing each banner's highest-rarity counts
- Rarity distribution pie chart
- Item type distribution pie chart
- Revelation history table: multi-column sort, keyword search (by name), rarity and item-type filters, pagination
- Auto-fetched item icons (from [Silver Palace Wiki](https://sp.csxylic.com/), an unofficial fan site): characters and Motives all have icons, shown in the table, timelines, and the 5★ overview
- Click any item for details: characters show their title, attribute, identity, role, introduction, and the art of each outfit; Motives show their identity, main stat, story, and the Initial and Enigma Resolution art; images can be copied or saved (and shared directly on Android), with a one-click jump to Silver Palace Wiki
- Generate a share image in one click (dark / light theme, full UID or first-3-digits mask), then copy it to the clipboard or save it as a PNG file; on Android you can also share it directly through the system share sheet
- Export / Import accounts as JSON
- Cloud sync: link your own Google account to automatically back up revelation records to your Google Drive and keep multiple devices in sync; deleting an account can optionally remove it from the cloud data too
- Dark / Light theme toggle
- Multi-language ([help us translate](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer))
- Optional UID masking in the UI (first 3 digits only) for added privacy
- Automatic update check on launch, with a manual trigger in Settings (the Android version updates through Google Play)
- All data stays on your machine by default — nothing is uploaded; cloud sync is opt-in and backs up only to your own Google Drive
- The Android version shows AdMob native ads (consent is requested first in regions that require it); the Windows version has no ads

## Screenshot

### Windows

![Overview page](docs/images/en/windows/1.png)
![Limited-Time Repertoire page](docs/images/en/windows/2.png)
![Limited-Time Monologue page](docs/images/en/windows/3.png)
![Item details](docs/images/en/windows/4.png)
![Share image options](docs/images/en/windows/5.png)
![Share image](docs/images/en/windows/6.png)
![Waiting for the Revelation Records page](docs/images/en/windows/7.png)
![Settings page](docs/images/en/windows/8.png)

### Android phone

<p>
<img src="docs/images/play-store/screenshots/en/phone/1.png" alt="Overview page" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/2.png" alt="Limited-Time Repertoire page" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/3.png" alt="5★ timeline and 5★ overview" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/4.png" alt="Limited-Time Monologue page" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/5.png" alt="Item details" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/6.png" alt="Share image options" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/7.png" alt="Waiting for the Revelation Records page" width="24%">
<img src="docs/images/play-store/screenshots/en/phone/8.png" alt="Settings page" width="24%">
</p>

### Android tablet

<p>
<img src="docs/images/play-store/screenshots/en/tablet-10/1.png" alt="Overview page" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/2.png" alt="Limited-Time Repertoire page" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/3.png" alt="5★ timeline and 5★ overview" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/4.png" alt="Limited-Time Monologue page" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/5.png" alt="Item details" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/6.png" alt="Share image options" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/7.png" alt="Waiting for the Revelation Records page" width="49%">
<img src="docs/images/play-store/screenshots/en/tablet-10/8.png" alt="Settings page" width="49%">
</p>

## Development

### Prerequisites

- Build the Windows version on Windows; the Android version also needs [Android Studio](https://developer.android.com/studio) (Android SDK)
- [Flutter SDK](https://docs.flutter.dev/install) (the version pinned in `.fvmrc`; [FVM](https://fvm.app/) recommended)
- [Rust toolchain](https://rustup.rs/) (stable)
- Run `flutter doctor` and install anything it flags as missing

### Clone and install dependencies

```bash
git clone https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer.git
cd silver-palace-revelation-gacha-analyzer
flutter pub get
```

Rust is compiled automatically by `rust_builder/`'s cargokit during `flutter run` / `flutter build`; no manual `cargo build` is needed (the Rust toolchain must be installed first).

### Run in development mode

```bash
flutter run -d windows        # Windows
flutter run -d <device id>    # Android device or emulator (find the ID with flutter devices)
```

### Cloud sync credentials (optional)

Cloud sync (Google Drive backup) requires Google OAuth credentials. Without them everything else works normally; the cloud sync section in Settings simply shows an "unconfigured" notice.

To enable it in your own build:

1. In the [Google Cloud Console](https://console.cloud.google.com/), create a project, enable the **Google Drive API**, configure the OAuth consent screen (scopes: `.../auth/drive.appdata` and `email`), and create a **Desktop app** OAuth client.
2. Create `secrets/cloud_sync_defines.json` at the project root (git-ignored):

   ```json
   {
     "CLOUD_SYNC_CLIENT_ID": "your client id",
     "CLOUD_SYNC_CLIENT_SECRET": "your client secret"
   }
   ```

3. Pass the file when running (JetBrains IDEs can use the bundled "main.dart (cloud sync + ads)" run configuration, which also passes `secrets/ads_defines.json` below, so both files must exist; `build_release.ps1` picks the file up automatically when packaging):

   ```bash
   flutter run -d windows --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

4. Android reuses the same `secrets/cloud_sync_defines.json`, but you must also create an **Android** OAuth client in the **same** Google Cloud project: package name `tw.reh.silverpalace.gacha`, and the SHA-1 of the key that signs the APK (for the debug key, run `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android`). This client's ID does not go into the defines file; Google matches the app by package name and signature. It must live in the same project as the desktop client, otherwise the phone and the PC see different sync files.

   ```bash
   flutter run -d <device id> --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

### Ad IDs (optional, Android)

The AdMob IDs for the Android native ads are also injected at build time and never committed. To serve real ads in your own build, create `secrets/ads_defines.json` at the project root (git-ignored) and pass it together with the cloud sync file:

```json
{
  "ADMOB_APP_ID": "ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy",
  "ADMOB_NATIVE_UNIT_ID": "ca-app-pub-xxxxxxxxxxxxxxxx/wwwwwwwwww"
}
```

```bash
flutter run -d <device id> --dart-define-from-file=secrets/cloud_sync_defines.json --dart-define-from-file=secrets/ads_defines.json
```

Without this file, or in any non-release build, Google's official test ad IDs are used and only test ads are shown.

### Rust ↔ Dart bridge code generation

After changing Rust functions in `rust/src/api/`, regenerate the bridge code. Install the codegen tool on first use:

```bash
cargo install flutter_rust_bridge_codegen --version 2.12.0
```

Then run this whenever the API changes:

```bash
flutter_rust_bridge_codegen generate
```

Generated files live in `lib/src/rust/`.

### Build for release

Windows:

```bash
flutter build windows --release
```

Output: `build\windows\x64\runner\Release\`

Android:

```bash
flutter build apk --release        # APK for direct install
flutter build appbundle --release  # AAB for Google Play upload
```

Output: `build/app/outputs/flutter-apk/app-release.apk`, `build/app/outputs/bundle/release/app-release.aab`

To sign with your own key, fill in `storeFile`, `storePassword`, `keyAlias` and `keyPassword` in `android/key.properties` (git-ignored); without that file the build is signed with the debug key.

### Run tests

```bash
flutter test
cargo test --manifest-path rust/Cargo.toml
```
