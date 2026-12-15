import 'dart:async';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/src/rust/api/capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';

/// 有效的入口頁網址與 HTML（UID 為假值）。
const _url =
    'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect'
    '?lang=c_zhtw&pool_id=1001&region=asia&role_id=123456789'
    '&timeoffset=28800&world_id=976';

/// 帶 [token] 的入口頁 HTML。
String _html(String token) =>
    'window.GACHA_LIST_URL = "/server/index.php/gacha/get_list";\n'
    'window.GACHA_ACCESS_TOKEN = "$token";';

/// 由 [html] 組成的攔截事件。
CapturedRedirect _redirect(String html) =>
    CapturedRedirect(url: _url, html: html, timestampMs: 0);

/// 種類為 [kind] 的 [CaptureFailure]。
Matcher _failure(CaptureFailureKind kind) =>
    predicate((e) => e is CaptureFailure && e.kind == kind, 'failure $kind');

void main() {
  late StreamController<CapturedRedirect> redirects;
  late int stops;
  late CaptureSession session;

  setUp(() {
    redirects = StreamController<CapturedRedirect>();
    stops = 0;
    session = captureSessionFromRedirects(redirects.stream, () async {
      stops++;
    });
  });

  test('emits a credential for a valid redirect page', () async {
    redirects.add(_redirect(_html('tok')));
    final cred = await session.credentials.first;
    expect(cred.poolId, '1001');
    expect(cred.accessToken, 'tok');
  });

  test('skips invalid redirect pages', () async {
    redirects
      ..add(_redirect(_html('')))
      ..add(_redirect(_html('tok')));
    expect((await session.credentials.first).accessToken, 'tok');
  });

  test('maps Rust start errors to failure kinds', () {
    expect(
      captureFailureKindOf(AnyhowException('cert_install_failed: x')),
      CaptureFailureKind.certInstall,
    );
    expect(
      captureFailureKindOf(AnyhowException('port_in_use: x')),
      CaptureFailureKind.portInUse,
    );
    expect(
      captureFailureKindOf(AnyhowException('proxy_apply_failed: x')),
      CaptureFailureKind.proxyApply,
    );
    expect(
      captureFailureKindOf(AnyhowException('start_failed: x')),
      CaptureFailureKind.startFailed,
    );
    expect(
      captureFailureKindOf(StateError('x')),
      CaptureFailureKind.startFailed,
    );
  });

  test('forwards Rust errors as capture failures', () {
    redirects.addError(AnyhowException('cert_install_failed: x'));
    expect(
      session.credentials,
      emitsError(_failure(CaptureFailureKind.certInstall)),
    );
  });

  test('reports interrupted when Rust closes the stream unasked', () {
    redirects.close();
    expect(
      session.credentials,
      emitsError(_failure(CaptureFailureKind.interrupted)),
    );
  });

  test('stop closes quietly and stops Rust', () async {
    final events = <Object>[];
    final done = Completer<void>();
    session.credentials.listen(
      events.add,
      onError: events.add,
      onDone: done.complete,
    );
    await session.stop();
    await done.future;
    expect(events, isEmpty);
    expect(stops, 1);
  });

  test(
    'start error followed by stream close emits exactly one failure',
    () async {
      final errors = <Object>[];
      final done = Completer<void>();
      session.credentials.listen(
        (_) {},
        onError: errors.add,
        onDone: done.complete,
      );
      redirects.addError(AnyhowException('port_in_use: x'));
      await redirects.close();
      await done.future;
      expect(errors, hasLength(1));
      expect(errors.single, _failure(CaptureFailureKind.portInUse));
    },
  );
}
