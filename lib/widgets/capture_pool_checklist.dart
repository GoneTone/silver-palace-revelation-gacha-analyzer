import 'package:material_ui/material_ui.dart';

import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/warning_note.dart';

/// 等待擷取時的卡池打勾清單（依側欄順序），需要首演劇目時附上它的說明；電腦版與 Android 共用。
class CapturePoolChecklist extends StatelessWidget {
  /// 建立 [CapturePoolChecklist]。
  const CapturePoolChecklist({
    super.key,
    required this.neededPools,
    required this.obtainedPools,
    this.centered = false,
  });

  /// 要列出的卡池 ID。
  final List<String> neededPools;

  /// 已取得 token 的卡池 ID。
  final Set<String> obtainedPools;

  /// 是否置中排列（Android）；預設靠左（電腦版）。
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          spacing: AppSpacing.l,
          runSpacing: AppSpacing.s,
          children: [
            for (final t in gachaTypes)
              if (neededPools.contains(t.key))
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    obtainedPools.contains(t.key)
                        ? Icon(
                            Icons.check_circle,
                            size: 18,
                            color: tokens.stateSuccess,
                          )
                        : Icon(
                            Icons.more_horiz,
                            size: 18,
                            color: tokens.textMuted,
                          ),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(child: Text(t.resolveName(l))),
                  ],
                ),
          ],
        ),
        if (neededPools.contains('4001')) ...[
          const SizedBox(height: AppSpacing.s),
          WarningNote(
            l.progressCapturePremiereNote(
              gachaTypeFor('4001').resolveName(l),
              gachaTypeFor('4001').primaryPity.threshold,
            ),
            centered: centered,
          ),
        ],
      ],
    );
  }
}
