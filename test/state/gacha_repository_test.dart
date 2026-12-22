import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/accounts_bundle.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/settings_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../helpers/capture_fakes.dart';
import '../helpers/wait_until.dart';
import '../helpers/fake_gacha_fetcher.dart';
import '../helpers/gacha_record_helpers.dart';

/// 不會送出任何憑證的擷取（用在不跑更新的測試）。
class _FakeCapture implements GachaCapture {
  @override
  CaptureSession start() =>
      CaptureSession(credentials: const Stream.empty(), stop: () async {});
}

/// 測試用虛假憑證。
GachaCredential _fakeCred() => testCredential(roleId: '100000001');

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('repo_test_');
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('bootstrap load 空目錄 → state 為空', () async {
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async {
              throw 'unreachable';
            }),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final initial = container.read(gachaRepositoryProvider);
    expect(initial.activeUid, isNull);
    expect(initial.byUid, isEmpty);

    // 等 bootstrap fire-and-forget 完成
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final after = container.read(gachaRepositoryProvider);
    expect(after.activeUid, isNull);
  });

  test('bootstrap load 有 2 個 UID 檔 → activeUid = 較新者', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9), // 較新
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final state = container.read(gachaRepositoryProvider);
    expect(state.knownUids.toSet(), {'100000001', '100000002'});
    expect(state.activeUid, '100000002');
  });

  test('update() 立刻進到 Preparing，讀完已存 token 後進到等待擷取', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    // 用一個永遠不 complete 的 Completer 阻塞抓取，state 停在首池抓取。
    final block = Completer<FetchedPoolResult>();
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(ScriptedCapture()),
        gachaFetcherProvider.overrideWithValue(
          FakeGachaFetcher((_) => block.future),
        ),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {
              if (!block.isCompleted) {
                block.completeError(http.ClientException('cancelled'));
              }
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // bootstrap

    final notifier = container.read(gachaRepositoryProvider.notifier);
    final updateFut = notifier.update();

    // update() 在第一個 await 之前同步進到 Preparing；此刻尚未跑任何
    // microtask，state.progress 已非 null（ref.listen 可立刻彈出 dialog）。
    expect(
      container.read(gachaRepositoryProvider).progress,
      isA<Preparing>(),
      reason: 'update() 應在第一個 await 之前同步進到 Preparing',
    );

    // 這個帳號沒有已存 token，讀完憑證檔就進到等待擷取。
    await waitUntil(
      () =>
          container.read(gachaRepositoryProvider).progress is WaitingForCapture,
    );

    // 送出憑證並按完成，進到首池 fetchPool 並 await 永不 complete 的抓取；
    // 此刻 state 已推進到 FetchingBanner。
    await captureAndFinish(
      notifier,
      container.read(gachaCaptureProvider) as ScriptedCapture,
      [_fakeCred()],
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(
      container.read(gachaRepositoryProvider).progress,
      isA<FetchingBanner>(),
      reason: '擷取到憑證後進首池抓取，state 應為 FetchingBanner',
    );

    // cleanup
    notifier.cancelPreparing();
    await updateFut;
  });

  test('cancelPreparing → 中斷 HTTP → progress 回到 null', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    final block = Completer<FetchedPoolResult>();
    final fetchStarted = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(ScriptedCapture()),
        gachaFetcherProvider.overrideWithValue(
          FakeGachaFetcher((_) {
            if (!fetchStarted.isCompleted) fetchStarted.complete();
            return block.future;
          }),
        ),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {
              if (!block.isCompleted) {
                block.completeError(http.ClientException('cancelled by test'));
              }
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final notifier = container.read(gachaRepositoryProvider.notifier);
    final updateFut = notifier.update();
    await (container.read(gachaCaptureProvider) as ScriptedCapture)
        .waitForStarts(1);
    await captureAndFinish(
      notifier,
      container.read(gachaCaptureProvider) as ScriptedCapture,
      [_fakeCred()],
    );
    await fetchStarted.future;

    notifier.cancelPreparing();
    await updateFut;

    // progress 應為 null（取消），不是 UpdateFailed
    expect(container.read(gachaRepositoryProvider).progress, isNull);
    // 既有資料保留
    expect(container.read(gachaRepositoryProvider).activeUid, '100000001');
  });

  test('probe 階段真實 ClientException（非取消） → UpdateFailed', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(ScriptedCapture()),
        gachaFetcherProvider.overrideWithValue(
          FakeGachaFetcher(
            (cred) => Future.error(
              http.ClientException('network down', Uri.parse(cred.origin)),
            ),
          ),
        ),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await updateWithCapture(
      container.read(gachaRepositoryProvider.notifier),
      container.read(gachaCaptureProvider) as ScriptedCapture,
      [_fakeCred()],
    );

    final progress = container.read(gachaRepositoryProvider).progress;
    expect(progress, isA<UpdateFailed>());
    expect((progress as UpdateFailed).error, isA<UpdateErrorNetwork>());
  });

  test('clearProgress 把 progress 重設為 null', () async {
    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(gachaRepositoryProvider.notifier);
    // 等 bootstrap 完成，避免 async 工作洩漏到測試邊界後
    await Future<void>.delayed(const Duration(milliseconds: 50));

    notifier.debugSetProgress(const UpdateFailed(UpdateErrorUnexpected()));
    expect(
      container.read(gachaRepositoryProvider).progress,
      isA<UpdateFailed>(),
    );

    notifier.clearProgress();
    expect(container.read(gachaRepositoryProvider).progress, isNull);
  });

  test('bootstrap：lastActiveUid 命中 → 用它（不用最新）', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9), // 較新
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({'pref.lastActiveUid': '100000001'});

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container.read(gachaRepositoryProvider).activeUid, '100000001');
  });

  test(
    'bootstrap：lastActiveUid 失效 → fallback 為 mergeUidOrder.first 並寫回',
    () async {
      final storage = GachaStorage(tempDir);
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: const {
            '1': [],
            '2': [],
            '3': [],
            '4': [],
            '5': [],
            '6': [],
            '8': [],
            '9': [],
          },
        ),
      );
      await storage.save(
        BannerStorage(
          playerId: '100000002',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 5, 9),
          banners: const {
            '1': [],
            '2': [],
            '3': [],
            '4': [],
            '5': [],
            '6': [],
            '8': [],
            '9': [],
          },
        ),
      );
      SharedPreferences.setMockInitialValues({'pref.lastActiveUid': 'GHOST'});

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        container.read(gachaRepositoryProvider).activeUid,
        '100000002',
      ); // 較新
      // 寫回 settings
      final reloaded = await SettingsStorage.load();
      expect(reloaded.lastActiveUid, '100000002');
    },
  );

  test('bootstrap：lastActiveUid 為 null → fallback 為最新並寫回', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container.read(gachaRepositoryProvider).activeUid, '100000001');
    final reloaded = await SettingsStorage.load();
    expect(reloaded.lastActiveUid, '100000001');
  });

  test('bootstrap：uidOrder 影響 fallback 順序', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({
      'pref.uidOrder': '["100000001","100000002"]', // 自訂 100000001 在前
    });

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // lastActiveUid 為 null → fallback 走 mergeUidOrder.first → 自訂順序的第一個 = 100000001
    expect(container.read(gachaRepositoryProvider).activeUid, '100000001');
  });

  test('setActiveUid 寫入 settings.lastActiveUid', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await container
        .read(gachaRepositoryProvider.notifier)
        .setActiveUid('100000001');
    expect(container.read(gachaRepositoryProvider).activeUid, '100000001');
    final reloaded = await SettingsStorage.load();
    expect(reloaded.lastActiveUid, '100000001');
  });

  test('removeUid（非 active）→ 清 alias/order，lastActiveUid 不變', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({
      'pref.lastActiveUid': '100000001',
      'pref.uidAliases': '{"100000001":"主","100000002":"小"}',
      'pref.uidOrder': '["100000001","100000002"]',
    });

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await container
        .read(gachaRepositoryProvider.notifier)
        .removeUid('100000002');
    expect(container.read(gachaRepositoryProvider).activeUid, '100000001');
    final s = await SettingsStorage.load();
    expect(s.lastActiveUid, '100000001');
    expect(s.uidAliases, {'100000001': '主'});
    expect(s.uidOrder, ['100000001']);
  });

  test('removeUid（active）→ fallback 新 active 並寫回 lastActiveUid', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({'pref.lastActiveUid': '100000001'});

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await container
        .read(gachaRepositoryProvider.notifier)
        .removeUid('100000001');
    expect(container.read(gachaRepositoryProvider).activeUid, '100000002');
    final s = await SettingsStorage.load();
    expect(s.lastActiveUid, '100000002');
  });

  test('removeUid（最後一個）→ activeUid = null 且 lastActiveUid = null', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({'pref.lastActiveUid': '100000001'});

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await container
        .read(gachaRepositoryProvider.notifier)
        .removeUid('100000001');
    expect(container.read(gachaRepositoryProvider).activeUid, isNull);
    final s = await SettingsStorage.load();
    expect(s.lastActiveUid, isNull);
  });

  test('clearActive 委派給 removeUid', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    await storage.save(
      BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 1, 1),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({'pref.lastActiveUid': '100000001'});

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await container.read(gachaRepositoryProvider.notifier).clearActive();
    expect(container.read(gachaRepositoryProvider).activeUid, '100000002');
    final s = await SettingsStorage.load();
    expect(s.lastActiveUid, '100000002');
  });

  test('clearAll 清掉所有 UID 偏好', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );
    SharedPreferences.setMockInitialValues({
      'pref.lastActiveUid': '100000001',
      'pref.uidAliases': '{"100000001":"主"}',
      'pref.uidOrder': '["100000001"]',
    });

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await container.read(gachaRepositoryProvider.notifier).clearAll();
    expect(container.read(gachaRepositoryProvider).activeUid, isNull);
    final s = await SettingsStorage.load();
    expect(s.lastActiveUid, isNull);
    expect(s.uidAliases, isEmpty);
    expect(s.uidOrder, isEmpty);
  });

  test('setActiveUid 不存在的 UID → 不變、不寫 settings', () async {
    final storage = GachaStorage(tempDir);
    await storage.save(
      BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 9),
        banners: const {
          '1': [],
          '2': [],
          '3': [],
          '4': [],
          '5': [],
          '6': [],
          '8': [],
          '9': [],
        },
      ),
    );

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final beforeReload = await SettingsStorage.load();
    await container
        .read(gachaRepositoryProvider.notifier)
        .setActiveUid('GHOST');
    expect(
      container.read(gachaRepositoryProvider).activeUid,
      '100000001',
    ); // 不變
    final afterReload = await SettingsStorage.load();
    expect(afterReload.lastActiveUid, beforeReload.lastActiveUid);
  });

  test(
    'importAccounts: merges into existing UID, preserves non-imported',
    () async {
      final storage = GachaStorage(tempDir);
      // Existing: 100000001 (old data), 100000003 (untouched)
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: const {'301': []},
        ),
      );
      await storage.save(
        BannerStorage(
          playerId: '100000003',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: const {'301': []},
        ),
      );
      SharedPreferences.setMockInitialValues({
        'pref.uidAliases': jsonEncode({'100000003': '另一支'}),
        'pref.uidOrder': jsonEncode(['100000001', '100000003']),
        'pref.lastActiveUid': '100000001',
      });

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final newA = BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 12),
        banners: const {'301': [], '302': []},
      );
      final newB = BannerStorage(
        playerId: '100000002',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 12),
        banners: const {'301': []},
      );
      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: '100000001',
        accounts: [
          ExportedAccount(data: newA, alias: '主號'),
          ExportedAccount(data: newB),
        ],
      );

      final result = await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      expect(result.failedUids, isEmpty);
      expect(result.successAccounts, 2);

      final state = container.read(gachaRepositoryProvider);
      expect(state.byUid.keys.toSet(), {'100000001', '100000002', '100000003'});
      // 100000001 merged: lastUpdated takes newer
      expect(state.byUid['100000001']!.lastUpdated, DateTime.utc(2026, 5, 12));
      // 100000003 preserved
      expect(state.byUid['100000003']!.lastUpdated, DateTime.utc(2026, 1, 1));
      expect(state.activeUid, '100000001');

      // Settings: alias on 100000001 (from bundle), alias on 100000003 (pre-existing, preserved)
      final settings = container.read(settingsProvider);
      expect(settings.uidAliases, {'100000001': '主號', '100000003': '另一支'});
      expect(settings.uidOrder, ['100000001', '100000003', '100000002']);
      expect(settings.lastActiveUid, '100000001');
    },
  );

  group('importAccounts: 別名依修改時間合併', () {
    final t1 = DateTime.utc(2026, 11, 24, 1);
    final t2 = DateTime.utc(2026, 11, 24, 2);

    /// 建立本機已有帳號 100000001（別名與修改時間由參數決定）的 container，匯入 [incoming] 後回傳設定。
    Future<AppSettings> importWith({
      required Map<String, Object> localPrefs,
      required ExportedAccount incoming,
    }) async {
      final storage = GachaStorage(tempDir);
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: const {'301': []},
        ),
      );
      SharedPreferences.setMockInitialValues(localPrefs);
      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();
      await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(
            AccountsBundle(
              exportedAt: DateTime.utc(2026, 11, 24),
              appVersion: 'x',
              lastActiveUid: null,
              accounts: [incoming],
            ),
          );
      return container.read(settingsProvider);
    }

    ExportedAccount account({String? alias, DateTime? at}) => ExportedAccount(
      data: BannerStorage(
        playerId: '100000001',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 5, 12),
        banners: const {'301': []},
      ),
      alias: alias,
      aliasUpdatedAt: at,
    );

    test('匯入方較新的清空 → 移除本機別名並採用其時間', () async {
      final s = await importWith(
        localPrefs: {
          'pref.uidAliases': jsonEncode({'100000001': '甲'}),
          'pref.uidAliasUpdatedAt': jsonEncode({
            '100000001': t1.toIso8601String(),
          }),
        },
        incoming: account(at: t2),
      );
      expect(s.uidAliases.containsKey('100000001'), isFalse);
      expect(s.uidAliasUpdatedAt['100000001'], t2);
    });

    test('本機較新 → 保留本機別名與時間', () async {
      final s = await importWith(
        localPrefs: {
          'pref.uidAliases': jsonEncode({'100000001': '甲'}),
          'pref.uidAliasUpdatedAt': jsonEncode({
            '100000001': t2.toIso8601String(),
          }),
        },
        incoming: account(alias: '乙', at: t1),
      );
      expect(s.uidAliases['100000001'], '甲');
      expect(s.uidAliasUpdatedAt['100000001'], t2);
    });

    test('本機舊別名沒有時間、匯入方有 → 採用匯入方', () async {
      final s = await importWith(
        localPrefs: {
          'pref.uidAliases': jsonEncode({'100000001': '甲'}),
        },
        incoming: account(alias: '乙', at: t1),
      );
      expect(s.uidAliases['100000001'], '乙');
      expect(s.uidAliasUpdatedAt['100000001'], t1);
    });
  });

  test('importAccounts: uidOrder keeps local order, appends new UIDs', () async {
    final storage = GachaStorage(tempDir);
    for (final uid in ['100000001', '100000003', '100000004']) {
      await storage.save(
        BannerStorage(
          playerId: uid,
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: const {'301': []},
        ),
      );
    }

    SharedPreferences.setMockInitialValues({
      'pref.uidOrder': jsonEncode(['100000004', '100000001', '100000003']),
    });

    final container = ProviderContainer(
      overrides: [
        gachaStorageProvider.overrideWithValue(storage),
        gachaCaptureProvider.overrideWithValue(_FakeCapture()),
        cancellableHttpClientFactoryProvider.overrideWithValue(
          () => CancellableHttpClient(
            client: MockClient((_) async => http.Response('{}', 200)),
            cancel: () {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(gachaRepositoryProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final bundle = AccountsBundle(
      exportedAt: DateTime.utc(2026, 5, 12),
      appVersion: 'x',
      lastActiveUid: null,
      accounts: [
        ExportedAccount(
          data: BannerStorage(
            playerId: '100000002',
            languageCode: 'zh-Hant',
            lastUpdated: DateTime.utc(2026, 5, 12),
            banners: const {'301': []},
          ),
        ),
        ExportedAccount(
          data: BannerStorage(
            playerId: '100000001',
            languageCode: 'zh-Hant',
            lastUpdated: DateTime.utc(2026, 5, 12),
            banners: const {'301': []},
          ),
        ),
      ],
    );

    await container
        .read(gachaRepositoryProvider.notifier)
        .debugImportOnly(bundle);

    final order = container.read(settingsProvider).uidOrder;
    // local order [100000004, 100000001, 100000003] unchanged; new 100000002 appended
    expect(order, ['100000004', '100000001', '100000003', '100000002']);
  });

  test(
    'importAccounts: storage write failure marks UID failed and skips it',
    () async {
      // Inject a storage that fails on UID == "100000002"
      final storage = _FailingStorage(tempDir, failOnUid: '100000002');
      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: '100000002',
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '100000001',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: const {'301': []},
            ),
            alias: '主號',
          ),
          ExportedAccount(
            data: BannerStorage(
              playerId: '100000002',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: const {'301': []},
            ),
          ),
        ],
      );

      final result = await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      expect(result.failedUids, ['100000002']);
      expect(result.successAccounts, 1);

      final state = container.read(gachaRepositoryProvider);
      expect(state.byUid.keys, ['100000001']);
      // lastActiveUid asked for 100000002 (failed) → falls back to 100000001
      expect(state.activeUid, '100000001');
      // uidOrder doesn't contain failed 100000002
      expect(
        container.read(settingsProvider).uidOrder.contains('100000002'),
        isFalse,
      );
    },
  );

  test(
    'importAccounts: keeps local active when local active is valid',
    () async {
      final storage = GachaStorage(tempDir);
      // Existing active = 200000001 (will remain after import)
      await storage.save(
        BannerStorage(
          playerId: '200000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: const {'301': []},
        ),
      );
      SharedPreferences.setMockInitialValues({
        'pref.lastActiveUid': '200000001',
      });

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(gachaRepositoryProvider).activeUid, '200000001');

      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: '200000002',
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '200000002',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: const {'301': []},
            ),
          ),
        ],
      );

      await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      expect(container.read(gachaRepositoryProvider).activeUid, '200000001');
      expect(container.read(settingsProvider).lastActiveUid, '200000001');
    },
  );

  test(
    'importAccounts: adopts bundle lastActiveUid when local has no active',
    () async {
      final storage = GachaStorage(tempDir);
      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: '200000002',
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '200000002',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: const {'301': []},
            ),
          ),
        ],
      );

      await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      expect(container.read(gachaRepositoryProvider).activeUid, '200000002');
    },
  );

  test(
    'importAccounts: merges records, never drops local, counts added/duplicate',
    () async {
      GachaRecord gr(int id, int sec) => GachaRecord(
        level: 3,
        resourceType: '角色',
        cardPoolType: '1',
        name: itemNameForId(id),
        time: DateTime(2026, 5, 21, 11, 0, sec),
      );

      final storage = GachaStorage(tempDir);
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: {
            '1': [gr(3, 30), gr(2, 20)],
          },
        ),
      );

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: null,
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '100000001',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: {
                '1': [gr(2, 20), gr(1, 10)],
              },
            ),
          ),
        ],
      );

      final result = await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      expect(result.addedRecords, 1); // id 1 是新的
      expect(result.duplicateRecords, 1); // id 2 已存在
      final merged = container
          .read(gachaRepositoryProvider)
          .byUid['100000001']!
          .banners['1']!
          .map(itemIdOf)
          .toList();
      expect(merged, [3, 2, 1]); // 本機 id 3 沒被丟、降序
    },
  );

  test(
    'importAccounts: multi-banner merge counts added/duplicate across pools',
    () async {
      GachaRecord gr(int id, int sec) => GachaRecord(
        level: 3,
        resourceType: '角色',
        cardPoolType: '1',
        name: itemNameForId(id),
        time: DateTime(2026, 5, 21, 11, 0, sec),
      );

      final storage = GachaStorage(tempDir);
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: {
            '1': [gr(3, 30), gr(2, 20)],
            '2': [gr(50, 50)],
          },
        ),
      );

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: null,
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '100000001',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: {
                '1': [gr(2, 20), gr(1, 10)],
                '2': [gr(50, 50)],
                '3': [gr(70, 70)],
              },
            ),
          ),
        ],
      );

      final result = await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      // '1': 新增 id1（id2 重複）；'2': id50 重複；'3': 新增 id70（全新池）
      expect(result.addedRecords, 2);
      expect(result.duplicateRecords, 2);
      final merged = container
          .read(gachaRepositoryProvider)
          .byUid['100000001']!;
      expect(merged.banners['1']!.map(itemIdOf).toList(), [3, 2, 1]);
      expect(merged.banners['2']!.map(itemIdOf).toList(), [50]);
      expect(merged.banners['3']!.map(itemIdOf).toList(), [70]);
    },
  );

  test(
    'importAccounts: re-import with a mid-batch gap counts only new records, no duplication',
    () async {
      GachaRecord gr(int id, int sec) => GachaRecord(
        level: 3,
        resourceType: '角色',
        cardPoolType: '1',
        name: itemNameForId(id),
        time: DateTime(2026, 5, 21, 11, 0, sec),
      );

      final storage = GachaStorage(tempDir);
      // 本機完整：t10..t7
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026, 1, 1),
          banners: {
            '1': [gr(10, 10), gr(9, 9), gr(8, 8), gr(7, 7)],
          },
        ),
      );

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(_FakeCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 匯入同 UID，但該池「中段缺 t8」
      final bundle = AccountsBundle(
        exportedAt: DateTime.utc(2026, 5, 12),
        appVersion: 'x',
        lastActiveUid: null,
        accounts: [
          ExportedAccount(
            data: BannerStorage(
              playerId: '100000001',
              languageCode: 'zh-Hant',
              lastUpdated: DateTime.utc(2026, 5, 12),
              banners: {
                '1': [gr(10, 10), gr(9, 9), gr(7, 7)],
              },
            ),
          ),
        ],
      );

      final result = await container
          .read(gachaRepositoryProvider.notifier)
          .debugImportOnly(bundle);

      // 匯入的三筆本機都已有 → 0 新增、3 已存在；絕非「整批新增」
      expect(result.addedRecords, 0);
      expect(result.duplicateRecords, 3);
      final merged = container
          .read(gachaRepositoryProvider)
          .byUid['100000001']!
          .banners['1']!
          .map(itemIdOf)
          .toList();
      expect(merged, [10, 9, 8, 7]); // 無複製、t8 仍在
    },
  );

  group('logging instrumentation', () {
    setUp(() {
      Logger.root.level = Level.ALL;
    });

    tearDown(() {
      Logger.root.clearListeners();
    });

    test('emits update start and update completed on happy path', () async {
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(sub.cancel);

      final storage = GachaStorage(tempDir);
      await storage.save(
        BannerStorage(
          playerId: '100000001',
          languageCode: 'zh-Hant',
          lastUpdated: DateTime.utc(2026),
          banners: const {
            '1': [],
            '2': [],
            '3': [],
            '4': [],
            '5': [],
            '6': [],
            '8': [],
            '9': [],
          },
        ),
      );

      final container = ProviderContainer(
        overrides: [
          gachaStorageProvider.overrideWithValue(storage),
          gachaCaptureProvider.overrideWithValue(ScriptedCapture()),
          cancellableHttpClientFactoryProvider.overrideWithValue(
            () => CancellableHttpClient(
              client: MockClient((_) async => http.Response('{}', 200)),
              cancel: () {},
            ),
          ),
          // 回一筆紀錄 → 走 happy path（非 NoRecords），確保抵達 `update completed` log。
          gachaFetcherProvider.overrideWithValue(
            FakeGachaFetcher(
              (cred) async => FetchedPoolResult([
                GachaRecord.fromApiJson(
                  const {
                    'pool_type_name': '限時劇目',
                    'item_name': '達妮婭',
                    'item_type_name': '角色',
                    'level': 4,
                    'date': '2026-05-21 10:39:03',
                  },
                  cardPoolType: cred.poolId,
                  languageCode: cred.languageCode,
                ),
              ]),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(gachaRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await updateWithCapture(
        container.read(gachaRepositoryProvider.notifier),
        container.read(gachaCaptureProvider) as ScriptedCapture,
        [_fakeCred()],
      );

      expect(
        records.where(
          (r) =>
              r.loggerName == 'gacha.repo' &&
              r.message.startsWith('update start'),
        ),
        isNotEmpty,
        reason: 'expected `update start` log',
      );
      expect(
        records.where(
          (r) =>
              r.loggerName == 'gacha.repo' &&
              r.message.startsWith('update completed'),
        ),
        isNotEmpty,
        reason: 'expected `update completed` log',
      );
    });
  });
}

class _FailingStorage extends GachaStorage {
  _FailingStorage(super.baseDir, {required this.failOnUid});
  final String failOnUid;

  @override
  Future<void> save(BannerStorage data) async {
    if (data.playerId == failOnUid) {
      throw Exception('simulated failure');
    }
    return super.save(data);
  }
}
