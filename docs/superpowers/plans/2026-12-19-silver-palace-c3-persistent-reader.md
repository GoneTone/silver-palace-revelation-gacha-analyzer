# Android 常駐讀取程式 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace per-poll `uiautomator dump` with a resident reader started via `app_process` from the App's own APK. It holds one UiAutomation connection and streams the game window's gacha-URL text back over a loopback socket, so 「已取得」 shows within 1 s. The dump loop stays as a one-way fallback.

**Architecture:**
- A Java entry class in `android/app` is launched by shell (root or wireless debugging) with `trap '' HUP; setsid`.
- It connects back to a Dart `ServerSocket` on `127.0.0.1` with a one-time token, then sends newline-delimited lines.
- `AndroidCaptureRunner` consumes those lines through the same URL → ticket-dedupe → announce → redeem path the dump loop uses. On any reader failure it falls back to the dump loop, once per capture.

**Tech Stack:** Flutter/Dart (`dart:io` sockets), Java (Android hidden `UiAutomation` APIs via reflection), Kotlin MethodChannel, R8 keep rules.

**Spec:** `docs/superpowers/specs/2026-12-19-silver-palace-c3-persistent-reader-design.md` (parent: `docs/superpowers/specs/2026-12-18-silver-palace-c-android-capture-design.md`). Ledger: `.superpowers/sdd/2026-12-19-silver-palace-c3-capture-wiring-and-ui/progress.md` (spike results, Task 7a/7b).

## Global Constraints

- **Language and comments:**
  - Logs are English.
  - Every declaration gets a one-line `///` dartdoc (Javadoc/KDoc in Java/Kotlin).
  - `//` comments are only for a non-obvious WHY, in Chinese with full-width punctuation.
- **Commits:** English conventional commits, ending `Co-Authored-By: <your real model> <noreply@anthropic.com>`. Never `--no-verify`. Never push.
- **Pre-commit checks:** `fvm dart format lib/ test/` → `fvm flutter analyze` ("No issues found!") → `fvm flutter test` ("All tests passed!"). Rerun the known flakes `log_service_test` "clearAll…" and `gacha_repository_test` once. Any Java/Kotlin/manifest change also needs `fvm flutter build apk --debug`.
- **Platform scope:** Android only. Desktop code paths and desktop tests are unchanged.
- **Privacy and security:**
  - No screen text, URL, ticket or token in any log.
  - Pool ids and timings may be logged.
  - The socket binds `127.0.0.1` only.
  - A connection whose first line is not `hello <token>` is closed and ignored.
- **Anti-goals (spec 〈二〉):**
  - Never push files to `/data/local/tmp`.
  - Never use `uiautomator runtest`.
  - Never change the gacha URL; it is redeemed with an unchanged GET (existing).
- **UiAutomation:** connect with `UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES` (value `1`), and call `Looper.prepareMainLooper()` first.
- **Reader class FQN:** `tw.reh.silverpalace.gacha.reader.ScreenReader`. The launch command and `pkill -f` use this exact string.
- **Wire protocol** (UTF-8, `\n`-terminated lines):
  - Args: `<port> <token> <gamePackagePrefix>`.
  - Reader → App:
    - `hello <token>` first;
    - then exactly one of `ready` or `error <code>`, where `<code>` ∈ `reflect`, `connect`;
    - then `text <json-string>`, once per distinct node text containing `-gacha.silverpalacegame.com`.
  - App → reader: `stop`.
- **Timing and values:** ready timeout 3 s; idle re-read every 500 ms; token = 32 lowercase hex chars from `Random.secure()`; game package prefix = existing `silverPalacePackagePrefix`.
- **Logger names:** Dart `capture.reader`; Java `android.util.Log` tag `SpReader`.

## Review Focus

1. **Real `/data/app/~~xxxx==/pkg-yyyy==/base.apk` paths:** `~`, `=`, `-` and `/` must survive the shell launch command. A path containing `'` is refused before exec. → Task 2 test `launch command quotes a real data-app apk path`.
2. **A reader that never answers** (hidden API gone on some Android version) → fallback to dump within the 3 s ready timeout, and the capture completes. → Task 3 test `reader timeout falls back to the dump loop`.
3. **A reader that disconnects after pools were read** → fallback continues, and a ticket already redeemed is not announced or redeemed again when the dump later sees the same page. → Task 3 test `fallback after disconnect keeps the redeemed tickets`.
4. **The player cancels while the reader is still launching** (before `ready`) → no dump loop starts after the halt, the server closes, and `pkill` is still sent. → Task 3 test `stop during reader startup starts no monitor`.
5. **A foreign local connection to the port** (wrong or no token) → closed, and the real reader connecting afterwards is still accepted. → Task 2 test `a wrong-token connection is rejected and the real reader still accepted`.

