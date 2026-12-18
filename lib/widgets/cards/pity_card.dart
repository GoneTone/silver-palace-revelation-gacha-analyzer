import 'package:material_ui/material_ui.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_pity.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/utils/stat_format.dart';

/// 顯示單一稀有度的保底進度卡片，包含抽數、進度條與副標題。
class PityCard extends StatelessWidget {
  /// 建立 [PityCard]。
  const PityCard({
    super.key,
    required this.label,
    required this.rank,
    required this.pity,
    required this.accent,
    this.upOnly = false,
    this.anyPity,
  });

  /// 卡片標籤（顯示於最上方，轉 uppercase）。
  final String label;

  /// 該 pity 對應的稀有度（5 / 4 / 3 / 2）。
  /// 用來決定「暫無 N★」副文字裡的 N。
  final int rank;

  /// 保底狀態資料。
  final Pity pity;

  /// 左側邊條與進度條的主色。
  final Color accent;

  /// 保底是否只在 UP 歸零（限時池五星）；為 true 時「暫無 N★」改寫成「暫無 UP N★」。
  final bool upOnly;

  /// 限時池同一稀有度「含歪」的保底資料；有值時平均改標「UP 平均」，並在下方
  /// 多一行全部平均。上次 UP 之後歪過時，該行前面再加「距上一個 N★（含歪）」；
  /// 沒歪過時這個距離跟 UP 的相同，不重複列。
  final Pity? anyPity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final l = AppLocalizations.of(context)!;
    final phase = pityPhaseOf(pity);
    final any = anyPity;
    final anyLine = any == null
        ? const <String>[]
        : [
            if (any.current < pity.current)
              l.pitySinceLastAny(l.rarityStar(rank), any.current),
            if (any.averageInterval case final avg?)
              l.pityAverageIntervalAll(formatAverage(avg)),
          ];

    return _PityCardFrame(
      accent: phase == PityPhase.guaranteed ? tokens.stateWarning : accent,
      children: [
        Text(label.toUpperCase(), style: theme.textTheme.labelSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l.pityCurrent(pity.current, pity.threshold),
          // 由右往左的語言會把「5 / 80」排成「80 / 5」。
          textDirection: TextDirection.ltr,
          style: displayNumberStyle(tokens),
        ),
        const SizedBox(height: AppSpacing.s),
        _BreathingBar(pity: pity, accent: accent),
        const SizedBox(height: AppSpacing.xs),
        _Subtitle(
          pity: pity,
          rank: rank,
          upOnly: upOnly,
          upAverage: any != null,
        ),
        if (anyLine.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            anyLine.join(' · '),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: tokens.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// [PityPairCard] 裡一條保底的資料。
@immutable
class PityGauge {
  /// 建立 [PityGauge]。
  const PityGauge({
    required this.label,
    required this.rank,
    required this.pity,
    this.upOnly = false,
  });

  /// 這條保底的標籤。
  final String label;

  /// 稀有度，用於「暫無 N★」文案。
  final int rank;

  /// 保底狀態資料。
  final Pity pity;

  /// 保底是否只在 UP 歸零，決定「暫無」文案是否寫「UP N★」。
  final bool upOnly;
}

/// 同一張卡片上下疊兩條保底（限時池的 UP 4★ 與 4★ 以上），每條為標籤＋抽數一行、
/// 進度條、副標題。
class PityPairCard extends StatelessWidget {
  /// 建立 [PityPairCard]。
  const PityPairCard({
    super.key,
    required this.top,
    required this.bottom,
    required this.accent,
  });

  /// 上方的保底。
  final PityGauge top;

  /// 下方的保底。
  final PityGauge bottom;

  /// 左側邊條與進度條的主色。
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    final guaranteed = [
      top,
      bottom,
    ].any((g) => pityPhaseOf(g.pity) == PityPhase.guaranteed);
    return _PityCardFrame(
      accent: guaranteed ? tokens.stateWarning : accent,
      children: [
        _CompactGauge(gauge: top, accent: accent),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
          child: Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
        ),
        _CompactGauge(gauge: bottom, accent: accent),
      ],
    );
  }
}

/// [PityPairCard] 的一條保底：標籤與抽數同一行，下接進度條與副標題。
class _CompactGauge extends StatelessWidget {
  const _CompactGauge({required this.gauge, required this.accent});

  /// 保底資料。
  final PityGauge gauge;

  /// 進度條主色。
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final l = AppLocalizations.of(context)!;
    final p = gauge.pity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 窄卡片（手機橫向、放大字體）放不下同一行時，抽數換到下一行。
        // Wrap 預設只有內容寬，要撐滿整列 spaceBetween 才能把抽數推到右側。
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.s,
            children: [
              Text(
                gauge.label.toUpperCase(),
                style: theme.textTheme.labelSmall,
              ),
              Text(
                l.pityCurrent(p.current, p.threshold),
                textDirection: TextDirection.ltr,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _BreathingBar(pity: p, accent: accent),
        const SizedBox(height: AppSpacing.xs),
        _Subtitle(pity: p, rank: gauge.rank, upOnly: gauge.upOnly),
      ],
    );
  }
}

/// 保底卡片的外框：左側色條＋卡片底色，內容由上而下排列。
class _PityCardFrame extends StatelessWidget {
  const _PityCardFrame({required this.accent, required this.children});

