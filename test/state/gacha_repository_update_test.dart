import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

/// 攔截一啟動就丟錯的 fake（模擬擷取啟動失敗）。
class _ThrowingCapture implements GachaCapture {
  /// `start()` 被呼叫的次數。
  int starts = 0;

  @override
  CaptureSession start() {
    starts++;
    return CaptureSession(
      credentials: Stream.error(StateError('boom')),
      stop: () async {},
    );
  }
}

/// [poolId] 的測試憑證（預設限時劇目 2001）。
GachaCredential _cred([String poolId = '2001']) =>
    testCredential(poolId: poolId, roleId: '701000000');

/// 跑一次更新，擷取到 [creds]（預設只有 2001）。
Future<void> _update(ProviderContainer c, [List<GachaCredential>? creds]) =>
    updateWithCapture(
      c.read(gachaRepositoryProvider.notifier),
      c.read(gachaCaptureProvider) as ScriptedCapture,
      creds ?? [_cred()],
    );

/// 一筆破幕紀錄（達妮婭）的 API 原始資料。
Map<String, dynamic> _row() => {
  'pool_type_name': '限時劇目',
  'item_name': '達妮婭',
  'item_type_name': '角色',
  'level': 4,
  'date': '2026-05-21 10:39:03',
};

/// 以 [rows] 決定各卡池回傳資料的抓取器。
FakeGachaFetcher _fetcherWith(
  Future<List<Map<String, dynamic>>> Function(GachaCredential cred) rows,
) => FakeGachaFetcher(
  (cred) async => FetchedPoolResult([
    for (final row in await rows(cred))
      GachaRecord.fromApiJson(
        row,
        cardPoolType: cred.poolId,
        languageCode: cred.languageCode,
      ),
  ]),
);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_update_');
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  ProviderContainer makeContainer({
    required GachaStorage storage,
    GachaCapture? capture,
    GachaFetcher? fetcher,
  }) => ProviderContainer(
    overrides: [
      gachaStorageProvider.overrideWithValue(storage),
      gachaCaptureProvider.overrideWithValue(capture ?? ScriptedCapture()),
      gachaFetcherProvider.overrideWithValue(
        fetcher ?? _fetcherWith((_) async => const []),
      ),
      cancellableHttpClientFactoryProvider.overrideWithValue(
        () => CancellableHttpClient(
          client: MockClient((_) async => http.Response('{}', 200)),
          cancel: () {},
        ),
      ),
    ],
  );

  test(
    'happy path: the captured pool is fetched, stored, UpdateCompleted',
    () async {
      final storage = GachaStorage(tempDir);
      final fetcher = _fetcherWith((_) async => [_row()]);
      final container = makeContainer(storage: storage, fetcher: fetcher);
      addTearDown(container.dispose);
      await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();

      await _update(container);

      expect(fetcher.fetchedPools, ['2001']);
      final progress = container.read(gachaRepositoryProvider).progress;
      expect(progress, isA<UpdateCompleted>());
      expect((progress as UpdateCompleted).totalNewRecords, 1);
      expect(progress.fromRecordUpdate, isTrue);
      final state = container.read(gachaRepositoryProvider);
      expect(state.activeUid, '701000000');
      expect(state.byUid['701000000']!.banners['2001'], hasLength(1));
      expect(state.byUid['701000000']!.languageCode, 'zh-Hant');
    },
  );

  group('超過官方保留期未更新', () {
    /// 準備 pool 2001 只有一筆舊紀錄的存檔，[lastUpdated] 為上次同步時間。
    Future<GachaStorage> seed(DateTime lastUpdated) async {
      final storage = GachaStorage(tempDir);
      await storage.save(
        BannerStorage(
          playerId: '701000000',
          languageCode: 'zh-Hant',
          lastUpdated: lastUpdated,
          banners: {
            '2001': [
              GachaRecord(
                level: 4,
                resourceType: '角色',
                cardPoolType: '限時劇目',
                name: '舊角色',
                time: DateTime(2024, 12, 31, 20),
                languageCode: 'zh-Hant',
              ),
            ],
          },
        ),
      );
      return storage;
    }

    /// 擷取到 2001 並回一筆新紀錄跑一次更新，回傳完成狀態。
    Future<(UpdateCompleted, ProviderContainer)> runUpdate(
      GachaStorage storage,
    ) async {
      final container = makeContainer(
        storage: storage,
        fetcher: _fetcherWith((_) async => [_row()]),
      );
      addTearDown(container.dispose);
      await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();
      await _update(container);
      final progress = container.read(gachaRepositoryProvider).progress;
      expect(progress, isA<UpdateCompleted>());
      return (progress as UpdateCompleted, container);
    }

    test('新舊不重疊 → 舊紀錄保留，並回報缺口卡池', () async {
      final storage = await seed(DateTime.utc(2025, 1, 1));
      final (done, container) = await runUpdate(storage);

      final pool = container
          .read(gachaRepositoryProvider)
          .byUid['701000000']!
          .banners['2001']!;
      expect(pool.map((r) => r.name), ['達妮婭', '舊角色']);
      expect(done.retentionGapBanners, ['gachaTypeLimitedRepertoire']);
    });

    test('上次同步仍在保留期內 → 不回報缺口', () async {
      final storage = await seed(DateTime.now().toUtc());
      final (done, _) = await runUpdate(storage);
      expect(done.retentionGapBanners, isEmpty);
    });
  });

  test('UpdateCompleted.fromRecordUpdate defaults to false', () {
    final done = UpdateCompleted(
      totalNewRecords: 0,
      failedBanners: const [],
      updatedAt: DateTime.utc(2026),
      itemImagesDownloaded: 0,
    );
    expect(done.fromRecordUpdate, isFalse);
  });

  test('uncaptured pools are neither fetched nor cleared', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '701000000',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.now().toUtc(),
        banners: {
          '1001': [
            GachaRecord(
              level: 4,
              resourceType: '角色',
              cardPoolType: '常駐劇目',
              name: '舊角色',
              time: DateTime(2026, 5, 1, 20),
              languageCode: 'zh-Hant',
            ),
          ],
        },
      ),
    );
    final fetcher = _fetcherWith((_) async => [_row()]);
    final container = makeContainer(storage: storage, fetcher: fetcher);
    addTearDown(container.dispose);
    await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();

    await _update(container);

    expect(fetcher.fetchedPools, ['2001']);
    expect(
      container.read(gachaRepositoryProvider).progress,
      isA<UpdateCompleted>(),
    );
    final banners = container
        .read(gachaRepositoryProvider)
        .byUid['701000000']!
        .banners;
    expect(banners['1001']!.map((r) => r.name), ['舊角色']);
    expect(banners['2001'], hasLength(1));
  });

  test(
    'every fetched pool failing → UpdateFailed(UpdateErrorGachaFailed)',
    () async {
      final capture = ScriptedCapture();
      final container = makeContainer(
        storage: GachaStorage(tempDir),
        capture: capture,
        fetcher: FakeGachaFetcher(
          (_) => Future.error(const GachaApiException(-1, 'x')),
        ),
      );
      addTearDown(container.dispose);
      await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();

      await _update(container, [_cred(), _cred('3001')]);

      expect(capture.starts, 1);
      final progress = container.read(gachaRepositoryProvider).progress;
      expect(progress, isA<UpdateFailed>());
      expect((progress as UpdateFailed).error, isA<UpdateErrorGachaFailed>());
      expect((progress.error as UpdateErrorGachaFailed).code, -1);
    },
  );

  test('a failing pool keeps its old records and is reported', () async {
    final fetcher = _fetcherWith(
      (cred) async => cred.poolId == '3001'
          ? throw const GachaApiException(-1, 'x')
          : [_row()],
    );
    final container = makeContainer(
      storage: GachaStorage(tempDir),
      fetcher: fetcher,
    );
    addTearDown(container.dispose);
    await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();

    await _update(container, [_cred(), _cred('3001')]);

    expect(fetcher.fetchedPools, ['2001', '3001']);
    final progress = container.read(gachaRepositoryProvider).progress;
    expect(progress, isA<UpdateCompleted>());
    expect((progress as UpdateCompleted).failedBanners, hasLength(1));
    expect(
      container
          .read(gachaRepositoryProvider)
          .byUid['701000000']!
          .banners['2001'],
      hasLength(1),
    );
  });

  test('all pools empty → UpdateErrorNoRecords', () async {
    final container = makeContainer(storage: GachaStorage(tempDir));
    addTearDown(container.dispose);
    await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();

    await _update(container);

    final progress = container.read(gachaRepositoryProvider).progress;
    expect(progress, isA<UpdateFailed>());
    expect((progress as UpdateFailed).error, isA<UpdateErrorNoRecords>());
  });

  test('capture error fails the update instead of waiting for a log', () async {
    final capture = _ThrowingCapture();
    final container = makeContainer(
      storage: GachaStorage(tempDir),
      capture: capture,
    );
    addTearDown(container.dispose);
    final repo = container.read(gachaRepositoryProvider.notifier);
    await repo.waitForBootstrap();

    await repo.update().timeout(const Duration(seconds: 5));
    expect(
      container.read(gachaRepositoryProvider).progress,
      isA<UpdateFailed>(),
    );

    // 失敗後要釋放更新鎖，再按一次會重新擷取。
    await repo.update().timeout(const Duration(seconds: 5));
    expect(capture.starts, 2);
  });
}
