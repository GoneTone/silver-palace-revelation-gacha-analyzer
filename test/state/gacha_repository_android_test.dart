import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/flutter_adb_session.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/root_shell.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/adb_pairing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';

import '../helpers/capture_fakes.dart';
import '../helpers/fake_gacha_fetcher.dart';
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
  }) async {
    aborts.add(abort);
    calls.add((preferred: preferred, force: forceDisableAfterUse));
    final f = results[(calls.length - 1).clamp(0, results.length - 1)];
    return f();
  }
}

/// 記錄 release 次數的 ready 結果。
class _Ready {
  /// 建立替身；[events] 與擷取替身共用。
  _Ready({this.events});

  /// 與擷取共用的事件順序紀錄（驗證先停擷取再 release）。
  final List<String>? events;

  /// release 被呼叫的次數。
  int released = 0;

  /// shell 執行函式（不會被真正呼叫，擷取是替身）。
  Future<Uint8List> exec(String command) async => Uint8List(0);

  /// 產生 [LogAccessReady]。
  LogAccessReady outcome() => LogAccessReady(
    exec: exec,
    method: LogAccessMethod.wirelessDebugging,
    game: silverPalaceGooglePlayPackage,
    release: () async {
      released++;
      events?.add('release');
      return false;
    },
  );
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
  late Directory tempDir;
  late GachaStorage storage;
  late _FakeResolver resolver;
  late ScriptedAndroidCapture androidCapture;
  late ScriptedCapture capture;
  late FakeGachaFetcher fetcher;
  late List<String> events;

  /// 這些卡池的已存 token 會被伺服器拒絕。
  late Set<String> rejectedPools;

  /// 每次重讀配對狀態時 release 過的次數。
  late List<int> pairingReads;

  /// 目前測試的 ready 替身（配對狀態重讀時記下它 release 過幾次）。
  _Ready? current;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_android_');
    SharedPreferences.setMockInitialValues({});
    storage = GachaStorage(tempDir);
    resolver = _FakeResolver();
    events = [];
    androidCapture = ScriptedAndroidCapture(events);
    capture = ScriptedCapture();
    rejectedPools = {};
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
}
