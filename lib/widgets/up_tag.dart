import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/rank_palette.dart';

/// 名稱旁的「UP」膠囊標籤，標示當期 UP 的紀錄；顏色跟著該筆的稀有度。
class UpTag extends StatelessWidget {
  /// 建立 [UpTag]，[rank] 為該筆紀錄的星級，[label] 為標籤文字。
  const UpTag({super.key, required this.rank, this.label = 'UP'});

  /// 該筆紀錄的星級，決定標籤顏色。
  final int rank;

  /// 標籤文字；預設「UP」，UP 統計列用「5★ UP」這類星級加 UP。
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = accentForRank(rank, Theme.of(context).gacha);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 11,
        ),
      ),
    );
  }
}
