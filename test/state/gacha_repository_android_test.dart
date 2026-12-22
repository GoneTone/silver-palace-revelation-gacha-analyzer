import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/overlay_prompt_store.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/root_shell.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/adb_pairing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/app_foreground.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';

import '../helpers/capture_fakes.dart';
import '../helpers/fake_gacha_fetcher.dart';
import '../helpers/fake_overlay_prompt_store.dart';
import '../helpers/wait_until.dart';

/// 側欄順序的 5 個卡池。
const _allPools = ['2001', '3001', '1001', '1002', '4001'];

/// 測試帳號（假 UID）。
const _uid = '123456789';

/// 依序回傳預先排好結果的 resolver 替身；結果可以是 gate（測試決定何時完成）。
class _FakeResolver extends LogAccessResolver {
  /// 建立替身；父類別的依賴都不會被用到。
  _FakeResolver()
    : super(
        platform: LogAccessPlatform(),
        root: RootShell(),
        keyStore: AdbKeyStore(),
        makeConnector: (_) => throw UnimplementedError(),
      );

  /// 每次 resolve 的結果，依呼叫順序取用；用完後重複最後一個。
  final results = <FutureOr<LogAccessOutcome> Function()>[];

  /// 每次 resolve 收到的參數。
  final calls = <({LogAccessMethod? preferred, bool force})>[];

  /// 每次 resolve 收到的 abort。
  final aborts = <Future<void>?>[];

  @override
  Future<LogAccessOutcome> resolve({
    LogAccessMethod? preferred,
    bool forceDisableAfterUse = false,
    Future<void>? abort,
    bool requireGame = true,
  }) async {
    aborts.add(abort);
    calls.add((preferred: preferred, force: forceDisableAfterUse));
    final f = results[(calls.length - 1).clamp(0, results.length - 1)];
    return f();
  }
}

/// 記錄 release 次數、可控制 health stream 的 ready 結果。
class _Ready {
  /// 建立替身；[events] 與擷取替身共用。
  _Ready({
    this.leftOn = false,
    this.events,
    this.method = LogAccessMethod.wirelessDebugging,
  });

  /// 回報的讀取方式。
  final LogAccessMethod method;

  /// release 回傳值（無線偵錯是否因沒有權限關而留著開）。
  final bool leftOn;

  /// 與擷取共用的事件順序紀錄（驗證先停擷取再 release）。
  final List<String>? events;

  /// release 被呼叫的次數。
  int released = 0;

  /// 設定時 release 等它完成才返回，模擬還在中斷連線。
  Completer<void>? releaseGate;

  /// 健康狀態事件來源。
  final health = StreamController<bool>.broadcast();

  /// shell 執行函式（不會被真正呼叫，擷取是替身）。
  Future<Uint8List> exec(String command) async => Uint8List(0);

  /// 產生 [LogAccessReady]。
  LogAccessReady outcome() => LogAccessReady(
    exec: exec,
    method: method,
    game: silverPalaceGooglePlayPackage,
    healthChanges: health.stream,
    release: () async {
      released++;
      await releaseGate?.future;
      events?.add('release');
      return leftOn;
    },
  );
}

/// 記錄無線偵錯開關寫入的系統功能替身。
class _FakePlatform extends LogAccessPlatform {
  /// 每次 setAdbWifiEnabled 收到的值。
  final writes = <bool>[];

  /// 是否有權限開關無線偵錯。
  bool canWrite = true;

  @override
  Future<bool> setAdbWifiEnabled(bool enabled) async {
    writes.add(enabled);
    return canWrite;
  }

  /// 遊戲內提示權限的狀態；預設不支援（不詢問）。
  OverlayPermission overlay = OverlayPermission.unsupported;

  /// openOverlaySettings 被呼叫的次數。
  int overlaySettingsOpens = 0;

  /// [openOverlaySettings] 是否找得到設定頁。
  bool overlayOpenOk = true;

  /// 非 null 時 [overlayPermission] 等它完成才回應，用來模擬查詢途中取消。
  Completer<void>? overlayGate;

  @override
  Future<OverlayPermission> overlayPermission() async {
    await overlayGate?.future;
    return overlay;
  }

  @override
  Future<bool> openOverlaySettings() async {
    overlaySettingsOpens++;
    return overlayOpenOk;
  }
}

/// 前景狀態可控制的替身。
class _Foreground extends AppForeground {
  /// 目前是否在前景。
  bool foreground = true;

  /// 回到前景時完成。
  Completer<void> resumed = Completer<void>();

  @override
  bool get isForeground => foreground;

  @override
  Future<void> untilForeground() => resumed.future;
}

/// [start] 同步丟出例外的擷取替身（還沒回傳 Future 就失敗）。
class _SyncThrowCapture extends ScriptedAndroidCapture {
  @override
  Future<CaptureSession> start(
    ShellExec exec, {
    required Set<String> neededPools,
    Set<String> obtainedPools = const {},
  }) {
    execs.add(exec);
    throw StateError('vpn service missing');
  }
}

/// 帳號 [_uid] 在卡池 [poolId] 的憑證。
GachaCredential _cred(String poolId) => testCredential(poolId: poolId);

