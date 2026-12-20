import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';

/// 依稀有度 rank 取對應主色 token（白銀之城僅 3/4/5★）。
Color accentForRank(int rank, GachaTokens t) => switch (rank) {
  5 => t.fiveStar,
  4 => t.fourStar,
  3 => t.threeStar,
  _ => t.textMuted,
};

/// 非 UP 部分的透明度：圓環的非 UP 段、圖例雙色色塊右半、UP 統計比例條淡色段共用，
/// 顏色是同星級主題色乘上這個值。
const double kNonUpAlpha = 0.42;
