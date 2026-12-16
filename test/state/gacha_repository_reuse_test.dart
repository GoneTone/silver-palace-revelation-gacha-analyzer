import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';

import '../helpers/capture_fakes.dart';
import '../helpers/fake_gacha_fetcher.dart';
import '../helpers/wait_until.dart';

/// 側欄順序的 5 個卡池。
const _allPools = ['2001', '3001', '1001', '1002', '4001'];

/// 帳號 A。
const _a = '123456789';

/// 帳號 B。
const _b = '987654321';

/// 帳號 [roleId] 在卡池 [poolId] 的憑證，token 為 [token]。
GachaCredential _cred(
  String poolId, {
  String roleId = _a,
  String token = 'tok',
}) => GachaCredential.fromJson({
  ...testCredential(poolId: poolId, roleId: roleId).toJson(),
  'access_token': token,
})!;

/// 卡池 [poolId] 抓到的一筆新紀錄（名稱帶上卡池與 token，方便辨認來源）。
GachaRecord _fresh(GachaCredential cred) => GachaRecord(
  level: 1,
  resourceType: '角色',
  cardPoolType: cred.poolId,
  name: '${cred.roleId}-${cred.poolId}-${cred.accessToken}',
  time: DateTime(2026, 12, 15, 12),
  languageCode: 'zh-Hant',
);

