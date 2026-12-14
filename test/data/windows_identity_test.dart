import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/data/game_versions.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/windows_installer.dart';

void main() {
  const pkg = 'silver_palace_revelation_gacha_analyzer';
  const caCn = 'Silver Palace Revelation Gacha Analyzer Root CA';
  final iss = File('scripts/build_installer/installer.iss').readAsStringSync();
  final rc = File('windows/runner/Runner.rc').readAsStringSync();
  final ca = File('rust/src/ca.rs').readAsStringSync();
  final cmake = File('windows/CMakeLists.txt').readAsStringSync();

  test('installer cleans the user data folder named by Runner.rc', () {
    // path_provider 的資料夾是 %APPDATA%\<CompanyName>\<ProductName>。
    expect(rc, contains('VALUE "CompanyName", "tw.reh"'));
    expect(rc, contains('VALUE "ProductName", "$pkg"'));
    expect(iss, contains(r'{userappdata}\tw.reh\' + pkg));
  });

  test('installer removes the root CA that ca.rs creates', () {
    expect(ca, contains('.join("$pkg")'));
    expect(iss, contains("'{userappdata}\\$pkg'"));
    expect(ca, contains('"$caCn"'));
    expect(iss, contains('Root "$caCn"'));
  });

  test('installer and app agree on AppId and executable', () {
    expect(iss, contains('#define MyAppId       "${WindowsInstaller.appId}"'));
    expect(
      iss,
      contains('#define MyAppExeName  "${WindowsInstaller.exeName}"'),
    );
    expect(WindowsInstaller.appId, currentGameVersion.windowsAppId);
    expect(WindowsInstaller.exeName, currentGameVersion.windowsExeName);
    expect(cmake, contains('set(BINARY_NAME "$pkg")'));
    expect('$pkg.exe', WindowsInstaller.exeName);
  });
}
