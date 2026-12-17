import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/accounts_bundle.dart';

/// 第三方平台匯入器：把該平台的匯出檔轉成本軟體的 [AccountsBundle]，之後接回
/// 既有匯入下游（帳號挑選 → 確認 → 合併寫入＋補圖）。新增平台＝加一個實作類別
/// 並在 [kPlatformImporters] 註冊一行。
abstract interface class PlatformImporter {
  /// 穩定識別鍵（平台名稱的 snake_case）。
  String get id;

  /// 平台顯示名（在地化）。
  String displayName(AppLocalizations l);

  /// 平台清單列的副標（在地化）；null 表示不顯示。
  String? subtitle(AppLocalizations l);

  /// 平台清單列前置的平台圖示（asset 路徑）。
  String get iconAsset;

  /// 可接受的副檔名（如 `['json']`）。
  List<String> get fileExtensions;

  /// 解析檔案內容為 [AccountsBundle]。
  ///
  /// 非此平台格式丟 `ForeignBundleException`；結構／型別不符丟 [FormatException]。
  AccountsBundle parse(String content);
}

/// 已支援的第三方平台清單。新增平台時在此追加。
const List<PlatformImporter> kPlatformImporters = [];
