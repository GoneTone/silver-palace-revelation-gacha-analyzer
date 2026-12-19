import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/capture_service_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(CaptureServicePlatform.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// 模擬 Kotlin 端呼叫 Dart 的 [method]。
  Future<void> callFromKotlin(String method) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method)),
    (_) {},
  );

  test('start sends arguments and returns true', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return null;
    });

    final ok = await CaptureServicePlatform().start(
      notificationChannelName: 'Capture',
      title: 'Updating',
      text: 'Switch to the game',
      cancelLabel: 'Cancel',
      proxyPort: 8123,
      originalProxy: null,
    );

    expect(ok, isTrue);
    expect(received!.method, 'start');
    expect(received!.arguments, {
      'notificationChannelName': 'Capture',
      'title': 'Updating',
      'text': 'Switch to the game',
      'cancelLabel': 'Cancel',
      'proxyPort': 8123,
      'originalProxy': null,
    });
  });

  test('announce sends the text', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return 'overlay';
    });

    await CaptureServicePlatform().announce('Read: Limited');

    expect(received!.method, 'announce');
    expect(received!.arguments, {
      'text': 'Read: Limited',
      'vibrate': true,
      'spinner': false,
      'last': false,
    });
  });

  test('announce sends last and returns the route', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return 'overlay';
    });

    final route = await CaptureServicePlatform().announce(
      'All read',
      last: true,
    );

    expect(route, 'overlay');
    expect(received!.arguments, {
      'text': 'All read',
      'vibrate': true,
      'spinner': false,
      'last': true,
    });
  });

  test('announce falls back to toast:error when the channel fails', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'boom'),
    );
    expect(await CaptureServicePlatform().announce('x'), 'toast:error');
  });

  test('announce falls back to toast:error without a route', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await CaptureServicePlatform().announce('x'), 'toast:error');
  });

  test('announce falls back to toast:error without a plugin', () async {
    expect(await CaptureServicePlatform().announce('x'), 'toast:error');
  });

  test('announce can skip the vibration', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return null;
    });

    await CaptureServicePlatform().announce(
      'Reading',
      vibrate: false,
      spinner: true,
    );

    expect(received!.arguments, {
      'text': 'Reading',
      'vibrate': false,
      'spinner': true,
      'last': false,
    });
  });

  test('start returns false on platform exception', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'boom'),
    );

    final ok = await CaptureServicePlatform().start(
      notificationChannelName: 'Capture',
      title: 't',
      text: 'x',
      cancelLabel: 'c',
      proxyPort: 1,
      originalProxy: '10.0.0.1:8080',
    );

    expect(ok, isFalse);
  });

  test('update and stop send their calls and swallow errors', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      throw PlatformException(code: 'boom');
    });
    final platform = CaptureServicePlatform();

    await platform.update(title: 't', text: 'x');
    await platform.stop();

    expect(methods, ['update', 'stop']);
  });

  test('update and stop send their notification flags', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final platform = CaptureServicePlatform();

    await platform.update(title: 't', text: 'x');
    await platform.update(title: 't', text: 'x', showCancel: false);
    await platform.stop();
    await platform.stop(keepNotification: true);

    expect(calls.map((c) => c.arguments), [
      {'title': 't', 'text': 'x', 'showCancel': true},
      {'title': 't', 'text': 'x', 'showCancel': false},
      {'keepNotification': false},
      {'keepNotification': true},
    ]);
  });

  test('missing plugin makes start false and swallows the rest', () async {
    final platform = CaptureServicePlatform();

    final ok = await platform.start(
      notificationChannelName: 'Capture',
      title: 't',
      text: 'x',
      cancelLabel: 'c',
      proxyPort: 1,
      originalProxy: null,
    );
    await platform.update(title: 't', text: 'x');
    await platform.stop();

    expect(ok, isFalse);
  });

  test('apkPath returns the channel value and null on failure', () async {
    const apk = '/data/app/~~a==/tw.reh.silverpalace.gacha-b==/base.apk';
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'apkPath');
      return apk;
    });
    expect(await CaptureServicePlatform.apkPath(), apk);

    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'boom'),
    );
    expect(await CaptureServicePlatform.apkPath(), isNull);
  });

  test('cancelRequested and serviceStopped invoke callbacks', () async {
    final platform = CaptureServicePlatform();
    var cancels = 0;
    var stops = 0;
    platform.onCancelRequested = () => cancels++;
    platform.onServiceStopped = () => stops++;

    await callFromKotlin('cancelRequested');
    await callFromKotlin('serviceStopped');

    expect((cancels, stops), (1, 1));
  });
}
