import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';

/// 假 shell：記錄指令，`settings get` 依 [getOutput] 回傳。
class _FakeShell {
  /// `settings get global http_proxy` 要回傳的輸出。
  String getOutput;

  /// 依序收到的指令。
  final commands = <String>[];

  /// 以 `settings get` 要回傳的 [getOutput] 建立假 shell。
  _FakeShell(this.getOutput);

  /// 符合 ShellExec 簽名的執行函式。
  Future<Uint8List> exec(String command) async {
    commands.add(command);
    return Uint8List.fromList(
      command == getProxyCommand ? getOutput.codeUnits : [],
    );
  }
}

void main() {
  const clearCmd = 'settings put global http_proxy :0';

  test('parseProxyValue treats null, empty and :0 as no proxy', () {
    expect(parseProxyValue('null\n'), isNull);
    expect(parseProxyValue(''), isNull);
    expect(parseProxyValue(':0'), isNull);
    expect(parseProxyValue('10.0.0.2:8080\n'), '10.0.0.2:8080');
  });

  test('restore of no proxy writes :0 and does not delete it', () {
    expect(restoreProxyCommand(null), clearCmd);
  });

  test('restore of custom proxy puts it back', () {
    expect(
      restoreProxyCommand('10.0.0.2:8080'),
      'settings put global http_proxy "10.0.0.2:8080"',
    );
    expect(
      restoreProxyCommand('[::1]:8080'),
      'settings put global http_proxy "[::1]:8080"',
    );
  });

  test('unsafe original value restores to cleared', () {
    expect(restoreProxyCommand('1.2.3.4:80; rm -rf /'), clearCmd);
    expect(isSafeProxyValue('[::1]:8080'), isTrue);
    expect(isSafeProxyValue('a' * 255), isTrue);
    for (final bad in [
      "a'b",
      'a;b',
      r'a$b',
      'a`b',
      'a b',
      'a\nb',
      '1.2.3.4:80\n',
      '',
      'a' * 256,
    ]) {
      expect(isSafeProxyValue(bad), isFalse, reason: bad);
    }
  });

  test('watchdog with unsafe original clears instead of embedding it', () {
    const unsafe = "1.2.3.4:80'; reboot; '";
    final cmd = watchdogCommand(
      port: 41234,
      appPackage: 'tw.reh.silverpalace.gacha',
      original: unsafe,
    );
    expect(cmd, contains('{ $clearCmd; exit 0; }'));
    expect(cmd, isNot(contains(unsafe)));
    expect(cmd, isNot(contains('reboot')));
  });

  test('watchdog command embeds port, package and restore', () {
    expect(
      watchdogCommand(
        port: 41234,
        appPackage: 'tw.reh.silverpalace.gacha',
        original: null,
      ),
      r"trap '' HUP; setsid sh -c 'n=0; while :; do p=$(settings get global http_proxy); "
      r'if [ "$p" = "127.0.0.1:41234" ]; then n=0; '
      r'pidof tw.reh.silverpalace.gacha >/dev/null || '
      '{ $clearCmd; exit 0; }; '
      r'elif [ -n "$p" ] || [ $n -ge 5 ]; then exit 0; else n=$((n+1)); fi; '
      r"sleep 2; done' </dev/null >/dev/null 2>&1 &",
    );
  });

  test('watchdog rejects a package name that is not safe to embed', () {
    for (final bad in ['', 'a b', "a'b", 'a;b', r'a$b', 'a\nb', 'a/b']) {
      expect(
        () => watchdogCommand(port: 1, appPackage: bad, original: null),
        throwsArgumentError,
        reason: bad,
      );
    }
  });

  test('host names with underscores are safe proxy values', () {
    expect(isSafeProxyValue('my_proxy.lan:8080'), isTrue);
    expect(
      restoreProxyCommand('my_proxy.lan:8080'),
      'settings put global http_proxy "my_proxy.lan:8080"',
    );
  });

  test('watchdog quotes a safe custom original inside its script', () {
    expect(
      watchdogCommand(
        port: 41234,
        appPackage: 'tw.reh.silverpalace.gacha',
        original: '[::1]:8080',
      ),
      r"trap '' HUP; setsid sh -c 'n=0; while :; do p=$(settings get global http_proxy); "
      r'if [ "$p" = "127.0.0.1:41234" ]; then n=0; '
      r'pidof tw.reh.silverpalace.gacha >/dev/null || '
      r'{ settings put global http_proxy "[::1]:8080"; exit 0; }; '
      r'elif [ -n "$p" ] || [ $n -ge 5 ]; then exit 0; else n=$((n+1)); fi; '
      r"sleep 2; done' </dev/null >/dev/null 2>&1 &",
    );
  });

  test('apply verifies the setting took effect', () async {
    final ok = _FakeShell('127.0.0.1:41234\n');
    await SystemProxyController(ok.exec).apply(41234);
    expect(ok.commands.first, 'settings put global http_proxy 127.0.0.1:41234');

    final bad = _FakeShell('null\n');
    await expectLater(
      SystemProxyController(bad.exec).apply(41234),
      throwsA(isA<SystemProxyException>()),
    );
  });

  test('controller methods send the expected commands', () async {
    final shell = _FakeShell('10.0.0.2:8080\n');
    final c = SystemProxyController(shell.exec);
    expect(await c.readCurrent(), '10.0.0.2:8080');
    await c.restore('10.0.0.2:8080');
    await c.restore(null);
    await c.startWatchdog(
      port: 41234,
      appPackage: 'tw.reh.silverpalace.gacha',
      original: null,
    );
    expect(shell.commands, [
      getProxyCommand,
      'settings put global http_proxy "10.0.0.2:8080"',
      clearCmd,
      watchdogCommand(
        port: 41234,
        appPackage: 'tw.reh.silverpalace.gacha',
        original: null,
      ),
    ]);
  });

  test('watchdog log reports a custom value only when it is safe', () async {
    final records = <LogRecord>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    addTearDown(() => Logger.root.level = level);
    final sub = Logger('capture.system_proxy').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    final c = SystemProxyController(_FakeShell('').exec);
    await c.startWatchdog(port: 1, appPackage: 'p', original: 'a b');
    await c.startWatchdog(port: 1, appPackage: 'p', original: '1.2.3.4:80');
    expect(records.map((r) => r.message), [
      'watchdog started port=1 hasCustomValue=false',
      'watchdog started port=1 hasCustomValue=true',
    ]);
  });
}