  /// 左側色條顏色。
  final Color accent;

  /// 卡片內容。
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    return Container(
      constraints: const BoxConstraints(minHeight: 80),
      padding: const EdgeInsets.all(AppSpacing.m),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        border: BorderDirectional(start: BorderSide(color: accent, width: 3)),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

/// 保底卡片的顯示階段，決定顏色與副標題文案。
enum PityPhase {
  /// 一般。
  normal,

  /// 快保底。
  close,

  /// 已達保底。
  guaranteed,
}

/// 依 [Pity] 狀態判斷目前顯示階段。
PityPhase pityPhaseOf(Pity p) {
  if (p.progress >= 1.0 || p.distance == 0) return PityPhase.guaranteed;
  // 5★ 池（threshold 80 以上）：剩餘 20 抽以內顯示「快保底」。
  // 4★ 等較小的保底用 30% 作為比例門檻。
  final closeAt = p.threshold > 20 ? 20 : (p.threshold * 0.3).ceil();
  if (p.distance <= closeAt) return PityPhase.close;
  return PityPhase.normal;
}

/// 保底進度條；「快保底」且未要求減少動態時加入呼吸閃爍動畫。
class _BreathingBar extends StatefulWidget {
  const _BreathingBar({required this.pity, required this.accent});

  /// 保底狀態資料，決定進度與階段。
  final Pity pity;

  /// 一般階段的主色。
  final Color accent;

  @override
  State<_BreathingBar> createState() => _BreathingBarState();
}

/// State for [_BreathingBar]；管理「快保底」閃爍動畫的 [AnimationController]。
class _BreathingBarState extends State<_BreathingBar>
    with SingleTickerProviderStateMixin {
  /// 用於進度條閃爍效果的動畫控制器（`close` phase 時啟動）。
  late final AnimationController _breath;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBreath();
  }

  @override
  void didUpdateWidget(_BreathingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBreath();
  }

  /// 只在「快保底」且未要求減少動態時跑呼吸動畫；計時器一跑就會每個 vsync 都排一幀。
  void _syncBreath() {
    final animate =
        pityPhaseOf(widget.pity) == PityPhase.close &&
        !MediaQuery.disableAnimationsOf(context);
    if (animate) {
      if (!_breath.isAnimating) _breath.repeat(reverse: true);
    } else if (_breath.isAnimating || _breath.value != 0) {
      _breath
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    final phase = pityPhaseOf(widget.pity);
    final accent = phase == PityPhase.guaranteed
        ? tokens.stateWarning
        : widget.accent;

    Widget bar = Container(
      width: double.infinity,
      height: 8,
      decoration: BoxDecoration(
        color: tokens.borderSubtle,
        borderRadius: BorderRadius.circular(4),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: widget.pity.progress.clamp(0.0, 1.0),
          heightFactor: 1.0,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: phase == PityPhase.normal
                    ? [accent.withValues(alpha: 0.7), accent]
                    : [tokens.fourStar, accent],
              ),
            ),
          ),
        ),
      ),
    );

    if (_breath.isAnimating) {
      bar = RepaintBoundary(
        child: AnimatedBuilder(
          animation: _breath,
          builder: (_, child) =>
              Opacity(opacity: 0.7 + 0.3 * _breath.value, child: child),
          child: bar,
        ),
      );
    }
    return bar;
  }
}

/// 保底副標題：依 [PityPhase] 顯示對應文案，接可選的平均間隔。
class _Subtitle extends StatelessWidget {
  const _Subtitle({
    required this.pity,
    required this.rank,
    required this.upOnly,
    this.upAverage = false,
  });

  /// 保底狀態資料，用於距離與平均間隔文案。
  final Pity pity;

  /// 稀有度，用於「暫無 N★」文案。
  final int rank;

  /// 保底是否只在 UP 歸零，決定文案是否寫「UP N★」。
  final bool upOnly;

  /// 平均是否標成「UP 平均」（同卡另有「全部平均」時用來區分）。
  final bool upAverage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final l = AppLocalizations.of(context)!;

    final (text, color) = switch (pityPhaseOf(pity)) {
      PityPhase.guaranteed => (l.pityGuaranteed, tokens.stateWarning),
      PityPhase.close => (l.pityClose(pity.distance), tokens.stateWarning),
      PityPhase.normal =>
        pity.lastRecordAt == null
            ? (
                l.pityNoMainRarity(formatPityStar(l, rank, upOnly: upOnly)),
                tokens.textMuted,
              )
            : (l.pityDistance(pity.distance), tokens.textMuted),
    };

    final baseStyle = theme.textTheme.bodyMedium;
    final avg = pity.averageInterval;

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: text,
            style: baseStyle?.copyWith(color: color),
          ),
          if (pity.hitCount >= 1 && avg != null)
            TextSpan(
              text:
                  ' · ${upAverage ? l.pityAverageIntervalUp(formatAverage(avg)) : l.pityAverageInterval(formatAverage(avg))}',
              style: baseStyle?.copyWith(color: tokens.textMuted),
            ),
        ],
      ),
      style: baseStyle,
    );
  }
}