void main() {
  late Directory tempDir;
  late GachaStorage storage;
  late ScriptedCapture capture;
  late FakeGachaFetcher fetcher;

  /// 這些 token 會被伺服器拒絕。
  late Set<String> rejectedTokens;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_reuse_');
    SharedPreferences.setMockInitialValues({});
    storage = GachaStorage(tempDir);
    capture = ScriptedCapture();
    rejectedTokens = {};
    fetcher = FakeGachaFetcher((cred) async {
      if (rejectedTokens.contains('${cred.poolId}/${cred.accessToken}')) {
        throw const GachaApiException(-1, 'invalid_ticket');
      }
      return FetchedPoolResult([_fresh(cred)]);
    });
  });
  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  /// 帳號 [uid] 的本機資料：[debut] 筆首演紀錄，其他池空；讓它成為目前帳號。
  Future<void> seedAccount(String uid, {int debut = 0}) => storage.save(
    BannerStorage(
      playerId: uid,
      languageCode: 'zh-Hant',
      lastUpdated: DateTime.utc(2026, 12, 1),
      banners: {
        for (final t in gachaTypes) t.key: <GachaRecord>[],
        '4001': [
          for (var i = 0; i < debut; i++)
            GachaRecord(
              level: 0,
              resourceType: '角色',
              cardPoolType: '4001',
              name: 'debut$i',
              time: DateTime(2026, 1, 1).add(Duration(minutes: i)),
              languageCode: 'zh-Hant',
            ),
        ],
      },
    ),
  );

  /// 為帳號 [uid] 存 [pools] 的 token（token 值為 `tok`）。
  Future<void> seedTokens(String uid, List<String> pools) =>
      storage.putPoolCredentials(uid, {
        for (final p in pools) p: _cred(p, roleId: uid),
      });

  /// 建立容器並等 bootstrap 完成。
  Future<(ProviderContainer, GachaRepository)> setUpRepo() async {
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(capture),
        gachaFetcherProvider.overrideWithValue(fetcher),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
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

  /// 卡池 [poolId] 的名稱 key。
  String nameOf(String poolId) => gachaTypeFor(poolId).nameKey;

  test('valid stored tokens update without opening capture', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    final (c, repo) = await setUpRepo();

    await repo.update();

    expect(capture.starts, 0);
    expect(fetcher.fetchedPools, _allPools);
    final done = progressOf(c)! as UpdateCompleted;
    expect(done.failedBanners, isEmpty);
    expect(done.totalNewRecords, 5);
  });

  test('debut is not requested once 50 local debut records exist', () async {
    await seedAccount(_a, debut: 50);
    await seedTokens(_a, ['2001', '3001', '1001', '1002']);
    final (c, repo) = await setUpRepo();

    await repo.update();

    expect(capture.starts, 0);
    expect(fetcher.fetchedPools, ['2001', '3001', '1001', '1002']);
    expect(progressOf(c), isA<UpdateCompleted>());
  });

  test(
    'rejected stored tokens open capture with fetched pools pre-ticked',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      rejectedTokens = {'3001/tok'};
      final (c, repo) = await setUpRepo();

      final run = repo.update();
      await waitUntil(() => progressOf(c) is WaitingForCapture);
      final waiting = progressOf(c)! as WaitingForCapture;
      expect(waiting.neededPools, _allPools);
      expect(waiting.obtainedPools, {'2001', '1001', '1002', '4001'});

      capture.controller.add(_cred('3001', token: 'new'));
      await run;

      expect(fetcher.fetchedPools, [..._allPools, '3001']);
      expect((progressOf(c)! as UpdateCompleted).failedBanners, isEmpty);
      expect(
        (await storage.loadPoolCredentials(_a))['3001']!.accessToken,
        'new',
      );
      final saved = await storage.load(_a);
      expect(saved!.banners['3001']!.single.name, '$_a-3001-new');
    },
  );

  test('Finish without new tokens completes with the stored pools', () async {
    await seedAccount(_a);
    await seedTokens(_a, ['2001', '3001', '1001', '1002']);
    final (c, repo) = await setUpRepo();

    final run = repo.update();
    await waitUntil(() => progressOf(c) is WaitingForCapture);
    final waiting = progressOf(c)! as WaitingForCapture;
    expect(waiting.obtainedPools, {'2001', '3001', '1001', '1002'});

    repo.finishCapture();
    await run;

    expect(fetcher.fetchedPools, ['2001', '3001', '1001', '1002']);
    final done = progressOf(c)! as UpdateCompleted;
    expect(done.failedBanners, isEmpty);
    expect(done.totalNewRecords, 4);
  });

  test(
    'cancel during recapture keeps round one and lists rejected pools as failed',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      rejectedTokens = {'3001/tok'};
      final (c, repo) = await setUpRepo();

      final run = repo.update();
      await waitUntil(() => progressOf(c) is WaitingForCapture);
      await repo.cancelCapture();
      await run;

      final done = progressOf(c)! as UpdateCompleted;
      expect(done.failedBanners, [nameOf('3001')]);
      final saved = await storage.load(_a);
      for (final p in ['2001', '1001', '1002', '4001']) {
        expect(saved!.banners[p], hasLength(1), reason: p);
      }
      expect(saved!.banners['3001'], isEmpty);
    },
  );

  test(
    'cancel during recapture with nothing fetched clears progress',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      rejectedTokens = {for (final p in _allPools) '$p/tok'};
      final (c, repo) = await setUpRepo();

      final run = repo.update();
      await waitUntil(() => progressOf(c) is WaitingForCapture);
      expect((progressOf(c)! as WaitingForCapture).obtainedPools, isEmpty);
      await repo.cancelCapture();
      await run;

      expect(progressOf(c), isNull);
      final saved = await storage.load(_a);
      expect(saved!.banners.values.every((l) => l.isEmpty), isTrue);
    },
  );

  test(
    'a pool rejected again after recapture fails without a second capture',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      rejectedTokens = {'3001/tok', '3001/new'};
      final (c, repo) = await setUpRepo();

      final run = repo.update();
      await waitUntil(() => progressOf(c) is WaitingForCapture);
      capture.controller.add(_cred('3001', token: 'new'));
      await run;

      expect(capture.starts, 1);
      expect((progressOf(c)! as UpdateCompleted).failedBanners, [
        nameOf('3001'),
      ]);
    },
  );

  test(
    'recapture from another account saves the first account and updates the captured one',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      rejectedTokens = {'3001/tok'};
      final (c, repo) = await setUpRepo();

      final run = repo.update();
      await waitUntil(() => progressOf(c) is WaitingForCapture);
      capture.controller.add(_cred('2001', roleId: _b, token: 'b'));
      await pumpEventQueue();
      final waiting = progressOf(c)! as WaitingForCapture;
      expect(waiting.neededPools, _allPools);
      expect(waiting.obtainedPools, {'2001'});

      repo.finishCapture();
      await run;

      final savedA = await storage.load(_a);
      for (final p in ['2001', '1001', '1002', '4001']) {
        expect(savedA!.banners[p]!.single.name, '$_a-$p-tok', reason: p);
      }
      expect(savedA!.banners['3001'], isEmpty);
      final savedB = await storage.load(_b);
      expect(savedB!.allRecords.map((r) => r.name), ['$_b-2001-b']);
      final state = c.read(gachaRepositoryProvider);
      expect(state.activeUid, _b);
      expect((state.progress! as UpdateCompleted).totalNewRecords, 1);
      expect(state.byUid[_a]!.banners['2001']!.single.name, '$_a-2001-tok');
    },
  );

  test('forceRecapture ignores stored tokens', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    final (c, repo) = await setUpRepo();

    final run = repo.forceRecaptureAndUpdate();
    await waitUntil(() => progressOf(c) is WaitingForCapture);
    expect(progressOf(c), isA<WaitingForCapture>());
    expect(fetcher.fetchedPools, isEmpty);
    expect(capture.starts, 1);

    await repo.cancelCapture();
    await run;
  });

  test('no stored tokens opens capture for every needed pool', () async {
    await seedAccount(_a);
    final (c, repo) = await setUpRepo();

    final run = repo.update();
    await waitUntil(() => progressOf(c) is WaitingForCapture);
    final waiting = progressOf(c)! as WaitingForCapture;
    expect(waiting.neededPools, _allPools);
    expect(waiting.obtainedPools, isEmpty);

    await repo.cancelCapture();
    await run;
  });
  test(
    'network errors on every stored pool show the network error without capture',
    () async {
      // 首演從沒存過 token 也一樣：斷網時開擷取沒有用。
      await seedAccount(_a);
      await seedTokens(_a, ['2001', '3001', '1001', '1002']);
      fetcher = FakeGachaFetcher((_) async => throw http.ClientException('x'));
      final (c, repo) = await setUpRepo();

      await repo.update();

      expect(capture.starts, 0);
      expect((progressOf(c)! as UpdateFailed).error, isA<UpdateErrorNetwork>());
    },
  );

  test('a timed-out stored pool fails without opening capture', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    fetcher = FakeGachaFetcher((cred) async {
      if (cred.poolId == '3001') throw TimeoutException('x');
      return FetchedPoolResult([_fresh(cred)]);
    });
    final (c, repo) = await setUpRepo();

    await repo.update();

    expect(capture.starts, 0);
    expect((progressOf(c)! as UpdateCompleted).failedBanners, [nameOf('3001')]);
  });

  test('a TLS error fails only that pool', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    fetcher = FakeGachaFetcher((cred) async {
      if (cred.poolId == '3001') throw const HandshakeException('x');
      return FetchedPoolResult([_fresh(cred)]);
    });
    final (c, repo) = await setUpRepo();

    await repo.update();

    expect((progressOf(c)! as UpdateCompleted).failedBanners, [nameOf('3001')]);
  });

  test('TLS errors on every pool show the network error', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    fetcher = FakeGachaFetcher(
      (_) async => throw const HandshakeException('x'),
    );
    final (c, repo) = await setUpRepo();

    await repo.update();

    expect((progressOf(c)! as UpdateFailed).error, isA<UpdateErrorNetwork>());
  });

  test(
    'a rejected pool still opens capture when others fail to connect',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      fetcher = FakeGachaFetcher((cred) async {
        if (cred.poolId == '3001') {
          throw const GachaApiException(-1, 'gacha_login_expired');
        }
        throw http.ClientException('x');
      });
      final (c, repo) = await setUpRepo();

      final run = repo.update();
      await waitUntil(() => progressOf(c) is WaitingForCapture);
      expect(capture.starts, 1);
      await repo.cancelCapture();
      await run;
    },
  );

  test('capture failure after round one keeps the fetched pools', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    rejectedTokens = {'3001/tok'};
    final (c, repo) = await setUpRepo();

    final run = repo.update();
    await waitUntil(() => progressOf(c) is WaitingForCapture);
    await capture.controller.close();
    await run;

    expect(
      (progressOf(c)! as UpdateFailed).error,
      isA<UpdateErrorCapture>().having(
        (e) => e.kind,
        'kind',
        CaptureFailureKind.interrupted,
      ),
    );
    final saved = await storage.load(_a);
    for (final p in ['2001', '1001', '1002', '4001']) {
      expect(saved!.banners[p], hasLength(1), reason: p);
    }
  });

  test(
    'cancel while fetching with stored tokens saves nothing and keeps tokens',
    () async {
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      final gate = Completer<void>();
      late GachaRepository repoRef;
      fetcher = FakeGachaFetcher((cred) async {
        if (cred.poolId == '1001') {
          await gate.future;
          throw http.ClientException('closed');
        }
        return FetchedPoolResult([_fresh(cred)]);
      });
      final (c, repo) = await setUpRepo();
      repoRef = repo;

      final run = repo.update();
      await waitUntil(() => fetcher.fetchedPools.contains('1001'));
      repoRef.cancelPreparing();
      expect((progressOf(c)! as FetchingBanner).stopping, isTrue);
      gate.complete();
      await run;

      expect(progressOf(c), isNull);
      expect(capture.starts, 0);
      final saved = await storage.load(_a);
      expect(saved!.banners.values.every((l) => l.isEmpty), isTrue);
      expect((await storage.loadPoolCredentials(_a)).keys, _allPools);
    },
  );

  test('cancel right after the last pool saves nothing', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    late GachaRepository repoRef;
    fetcher = FakeGachaFetcher((cred) async {
      if (cred.poolId == '4001') repoRef.cancelPreparing();
      return FetchedPoolResult([_fresh(cred)]);
    });
    final (c, repo) = await setUpRepo();
    repoRef = repo;

    await repo.update();

    expect(progressOf(c), isNull);
    final saved = await storage.load(_a);
    expect(saved!.banners.values.every((l) => l.isEmpty), isTrue);
  });

  test('cancel while preparing does not open capture', () async {
    await seedAccount(_a);
    final (c, repo) = await setUpRepo();

    final run = repo.update();
    repo.cancelPreparing();
    await run;

    expect(capture.starts, 0);
    expect(progressOf(c), isNull);
  });
  test(
    'cancel during the last failing pool clears instead of failing',
    () async {
      // 強制關閉 client 時，進行中的請求可能丟出不是 ClientException 的錯誤。
      await seedAccount(_a);
      await seedTokens(_a, _allPools);
      late GachaRepository repoRef;
      fetcher = FakeGachaFetcher((cred) async {
        if (cred.poolId == '4001') repoRef.cancelPreparing();
        throw TimeoutException('x');
      });
      final (c, repo) = await setUpRepo();
      repoRef = repo;

      await repo.update();

      expect(progressOf(c), isNull);
    },
  );

  test('pages reported after cancel keep the cancel button disabled', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    late GachaRepository repoRef;
    late ProviderContainer container;
    bool? stoppingOnNextPool;
    fetcher = FakeGachaFetcher((cred) async {
      if (cred.poolId == '1001') repoRef.cancelPreparing();
      if (cred.poolId == '1002') {
        stoppingOnNextPool =
            (progressOf(container)! as FetchingBanner).stopping;
      }
      return FetchedPoolResult([_fresh(cred)]);
    });
    final (c, repo) = await setUpRepo();
    repoRef = repo;
    container = c;

    await repo.update();

    expect(stoppingOnNextPool, isTrue);
  });

  test('a failed round-one save still shows the capture failure', () async {
    await seedAccount(_a);
    await seedTokens(_a, _allPools);
    rejectedTokens = {'3001/tok'};
    storage = _FailingSaveStorage(tempDir);
    final (c, repo) = await setUpRepo();

    final run = repo.update();
    await waitUntil(() => progressOf(c) is WaitingForCapture);
    await capture.controller.close();
    await run;

    expect((progressOf(c)! as UpdateFailed).error, isA<UpdateErrorCapture>());
  });
}

/// 存檔一律失敗的儲存層。
class _FailingSaveStorage extends GachaStorage {
  /// 建立 [_FailingSaveStorage]。
  _FailingSaveStorage(super.baseDir);

  @override
  Future<void> save(BannerStorage data) async =>
      throw const FileSystemException('simulated save failure');
}