/// 卡池 [cred] 抓到的一筆新紀錄。
GachaRecord _fresh(GachaCredential cred) => GachaRecord(
  level: 1,
  resourceType: '角色',
  cardPoolType: cred.poolId,
  name: '${cred.poolId}-${cred.accessToken}',
  time: DateTime(2026, 12, 15, 12),
  languageCode: 'zh-Hant',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late GachaStorage storage;
  late _FakeResolver resolver;
  late ScriptedAndroidCapture androidCapture;
  late ScriptedCapture capture;
  late FakeGachaFetcher fetcher;
  late List<String> events;
  late _FakePlatform platform;
  late FakeOverlayPromptStore overlayStore;
  late _Foreground foreground;

  /// 這些卡池的已存 token 會被伺服器拒絕。
  late Set<String> rejectedPools;

  /// 每次重讀配對狀態時 release 過的次數。
  late List<int> pairingReads;

  /// 目前測試的 ready 替身（配對狀態重讀時記下它 release 過幾次）。
  _Ready? current;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_android_');
    SharedPreferences.setMockInitialValues({});
    overlayStore = FakeOverlayPromptStore();
    storage = GachaStorage(tempDir);
    resolver = _FakeResolver();
    events = [];
    androidCapture = ScriptedAndroidCapture(events);
    capture = ScriptedCapture();
    rejectedPools = {};
    platform = _FakePlatform();
    foreground = _Foreground();
    pairingReads = [];
    current = null;
    fetcher = FakeGachaFetcher((cred) async {
      if (rejectedPools.contains(cred.poolId)) {
        throw const GachaApiException(-1, 'invalid_ticket');
      }
      return FetchedPoolResult([_fresh(cred)]);
    });
  });
  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  /// 建立容器並等 bootstrap 完成；[android] 為 false 時走電腦版。
  Future<(ProviderContainer, GachaRepository)> setUpRepo({
    bool android = true,
  }) async {
    final container = ProviderContainer(
      overrides: [
        isAndroidProvider.overrideWithValue(android),
        logAccessResolverProvider.overrideWithValue(resolver),
        logAccessPlatformProvider.overrideWithValue(platform),
        overlayPromptStoreProvider.overrideWithValue(overlayStore),
        appForegroundProvider.overrideWithValue(foreground),
        androidCaptureProvider.overrideWithValue(androidCapture),
        gachaCaptureProvider.overrideWithValue(capture),
        gachaStorageProvider.overrideWithValue(storage),
        gachaFetcherProvider.overrideWithValue(fetcher),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
        wirelessPairingStatusProvider.overrideWith((ref) async {
          pairingReads.add(current?.released ?? 0);
          return (paired: true, canToggle: true);
        }),
      ],
    );
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();
    return (container, repo);
  }

  /// 目前的進度。
  UpdateProgress? progressOf(ProviderContainer c) =>
      c.read(gachaRepositoryProvider).progress;

  /// 目前的等待狀態；不在等待時為 null。
  WaitingForCapture? waitingOf(ProviderContainer c) =>
      progressOf(c) is WaitingForCapture
      ? progressOf(c)! as WaitingForCapture
      : null;

  /// 送出 5 個卡池的憑證，讓擷取自動完成。
  void sendAllPools() {
    for (final pool in _allPools) {
      androidCapture.controller.add(_cred(pool));
    }
  }

  test('checking state lasts until the resolver answers', () async {
    // 判斷完成前不能引導玩家開遊戲，否則進遊戲後才發現不能自動擷取。
    final first = Completer<LogAccessOutcome>();
    final second = Completer<LogAccessOutcome>();
    final ready = _Ready();
    resolver.results
      ..add(() => first.future)
      ..add(() => second.future);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => resolver.calls.isNotEmpty);
    expect(waitingOf(c)!.checkingLogAccess, isTrue);
    expect(waitingOf(c)!.neededPools, _allPools);
    expect(androidCapture.starts, 0);

    first.complete(const LogAccessBlocked(LogAccessUnavailable.notPaired));
    await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
    expect(waitingOf(c)!.checkingLogAccess, isFalse);

    await repo.retryLogAccess();
    await waitUntil(() => resolver.calls.length == 2);
    expect(waitingOf(c)!.checkingLogAccess, isTrue);
    expect(waitingOf(c)!.logAccessUnavailable, isNull);

    second.complete(ready.outcome());
    await waitUntil(() => androidCapture.starts == 1);
    expect(waitingOf(c)!.checkingLogAccess, isFalse);
    expect(waitingOf(c)!.neededPools, _allPools);
    sendAllPools();
    await run;
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test('ready: waiting state names the game to open', () async {
    resolver.results.add(_Ready().outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    expect(waitingOf(c)!.gamePackage, silverPalaceGooglePlayPackage);

    androidCapture.controller.add(_cred('3001'));
    await pumpEventQueue();
    expect(waitingOf(c)!.obtainedPools, {'3001'});
    expect(waitingOf(c)!.gamePackage, silverPalaceGooglePlayPackage);

    await repo.cancelCapture();
    await run;
  });

  test('blocked: root denial is shown in the waiting state', () async {
    resolver.results.add(
      () => const LogAccessBlocked(
        LogAccessUnavailable.notPaired,
        rootDenied: true,
      ),
    );
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
    expect(waitingOf(c)!.rootDenied, isTrue);
    await repo.cancelCapture();
    await run;
  });

  test('game not installed is a blocked reason', () async {
    resolver.results.add(
      () => const LogAccessBlocked(LogAccessUnavailable.gameNotInstalled),
    );
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(
      () =>
          waitingOf(c)?.logAccessUnavailable ==
          LogAccessUnavailable.gameNotInstalled,
    );
    expect(androidCapture.starts, 0);
    await repo.cancelCapture();
    await run;
    expect(progressOf(c), isNull);
  });

  test('blocked: cancel clears progress', () async {
    resolver.results.add(
      () => const LogAccessBlocked(LogAccessUnavailable.noWifi),
    );
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
    await repo.cancelCapture();
    await run;
    expect(progressOf(c), isNull);
    expect(fetcher.fetchedPools, isEmpty);
  });

  test('notification cancel cancels the update', () async {
    resolver.results.add(_Ready().outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    expect(waitingOf(c), isNotNull);

    c.read(androidCaptureRunnerProvider).onCancelRequested!();
    await run;
    expect(progressOf(c), isNull);
  });

  test('blocked: cancel does not flash a stopping state', () async {
    resolver.results.add(
      () => const LogAccessBlocked(LogAccessUnavailable.noWifi),
    );
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
    final seen = <UpdateProgress?>[];
    c.listen(gachaRepositoryProvider, (_, s) => seen.add(s.progress));
    await repo.cancelCapture();
    await run;
    expect(
      seen.whereType<WaitingForCapture>().where((w) => w.stopping),
      isEmpty,
    );
  });

  test('retryLogAccess switches blocked wait to watching', () async {
    final ready = _Ready();
    resolver.results
      ..add(
        () => const LogAccessBlocked(LogAccessUnavailable.wirelessDebuggingOff),
      )
      ..add(ready.outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
    await repo.retryLogAccess();
    await waitUntil(() => androidCapture.starts == 1);
    expect(waitingOf(c)!.logAccessUnavailable, isNull);
    // 玩家照引導打開的無線偵錯，用完要關回去。
    expect(resolver.calls.map((call) => call.force), [false, true]);
    sendAllPools();
    await run;
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test('preferred method comes from settings', () async {
    final (c, repo) = await setUpRepo();
    await c
        .read(settingsProvider.notifier)
        .setLogAccessMethod(LogAccessMethod.root);
    resolver.results.add(_Ready().outcome);
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    sendAllPools();
    await run;
    expect(resolver.calls.single.preferred, LogAccessMethod.root);
  });

  test('resolver error fails the update instead of hanging', () async {
    resolver.results.add(() => throw StateError('secure storage broken'));
    final (c, repo) = await setUpRepo();
    await repo.update().timeout(const Duration(seconds: 5));
    expect(progressOf(c), isA<UpdateFailed>());
  });

  test('desktop path still uses capture', () async {
    final (_, repo) = await setUpRepo(android: false);
    final run = repo.update();
    await capture.waitForStarts(1);
    expect(resolver.calls, isEmpty);
    expect(capture.starts, 1);
    await repo.cancelCapture();
    await run;
  });

  test('desktop does not wait for the app to return', () async {
    // 電腦版玩家在遊戲裡時視窗可能失焦，不能因此卡住。
    foreground.foreground = false;
    final (c, repo) = await setUpRepo(android: false);
    final run = repo.update();
    await capture.waitForStarts(1);
    for (final pool in _allPools) {
      capture.controller.add(_cred(pool));
    }
    await run.timeout(const Duration(seconds: 2));
    expect(fetcher.fetchedPools, _allPools);
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test(
    'ready starts capture with the ready exec and persists the method',
    () async {
      final ready = _Ready();
      resolver.results.add(ready.outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      expect(androidCapture.execs.single, equals(ready.exec));
      expect(
        capture.starts,
        0,
        reason: 'android never starts the desktop capture',
      );
      sendAllPools();
      await run;

      expect(fetcher.fetchedPools, _allPools);
      expect(ready.released, 1);
      expect(
        c.read(settingsProvider).logAccessMethod,
        LogAccessMethod.wirelessDebugging,
      );
      expect(progressOf(c), isA<UpdateCompleted>());
    },
  );

  test(
    'cancel while resolving clears progress and releases a late ready',
    () async {
      // root 授權視窗最多等 60 秒；這段期間按取消要立刻有反應。
      final ready = _Ready();
      final gate = Completer<LogAccessOutcome>();
      resolver.results.add(() => gate.future);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => resolver.calls.isNotEmpty);
      await repo.cancelCapture();
      await run;
      expect(progressOf(c), isNull);
      var aborted = false;
      unawaited(resolver.aborts.single!.then((_) => aborted = true));
      await waitUntil(() => aborted);

      gate.complete(ready.outcome());
      await waitUntil(() => ready.released == 1);
      expect(androidCapture.starts, 0);
      await repo.waitAndroidTeardown();
    },
  );

  test('finish while resolving uses the prefetched pools', () async {
    await storage.save(
      BannerStorage(
        playerId: _uid,
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 12, 1),
        banners: {for (final t in gachaTypes) t.key: <GachaRecord>[]},
      ),
    );
    await storage.putPoolCredentials(_uid, {
      for (final p in _allPools) p: _cred(p),
    });
    rejectedPools = {'1001', '1002', '4001'};
    final ready = _Ready();
    final gate = Completer<LogAccessOutcome>();
    resolver.results.add(() => gate.future);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => resolver.calls.isNotEmpty);
    expect(waitingOf(c)!.obtainedPools, {'2001', '3001'});

    repo.finishCapture();
    await run;

    expect(fetcher.fetchedPools, _allPools);
    final done = progressOf(c)! as UpdateCompleted;
    expect(done.totalNewRecords, 2);
    expect(androidCapture.starts, 0);
    gate.complete(ready.outcome());
    await waitUntil(() => ready.released == 1);
  });

  group('capture progress', () {
    /// 存好帳號 [_uid] 的紀錄與 2001、3001 還能用的舊憑證，其餘卡池要重新擷取。
    Future<void> prefetchTwoPools() async {
      await storage.save(
        BannerStorage(
          playerId: _uid,
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 12, 1),
          banners: {for (final t in gachaTypes) t.key: <GachaRecord>[]},
        ),
      );
      await storage.putPoolCredentials(_uid, {
        for (final p in _allPools) p: _cred(p),
      });
      rejectedPools = {'1001', '1002', '4001'};
    }

    test('same account reports every pool and completes on the last', () async {
      await prefetchTwoPools();
      resolver.results.add(_Ready().outcome);
      final (_, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      // 通知和等待畫面一樣算全部卡池，用舊憑證抓好的先算已取得。
      expect(androidCapture.neededPools.single, _allPools.toSet());
      expect(androidCapture.obtainedPools.single, {'2001', '3001'});
      for (final p in ['1001', '1002', '4001']) {
        androidCapture.controller.add(_cred(p));
      }
      await run;
      expect(androidCapture.progress.map((p) => p.obtained.length), [3, 4, 5]);
      final last = androidCapture.progress.last;
      expect(last.needed, _allPools.toSet());
      expect(last.obtained, last.needed);
      expect(androidCapture.progressAtStop, 3);
    });

    test('another account switches the reported pools', () async {
      await prefetchTwoPools();
      resolver.results.add(_Ready().outcome);
      final (_, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);

      /// 遊戲登入的另一個帳號的憑證。
      GachaCredential other(String p) =>
          testCredential(poolId: p, roleId: '987654321');
      androidCapture.controller.add(other('4001'));
      await pumpEventQueue();
      expect(androidCapture.progress.single.needed, _allPools.toSet());
      expect(androidCapture.progress.single.obtained, {'4001'});
      for (final p in _allPools) {
        androidCapture.controller.add(other(p));
      }
      await run;
      final last = androidCapture.progress.last;
      expect(last.obtained, _allPools.toSet());
      expect(last.needed, _allPools.toSet());
    });
  });

  test('stop runs before release', () async {
    final ready = _Ready(events: events);
    resolver.results.add(ready.outcome);
    final (_, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    sendAllPools();
    await run;
    expect(events, ['stop', 'release']);
  });

  test('start failure releases the access and fails', () async {
    final ready = _Ready();
    resolver.results.add(ready.outcome);
    androidCapture.startError = StateError('vpn refused');
    final (c, repo) = await setUpRepo();
    await repo.update();

    final progress = progressOf(c)! as UpdateFailed;
    expect(
      (progress.error as UpdateErrorCapture).kind,
      CaptureFailureKind.startFailed,
    );
    await waitUntil(() => ready.released == 1);
  });

  test('start failure is logged once', () async {
    // 背景收尾不能再等一次已經失敗的啟動，把同一個錯誤又記成停止失敗。
    final messages = <String>[];
    final sub = Logger.root.onRecord.listen((r) => messages.add(r.message));
    addTearDown(sub.cancel);
    final ready = _Ready();
    resolver.results.add(ready.outcome);
    androidCapture.startError = StateError('vpn refused');
    final (_, repo) = await setUpRepo();
    await repo.update();
    await waitUntil(() => ready.released == 1);
    await repo.waitAndroidTeardown();

    expect(
      messages.where((m) => m == 'android capture start failed'),
      hasLength(1),
    );
    expect(messages, isNot(contains('android capture stop failed')));
  });

  test('start failure keeps the capture failure kind', () async {
    final ready = _Ready();
    resolver.results.add(ready.outcome);
    androidCapture.startError = const CaptureFailure(
      CaptureFailureKind.proxyApply,
    );
    final (c, repo) = await setUpRepo();
    await repo.update();

    final progress = progressOf(c)! as UpdateFailed;
    expect(
      (progress.error as UpdateErrorCapture).kind,
      CaptureFailureKind.proxyApply,
    );
    await waitUntil(() => ready.released == 1);
  });

  test('interrupted capture fails and releases the access', () async {
    // 擷取中斷會讓結局帶錯誤完成；判斷時交給 resolver 的 abort 不能因此留下未處理的錯誤。
    final ready = _Ready(events: events);
    resolver.results.add(ready.outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    // 真的 resolver 會一直掛著 abort 的監聽。
    unawaited(resolver.aborts.single!.then((_) {}));
    androidCapture.controller.addError(
      const CaptureFailure(CaptureFailureKind.interrupted),
    );
    await run;

    final progress = progressOf(c)! as UpdateFailed;
    expect(
      (progress.error as UpdateErrorCapture).kind,
      CaptureFailureKind.interrupted,
    );
    await waitUntil(() => ready.released == 1);
    expect(events, ['stop', 'release']);
  });

  test('refreshes pairing status after release', () async {
    final ready = current = _Ready();
    resolver.results.add(ready.outcome);
    final (c, repo) = await setUpRepo();
    c.listen(wirelessPairingStatusProvider, (_, _) {});
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    sendAllPools();
    await run;
    await waitUntil(() => pairingReads.length == 2);
    expect(pairingReads, [0, 1]);
  });

  /// 讓帳號 [_uid] 有本機資料與 5 個卡池的已存 token；[rejectedPools] 決定哪些會被拒。
  Future<void> storeTokens() async {
    await storage.save(
      BannerStorage(
        playerId: _uid,
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 12, 1),
        banners: {for (final t in gachaTypes) t.key: <GachaRecord>[]},
      ),
    );
    await storage.putPoolCredentials(_uid, {
      for (final p in _allPools) p: _cred(p),
    });
  }

  test('capture only waits for the pools without a usable token', () async {
    await storeTokens();
    rejectedPools = {'1001', '4001'};
    resolver.results.add(_Ready().outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    expect(androidCapture.neededPools.single, _allPools.toSet());
    expect(androidCapture.obtainedPools.single, {'2001', '3001', '1002'});

    await repo.cancelCapture();
    await run;
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test(
    'start that throws synchronously releases the access and fails',
    () async {
      final ready = _Ready();
      resolver.results.add(ready.outcome);
      androidCapture = _SyncThrowCapture();
      final (c, repo) = await setUpRepo();
      await repo.update();

      final progress = progressOf(c)! as UpdateFailed;
      expect(
        (progress.error as UpdateErrorCapture).kind,
        CaptureFailureKind.startFailed,
      );
      await waitUntil(() => ready.released == 1);
    },
  );

  group('pending proxy restore', () {
    /// 開始更新並讓擷取在 stop 後回報還原失敗，停在待還原畫面。
    Future<(ProviderContainer, GachaRepository, _Ready, Future<void>)>
    reachPending() async {
      final ready = _Ready(events: events);
      resolver.results.add(ready.outcome);
      androidCapture.restorePending = true;
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      sendAllPools();
      await waitUntil(() => waitingOf(c)?.restorePending ?? false);
      return (c, repo, ready, run);
    }

    test('restore pending keeps the shell and shows the retry state', () async {
      final (c, _, ready, run) = await reachPending();
      expect(events, ['stop']);
      expect(ready.released, 0);
      expect(waitingOf(c)!.restoreRetrying, isFalse);
      expect(waitingOf(c)!.restoreRetryFailed, isFalse);
      expect(waitingOf(c)!.obtainedPools, _allPools.toSet());
      androidCapture.retryResults.add(true);
      await c.read(gachaRepositoryProvider.notifier).retryRestore();
      await run;
    });

    test('an automatic restore leaves the pending screen', () async {
      final (c, repo, ready, run) = await reachPending();
      androidCapture.restorePending = false;
      repo.releaseHeldShells();
      await run;
      expect(androidCapture.retries, 0);
      expect(ready.released, 1);
      expect(progressOf(c), isA<UpdateCompleted>());
    });

    test('retry restore twice runs one attempt', () async {
      final (c, repo, _, run) = await reachPending();
      final gate = androidCapture.retryGate = Completer<void>();
      final first = repo.retryRestore();
      final second = repo.retryRestore();
      await waitUntil(() => waitingOf(c)!.restoreRetrying);
      expect(waitingOf(c)!.restorePending, isTrue);
      gate.complete();
      await Future.wait([first, second]);
      await run;
      expect(androidCapture.retries, 1);
    });

    test('failed retry shows the failure and keeps waiting', () async {
      final (c, repo, ready, run) = await reachPending();
      androidCapture.retryResults.add(false);
      await repo.retryRestore();
      expect(waitingOf(c)!.restorePending, isTrue);
      expect(waitingOf(c)!.restoreRetrying, isFalse);
      expect(waitingOf(c)!.restoreRetryFailed, isTrue);
      expect(ready.released, 0);

      await repo.retryRestore();
      await run;
      expect(androidCapture.retries, 2);
      expect(progressOf(c), isA<UpdateCompleted>());
    });

    test('successful retry releases the shell and fetches', () async {
      final fetch = fetcher;
      fetcher = FakeGachaFetcher((cred) {
        events.add('fetch');
        return fetch.onFetch(cred);
      });
      final (c, repo, ready, run) = await reachPending();
      await repo.retryRestore();
      await run;
      expect(events.take(3), ['stop', 'retryRestore', 'release']);
      expect(events.skip(3), [for (final _ in _allPools) 'fetch']);
      expect(ready.released, 1);
      expect(fetcher.fetchedPools, _allPools);
      expect(progressOf(c), isA<UpdateCompleted>());
    });

    test('close after a failed retry releases the shell and fetches', () async {
      final (c, repo, ready, run) = await reachPending();
      androidCapture.retryResults.add(false);
      await repo.retryRestore();
      expect(waitingOf(c)!.restoreRetryFailed, isTrue);

      repo.closeRestorePending();
      await run;
      expect(events, ['stop', 'retryRestore', 'release']);
      expect(ready.released, 1);
      expect(androidCapture.restorePending, isTrue);
      expect(fetcher.fetchedPools, _allPools);
      expect(progressOf(c), isA<UpdateCompleted>());
    });

    test('close on a cancelled capture releases the shell', () async {
      final ready = _Ready(events: events);
      resolver.results.add(ready.outcome);
      androidCapture.restorePending = true;
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      await repo.cancelCapture();
      await waitUntil(() => waitingOf(c)?.restorePending ?? false);
      androidCapture.retryResults.add(false);
      await repo.retryRestore();

      repo.closeRestorePending();
      await run;
      await repo.waitAndroidTeardown();
      expect(ready.released, 1);
      expect(progressOf(c), isNull);
    });

    test('a retry after a failure keeps close shown but ignored', () async {
      final (c, repo, ready, run) = await reachPending();
      androidCapture.retryResults.add(false);
      await repo.retryRestore();
      final gate = androidCapture.retryGate = Completer<void>();
      final retry = repo.retryRestore();
      await waitUntil(() => waitingOf(c)!.restoreRetrying);
      expect(waitingOf(c)!.restoreRetryFailed, isTrue);
      repo.closeRestorePending();
      expect(ready.released, 0);
      gate.complete();
      await retry;
      await run;
      expect(ready.released, 1);
    });

    test('close does nothing before a retry has failed', () async {
      final (c, repo, ready, run) = await reachPending();
      repo.closeRestorePending();
      await pumpEventQueue();
      expect(waitingOf(c)!.restorePending, isTrue);
      expect(ready.released, 0);
      await repo.retryRestore();
      await run;
    });

    test('cancel is ignored while restore is pending', () async {
      final (c, repo, ready, run) = await reachPending();
      await repo.cancelCapture();
      repo.finishCapture();
      expect(waitingOf(c)!.restorePending, isTrue);
      expect(ready.released, 0);
      await repo.retryRestore();
      await run;
      expect(fetcher.fetchedPools, _allPools);
    });
  });

  test('resolver error saves round one first on android', () async {
    await storeTokens();
    rejectedPools = {'4001'};
    resolver.results.add(() => throw StateError('resolver exploded'));
    final (c, repo) = await setUpRepo();
    await repo.update();

    expect(progressOf(c), isA<UpdateFailed>());
    final saved = await storage.load(_uid);
    expect(saved!.banners['2001'], isNotEmpty);
  });

  test(
    'cancel with round one shows the wireless left on hint once release reports it',
    () async {
      await storeTokens();
      rejectedPools = {'4001'};
      final ready = _Ready(leftOn: true);
      final releaseGate = ready.releaseGate = Completer<void>();
      resolver.results.add(ready.outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      await repo.cancelCapture();
      await run;
      final done = progressOf(c)! as UpdateCompleted;
      expect(done.wirelessDebuggingLeftOn, isFalse);

      releaseGate.complete();
      await repo.waitAndroidTeardown();
      expect(
        (progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn,
        isTrue,
      );
    },
  );

  test('leftOn hint is not applied to a different completed result', () async {
    await storeTokens();
    rejectedPools = {'4001'};
    final ready = _Ready(leftOn: true);
    final releaseGate = ready.releaseGate = Completer<void>();
    resolver.results.add(ready.outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    await repo.cancelCapture();
    await run;
    repo.clearProgress();
    rejectedPools = {};
    await repo.update();
    expect(progressOf(c), isA<UpdateCompleted>());

    releaseGate.complete();
    await repo.waitAndroidTeardown();
    expect(
      (progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn,
      isFalse,
    );
  });

  test(
    'abandoned start with a pending restore retries once and keeps the shell',
    () async {
      final ready = _Ready(events: events);
      resolver.results.add(ready.outcome);
      final gate = androidCapture.startGate = Completer<void>();
      androidCapture.restorePending = true;
      androidCapture.retryResults.add(false);
      final (_, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      await repo.cancelCapture();
      await run;
      gate.complete();
      await repo.waitAndroidTeardown();
      expect(androidCapture.retries, 1);
      expect(ready.released, 0, reason: 'a later start needs a live shell');
    },
  );

  test('abandoned start releases once the single retry restores', () async {
    final ready = _Ready(events: events);
    resolver.results.add(ready.outcome);
    final gate = androidCapture.startGate = Completer<void>();
    androidCapture.restorePending = true;
    final (_, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    await repo.cancelCapture();
    await run;
    gate.complete();
    await repo.waitAndroidTeardown();
    expect(events, ['stop', 'retryRestore', 'release']);
  });

  group('pending restore without a session', () {
    test('start failure with a pending restore keeps the shell', () async {
      final ready = _Ready();
      resolver.results.add(ready.outcome);
      androidCapture
        ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
        ..restorePending = true;
      final (c, repo) = await setUpRepo();
      await repo.update();
      await repo.waitAndroidTeardown();
      expect(progressOf(c), isA<UpdateFailed>());
      expect(ready.released, 0, reason: 'a later start needs a live shell');
    });

    test('stop throwing with a pending restore keeps the shell', () async {
      final ready = _Ready();
      resolver.results.add(ready.outcome);
      final gate = androidCapture.startGate = Completer<void>();
      androidCapture
        ..stopError = StateError('stop exploded')
        ..restorePending = true;
      final (_, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 1);
      await repo.cancelCapture();
      await run;
      gate.complete();
      await repo.waitAndroidTeardown();
      expect(androidCapture.stops, 1);
      expect(ready.released, 0, reason: 'a later start needs a live shell');
    });

    test(
      'the held shell is released once the restore settles outside an update',
      () async {
        final held = _Ready();
        resolver.results.add(held.outcome);
        androidCapture
          ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
          ..restorePending = true;
        final (_, repo) = await setUpRepo();
        await repo.update();
        await repo.waitAndroidTeardown();
        expect(held.released, 0);

        // 例如前景服務被停掉後執行器自己重試還原成功。
        androidCapture.restorePending = false;
        repo.releaseHeldShells();
        await repo.waitAndroidTeardown();
        expect(held.released, 1);
      },
    );

    test(
      'a settled restore during a non-capture update still releases the held shell',
      () async {
        final held = _Ready();
        resolver.results.add(held.outcome);
        androidCapture
          ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
          ..restorePending = true;
        final (_, repo) = await setUpRepo();
        await repo.update();
        await repo.waitAndroidTeardown();
        repo.clearProgress();

        androidCapture.restorePending = false;
        // 補圖不會用到擷取的 shell，所以不必等它結束。
        final refreshing = repo.refreshAllItemDetails();
        repo.releaseHeldShells();
        await repo.waitAndroidTeardown();
        expect(held.released, 1);
        await refreshing;
      },
    );

    test(
      'a settled restore during a token-reuse update releases at its end',
      () async {
        final fetching = Completer<void>();
        final fetchGate = Completer<void>();
        var gated = false;
        fetcher = FakeGachaFetcher((cred) async {
          if (rejectedPools.contains(cred.poolId)) {
            throw const GachaApiException(-1, 'invalid_ticket');
          }
          if (gated) {
            if (!fetching.isCompleted) fetching.complete();
            await fetchGate.future;
          }
          return FetchedPoolResult([_fresh(cred)]);
        });
        // 第一次：已存 token 被拒、擷取啟動失敗且代理待還原，shell 被保留。
        await storeTokens();
        rejectedPools = {..._allPools};
        final held = _Ready();
        resolver.results.add(held.outcome);
        androidCapture
          ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
          ..restorePending = true;
        final (_, repo) = await setUpRepo();
        await repo.update();
        await repo.waitAndroidTeardown();
        expect(held.released, 0);
        repo.clearProgress();

        // 第二次：token 可用、不必擷取；途中還原補成功。
        rejectedPools = {};
        gated = true;
        androidCapture.restorePending = false;
        final run = repo.update();
        await fetching.future;
        repo.releaseHeldShells();
        await pumpEventQueue();
        expect(held.released, 0, reason: 'deferred until the update ends');
        fetchGate.complete();
        await run;
        await repo.waitAndroidTeardown();
        expect(androidCapture.starts, 1, reason: 'the stored tokens are used');
        expect(held.released, 1);
      },
    );

    test(
      'a deferred release still runs when the background teardown fails',
      () async {
        final held = _Ready();
        final next = _Ready();
        resolver.results
          ..add(held.outcome)
          ..add(next.outcome);
        androidCapture
          ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
          ..restorePending = true;
        final (_, repo) = await setUpRepo();
        await repo.update();
        await repo.waitAndroidTeardown();
        repo.clearProgress();

        androidCapture
          ..startError = null
          ..restorePending = false
          ..stopError = StateError('stop exploded');
        final gate = androidCapture.startGate = Completer<void>();
        final run = repo.update();
        await waitUntil(() => androidCapture.starts == 2);
        repo.releaseHeldShells();
        await repo.cancelCapture();
        await run;
        gate.complete();
        await repo.waitAndroidTeardown();
        await pumpEventQueue();
        await repo.waitAndroidTeardown();
        expect(held.released, 1);
      },
    );

    test(
      'a settled restore during an update leaves held shells to its teardown',
      () async {
        final held = _Ready();
        final next = _Ready();
        resolver.results
          ..add(held.outcome)
          ..add(next.outcome);
        androidCapture
          ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
          ..restorePending = true;
        final (_, repo) = await setUpRepo();
        await repo.update();
        await repo.waitAndroidTeardown();
        repo.clearProgress();
        androidCapture
          ..startError = null
          ..restorePending = false;
        final run = repo.update();
        await waitUntil(() => androidCapture.starts == 2);
        repo.releaseHeldShells();
        await pumpEventQueue();
        expect(held.released, 0, reason: 'the new capture is still running');
        sendAllPools();
        await run;
        await repo.waitAndroidTeardown();
        expect(held.released, 1);
      },
    );

    test('the held shell is released after a later successful start', () async {
      final held = _Ready(events: events);
      final next = _Ready(events: events);
      resolver.results
        ..add(held.outcome)
        ..add(next.outcome);
      androidCapture
        ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
        ..restorePending = true;
      final (c, repo) = await setUpRepo();
      await repo.update();
      await repo.waitAndroidTeardown();
      expect(held.released, 0);

      repo.clearProgress();
      androidCapture
        ..startError = null
        // 真的執行器在下一次啟動成功前會先還原上一次的代理。
        ..restorePending = false;
      final run = repo.update();
      await waitUntil(() => androidCapture.starts == 2);
      expect(held.released, 0, reason: 'the new capture is still running');
      sendAllPools();
      await run;
      await repo.waitAndroidTeardown();
      expect(progressOf(c), isA<UpdateCompleted>());
      expect(next.released, 1);
      expect(held.released, 1);
      expect(events, ['stop', 'release', 'release']);
    });

    test(
      'a held shell whose release hangs does not block the next update',
      () async {
        // 被保留的 shell 多半已經斷線，release 可能永遠等不到回應。
        final held = _Ready()..releaseGate = Completer<void>();
        final next = _Ready();
        resolver.results
          ..add(held.outcome)
          ..add(next.outcome);
        androidCapture
          ..startError = const CaptureFailure(CaptureFailureKind.startFailed)
          ..restorePending = true;
        final (c, repo) = await setUpRepo();
        await repo.update();
        await repo.waitAndroidTeardown();

        repo.clearProgress();
        androidCapture
          ..startError = null
          ..restorePending = false;
        final run = repo.update();
        await waitUntil(() => androidCapture.starts == 2);
        sendAllPools();
        await run.timeout(const Duration(seconds: 5));
        expect(progressOf(c), isA<UpdateCompleted>());
        expect(next.released, 1);
        expect(held.released, 1);
      },
    );
  });

  test('afterPairing passes forceDisableAfterUse', () async {
    resolver.results.add(_Ready().outcome);
    final (_, repo) = await setUpRepo();
    final run = repo.update(afterPairing: true);
    await waitUntil(() => androidCapture.starts == 1);
    sendAllPools();
    await run;
    expect(resolver.calls.single.force, isTrue);
  });

  test('release left wireless debugging on is reported', () async {
    resolver.results.add(_Ready(leftOn: true).outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    sendAllPools();
    await run;
    expect((progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn, isTrue);
  });

  test('health false shows connection lost, true clears it', () async {
    final ready = _Ready();
    resolver.results.add(ready.outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);

    ready.health.add(false);
    await waitUntil(() => waitingOf(c)!.logConnectionLost);
    expect(waitingOf(c)!.neededPools, _allPools);
    expect(waitingOf(c)!.gamePackage, silverPalaceGooglePlayPackage);
    // 斷線期間收到的卡池不能把提示蓋掉。
    androidCapture.controller.add(_cred('3001'));
    await pumpEventQueue();
    expect(waitingOf(c)!.obtainedPools, {'3001'});
    expect(waitingOf(c)!.logConnectionLost, isTrue);
    ready.health.add(true);
    await waitUntil(() => !waitingOf(c)!.logConnectionLost);
    expect(waitingOf(c)!.obtainedPools, {'3001'});

    sendAllPools();
    await run;
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test('hit while in background waits for the app before fetching', () async {
    final ready = _Ready(events: events);
    resolver.results.add(ready.outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    foreground.foreground = false;
    sendAllPools();
    await waitUntil(() => waitingOf(c)?.credentialReady ?? false);
    // 代理要盡快還原：先停擷取、release，再等玩家回來。
    expect(events, ['stop', 'release']);
    expect(
      fetcher.fetchedPools,
      isEmpty,
      reason: 'background network is blocked',
    );
    expect(waitingOf(c)!.obtainedPools, _allPools.toSet());
    expect(waitingOf(c)!.gamePackage, silverPalaceGooglePlayPackage);
    // 等待期間 App 可能被系統收掉，一次性的 token 要先存起來。
    expect(
      (await storage.loadPoolCredentials(_uid)).keys.toSet(),
      _allPools.toSet(),
    );
    foreground.resumed.complete();
    await run;
    expect(fetcher.fetchedPools, _allPools);
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test('cancel while waiting for the app clears progress', () async {
    resolver.results.add(_Ready().outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    foreground.foreground = false;
    sendAllPools();
    await waitUntil(() => waitingOf(c)?.credentialReady ?? false);
    await repo.cancelCapture();
    await run;
    expect(fetcher.fetchedPools, isEmpty);
    expect(progressOf(c), isNull);
  });

  test('cancel while waiting for the app keeps the saved tokens', () async {
    await storeTokens();
    rejectedPools = {'4001'};
    final fresh = GachaCredential(
      poolId: '4001',
      roleId: _uid,
      region: 'asia',
      worldId: '976',
      lang: 'c_zhtw',
      timeOffset: const Duration(hours: 8),
      origin: 'https://pd-release-asia-gacha.silverpalacegame.com',
      listPath: '/server/index.php/gacha/get_list',
      accessToken: 'fresh',
      capturedAt: DateTime.utc(2026, 12, 16),
    );
    resolver.results.add(_Ready().outcome);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await waitUntil(() => androidCapture.starts == 1);
    foreground.foreground = false;
    androidCapture.controller.add(fresh);
    await waitUntil(() => waitingOf(c)?.credentialReady ?? false);
    await repo.cancelCapture();
    await run;

    expect(
      fetcher.fetchedPools,
      _allPools,
      reason: 'only round one ran; the captured token is not fetched',
    );
    expect(progressOf(c), isA<UpdateCompleted>());
    final saved = await storage.loadPoolCredentials(_uid);
    expect(saved['4001']!.accessToken, 'fresh');

    rejectedPools = {};
    foreground.foreground = true;
    fetcher.fetchedPools.clear();
    await repo.update();
    expect(
      androidCapture.starts,
      1,
      reason: 'the next update reuses the saved token without capturing',
    );
    expect(fetcher.fetchedPools, _allPools);
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  group('connect failure that left wireless debugging on', () {
    /// 連不上又沒權限關掉無線偵錯的判斷結果。
    LogAccessBlocked leftOn() => const LogAccessBlocked(
      LogAccessUnavailable.adbConnectFailed,
      enabledWireless: true,
      wirelessLeftOn: true,
    );

    test(
      'shows the hint when finishing with stored tokens completes the update',
      () async {
        await storeTokens();
        rejectedPools = {'4001'};
        resolver.results.add(leftOn);
        final (c, repo) = await setUpRepo();
        final run = repo.update();
        await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
        repo.finishCapture();
        await run;
        expect(
          (progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn,
          isTrue,
        );
      },
    );

    test('leaves it to the release once a retry connects', () async {
      final ready = _Ready();
      resolver.results
        ..add(leftOn)
        ..add(ready.outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => waitingOf(c)?.logAccessUnavailable != null);
      await repo.retryLogAccess();
      await waitUntil(() => androidCapture.starts == 1);
      expect(resolver.calls.last.force, isTrue);
      sendAllPools();
      await run;
      expect(
        (progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn,
        isFalse,
      );
    });
  });

  group('after pairing without an android wait', () {
    test('usable stored tokens turn wireless debugging off', () async {
      // 設定前沒開、為了配對才打開的無線偵錯，沒跑等待也要關回去。
      await storeTokens();
      final (c, repo) = await setUpRepo();
      await repo.update(afterPairing: true);
      expect(resolver.calls, isEmpty, reason: 'the stored tokens are used');
      expect(platform.writes, [false]);
      expect(
        (progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn,
        isFalse,
      );
    });

    test('no permission to turn it off shows the completion hint', () async {
      await storeTokens();
      platform.canWrite = false;
      final (c, repo) = await setUpRepo();
      await repo.update(afterPairing: true);
      expect(platform.writes, [false]);
      expect(
        (progressOf(c)! as UpdateCompleted).wirelessDebuggingLeftOn,
        isTrue,
      );
    });

    test('rejected stored tokens leave it to the android wait', () async {
      // token 被拒時改跑等待，由它依 forceDisableAfterUse 處理，這裡不能重複開關。
      await storeTokens();
      rejectedPools = {'4001'};
      resolver.results.add(_Ready().outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update(afterPairing: true);
      await waitUntil(() => androidCapture.starts == 1);
      androidCapture.controller.add(_cred('4001'));
      await run;
      expect(resolver.calls.single.force, isTrue);
      expect(platform.writes, isEmpty);
      expect(progressOf(c), isA<UpdateCompleted>());
    });

    test('desktop ignores afterPairing', () async {
      await storeTokens();
      final (c, repo) = await setUpRepo(android: false);
      await repo.update(afterPairing: true);
      expect(platform.writes, isEmpty);
      expect(progressOf(c), isA<UpdateCompleted>());
    });
  });

  group(
    'a cancelled or interrupted wait finishes its teardown before the next one',
    () {
      // root shell 與無線偵錯是共用的；上一次晚到的 release 不能關掉下一次剛拿到的連線。

      /// 等下一次更新進入判斷前的等待（避開前面讀檔的 I/O），再讓出一段時間。
      Future<void> settleInWait(ProviderContainer c) async {
        await waitUntil(() => waitingOf(c)?.checkingLogAccess ?? false);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      test('late release of an abandoned resolve', () async {
        final gate = Completer<LogAccessOutcome>();
        final first = _Ready(events: events);
        final second = _Ready();
        resolver.results
          ..add(() => gate.future)
          ..add(second.outcome);
        final (c, repo) = await setUpRepo();
        var run = repo.update();
        await waitUntil(() => resolver.calls.isNotEmpty);
        await repo.cancelCapture();
        await run;

        run = repo.update();
        await settleInWait(c);
        expect(resolver.calls, hasLength(1));
        gate.complete(first.outcome());
        await waitUntil(() => androidCapture.starts == 1);
        expect(first.released, 1);
        expect(resolver.calls, hasLength(2));
        sendAllPools();
        await run;
        expect(progressOf(c), isA<UpdateCompleted>());
      });

      test('late teardown of a capture that was still starting', () async {
        final first = _Ready(events: events);
        final second = _Ready();
        resolver.results
          ..add(first.outcome)
          ..add(second.outcome);
        final gate = androidCapture.startGate = Completer<void>();
        final (c, repo) = await setUpRepo();
        var run = repo.update();
        await waitUntil(() => androidCapture.starts == 1);
        await repo.cancelCapture();
        await run;

        run = repo.update();
        await settleInWait(c);
        expect(resolver.calls, hasLength(1));
        androidCapture.startGate = null;
        gate.complete();
        await waitUntil(() => androidCapture.starts == 2);
        expect(events, ['stop', 'release']);
        expect(resolver.calls, hasLength(2));
        sendAllPools();
        await run;
        expect(progressOf(c), isA<UpdateCompleted>());
      });

      test('a second cancel keeps the earlier pending teardown', () async {
        final gate = Completer<LogAccessOutcome>();
        final first = _Ready();
        resolver.results
          ..add(() => gate.future)
          ..add(_Ready().outcome);
        final (c, repo) = await setUpRepo();
        var run = repo.update();
        await waitUntil(() => resolver.calls.isNotEmpty);
        await repo.cancelCapture();
        await run;

        run = repo.update();
        await settleInWait(c);
        await repo.cancelCapture();
        await run;
        expect(progressOf(c), isNull);

        run = repo.update();
        await settleInWait(c);
        expect(resolver.calls, hasLength(1));
        gate.complete(first.outcome());
        await waitUntil(() => androidCapture.starts == 1);
        expect(first.released, 1);
        sendAllPools();
        await run;
        expect(progressOf(c), isA<UpdateCompleted>());
      });

      test(
        'cancel after the capture started stops it, then releases in the background',
        () async {
          // 取消時先停擷取（還原代理）才結束；release 可能卡在中斷連線，改在背景做，下一次判斷要等它。
          final first = _Ready(events: events);
          final releaseGate = first.releaseGate = Completer<void>();
          resolver.results
            ..add(first.outcome)
            ..add(_Ready().outcome);
          final (c, repo) = await setUpRepo();
          var run = repo.update();
          await waitUntil(() => androidCapture.starts == 1);
          await repo.cancelCapture();
          await run.timeout(const Duration(seconds: 1));
          expect(progressOf(c), isNull);
          expect(events, ['stop'], reason: 'the proxy is restored before done');
          var waited = false;
          unawaited(repo.waitAndroidTeardown().then((_) => waited = true));
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(waited, isFalse, reason: 'the settings page waits for it');

          run = repo.update();
          await settleInWait(c);
          expect(resolver.calls, hasLength(1));
          releaseGate.complete();
          await waitUntil(() => androidCapture.starts == 2);
          expect(waited, isTrue);
          expect(events, ['stop', 'release']);
          sendAllPools();
          await run;
          expect(progressOf(c), isA<UpdateCompleted>());
        },
      );

      test(
        'interrupted capture stops it, then releases in the background',
        () async {
          // 中斷時同樣先停擷取（還原代理）才顯示失敗；release 卡住時畫面不能停在停止中、沒有取消可按。
          final first = _Ready(events: events);
          final releaseGate = first.releaseGate = Completer<void>();
          resolver.results
            ..add(first.outcome)
            ..add(_Ready().outcome);
          final (c, repo) = await setUpRepo();
          var run = repo.update();
          await waitUntil(() => androidCapture.starts == 1);
          androidCapture.controller.addError(
            const CaptureFailure(CaptureFailureKind.interrupted),
          );
          await run.timeout(const Duration(seconds: 1));
          expect(
            ((progressOf(c)! as UpdateFailed).error as UpdateErrorCapture).kind,
            CaptureFailureKind.interrupted,
          );
          expect(events, ['stop'], reason: 'the proxy is restored before done');

          run = repo.update();
          await settleInWait(c);
          expect(resolver.calls, hasLength(1));
          releaseGate.complete();
          await waitUntil(() => androidCapture.starts == 2);
          expect(events, ['stop', 'release']);
          sendAllPools();
          await run;
          expect(progressOf(c), isA<UpdateCompleted>());
        },
      );
    },
  );

  group('overlay prompt at the first capture', () {
    /// 目前是否停在遊戲內提示詢問。
    bool asking(ProviderContainer c) => waitingOf(c)?.overlayPrompt ?? false;

    for (final method in [
      LogAccessMethod.wirelessDebugging,
      LogAccessMethod.root,
    ]) {
      test('asks once before starting when denied and not asked '
          '(${method.name})', () async {
        platform.overlay = OverlayPermission.denied;
        resolver.results.add(_Ready(method: method).outcome);
        final (c, repo) = await setUpRepo();
        final run = repo.update();
        await waitUntil(() => asking(c));
        expect(waitingOf(c)!.gamePackage, silverPalaceGooglePlayPackage);
        expect(androidCapture.starts, 0);

        await repo.overlayPromptSkip();
        await waitUntil(() => androidCapture.starts == 1);
        expect(overlayStore.value, isTrue);
        expect(asking(c), isFalse);
        expect(waitingOf(c)!.gamePackage, silverPalaceGooglePlayPackage);
        sendAllPools();
        await run;
        expect(progressOf(c), isA<UpdateCompleted>());
        expect(androidCapture.starts, 1);
      });
    }

    test('open settings continues only after returning', () async {
      final messages = <String>[];
      final sub = Logger.root.onRecord.listen((r) => messages.add(r.message));
      addTearDown(sub.cancel);
      platform.overlay = OverlayPermission.denied;
      resolver.results.add(_Ready().outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));

      await repo.overlayPromptOpenSettings();
      await pumpEventQueue();
      expect(androidCapture.starts, 0);
      expect(platform.overlaySettingsOpens, 1);
      expect(overlayStore.value, isTrue);
      expect(asking(c), isTrue);

      await repo.overlayPromptReturned();
      await waitUntil(() => androidCapture.starts == 1);
      expect(
        messages,
        contains(
          'overlay permission after settings granted=false '
          'source=capture',
        ),
      );
      sendAllPools();
      await run;
      expect(progressOf(c), isA<UpdateCompleted>());
    });

    test('a double tap opens the settings once', () async {
      platform.overlay = OverlayPermission.denied;
      resolver.results.add(_Ready().outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));

      await Future.wait([
        repo.overlayPromptOpenSettings(),
        repo.overlayPromptOpenSettings(),
      ]);
      expect(platform.overlaySettingsOpens, 1);

      await repo.cancelCapture();
      await run;
    });

    test('a failed open keeps asking and can be tried again', () async {
      final messages = <String>[];
      final sub = Logger.root.onRecord.listen((r) => messages.add(r.message));
      addTearDown(sub.cancel);
      platform
        ..overlay = OverlayPermission.denied
        ..overlayOpenOk = false;
      resolver.results.add(_Ready().outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));

      await repo.overlayPromptOpenSettings();
      await repo.overlayPromptReturned();
      await pumpEventQueue();
      expect(asking(c), isTrue);
      expect(androidCapture.starts, 0);
      expect(
        messages.where((m) => m.startsWith('overlay prompt opened settings')),
        isEmpty,
      );
      await repo.overlayPromptOpenSettings();
      expect(platform.overlaySettingsOpens, 2);

      await repo.cancelCapture();
      await run;
    });

    test('a resume after cancelling logs nothing and never starts', () async {
      final messages = <String>[];
      final sub = Logger.root.onRecord.listen((r) => messages.add(r.message));
      addTearDown(sub.cancel);
      platform.overlay = OverlayPermission.denied;
      final ready = _Ready();
      resolver.results.add(ready.outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));
      await repo.overlayPromptOpenSettings();

      final gate = platform.overlayGate = Completer<void>();
      final returned = repo.overlayPromptReturned();
      await repo.cancelCapture();
      await run;
      gate.complete();
      await returned;
      await repo.overlayPromptReturned();
      await repo.waitAndroidTeardown();
      expect(
        messages.where(
          (m) => m.startsWith('overlay permission after settings'),
        ),
        isEmpty,
      );
      expect(androidCapture.starts, 0);
      expect(ready.released, 1);
    });

    test(
      'a resume while saving the answer does not open settings later',
      () async {
        platform.overlay = OverlayPermission.denied;
        resolver.results.add(_Ready().outcome);
        final (c, repo) = await setUpRepo();
        final run = repo.update();
        await waitUntil(() => asking(c));

        final gate = overlayStore.markGate = Completer<void>();
        final open = repo.overlayPromptOpenSettings();
        await repo.overlayPromptReturned();
        gate.complete();
        await open;
        expect(platform.overlaySettingsOpens, 0);
        await waitUntil(() => androidCapture.starts == 1);
        sendAllPools();
        await run;
      },
    );

    test('a double resume logs the result once', () async {
      final messages = <String>[];
      final sub = Logger.root.onRecord.listen((r) => messages.add(r.message));
      addTearDown(sub.cancel);
      platform.overlay = OverlayPermission.denied;
      resolver.results.add(_Ready().outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));
      await repo.overlayPromptOpenSettings();

      await Future.wait([
        repo.overlayPromptReturned(),
        repo.overlayPromptReturned(),
      ]);
      await waitUntil(() => androidCapture.starts == 1);
      expect(
        messages.where(
          (m) => m.startsWith('overlay permission after settings'),
        ),
        hasLength(1),
      );
      sendAllPools();
      await run;
    });

    test('returned without opening settings is a no-op', () async {
      platform.overlay = OverlayPermission.denied;
      resolver.results.add(_Ready().outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));

      await repo.overlayPromptReturned();
      await pumpEventQueue();
      expect(asking(c), isTrue);
      expect(androidCapture.starts, 0);

      await repo.cancelCapture();
      await run;
    });

    for (final (label, permission, asked) in [
      ('granted', OverlayPermission.granted, false),
      ('unsupported', OverlayPermission.unsupported, false),
      ('already asked', OverlayPermission.denied, true),
    ]) {
      test('no prompt when $label', () async {
        platform.overlay = permission;
        resolver.results.add(_Ready().outcome);
        final (c, repo) = await setUpRepo();
        if (asked) {
          await overlayStore.markAsked();
        }
        final seen = <UpdateProgress?>[];
        c.listen(gachaRepositoryProvider, (_, s) => seen.add(s.progress));
        final run = repo.update();
        await waitUntil(() => androidCapture.starts == 1);
        sendAllPools();
        await run;
        expect(
          seen.whereType<WaitingForCapture>().where((w) => w.overlayPrompt),
          isEmpty,
        );
        expect(progressOf(c), isA<UpdateCompleted>());
      });
    }

    test('cancel during the prompt releases and never starts', () async {
      platform.overlay = OverlayPermission.denied;
      final ready = _Ready();
      resolver.results.add(ready.outcome);
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await waitUntil(() => asking(c));

      await repo.cancelCapture();
      await run;
      await repo.waitAndroidTeardown();
      expect(progressOf(c), isNull);
      expect(androidCapture.starts, 0);
      expect(ready.released, 1);
      expect(overlayStore.value, isFalse);
    });
  });
}
