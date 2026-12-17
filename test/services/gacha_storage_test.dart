import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';

import '../helpers/fake_gacha_fetcher.dart';

void main() {
  late Directory tempDir;
  late GachaStorage storage;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('gacha_test_');
    storage = GachaStorage(tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  GachaRecord makeRecord(String name) => GachaRecord(
    level: 4,
    resourceType: '角色',
    cardPoolType: '2001',
    name: name,
    time: DateTime(2026, 5, 21, 10, 39, 3),
  );

  BannerStorage makeStorage(String playerId) => BannerStorage(
    playerId: playerId,
    languageCode: 'zh-Hant',
    lastUpdated: DateTime.utc(2026, 5, 21),
    banners: {
      '2001': [makeRecord('法索')],
      '4001': [],
    },
  );

  test('save → 檔名為 <playerId>.records.json', () async {
    await storage.save(makeStorage('701000000'));
    expect(
      await File('${tempDir.path}/701000000.records.json').exists(),
      isTrue,
    );
  });

  test('save → load roundtrip', () async {
    await storage.save(makeStorage('701000000'));
    final loaded = await storage.load('701000000');
    expect(loaded, isNotNull);
    expect(loaded!.playerId, '701000000');
    expect(loaded.languageCode, 'zh-Hant');
    expect(loaded.banners['2001']!.single.name, '法索');
    expect(loaded.banners['2001']!.single.level, 4);
  });

  test('load 不存在的 playerId → null', () async {
    expect(await storage.load('not_exist'), isNull);
  });

  test('skips a records file whose records lack level', () async {
    // 鳴潮格式的殘留檔：每筆有 resource_id、quality_level、count，沒有 level。
    await File('${tempDir.path}/legacy.records.json').writeAsString(
      '{"player_id":"legacy","language_code":"zh-Hant",'
      '"last_updated":"2026-01-01T00:00:00.000Z",'
      '"banners":{"1":[{"resource_id":1211,"quality_level":5,'
      '"resource_type":"角色","card_pool_type":"1","name":"x","count":1,'
      '"time":"2025-01-01 00:00:00","language_code":"zh-Hant"}]}}',
    );
    await storage.save(makeStorage('701000000'));
    expect(await storage.load('legacy'), isNull);
    expect(await storage.load('701000000'), isNotNull);
  });

  test('load 損毀的 JSON → 回 null，主 isolate 記 warning log', () async {
    await File('${tempDir.path}/bad.records.json').writeAsString('{not json');
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(sub.cancel);

    expect(await storage.load('bad'), isNull);

    final warnings = records.where((r) => r.level == Level.WARNING);
    expect(warnings, hasLength(1));
    expect(
      warnings.single.message,
      startsWith('skip unparseable records file'),
    );
    expect(warnings.single.error, isA<FormatException>());
  });

  test('listKnownUids 只列 <playerId>.records.json，忽略 cred 與 metadata', () async {
    await File('${tempDir.path}/701.records.json').writeAsString('{}');
    await File('${tempDir.path}/abc.records.json').writeAsString('{}');
    await File('${tempDir.path}/701.cred.json').writeAsString('{}');
    await File('${tempDir.path}/item_image_index.json').writeAsString('{}');
    await File('${tempDir.path}/garbage.txt').writeAsString('');

    final uids = await storage.listKnownUids();
    expect(uids.toSet(), {'701', 'abc'});
  });

  group('pool credentials', () {
    test('putPoolCredentials merges by pool', () async {
      await storage.putPoolCredentials('123456789', {
        '2001': testCredential(poolId: '2001'),
        '1001': testCredential(poolId: '1001'),
      });
      final newer = GachaCredential.fromJson({
        ...testCredential(poolId: '2001').toJson(),
        'access_token': 'tok2',
      })!;
      await storage.putPoolCredentials('123456789', {'2001': newer});

      final loaded = await storage.loadPoolCredentials('123456789');
      expect(loaded.keys.toSet(), {'2001', '1001'});
      expect(loaded['2001']!.accessToken, 'tok2');
      expect(loaded['1001']!.accessToken, 'tok');
    });

    test('corrupt cred file loads as no tokens', () async {
      final f = File('${tempDir.path}/123456789.cred.json');
      await f.writeAsString('{"2001": ');
      expect(await storage.loadPoolCredentials('123456789'), isEmpty);
      expect(await f.exists(), isTrue);
    });

    test('invalid entries are skipped', () async {
      await File('${tempDir.path}/123456789.cred.json').writeAsString(
        jsonEncode({
          '2001': testCredential(poolId: '2001').toJson(),
          '9999': {...testCredential().toJson(), 'pool_id': '9999'},
          '1001': 'x',
        }),
      );
      final loaded = await storage.loadPoolCredentials('123456789');
      expect(loaded.keys, ['2001']);
    });

    test('entries of another account are skipped', () async {
      await File('${tempDir.path}/123456789.cred.json').writeAsString(
        jsonEncode({
          '2001': testCredential(poolId: '2001').toJson(),
          '3001': testCredential(poolId: '3001', roleId: '987654321').toJson(),
        }),
      );
      final loaded = await storage.loadPoolCredentials('123456789');
      expect(loaded.keys, ['2001']);
    });

    test('missing cred file loads as no tokens', () async {
      expect(await storage.loadPoolCredentials('123456789'), isEmpty);
    });

    test('deleteCapturedCredential removes the file', () async {
      await storage.putPoolCredentials('123456789', {'2001': testCredential()});
      await storage.deleteCapturedCredential('123456789');
      expect(await storage.loadPoolCredentials('123456789'), isEmpty);
    });
  });

  test('cred 檔名為 <playerId>.cred.json', () async {
    await storage.putPoolCredentials('701', {'2001': testCredential()});
    expect(await File('${tempDir.path}/701.cred.json').exists(), isTrue);
  });

  test('save 用 atomic rename：.tmp 不殘留', () async {
    await storage.save(makeStorage('1'));
    expect(await File('${tempDir.path}/1.records.json.tmp').exists(), isFalse);
  });

  test('save 同一 playerId 兩次 → 第二份覆蓋第一份', () async {
    await storage.save(makeStorage('999'));
    final v2 = makeStorage('999').copyWith(
      lastUpdated: DateTime.utc(2026, 6, 1),
      banners: {
        '2001': [makeRecord('梭閃')],
        '8': [],
      },
    );
    await storage.save(v2);
    final loaded = await storage.load('999');
    expect(loaded!.banners['2001']!.single.name, '梭閃');
    expect(loaded.lastUpdated, DateTime.utc(2026, 6, 1));
  });

  test('delete 移除 records 與 cred 檔', () async {
    await storage.save(makeStorage('701'));
    await storage.putPoolCredentials('701', {'2001': testCredential()});
    await storage.delete('701');
    expect(await File('${tempDir.path}/701.records.json').exists(), isFalse);
    expect(await File('${tempDir.path}/701.cred.json').exists(), isFalse);
  });

  group('背景讀檔占住紀錄檔時（Windows 無 FILE_SHARE_DELETE）', () {
    /// 先存一份舊資料，回傳以唯讀開啟 `<playerId>.records.json` 的 handle。
    Future<RandomAccessFile> holdOpen(String playerId) async {
      await storage.save(makeStorage(playerId));
      return storage.recordsFile(playerId).open();
    }

    test('save retries when the records file is briefly held open', () async {
      final raf = await holdOpen('42');
      Future<void>.delayed(
        const Duration(milliseconds: 50),
      ).then((_) => raf.close());

      await storage.save(
        makeStorage('42').copyWith(lastUpdated: DateTime.utc(2026, 6, 1)),
      );

      final loaded = await storage.load('42');
      expect(loaded!.lastUpdated, DateTime.utc(2026, 6, 1));
    }, skip: !Platform.isWindows);

    test('save still throws when the records file stays locked', () async {
      final raf = await holdOpen('42');
      addTearDown(raf.close);

      await expectLater(
        storage.save(
          makeStorage('42').copyWith(lastUpdated: DateTime.utc(2026, 6, 1)),
        ),
        throwsA(isA<PathAccessException>()),
      );
      expect(await storage.listKnownUids(), ['42']);
      final kept = await storage.recordsFile('42').readAsString();
      expect(kept, contains('2026-05-21'));
    }, skip: !Platform.isWindows);

    test('delete retries when the records file is briefly held open', () async {
      final raf = await holdOpen('42');
      Future<void>.delayed(
        const Duration(milliseconds: 50),
      ).then((_) => raf.close());

      await storage.delete('42');

      expect(await storage.recordsFile('42').exists(), isFalse);
    }, skip: !Platform.isWindows);

    test('clearAll retries when a records file is briefly held open', () async {
      final raf = await holdOpen('42');
      Future<void>.delayed(
        const Duration(milliseconds: 50),
      ).then((_) => raf.close());

      await storage.clearAll();

      expect(await storage.recordsFile('42').exists(), isFalse);
    }, skip: !Platform.isWindows);
  });

  group('retryWhileHeld', () {
    /// 前 [failures] 次丟 [error]、之後成功的操作；[calls] 記錄被呼叫次數。
    Future<Object?> Function() flaky(
      List<int> calls,
      int failures,
      Object error,
    ) => () async {
      calls.add(calls.length + 1);
      if (calls.length <= failures) throw error;
      return null;
    };

    test(
      'succeeds after two PathAccessException retries and logs it',
      () async {
        final messages = <String>[];
        final sub = Logger.root.onRecord
            .where((r) => r.loggerName == 'gacha.storage')
            .listen((r) => messages.add(r.message));
        addTearDown(sub.cancel);
        final calls = <int>[];

        await retryWhileHeld(
          flaky(calls, 2, const PathAccessException('x', OSError('held', 32))),
          '42',
        );

        expect(calls, hasLength(3));
        expect(messages, contains(contains('retries=2')));
      },
    );

    test('rethrows after five attempts when always held', () async {
      final calls = <int>[];
      await expectLater(
        retryWhileHeld(
          flaky(calls, 99, const PathAccessException('x', OSError('held', 32))),
          '42',
        ),
        throwsA(isA<PathAccessException>()),
      );
      expect(calls, hasLength(5));
    });

    test('rethrows another FileSystemException without retrying', () async {
      final calls = <int>[];
      await expectLater(
        retryWhileHeld(
          flaky(calls, 99, const FileSystemException('other')),
          '42',
        ),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e is PathAccessException,
            'is PathAccessException',
            isFalse,
          ),
        ),
      );
      expect(calls, hasLength(1));
    });
  });
}
