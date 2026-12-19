import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:http/testing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/android_capture_runner.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';

/// 前景服務替身：父類別建構子仍會接管 channel 的回呼，但執行器替身不會呼叫任何服務方法。
class _FakeService extends CaptureServicePlatform {
  /// 建立替身。
  _FakeService();
}

/// 只記錄 [start] 收到的內容、不真的擷取的執行器替身。
class _FakeRunner extends AndroidCaptureRunner {
  /// 建立替身。
  _FakeRunner()
    : super(
        service: _FakeService(),
        httpClient: MockClient((_) async => throw 1),
      );

  /// [start] 收到的通知文字。
  CaptureNotice? notice;

  /// [start] 收到的 shell。
  ShellExec? exec;

  /// 憑證來源。
  final controller = StreamController<GachaCredential>();

  /// 通知更新紀錄，格式 `title|text`。
  final notifies = <String>[];

  /// 每次通知更新是否標成已取得全部卡池。
  final allObtained = <bool>[];

  /// 底層會話 `stop` 被呼叫的次數。
  int stops = 0;

  /// [announceAllRead] 收到的文字。
  final allReads = <String>[];

  @override
  void announceAllRead(String text) => allReads.add(text);

  /// 假的待還原狀態。
  bool pending = false;

  /// [retryRestore] 被呼叫的次數。
  int retries = 0;

  /// 開始前的事件順序紀錄。
  List<String> events = [];

  @override
  bool get restorePending => pending;

  @override
  Future<bool> retryRestore() async {
    retries++;
    pending = false;
    return true;
  }

  @override
  Future<void> notify({
    required String title,
    required String text,
    bool allObtained = false,
  }) async {
    notifies.add('$title|$text');
    this.allObtained.add(allObtained);
  }

  @override
  Future<CaptureSession> start(CaptureNotice notice, ShellExec exec) async {
    events.add('start');
    this.notice = notice;
    this.exec = exec;
    return CaptureSession(
      credentials: controller.stream,
      stop: () async => stops++,
    );
  }
}

/// 記錄通知權限呼叫的替身。
class _FakePlatform extends LogAccessPlatform {
  /// 建立替身；[enabled] 為通知是否已開。
  _FakePlatform(
    this.enabled,
    this.events, [
    this.overlay = OverlayPermission.granted,
  ]);

  /// 懸浮權限狀態。
  final OverlayPermission overlay;

  /// 通知是否已開。
  final bool enabled;

  /// 與執行器共用的事件順序。
  final List<String> events;

  @override
  Future<bool> areNotificationsEnabled() async => enabled;

  @override
  Future<OverlayPermission> overlayPermission() async => overlay;

  @override
  Future<bool> requestNotificationPermission() async {
    events.add('request');
    return false;
  }
}

