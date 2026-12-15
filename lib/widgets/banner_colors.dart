import 'package:material_ui/material_ui.dart';

/// 卡池配色表，給 Timeline 系列 widget 共用。
///
/// 配色刻意全部落在 cyan → 洋紅 的冷色／洋紅弧段，避開「歐非色」占用的綠
/// （[GachaTokens.stateSuccess]）、琥珀（[GachaTokens.stateWarning]）、紅
/// （[GachaTokens.stateDanger]）三個色帶——時間軸已改以歐非色標示節點與抽數，
/// 卡池色僅作為卡池名稱／圖例的識別，若落在同色帶會與歐非語意混淆。每個
/// 卡池一個獨特色相，dark / light 各一組對應飽和度。
@immutable
class BannerColors {
  /// 建立 [BannerColors]。
  const BannerColors({
    required this.limitedRepertoire,
    required this.limitedMonologue,
    required this.standardRepertoire,
    required this.standardMonologue,
    required this.debutPerformance,
    required this.fallback,
  });

  /// 依當前 [Brightness] 取得 dark / light palette。
  factory BannerColors.of(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;

  /// Dark mode palette（全部位於 cyan → 洋紅 弧段，避開綠／琥珀／紅）。
  static const _dark = BannerColors(
    limitedRepertoire: Color(0xFF22B5C2), // 青藍
    limitedMonologue: Color(0xFF4C9CEA), // 天藍
    standardRepertoire: Color(0xFF6E7CE8), // 矢車菊藍
    standardMonologue: Color(0xFFA56FDE), // 紫羅蘭
    debutPerformance: Color(0xFF7E8AA8), // 灰藍
    fallback: Color(0xFF8A92A6), // 中性
  );

  /// Light mode palette（同色相、加深以利白底對比）。
  static const _light = BannerColors(
    limitedRepertoire: Color(0xFF0E8C99), // 青藍
    limitedMonologue: Color(0xFF2E6FC4), // 天藍
    standardRepertoire: Color(0xFF4A4FC0), // 矢車菊藍
    standardMonologue: Color(0xFF8341B0), // 紫羅蘭
    debutPerformance: Color(0xFF5A6680), // 灰藍
    fallback: Color(0xFF6A7080), // 中性
  );

  /// 限時劇目配色（pool_id 2001）。
  final Color limitedRepertoire;

  /// 限時獨白配色（pool_id 3001）。
  final Color limitedMonologue;

  /// 固定劇目配色（pool_id 1001）。
  final Color standardRepertoire;

  /// 固定獨白配色（pool_id 1002）。
  final Color standardMonologue;

  /// 首演劇目配色（pool_id 4001）。
  final Color debutPerformance;

  /// 未知 cardPoolType 的備用配色。
  final Color fallback;

  /// 依 [cardPoolType] 字串（如 `'2001'`）回傳對應色；未知 type 回傳 [fallback]。
  Color colorFor(String cardPoolType) => switch (cardPoolType) {
    '2001' => limitedRepertoire,
    '3001' => limitedMonologue,
    '1001' => standardRepertoire,
    '1002' => standardMonologue,
    '4001' => debutPerformance,
    _ => fallback,
  };
}
