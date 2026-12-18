import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';

/// 保底規則：指定 rank 的抽數門檻。
class PityRule {
  /// 建立 [PityRule]。
  const PityRule({
    required this.rank,
    required this.threshold,
    this.upOnly = false,
  });

  /// 觸發保底的星級。
  final int rank;

  /// 觸發保底所需的抽數。
  final int threshold;

  /// 只有抽到 UP 才讓計數歸零（限時池五星：歪到非限定五星不歸零）。
  final bool upOnly;
}

/// 卡池類型定義，含 API cardPoolType、名稱 i18n key 與保底規則。
class GachaType {
  /// 建立 [GachaType]。
  const GachaType({
    required this.cardPoolType,
    required this.nameKey,
    required this.pities,
    this.secondaryUpPity,
  });

  /// 白銀之城紀錄頁的 `pool_id`（2001、3001、1001、1002、4001）。
  final int cardPoolType;

  /// 對外 key/route/map 用的字串（即 [cardPoolType] 的字串形式）。
  /// 轉換只發生於此 getter，禁止散落於各處硬轉（spec D4）。
  String get key => cardPoolType.toString();

  /// i18n key（透過 [resolveName] 取顯示字串）。
  final String nameKey;

  /// 由高 rank 到低 rank。[0] 為主保底（5★），[1] 為副保底（4★）。
  final List<PityRule> pities;

  /// 主保底（[pities] 第一條）。
  PityRule get primaryPity => pities.first;

  /// 副保底（若 [pities] 長度 > 1），否則 null。
  PityRule? get secondaryPity => pities.length > 1 ? pities[1] : null;

  /// 限時池的「UP 4★」保底，跟 [secondaryPity] 顯示在同一張卡片；沒有 UP 的卡池為 null。
  final PityRule? secondaryUpPity;

  /// 將 [nameKey] 對應到目前語言的顯示字串。
  String resolveName(AppLocalizations l) => switch (nameKey) {
    'gachaTypeLimitedRepertoire' => l.gachaTypeLimitedRepertoire,
    'gachaTypeLimitedMonologue' => l.gachaTypeLimitedMonologue,
    'gachaTypeStandardRepertoire' => l.gachaTypeStandardRepertoire,
    'gachaTypeStandardMonologue' => l.gachaTypeStandardMonologue,
    'gachaTypeDebutPerformance' => l.gachaTypeDebutPerformance,
    _ => nameKey,
  };
}

/// 限時劇目五星保底：100 抽，從上一個 UP 五星起算。
const _pityFive100Up = PityRule(rank: 5, threshold: 100, upOnly: true);

/// 限時獨白五星保底：80 抽，從上一個 UP 五星起算。
const _pityFive80Up = PityRule(rank: 5, threshold: 80, upOnly: true);

/// 固定劇目、固定獨白五星保底：80 抽。
const _pityFive80 = PityRule(rank: 5, threshold: 80);

/// 首演劇目五星保底：50 抽。
const _pityFive50 = PityRule(rank: 5, threshold: 50);

/// 四星保底 10 抽（所有卡池統一，不分 UP）。
const _pityFour10 = PityRule(rank: 4, threshold: 10);

/// 限時池四星 UP 保底：20 抽，從上一個 UP 四星起算。
const _pityFourUp20 = PityRule(rank: 4, threshold: 20, upOnly: true);

/// 全部支援的卡池類型定義，順序對應側欄顯示順序。
const gachaTypes = <GachaType>[
  GachaType(
    cardPoolType: 2001,
    nameKey: 'gachaTypeLimitedRepertoire',
    pities: [_pityFive100Up, _pityFour10],
    secondaryUpPity: _pityFourUp20,
  ),
  GachaType(
    cardPoolType: 3001,
    nameKey: 'gachaTypeLimitedMonologue',
    pities: [_pityFive80Up, _pityFour10],
    secondaryUpPity: _pityFourUp20,
  ),
  GachaType(
    cardPoolType: 1001,
    nameKey: 'gachaTypeStandardRepertoire',
    pities: [_pityFive80, _pityFour10],
  ),
  GachaType(
    cardPoolType: 1002,
    nameKey: 'gachaTypeStandardMonologue',
    pities: [_pityFive80, _pityFour10],
  ),
  GachaType(
    cardPoolType: 4001,
    nameKey: 'gachaTypeDebutPerformance',
    pities: [_pityFive50, _pityFour10],
  ),
];

/// 依 [cardPoolType] 字串查 [GachaType]；查無時回傳帶預設保底（5★80／4★10）
/// 的 fallback（[cardPoolType] 非數字時其 `cardPoolType` 欄為 0）。
GachaType gachaTypeFor(String cardPoolType) => gachaTypes.firstWhere(
  (t) => t.key == cardPoolType,
  orElse: () => GachaType(
    cardPoolType: int.tryParse(cardPoolType) ?? 0,
    nameKey: cardPoolType,
    pities: const [
      PityRule(rank: 5, threshold: 80),
      PityRule(rank: 4, threshold: 10),
    ],
  ),
);

/// 查 [cardPoolType] 池中 [rank] 的保底門檻；該池無對應 [rank] 的規則時，
/// 回傳主保底門檻當保守值。
int pityThresholdFor(String cardPoolType, int rank) {
  final type = gachaTypeFor(cardPoolType);
  for (final p in type.pities) {
    if (p.rank == rank) return p.threshold;
  }
  return type.primaryPity.threshold;
}