/// 假憑證，只有 [poolId] 有意義。
GachaCredential _cred(String poolId) => GachaCredential(
  poolId: poolId,
  roleId: '123456789',
  region: 'asia',
  worldId: '976',
  lang: 'c_zhtw',
  timeOffset: const Duration(hours: 8),
  origin: 'https://example.invalid',
  listPath: '/list',
  accessToken: 'fake-token-0123456789012345678901234567890',
  capturedAt: DateTime.utc(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeRunner runner;
  late ProviderContainer container;

  /// 建立容器；[notifications] 為通知權限是否已開，[locale] 為 App 語言。
  AndroidCapture make({
    bool notifications = true,
    Locale? locale,
    OverlayPermission overlay = OverlayPermission.granted,
  }) {
    runner = _FakeRunner();
    container = ProviderContainer(
      overrides: <Override>[
        androidCaptureRunnerProvider.overrideWithValue(runner),
        logAccessPlatformProvider.overrideWithValue(
          _FakePlatform(notifications, runner.events, overlay),
        ),
        localeProvider.overrideWithValue(locale ?? const Locale('zh')),
      ],
    );
    addTearDown(container.dispose);
    return container.read(androidCaptureProvider);
  }

  test('start passes the exec and a notice in the app language', () async {
    final capture = make();
    Future<Uint8List> exec(String c) async => throw StateError(c);
    await capture.start(exec, neededPools: {'2001', '3001'});
    expect(runner.exec, same(exec));
    final n = runner.notice!;
    expect(n.notificationChannelName, '擷取');
    expect(n.title, '擷取中…已取得 0／2 個卡池');
    expect(n.text, '切到每個卡池後，看到「已取得」的提示再切下一個');
    expect(n.cancelLabel, '取消');
    expect(n.restorePendingTitle, '手機的代理設定還沒還原');
    expect(n.restorePendingText, '請回到 App');
  });

  test('credentials pass through without touching the notification', () async {
    final capture = make();
    final session = await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '3001'},
    );
    final got = <GachaCredential>[];
    session.credentials.listen(got.add);
    runner.controller
      ..add(_cred('2001'))
      ..add(_cred('3001'));
    await pumpEventQueue();
    expect(got, hasLength(2));
    expect(runner.notifies, isEmpty);
  });

  test('progress updates the notification count once per change', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '3001'},
    );
    capture
      ..updateProgress(needed: {'2001', '3001'}, obtained: {'2001'})
      ..updateProgress(needed: {'2001', '3001'}, obtained: {'2001'})
      ..updateProgress(needed: {'2001', '3001'}, obtained: {'2001', '3001'});
    expect(runner.notifies, [
      '擷取中…已取得 1／2 個卡池|切到每個卡池後，看到「已取得」的提示再切下一個',
      '已取得全部卡池|請回到 App',
    ]);
    expect(runner.allObtained, [false, true]);
  });

  test('the first read never says all before the account is known', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'4001'},
    );
    final zh = await AppLocalizations.delegate.load(const Locale('zh'));
    final read = runner.notice!.poolRead('4001');
    expect(read.last, isFalse);
    expect(read.text, zh.capturePoolRead(gachaTypeFor('4001').resolveName(zh)));
    capture.updateProgress(needed: {'4001'}, obtained: {'4001'});
    expect(runner.allReads, [zh.capturePoolReadAll]);
  });

  test('no follow-up when the last read already said all', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '1001'},
    );
    runner.notice!.poolRead('2001');
    capture.updateProgress(needed: {'2001', '1001'}, obtained: {'2001'});
    expect(runner.notice!.poolRead('1001').last, isTrue);
    capture.updateProgress(
      needed: {'2001', '1001'},
      obtained: {'2001', '1001'},
    );
    expect(runner.allReads, isEmpty);
  });

  test('a second capture starts from a clean state', () async {
    final capture = make();
    Future<Uint8List> exec(String c) async => throw StateError(c);
    await capture.start(exec, neededPools: {'4001'});
    capture.updateProgress(needed: {'4001'}, obtained: {'4001'});
    await capture.start(exec, neededPools: {'4001'});
    expect(runner.notice!.poolRead('4001').last, isFalse);
    capture.updateProgress(needed: {'4001'}, obtained: {'4001'});
    expect(runner.allReads, hasLength(2));
    expect(runner.allObtained, [true, true]);
  });

  test('a switched pool list keeps the capture going', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'4001'},
    );
    capture.updateProgress(
      needed: {'2001', '3001', '1001', '1002', '4001'},
      obtained: {'4001'},
    );
    expect(runner.notifies, ['擷取中…已取得 1／5 個卡池|切到每個卡池後，看到「已取得」的提示再切下一個']);
    expect(runner.allObtained, [false]);
    expect(runner.notice!.poolRead('4001').last, isFalse);
  });

  test('stop completes without a credentials subscriber', () async {
    final capture = make();
    final session = await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001'},
    );
    await session.stop().timeout(const Duration(seconds: 1));
    expect(runner.stops, 1);
  });

  test('asks for notifications before starting when they are off', () async {
    final capture = make(notifications: false);
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001'},
    );
    expect(runner.events, ['request', 'start']);
  });

  test('does not ask for notifications when they are on', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001'},
    );
    expect(runner.events, ['start']);
  });

  test('session exposes restore pending and retry', () async {
    final capture = make();
    final session = await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001'},
    );
    runner.pending = true;
    expect(session.restorePending!(), isTrue);
    expect(await session.retryRestore!(), isTrue);
    expect(runner.retries, 1);
    expect(session.restorePending!(), isFalse);
  });

  test('poolRead asks to return once every needed pool is read', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '3001'},
    );
    final zh = await AppLocalizations.delegate.load(const Locale('zh'));
    final name = gachaTypeFor('2001').resolveName(zh);
    expect(runner.notice!.poolRead('2001').text, '已取得：$name，可以切下一個');
    capture.updateProgress(needed: {'2001', '3001'}, obtained: {'2001'});
    expect(runner.notice!.poolRead('3001').text, '已取得全部卡池，請回到 App');
  });

  test('poolRead marks only the final needed pool as last', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '1001'},
    );
    final zh = await AppLocalizations.delegate.load(const Locale('zh'));
    final first = runner.notice!.poolRead('2001');
    expect(first.last, isFalse);
    expect(
      first.text,
      zh.capturePoolRead(gachaTypeFor('2001').resolveName(zh)),
    );
    capture.updateProgress(needed: {'2001', '1001'}, obtained: {'2001'});
    final second = runner.notice!.poolRead('1001');
    expect(second.last, isTrue);
    expect(second.text, zh.capturePoolReadAll);
  });

  test('capture start logs the overlay permission', () async {
    final records = <LogRecord>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    addTearDown(() => Logger.root.level = level);
    final sub = Logger('capture.android').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    for (final (permission, expected) in [
      (
        OverlayPermission.denied,
        'overlay permission granted=false supported=true',
      ),
      (
        OverlayPermission.unsupported,
        'overlay permission granted=false supported=false',
      ),
    ]) {
      records.clear();
      await make(
        overlay: permission,
      ).start((c) async => throw StateError(c), neededPools: {'2001'});
      expect(records.map((r) => r.message), contains(expected));
    }
  });

  test('poolReadingText asks to wait in the app language', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001'},
    );
    expect(runner.notice!.poolReadingText, '讀取中，請先別切換卡池');
  });

  test('poolRead names the pool in the app language', () async {
    final capture = make();
    await capture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '3001'},
    );
    final zh = await AppLocalizations.delegate.load(const Locale('zh'));
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final zhName = gachaTypeFor('2001').resolveName(zh);
    expect(runner.notice!.poolRead('2001').text, '已取得：$zhName，可以切下一個');
    final enCapture = make(locale: const Locale('en'));
    await enCapture.start(
      (c) async => throw StateError(c),
      neededPools: {'2001', '3001'},
    );
    final enName = gachaTypeFor('2001').resolveName(en);
    expect(
      runner.notice!.poolRead('2001').text,
      'Obtained: $enName. You can switch to the next one',
    );
  });

  test('system locale skips unsupported languages to the next preference', () {
    expect(
      resolveSystemLocale(const [
        Locale('sw'),
        Locale('ja'),
      ], AppLocalizations.supportedLocales),
      const Locale('ja'),
    );
  });
}
