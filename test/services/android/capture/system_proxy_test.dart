import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/system_proxy.dart';

/// 假 shell：記錄指令，`settings get` 依 [getOutput] 回傳。
class _FakeShell {
  /// `settings get global http_proxy` 要回傳的輸出。
  String getOutput;

  /// 依序收到的指令。
  final commands = <String>[];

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
  const clearCmd =
      'settings put global http_proxy :0 && settings delete global http_proxy';

  test('parseProxyValue treats null, empty and :0 as no proxy', () {
    expect(parseProxyValue('null\n'), isNull);
    expect(parseProxyValue(''), isNull);
    expect(parseProxyValue(':0'), isNull);
    expect(parseProxyValue('10.0.0.2:8080\n'), '10.0.0.2:8080');
  });

  test('restore of no proxy clears then deletes', () {
    expect(restoreProxyCommand(null), clearCmd);
  });

  test('restore of custom proxy puts it back', () {
    expect(
      restoreProxyCommand('10.0.0.2:8080'),
      'settings put global http_proxy 10.0.0.2:8080',
    );
  });

  test('unsafe original value restores to cleared', () {
    expect(restoreProxyCommand('1.2.3.4:80; rm -rf /'), clearCmd);
    expect(isSafeProxyValue("a'b"), isFalse);
    expect(isSafeProxyValue('[::1]:8080'), isTrue);
  });

  test('watchdog command embeds port, package and restore', () {
    expect(
      watchdogCommand(
        port: 41234,
        appPackage: 'tw.reh.silverpalace.gacha',
        original: null,
      ),
      r"trap '' HUP; setsid sh -c 'while :; do p=$(settings get global http_proxy); "
      r'[ "$p" = "127.0.0.1:41234" ] || exit 0; '
      r'pidof tw.reh.silverpalace.gacha >/dev/null || '
      '{ $clearCmd; exit 0; }; '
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
}
