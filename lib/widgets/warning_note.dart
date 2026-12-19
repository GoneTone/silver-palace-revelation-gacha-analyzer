import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';

/// 提醒色小字加前置 i 圖示的提示列；[centered] 時文字與整列置中，否則靠左。
class WarningNote extends StatelessWidget {
  /// 建立 [WarningNote]。
  const WarningNote(this.text, {super.key, this.centered = false});

  /// 提示文字。
  final String text;

  /// 是否置中。
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.gacha.stateWarning;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.info_outline, size: 16, color: color),
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            text,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
