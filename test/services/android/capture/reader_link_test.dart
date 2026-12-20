import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/capture/reader_link.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/shell_exec.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';

/// 測試用 apk 路徑。
const _apk = '/data/app/~~Ab3-_==/tw.reh.silverpalace.gacha-Zx9==/base.apk';

/// 假讀取程式腳本：收到已連上的 [Socket] 與啟動指令中解析出的讀取程式 token。
typedef _Script = Future<void> Function(Socket socket, String token);

/// 從啟動指令解析出的 `<port> <readerToken> <appToken>`。
RegExpMatch _parse(String command) =>
    RegExp(r'ScreenReader (\d+) ([0-9a-f]+) ([0-9a-f]+) ').firstMatch(command)!;

/// 建立假 exec：解析啟動指令後連回 loopback，並交給 [script] 處理；測試結束時關掉連線。
ShellExec _fakeExec(_Script script) {
  return (command) async {
    final m = _parse(command);
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      int.parse(m.group(1)!),
    );
    addTearDown(socket.destroy);
    unawaited(script(socket, m.group(2)!));
    return Uint8List(0);
  };
}

/// 對 [socket] 寫入一行並 flush。
Future<void> _send(Socket socket, String line) async {
  socket.write('$line\n');
  await socket.flush();
}

void main() {
  group('launch command', () {
    test('launch command quotes a real data-app apk path', () {
      final c = readerLaunchCommand(
        apkPath: _apk,
        port: 40123,
        token: 'abc123',
        appToken: 'def456',
        gamePackagePrefix: silverPalacePackagePrefix,
      );
      expect(c, contains("CLASSPATH='$_apk'"));
      expect(c, contains("trap '' HUP"));
      expect(c, contains('setsid app_process /system/bin $screenReaderClass'));
      expect(c, contains('40123 abc123 def456 $silverPalacePackagePrefix'));
      expect(c, endsWith(' </dev/null >/dev/null 2>&1 &'));
    });

    test('an apk path with a quote or newline is refused', () {
      for (final bad in ["/a'b/base.apk", '/a\nb/base.apk']) {
        expect(
          () => readerLaunchCommand(
            apkPath: bad,
            port: 1,
            token: 't',
            appToken: 'a',
            gamePackagePrefix: 'p',
          ),
          throwsArgumentError,
        );
      }
    });

    test('kill command pattern matches the reader but not its own shell', () {
      final pattern = RegExp(
        RegExp(r"'([^']+)'").firstMatch(readerKillCommand)!.group(1)!,
      );
      expect(
        pattern.hasMatch('app_process /system/bin $screenReaderClass 1 t p'),
        isTrue,
      );
      expect(pattern.hasMatch(readerKillCommand), isFalse);
      expect(pattern.hasMatch('sh -c "$readerKillCommand"'), isFalse);
    });
  });

  group('ReaderLink', () {
    test('ready opens the link and texts arrive decoded', () async {
      final link = await ReaderLink.open(
        exec: _fakeExec((s, token) async {
          await _send(s, 'hello $token');
          await _send(s, 'ready');
          await _send(
            s,
            'text ${jsonEncode("https://x-gacha.silverpalacegame.com/a?b=1")}',
          );
        }),
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      expect(
        await link.texts.first,
        'https://x-gacha.silverpalacegame.com/a?b=1',
      );
      await link.stop();
    });

    test('both tokens are distinct 32 lowercase hex chars', () async {
      RegExpMatch? seen;
      final link = await ReaderLink.open(
        exec: (command) async {
          seen = _parse(command);
          return _fakeExec((s, token) async {
            await _send(s, 'hello $token');
            await _send(s, 'ready');
          })(command);
        },
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      final hex = matches(RegExp(r'^[0-9a-f]{32}$'));
      expect(seen!.group(2), hex);
      expect(seen!.group(3), hex);
      expect(seen!.group(2), isNot(seen!.group(3)));
      await link.stop();
    });

    test('the reader gets the app token right after its own hello', () async {
      final first = Completer<String>();
      String? appToken;
      final link = await ReaderLink.open(
        exec: (command) async {
          appToken = _parse(command).group(3);
          return _fakeExec((s, token) async {
            utf8.decoder.bind(s).transform(const LineSplitter()).listen((l) {
              if (!first.isCompleted) first.complete(l);
            });
            await _send(s, 'hello $token');
            await first.future;
            await _send(s, 'ready');
          })(command);
        },
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      expect(await first.future, 'ack $appToken');
      await link.stop();
    });

    test('a disconnect after hello fails fast as closedBeforeReady', () async {
      final watch = Stopwatch()..start();
      await expectLater(
        ReaderLink.open(
          exec: _fakeExec((s, token) async {
            await _send(s, 'hello $token');
            s.destroy();
          }),
          apkPath: _apk,
          readyTimeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<ReaderUnavailable>().having(
            (e) => e.reason,
            'reason',
            'closedBeforeReady',
          ),
        ),
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    });

    test('text sent before ready is still delivered', () async {
      final link = await ReaderLink.open(
        exec: _fakeExec((s, token) async {
          await _send(s, 'hello $token');
          await _send(s, 'text ${jsonEncode("early")}');
          await _send(s, 'ready');
        }),
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      expect(await link.texts.first, 'early');
      await link.stop();
    });

    test('a repeated ready logs the connection once', () async {
      final records = <LogRecord>[];
      final oldLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(() {
        sub.cancel();
        Logger.root.level = oldLevel;
      });
      final link = await ReaderLink.open(
        exec: _fakeExec((s, token) async {
          await _send(s, 'hello $token');
          await _send(s, 'ready');
          await _send(s, 'ready');
          await _send(s, 'text ${jsonEncode("after")}');
        }),
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      expect(await link.texts.first, 'after');
      await link.stop();
      expect(
        records.where((r) => r.message.startsWith('reader connected')),
        hasLength(1),
      );
    });

    test('error line fails with its code', () async {
      await expectLater(
        ReaderLink.open(
          exec: _fakeExec((s, token) async {
            await _send(s, 'hello $token');
            await _send(s, 'error reflect');
          }),
          apkPath: _apk,
          readyTimeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<ReaderUnavailable>().having(
            (e) => e.reason,
            'reason',
            'error:reflect',
          ),
        ),
      );
    });

    test('no ready within the timeout fails', () async {
      await expectLater(
        ReaderLink.open(
          exec: _fakeExec((s, token) => _send(s, 'hello $token')),
          apkPath: _apk,
          readyTimeout: const Duration(milliseconds: 100),
        ),
        throwsA(
          isA<ReaderUnavailable>().having((e) => e.reason, 'reason', 'timeout'),
        ),
      );
    });

    test('exec failure fails as launchFailed', () async {
      await expectLater(
        ReaderLink.open(
          exec: (_) async => throw StateError('boom'),
          apkPath: _apk,
          readyTimeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<ReaderUnavailable>().having(
            (e) => e.reason,
            'reason',
            'launchFailed',
          ),
        ),
      );
    });

    test(
      'a wrong-token connection is closed without the app token and the real reader still accepted',
      () async {
        late List<int> foreignGot;
        Socket? real;
        final link = await ReaderLink.open(
          exec: (command) async {
            final m = _parse(command);
            final port = int.parse(m.group(1)!);
            final foreign = await Socket.connect(
              InternetAddress.loopbackIPv4,
              port,
            );
            await _send(foreign, 'hello wrong');
            foreignGot = await foreign
                .fold<List<int>>([], (a, b) => a..addAll(b))
                .timeout(const Duration(seconds: 5));
            foreign.destroy();
            real = await Socket.connect(InternetAddress.loopbackIPv4, port);
            await _send(real!, 'hello ${m.group(2)}');
            await _send(real!, 'ready');
            return Uint8List(0);
          },
          apkPath: _apk,
          readyTimeout: const Duration(seconds: 5),
        );
        expect(foreignGot, isEmpty);
        await link.stop();
        real?.destroy();
      },
    );

    test(
      'a silent connection is closed once the reader authenticates',
      () async {
        late Future<void> silentDone;
        Socket? silent;
        final link = await ReaderLink.open(
          exec: (command) async {
            final port = int.parse(_parse(command).group(1)!);
            silent = await Socket.connect(InternetAddress.loopbackIPv4, port);
            silentDone = silent!.drain<void>();
            return _fakeExec((s, token) async {
              await _send(s, 'hello $token');
              await _send(s, 'ready');
            })(command);
          },
          apkPath: _apk,
          readyTimeout: const Duration(seconds: 5),
        );
        await silentDone.timeout(const Duration(seconds: 5));
        silent?.destroy();
        await link.stop();
      },
    );

    test('a silent connection is closed when opening times out', () async {
      late Future<void> silentDone;
      Socket? silent;
      await expectLater(
        ReaderLink.open(
          exec: (command) async {
            final port = int.parse(_parse(command).group(1)!);
            silent = await Socket.connect(InternetAddress.loopbackIPv4, port);
            silentDone = silent!.drain<void>();
            return Uint8List(0);
          },
          apkPath: _apk,
          readyTimeout: const Duration(milliseconds: 200),
        ),
        throwsA(isA<ReaderTimeout>()),
      );
      await silentDone.timeout(const Duration(seconds: 5));
      silent?.destroy();
    });

    test(
      'a malformed text line is skipped without logging its content',
      () async {
        final oldLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final records = <LogRecord>[];
        final sub = Logger.root.onRecord.listen(records.add);
        addTearDown(() {
          sub.cancel();
          Logger.root.level = oldLevel;
        });
        final link = await ReaderLink.open(
          exec: _fakeExec((s, token) async {
            await _send(s, 'hello $token');
            await _send(s, 'ready');
            await _send(
              s,
              'text "https://x-gacha.silverpalacegame.com/a?ticket=SECRET',
            );
            await _send(s, 'text ${jsonEncode("ok")}');
          }),
          apkPath: _apk,
          readyTimeout: const Duration(seconds: 5),
        );
        expect(await link.texts.first, 'ok');
        await link.stop();
        expect(records.any((r) => r.message.contains('malformed')), isTrue);
        for (final r in records) {
          expect(
            '${r.message} ${r.error} ${r.stackTrace}',
            isNot(contains('SECRET')),
          );
        }
      },
    );

    test('stop sends stop and closes', () async {
      final received = Completer<String>();
      final link = await ReaderLink.open(
        exec: _fakeExec((s, token) async {
          utf8.decoder.bind(s).transform(const LineSplitter()).listen((line) {
            if (!line.startsWith('ack ') && !received.isCompleted) {
              received.complete(line);
            }
          }, onDone: () => s.destroy());
          await _send(s, 'hello $token');
          await _send(s, 'ready');
        }),
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      await link.stop();
      expect(await received.future.timeout(const Duration(seconds: 5)), 'stop');
      await link.closed.timeout(const Duration(seconds: 5));
      await link.stop();
    });

    test('closed completes when the reader disconnects', () async {
      late Socket client;
      final link = await ReaderLink.open(
        exec: _fakeExec((s, token) async {
          client = s;
          await _send(s, 'hello $token');
          await _send(s, 'ready');
        }),
        apkPath: _apk,
        readyTimeout: const Duration(seconds: 5),
      );
      client.destroy();
      await link.closed.timeout(const Duration(seconds: 5));
      await link.stop();
    });
  });
}
