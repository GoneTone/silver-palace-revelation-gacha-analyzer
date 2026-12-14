/// Windows 安裝程式（Inno Setup）的固定識別資訊。
class WindowsInstaller {
  /// 防止外部實例化。
  const WindowsInstaller._();

  /// 安裝程式的 AppId；須與 `scripts/build_installer/installer.iss` 的 `MyAppId` 一致。
  static const String appId = '{2ADE7146-8ACD-405B-AD53-2B269EEC7311}';

  /// 主程式執行檔名；須與 `installer.iss` 的 `MyAppExeName` 一致。
  static const String exeName = 'silver_palace_revelation_gacha_analyzer.exe';

  /// 版本 [version] 的安裝檔檔名；須與 `installer.iss` 的 `OutputBaseFilename`（加 `.exe`）一致。
  static String fileName(String version) =>
      'Silver_Palace_Revelation_Gacha_Analyzer-Setup-$version.exe';
}
