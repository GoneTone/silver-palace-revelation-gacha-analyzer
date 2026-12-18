import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

/// 將出率（0.0–1.0）格式化為固定兩位小數的百分比「數字」字串（不含 % 符號）。
String formatPercent(double rate) => (rate * 100).toStringAsFixed(2);

/// 組裝「佔比 · 平均間隔」副標題。
///
/// [rate] 為出率（0.0–1.0），[avg] 為平均間隔抽數；[avg] 為 null 時只回傳佔比，
/// 不接「· 平均間隔」段。有 [upAvg]（限時池 UP 的平均）時改成三行：佔比、
/// UP 平均、全部平均。
String formatRateWithAvg(
  AppLocalizations l,
  double rate,
  double? avg, {
  double? upAvg,
}) {
  final pct = l.statsShareOfTotal(formatPercent(rate));
  if (avg == null) return pct;
  if (upAvg == null) {
    return '$pct · ${l.pityAverageInterval(formatAverage(avg))}';
  }
  return [
    pct,
    l.pityAverageIntervalUp(formatAverage(upAvg)),
    l.pityAverageIntervalAll(formatAverage(avg)),
  ].join('\n');
}

/// 平均間隔抽數固定顯示兩位小數。
String formatAverage(double avg) => avg.toStringAsFixed(2);

/// 保底文案裡的稀有度字樣：[upOnly]（限時池五星只在 UP 歸零）時為「UP 5★」，
/// 否則為「5★」。
String formatPityStar(AppLocalizations l, int rank, {bool upOnly = false}) {
  final star = l.rarityStar(rank);
  return upOnly ? l.rarityUpStar(star) : star;
}
