import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';

/// 依稀有度 rank 取對應主色 token（白銀之城僅 3/4/5★）。
Color accentForRank(int rank, GachaTokens t) => switch (rank) {
  5 => t.fiveStar,
  4 => t.fourStar,
  3 => t.threeStar,
  _ => t.textMuted,
};

/// 非 UP 部分的顏色：把 [color] 往白色混 35%，深淺主題都是同色「淡一階」。
///
/// 圓環的非 UP 段、圖例雙色色塊右半、UP 統計的比例條淡色段與說明色塊共用。
/// 不用半透明是因為深色卡底會把金、紫兩色都壓成灰褐，分不出星級。
Color nonUpColor(Color color) => Color.lerp(color, Colors.white, 0.35)!;
