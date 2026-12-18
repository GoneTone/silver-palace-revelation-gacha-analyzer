import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';

import '../helpers/capture_fakes.dart';
import '../helpers/fake_gacha_fetcher.dart';

/// `start()` 直接丟例外的擷取。
class _ThrowingCapture implements GachaCapture {
  @override
  CaptureSession start() => throw StateError('boom');
}

/// 側欄順序的 5 個卡池。
const _allPools = ['2001', '3001', '1001', '1002', '4001'];

void main() {
  late Directory tempDir;
  late ScriptedCapture capture;
  late FakeGachaFetcher fetcher;
  int? stopsAtFirstFetch;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_capture_');
    SharedPreferences.setMockInitialValues({});
    capture = ScriptedCapture();
    stopsAtFirstFetch = null;
    fetcher = FakeGachaFetcher((_) async {
      stopsAtFirstFetch ??= capture.stops;
      return const FetchedPoolResult([]);
    });
  });
  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  /// 建立容器並等 bootstrap 完成，回傳 repository。
  Future<(ProviderContainer, GachaRepository)> setUpRepo({
    GachaCapture? withCapture,
  }) async {
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
        gachaCaptureProvider.overrideWithValue(withCapture ?? capture),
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

  /// 存一個首演劇目有 [count] 筆紀錄的帳號 [playerId]。
  Future<void> seedDebut(int count, {String playerId = '123456789'}) =>
      GachaStorage(tempDir).save(
        BannerStorage(
          playerId: playerId,
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026),
          banners: {
            '4001': [
              for (var i = 0; i < count; i++)
                GachaRecord(
                  level: 3,
                  resourceType: '角色',
                  cardPoolType: '首演劇目',
                  name: 'item$i',
                  time: DateTime(2026, 1, 1).add(Duration(minutes: i)),
                  languageCode: 'zh-Hant',
                ),
            ],
          },
        ),
      );

  /// 目前的進度。
  UpdateProgress? progressOf(ProviderContainer c) =>
      c.read(gachaRepositoryProvider).progress;

  test('first capture waits for all five pools in rail order', () async {
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);

    expect((progressOf(c)! as WaitingForCapture).neededPools, _allPools);

    await repo.cancelCapture();
    await run;
  });

  test('skips the debut pool once 50 of its records are stored', () async {
    for (final (count, included) in [(50, false), (49, true)]) {
      await seedDebut(count);
      final (c, repo) = await setUpRepo();
      final startsBefore = capture.starts;
      final run = repo.update();
      await capture.waitForStarts(startsBefore + 1);

      final needed = (progressOf(c)! as WaitingForCapture).neededPools;
      expect(needed.contains('4001'), included, reason: '$count records');

      await repo.cancelCapture();
      await run;
    }
  });

  test('re-evaluates the debut pool for the captured account', () async {
    await seedDebut(50);
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);
    expect(
      (progressOf(c)! as WaitingForCapture).neededPools.contains('4001'),
      isFalse,
    );

    capture.controller.add(testCredential(poolId: '2001', roleId: '987654321'));
    await pumpEventQueue();
    expect((progressOf(c)! as WaitingForCapture).neededPools, _allPools);

    await repo.cancelCapture();
    await run;
  });

  test('auto-finishes without the debut pool when the captured account '
      'already filled it', () async {
    await seedDebut(0, playerId: '111111111');
    await seedDebut(50);
    final (c, repo) = await setUpRepo();
    await repo.setActiveUid('111111111');
    final run = repo.update();
    await capture.waitForStarts(1);
    expect((progressOf(c)! as WaitingForCapture).neededPools, _allPools);

    for (final pool in ['2001', '3001', '1001', '1002']) {
      capture.controller.add(testCredential(poolId: pool));
    }
    await run;

    expect(fetcher.fetchedPools, ['2001', '3001', '1001', '1002']);
  });

  test('marks each arriving pool as obtained', () async {
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);

    capture.controller.add(testCredential(poolId: '3001'));
    await pumpEventQueue();
    expect((progressOf(c)! as WaitingForCapture).obtainedPools, {'3001'});

    await repo.cancelCapture();
    await run;
  });

  test(
    'auto-finishes when every needed pool arrived and stops before fetching',
    () async {
      final (_, repo) = await setUpRepo();
      final run = repo.update();
      await capture.waitForStarts(1);

      for (final pool in _allPools.reversed) {
        capture.controller.add(testCredential(poolId: pool));
      }
      await run;

      expect(fetcher.fetchedPools, _allPools);
      expect(stopsAtFirstFetch, 1);
    },
  );

  test('finish fetches only the pools obtained so far', () async {
    final (_, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);

    await captureAndFinish(repo, capture, [
      testCredential(poolId: '1001'),
      testCredential(poolId: '2001'),
    ]);
    await run;

    expect(fetcher.fetchedPools, ['2001', '1001']);
  });

  test('finish with no pools does nothing', () async {
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);

    repo.finishCapture();
    await pumpEventQueue();
    expect(progressOf(c), isA<WaitingForCapture>());
    expect(capture.stops, 0);

    await repo.cancelCapture();
    await run;
  });

  test('cancel clears progress without fetching', () async {
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);
    capture.controller.add(testCredential(poolId: '2001'));
    await pumpEventQueue();

    await repo.cancelCapture();
    await run;

    expect(progressOf(c), isNull);
    expect(fetcher.fetchedPools, isEmpty);
    expect(capture.stops, 1);
  });

  test('start failure shows its specific error', () async {
    final (c, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);

    capture.controller.addError(
      const CaptureFailure(CaptureFailureKind.certInstall),
    );
    await run;

    final progress = progressOf(c)! as UpdateFailed;
    expect(
      (progress.error as UpdateErrorCapture).kind,
      CaptureFailureKind.certInstall,
    );
    expect(capture.stops, 1);

    repo.clearProgress();
    final again = repo.update();
    await capture.waitForStarts(2);
    expect(capture.starts, 2);
    await repo.cancelCapture();
    await again;
  });

  test(
    'interrupted capture fails without fetching and stops the session',
    () async {
      final (c, repo) = await setUpRepo();
      final run = repo.update();
      await capture.waitForStarts(1);
      capture.controller.add(testCredential(poolId: '2001'));
      await pumpEventQueue();

      capture.controller.addError(
        const CaptureFailure(CaptureFailureKind.interrupted),
      );
      await run;

      final progress = progressOf(c)! as UpdateFailed;
      expect(
        (progress.error as UpdateErrorCapture).kind,
        CaptureFailureKind.interrupted,
      );
      expect(fetcher.fetchedPools, isEmpty);
      expect(capture.stops, 1);
    },
  );

  test(
    'marks the waiting screen as stopping until the capture stops',
    () async {
      final (c, repo) = await setUpRepo();
      capture.stopGate = Completer<void>();
      final run = repo.update();
      await capture.waitForStarts(1);
      capture.controller.add(testCredential(poolId: '2001'));
      await pumpEventQueue();
      expect((progressOf(c)! as WaitingForCapture).stopping, isFalse);

      repo.finishCapture();
      await pumpEventQueue();
      final waiting = progressOf(c)! as WaitingForCapture;
      expect(waiting.stopping, isTrue);
      expect(waiting.obtainedPools, {'2001'});

      capture.stopGate!.complete();
      await run;
    },
  );

  test('cancel after auto-finish is ignored', () async {
    final (_, repo) = await setUpRepo();
    final run = repo.update();
    await capture.waitForStarts(1);
    for (final pool in _allPools) {
      capture.controller.add(testCredential(poolId: pool));
    }
    await pumpEventQueue();

    await repo.cancelCapture();
    await run;

    expect(fetcher.fetchedPools, _allPools);
    expect(capture.stops, 1);
  });

  test('capture start throwing synchronously fails the update', () async {
    final (c, repo) = await setUpRepo(withCapture: _ThrowingCapture());

    await repo.update();

    final progress = progressOf(c)! as UpdateFailed;
    expect(
      (progress.error as UpdateErrorCapture).kind,
      CaptureFailureKind.startFailed,
    );
  });

  test(
    'capture start throwing synchronously skips the stopping state',
    () async {
      final (c, repo) = await setUpRepo(withCapture: _ThrowingCapture());
      final seen = <UpdateProgress?>[];
      c.listen(gachaRepositoryProvider, (_, s) => seen.add(s.progress));

      await repo.update();

      expect(
        seen.whereType<WaitingForCapture>().where((w) => w.stopping),
        isEmpty,
      );
      expect(seen.last, isA<UpdateFailed>());
    },
  );
}