---

### Task 1: Java reader, R8 keep rule, APK path channel

**Files:**
- Create: `android/app/src/main/java/tw/reh/silverpalace/gacha/reader/ScreenReader.java`
- Modify: `android/app/proguard-rules.pro`
- Modify: `android/app/src/main/kotlin/tw/reh/silverpalace/gacha/CaptureChannel.kt` — add method `apkPath` → `context.applicationInfo.sourceDir`
- Modify: `lib/services/android/capture/capture_service_platform.dart`
- Test: `test/services/android/capture/capture_service_platform_test.dart`

**Interfaces:**
- Produces:
  - `CaptureServicePlatform.apkPath() → Future<String?>` (null when the channel fails).
  - The Java entry `ScreenReader.main(String[] args)` speaking the wire protocol from Global Constraints.

- [ ] **Step 1: Write the failing Dart test.** `apkPath returns the channel value and null on failure`. Mock the MethodChannel the way the file's existing tests do:
  - `'apkPath'` → `'/data/app/~~a==/tw.reh.silverpalace.gacha-b==/base.apk'` → expect that string;
  - a `PlatformException` → expect `null`.
- [ ] **Step 2: Run it and see it fail.** `fvm flutter test test/services/android/capture/capture_service_platform_test.dart` → FAIL (method missing).
- [ ] **Step 3: Implement `apkPath()`** in Dart and the Kotlin `apkPath` branch. Log failures with `warning('apk path failed', e, st)`.
- [ ] **Step 4: Write `ScreenReader.java`** (no JVM unit test; spec 〈十〉). Required behaviour, in order:
  1. Parse args.
  2. Connect a `java.net.Socket` to `127.0.0.1:<port>`.
  3. Send `hello <token>`.
  4. `Looper.prepareMainLooper()`.
  5. Start a `HandlerThread` for UiAutomation.
  6. By reflection: `new android.app.UiAutomationConnection()`, `UiAutomation(Looper, IUiAutomationConnection)`, `connect(int)` with flag `1`. A missing class, constructor or method → `error reflect`, then exit. `connect` throwing → `error connect`, then exit.
  7. Send `ready`.
  8. Register `setOnAccessibilityEventListener`. Events whose package starts with the prefix set a dirty flag.
  9. Loop: wait for dirty or 500 ms.
     - Take `getRootInActiveWindow()`.
     - If its package starts with the prefix, walk it breadth-first and collect each `getText()` / `getContentDescription()` containing `-gacha.silverpalacegame.com`.
     - Send `text <json>` for each string not sent before this session. Use `org.json.JSONObject.quote`.
  10. A reader thread on the socket input ends the loop on `stop` or EOF. A write `IOException` also ends it.
  11. Finally `disconnect()` (reflection), quit the thread, close the socket, `System.exit(0)`.
  - `Log.i/w(SpReader, …)` carries only states and codes, never text.
- [ ] **Step 5: Add the keep rule** to `proguard-rules.pro`, with a one-line Chinese WHY comment (`app_process` finds the class by name): `-keep class tw.reh.silverpalace.gacha.reader.ScreenReader { public static void main(java.lang.String[]); }`.
- [ ] **Step 6: Verify.** Run the pre-commit checks, then `fvm flutter build apk --debug` → `Built build\app\outputs\flutter-apk\app-debug.apk`.
- [ ] **Step 7: Commit.** `feat(capture): add the resident screen reader entry and the apk path channel`.
- [ ] **Step 8 (controller only, not the implementer): device feasibility (spec 〈十一〉-0).** Ask the user before installing.
  - Install the debug apk.
  - Phone: from PC `adb shell`, which is the same uid 2000 as the App's wireless-debugging shell:
    - start `nc -l -p <port>` (or `toybox nc -L`);
    - launch `trap '' HUP; CLASSPATH='<sourceDir>' setsid app_process /system/bin tw.reh.silverpalace.gacha.reader.ScreenReader <port> deadbeef com.elementagames.silverpalace &`;
    - expect `hello deadbeef` then `ready`;
    - send `stop`, then check `ps -A | grep app_process` is empty.
  - Emulator `wuwa_api33` (ask first): repeat inside `su`.
  - Ledger the result. On failure, stop and report to the user (spec 〈三〉); do not continue to Task 2.

### Task 2: `ReaderLink` (Dart side of the socket)

**Files:**
- Create: `lib/services/android/capture/reader_link.dart`
- Test: `test/services/android/capture/reader_link_test.dart`

**Interfaces:**
- Consumes: `ShellExec` (`lib/services/android/shell_exec.dart`), `silverPalacePackagePrefix`.
- Produces:
  - `const screenReaderClass = 'tw.reh.silverpalace.gacha.reader.ScreenReader';`
  - `String readerLaunchCommand({required String apkPath, required int port, required String token, required String gamePackagePrefix})` — throws `ArgumentError` when `apkPath` contains `'` or a newline.
  - `const readerKillCommand = 'pkill -f $screenReaderClass';`
  - `sealed class ReaderUnavailable implements Exception` with `reason` getter values `timeout`, `launchFailed`, `error:<code>`.
  - `class ReaderLink` with:
    - `static Future<ReaderLink> open({required ShellExec exec, required String apkPath, String gamePackagePrefix = silverPalacePackagePrefix, Duration readyTimeout = const Duration(seconds: 3), Random? random})`. It throws `ReaderUnavailable`, and closes the server on every failure.
    - `Stream<String> get texts`: decoded JSON strings from `text` lines.
    - `Future<void> get closed`: completes when the reader connection ends for any reason.
    - `Future<void> stop()`: sends `stop`, closes the socket and server. Idempotent.

- [ ] **Step 1: Write the failing tests.** Use a real `ServerSocket` via `ReaderLink.open`. Use a fake `exec` that parses the port and token out of the launch command and connects a client `Socket` scripted per test.
  - `launch command quotes a real data-app apk path`: `/data/app/~~Ab3-_==/tw.reh.silverpalace.gacha-Zx9==/base.apk` → the command contains `CLASSPATH='<that path>'`, `trap '' HUP`, `setsid app_process /system/bin $screenReaderClass`, port, token and prefix, and ends with `&`. A path with `'` → `ArgumentError`.
  - `ready opens the link and texts arrive decoded`: client sends hello, `ready` and `text "https://x-gacha.silverpalacegame.com/a?b=1"` → `texts` emits the decoded string.
  - `error line fails with its code`: `error reflect` → `ReaderUnavailable` with reason `error:reflect`.
  - `no ready within the timeout fails`: client sends only hello, `readyTimeout` 100 ms → reason `timeout`.
  - `exec failure fails as launchFailed`.
  - `a wrong-token connection is rejected and the real reader still accepted` (Review Focus 5).
  - `stop sends stop and closes`: the client receives `stop\n`, then `closed` completes.
  - `closed completes when the reader disconnects`.
- [ ] **Step 2: Run them and see them fail.** `fvm flutter test test/services/android/capture/reader_link_test.dart` → FAIL (file missing).
- [ ] **Step 3: Implement `reader_link.dart`.**
  - Line-split with `utf8.decoder` + `LineSplitter`.
  - The token comes from `Random.secure()` unless one is injected.
  - Log `reader connected ms=<ms>` on `ready`.
- [ ] **Step 4: Run the tests and see them pass,** then run the pre-commit checks.
- [ ] **Step 5: Commit.** `feat(capture): add the loopback link to the resident screen reader`.

### Task 3: Runner uses the reader, with a one-way dump fallback

**Files:**
- Modify: `lib/services/android/capture/error_page_reader.dart` — extract `List<String> redirectUrlsFromText(String text)`. It does the URL regex, legacy-entity restore and `isGachaRedirectUri` filter, with order-preserving dedupe. `redirectUrlsFromDump` calls it per attribute.
- Modify: `lib/services/android/capture/android_capture_runner.dart`
- Modify: `lib/state/android_capture.dart` (only if a provider must pass `apkPath`)
- Test: `test/services/android/capture/error_page_reader_test.dart`, `test/services/android/capture/android_capture_runner_test.dart`

**Interfaces:**
- Consumes: Task 1 `CaptureServicePlatform.apkPath()`; Task 2 `ReaderLink.open`, `readerKillCommand`, `ReaderUnavailable`.
- Produces: new injectable constructor param on `AndroidCaptureRunner`: `Future<ReaderLink> Function({required ShellExec exec, required String apkPath})? openReader`. It defaults to `ReaderLink.open`, and tests inject a fake.

- [ ] **Step 1: Write the failing tests.**
  - `error_page_reader_test`:
    - `redirectUrlsFromText finds a url in plain node text and restores ®ion` — text `位於 https://x-gacha.silverpalacegame.com/gacha/redirect?ticket=t1®ion=asia 的網頁` → one URL ending `ticket=t1&region=asia`;
    - `redirectUrlsFromText ignores other hosts`;
    - all existing dump tests unchanged.
  - `android_capture_runner_test`, with a fake `openReader` returning a controllable link (texts controller, closed completer) or throwing:
    - `reader mode redeems a url from reader text without running dump`: no `monitorCommand` is sent to exec; a credential is emitted; the pool-read announce happens.
    - `reader timeout falls back to the dump loop` (Review Focus 2): `openReader` throws `ReaderUnavailable` timeout → `readerKillCommand` is executed, then `monitorCommand`, and a URL from the dump is redeemed.
    - `fallback after disconnect keeps the redeemed tickets` (Review Focus 3): ticket t1 comes via the reader, then `closed` completes. Then the dump shows t1 and t2 → only t2 is redeemed and announced; `readerKillCommand` runs before the first dump.
    - `stop during reader startup starts no monitor` (Review Focus 4): `openReader` pending, `stop()`, then `openReader` completes → link.stop is called, no `monitorCommand`, `readerKillCommand` executed.
    - `the reader is stopped on capture stop`.
    - `apk path unavailable falls back to dump` (`apkPath()` → null).
    - `the reading toast still shows in reader mode when no text arrives`: block, no text, `readingToastDelay` elapses → one reading announce.
- [ ] **Step 2: Run them and see them fail.** `fvm flutter test test/services/android/capture/` → FAIL.
- [ ] **Step 3: Implement.**
  - Extract the per-URL loop of `_round` into `Future<_RoundOutcome> _handleUrls(List<String> urls)`, shared by `_round` and reader texts.
  - Replace `_loop = _monitor()` with `_loop = _watch()`, which:
    1. executes `readerKillCommand` and ignores failure;
    2. gets `apkPath`;
    3. `openReader`;
    4. on success, feeds `texts` through `redirectUrlsFromText` → `_handleUrls`, serialized so two texts never redeem concurrently, and awaits `closed` or halt;
    5. on failure or `closed` before halt, logs `reader fallback reason=<timeout|launchFailed|error:code|disconnected|noApkPath>`, executes `readerKillCommand`, then runs `_monitor()` once;
    6. if halted at any await, returns without starting `_monitor()`.
  - `_halt()` calls `link.stop()` when one is open.
  - Burst and `_wake` logic is untouched; it is harmless in reader mode.
- [ ] **Step 4: Run the tests and see them pass,** then run the pre-commit checks (all, including desktop tests untouched).
- [ ] **Step 5: Commit.** `feat(capture): read the error page through the resident reader and fall back to dump`.

### Task 4: Device acceptance and spec write-back (controller with the user)

**Files:**
- Modify: `docs/superpowers/specs/2026-12-19-silver-palace-c3-persistent-reader-design.md` — append 「十三、實機驗收結果（日期）」.

- [ ] **Step 1.** Ask the user, then build and install the debug apk on the phone (ASUS, Android 16) and launch it.
- [ ] **Step 2.** Run spec 〈十一〉 items 1–8 with the user:
  - **Phone.** The user switches through all pools. Every 「已取得」 shows within 1 s. The App log has `reader connected`. Logcat has no `toast quota`.
  - **Emulator `wuwa_api33` with root.** Ask first.
  - **Fallback.** Mid-capture, run `adb shell pkill -f tw.reh.silverpalace.gacha.reader.ScreenReader` from the PC. Expect `reader fallback reason=disconnected`, and the later pools are still obtained.
  - **Force-stop.** Ask first. Expect no `app_process` reader left and the proxy restored. The next capture enters reader mode.
  - **TalkBack.** Only if the user has it; otherwise record it as unverified.
  - **After each run.** `settings get global http_proxy` is back to `null`.
- [ ] **Step 3.** Write the results into the spec section, then commit `docs(spec): record the resident reader device acceptance`.
