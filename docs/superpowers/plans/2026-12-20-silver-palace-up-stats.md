# 稀有度分布加入 UP 統計 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 稀有度分布卡在限時卡池（與綜合）把 5★、4★ 切成 UP／非 UP，並在卡片下方加「UP 統計」區，卡池頁、綜合頁、分享圖三處共用。

**Architecture:** 新增 `computeUpStats`（只吃限時卡池的紀錄，回傳 `UpStats?`；null＝不顯示任何 UP 部分），卡池頁、`buildOverviewSections`、`ShareCard.banner` 三處用同一個函式。圓環另有 5 段的 `rarityRingEntries`；圖例的 `DistributionEntry` 多一個可選的第二色畫雙色色塊；新元件 `UpStatsSection` 放進 `ChartCard`／分享圖 `_PieBox` 新增的 `footer` 槽。

**Tech Stack:** Flutter（FVM）、fl_chart、flutter gen-l10n（31 個 ARB）、flutter_test。

**Spec:** `docs/superpowers/specs/2026-12-20-silver-palace-up-stats-design.md`

## Global Constraints

- 所有 Flutter／Dart 指令用 `fvm`。每次 commit 前依序：`fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`）。已知偶發失敗：`log_service_test` 的 "clearAll…" 與 `gacha_repository_test`，失敗就重跑一次。
- 在 `silver-palace-up-stats` 分支上做；commit 用 `git add -- <paths> && git commit -- <paths>`，英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。不 push。
- 每個宣告（含 private）都要一行 `///` dartdoc；Flutter override 免。中文註解、dartdoc、ARB、文件用全形標點。
- log 訊息用英文；Logger 名稱沿用 `gacha.stats`。
- UP 紀錄＝`GachaRecord.isUp`，要和 `qualityLevel` 一起看（`isUp` 不分 4★、5★）。
- 「限時卡池」＝`GachaType.primaryPity.upOnly` 為 true 的卡池（2001、3001），看卡池定義、不看紀錄。
- 綜合頁兩個比例的分母都只算限時卡池；圓環的非 UP 段＝全部卡池該星級件數減限時卡池 UP 件數；一律稱「非 UP」，不稱「歪」。
- 非 UP 色＝同星級主題色 `withValues(alpha: kNonUpAlpha)`，`kNonUpAlpha` 起始值 0.42，最後的值在〈實機驗收〉確認後回填到本計畫。
- 分母為 0（該星級件數 0）時兩個比例都是 null，畫面顯示「0 / 0」、兩個「—」、整條淡色比例條，列不隱藏。
- 顯示 UP 部分的條件：卡池頁與單一卡池分享圖只在限時卡池；綜合頁與綜合分享圖在限時卡池合計至少 1 筆紀錄時。其餘情況畫面和現在完全一樣。
- 圓環段數上限 5，順序固定：5★ UP、5★ 非 UP、4★ UP、4★ 非 UP、3★；件數 0 的段不畫；`sectionsSpace: 2` 不變。
- `UpStatsSection` 與其中的比例條不可用 `LayoutBuilder`：兩頁的稀有度卡都在 `IntrinsicHeight` 底下。換行一律用現有 `CompactLegendRow`。
- 任何 UI 改動都要通過電腦版（1280×800）、手機直向（360×800）、手機橫向（800×360）與字級 1.3 的版面測試。

## Review Focus

1. **固定池的紀錄出現 `level` 2／4**：不顯示任何 UP 部分，圓環仍 3 段（Task 1 綜合測試、Task 5 卡池頁測試）。
2. **限時卡池只有 3★**：UP 統計兩列都是「0 / 0」與「—」，比例條整條淡色，不是 0% 也不是 NaN（Task 1、Task 4 測試）。
3. **100% UP**：非 UP 段件數 0，圓環少一段、比例條沒有非 UP 段也沒有 2px 間隔（Task 2、Task 4 測試）。
4. **由右往左語言**：比例條 UP 段在起始側（右邊），圖例雙色色塊 UP 色也在起始側（Task 2、Task 4 測試）。
5. **手機橫向半寬卡＋字級 1.3**：卡片不溢出，比例換到下一行（Task 5 測試）。

---

### Task 1: UP 統計計算

**Files:**
- Create: `lib/services/up_stats.dart`
- Modify: `lib/services/overview_sections.dart`
- Modify: `docs/白銀之城抽卡紀錄調查.md`（第 137～139 行一帶、〈尚未驗證〉第 343 行）
- Test: `test/services/up_stats_test.dart`（新）、`test/services/overview_sections_test.dart`

**Interfaces:**
- Produces:
  - `class RankUpStats { const RankUpStats({required int upCount, required int rankCount, required int pulls}); final int upCount; final int rankCount; final int pulls; double? get shareOfRank; double? get shareOfPulls; }`，兩個 getter 在 `rankCount == 0` 時回 null。
  - `class UpStats { const UpStats({required int pulls, required RankUpStats fiveStar, required RankUpStats fourStar}); final int pulls; final RankUpStats fiveStar; final RankUpStats fourStar; }`
  - `UpStats? computeUpStats(Iterable<GachaRecord> limitedRecords)`：呼叫端只傳限時卡池的紀錄；沒有紀錄時回 null。
  - `OverviewSections.upStats`（`UpStats?`），由 `buildOverviewSections` 以 `upOnlyFor` 篩出的限時卡池紀錄呼叫 `computeUpStats` 填入。

- [ ] **Step 1: 寫失敗測試** `test/services/up_stats_test.dart`（紀錄用 `test/helpers/gacha_record_helpers.dart` 的 `recordsFromLevels`；level：4＝5★ UP、3＝5★、2＝4★ UP、1＝4★、0＝3★）

```dart
test('counts UP per rarity with both denominators', () {
  final up = computeUpStats(recordsFromLevels([4, 3, 4, 2, 1, 1, 0, 0, 0, 0]))!;
  expect(up.pulls, 10);
  expect(up.fiveStar.upCount, 2);
  expect(up.fiveStar.rankCount, 3);
  expect(up.fiveStar.shareOfRank, closeTo(2 / 3, 1e-9));
  expect(up.fiveStar.shareOfPulls, closeTo(0.2, 1e-9));
  expect(up.fourStar.upCount, 1);
  expect(up.fourStar.rankCount, 3);
  expect(up.fourStar.shareOfPulls, closeTo(0.1, 1e-9));
});

test('returns null without records', () {
  expect(computeUpStats(const []), isNull);
});

test('a rarity with no records has null shares, not 0 or NaN', () {
  final up = computeUpStats(recordsFromLevels([0, 0, 0]))!;
  for (final r in [up.fiveStar, up.fourStar]) {
    expect(r.upCount, 0);
    expect(r.rankCount, 0);
    expect(r.shareOfRank, isNull);
    expect(r.shareOfPulls, isNull);
  }
});
```

`test/services/overview_sections_test.dart` 加兩個（索引用 `const ItemImageIndex.empty()`）：

```dart
test('upStats counts limited banners only', () {
  final s = buildOverviewSections({
    '2001': recordsFromLevels([4, 2, 0, 0], pool: '2001'),
    '3001': recordsFromLevels([3, 1], pool: '3001'),
    // 固定池出現 level 4／2 也不算 UP。
    '1001': recordsFromLevels([4, 2, 3, 0], pool: '1001'),
  }, const ItemImageIndex.empty());
  expect(s.upStats!.pulls, 6);
  expect(s.upStats!.fiveStar.upCount, 1);
  expect(s.upStats!.fiveStar.rankCount, 2);
  expect(s.upStats!.fourStar.upCount, 1);
  expect(s.upStats!.fourStar.rankCount, 2);
  expect(s.stats.fiveStarCount, 4); // 圓環仍用全部卡池
});

test('upStats is null without limited-banner records', () {
  final s = buildOverviewSections({
    '1001': recordsFromLevels([4, 2, 0], pool: '1001'),
  }, const ItemImageIndex.empty());
  expect(s.upStats, isNull);
});
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/services/up_stats_test.dart test/services/overview_sections_test.dart`
Expected: FAIL（`computeUpStats`、`upStats` 未定義）

- [ ] **Step 3: 實作** `lib/services/up_stats.dart` 的 `RankUpStats`、`UpStats`、`computeUpStats`（加 `@immutable`）；結果非 null 時用 `Logger('gacha.stats')` 記一行 fine：`computeUpStats: pulls=<n> five=<up>/<rank> four=<up>/<rank>`。`OverviewSections` 加 `required this.upStats` 欄位，`buildOverviewSections` 傳 `computeUpStats([for (final t in gachaList) if (upOnlyFor(t.key)) ...gachaBanners[t.key]!])`。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/services/up_stats_test.dart test/services/overview_sections_test.dart`
Expected: PASS

- [ ] **Step 5: 修正調查文件**
  - 第 137 行起的段落改寫：`level` 4 已於 2026-12-17 用實際紀錄確認（限時劇目抽到的限定角色、限時獨白抽到的限定動機都是 4，出處 `docs/superpowers/specs/2026-12-14-silver-palace-windows-port-design.md`〈五〉），刪掉「仍是推測」「若成立，…」。
  - 下一段「推測的依據只有…」改成「確認之前的推測依據是…」一類的過去式，不能和上一段矛盾。
  - 〈尚未驗證〉刪掉 `level` 4 那一項（或照 Windows 規格的寫法改成刪除線＋「已驗證（2026-12-17）」，兩份文件寫法一致即可）。
  - 驗證：`grep -n "仍是推測\|若成立" docs/白銀之城抽卡紀錄調查.md` 不再出現 `level` 4 相關的句子。

- [ ] **Step 6: Commit**（先跑 Global Constraints 的三項檢查）

```bash
git add -- lib/services/up_stats.dart lib/services/overview_sections.dart test/services/up_stats_test.dart test/services/overview_sections_test.dart
git commit -m "feat(stats): compute UP counts for limited banners" -- lib/services/up_stats.dart lib/services/overview_sections.dart test/services/up_stats_test.dart test/services/overview_sections_test.dart
git add -- "docs/白銀之城抽卡紀錄調查.md"
git commit -m "docs(research): mark record level 4 as the verified limited 5-star" -- "docs/白銀之城抽卡紀錄調查.md"
```

---

### Task 2: 圓環切段與圖例雙色色塊

**Files:**
- Modify: `lib/widgets/rank_palette.dart`（`kNonUpAlpha`）
- Modify: `lib/widgets/distribution_legend.dart`（`DistributionEntry.secondaryColor`、色塊）
- Modify: `lib/widgets/rarity_pie.dart`（`rarityRingEntries`、`rarityDistributionEntries` 的 `upStats`、`RarityPie.upStats`）
- Test: `test/widgets/rarity_pie_test.dart`、`test/widgets/distribution_legend_test.dart`

**Interfaces:**
- Consumes: Task 1 的 `UpStats`、`RankUpStats`。
- Produces:
  - `const double kNonUpAlpha = 0.42;`（`rank_palette.dart`）
  - `DistributionEntry({required color, required name, required count, required rate, this.secondaryColor})`，`final Color? secondaryColor;` 非 null 時色塊起始側半格 `color`、結束側半格 `secondaryColor`。
  - `List<DistributionEntry> rarityDistributionEntries(GachaStats stats, GachaTokens tokens, AppLocalizations l, {UpStats? upStats})`：仍回 3 筆；`upStats` 非 null 時 5★、4★ 的 `secondaryColor` 是同色 `withValues(alpha: kNonUpAlpha)`，3★ 永遠 null。
  - `List<DistributionEntry> rarityRingEntries(GachaStats stats, GachaTokens tokens, AppLocalizations l, {UpStats? upStats})`：`upStats` 為 null 時等於 `rarityDistributionEntries`；否則 5 筆，順序 5★ UP、5★ 非 UP、4★ UP、4★ 非 UP、3★，非 UP 件數＝`stats.xStarCount - upStats.x.upCount`。
  - `RarityPie({..., this.upStats})`（仍是 `const` 建構子），圓環改用 `rarityRingEntries`。

- [ ] **Step 1: 寫失敗測試** `test/widgets/rarity_pie_test.dart`

```dart
const _overall = GachaStats(total: 100, fiveStarCount: 3, fourStarCount: 10, threeStarCount: 87, byItemType: {});
const _up = UpStats(
  pulls: 60,
  fiveStar: RankUpStats(upCount: 2, rankCount: 2, pulls: 60),
  fourStar: RankUpStats(upCount: 4, rankCount: 6, pulls: 60),
);

test('rarityRingEntries splits 5★ and 4★ into UP and non-UP', () {
  final e = rarityRingEntries(_overall, GachaTokens.dark, zh, upStats: _up);
  expect(e.map((x) => x.count), [2, 1, 4, 6, 87]);
  expect(e[0].color, GachaTokens.dark.fiveStar);
  expect(e[1].color, GachaTokens.dark.fiveStar.withValues(alpha: kNonUpAlpha));
  expect(e[2].color, GachaTokens.dark.fourStar);
  expect(e[3].color, GachaTokens.dark.fourStar.withValues(alpha: kNonUpAlpha));
  expect(e[4].color, GachaTokens.dark.threeStar);
});

test('rarityRingEntries without upStats keeps the three rarities', () {
  expect(rarityRingEntries(_overall, GachaTokens.dark, zh).map((x) => x.count), [3, 10, 87]);
});

test('rarityDistributionEntries adds the non-UP color only with upStats', () {
  final withUp = rarityDistributionEntries(_overall, GachaTokens.dark, zh, upStats: _up);
  expect(withUp, hasLength(3));
  expect(withUp[0].secondaryColor, GachaTokens.dark.fiveStar.withValues(alpha: kNonUpAlpha));
  expect(withUp[1].secondaryColor, GachaTokens.dark.fourStar.withValues(alpha: kNonUpAlpha));
  expect(withUp[2].secondaryColor, isNull);
  expect(rarityDistributionEntries(_overall, GachaTokens.dark, zh).map((x) => x.secondaryColor), everyElement(isNull));
});

testWidgets('RarityPie draws five sections with UP and skips empty ones', (tester) async {
  // 測試外殼沿用本檔或 distribution_legend_test.dart 現有的 MaterialApp＋主題寫法。
  int sections() => tester.widget<PieChart>(find.byType(PieChart)).data.sections.length;
  await pumpPie(tester, const RarityPie(stats: _overall, upStats: _up, animationDuration: Duration.zero));
  expect(sections(), 5);
  const allUp = UpStats(pulls: 60, fiveStar: RankUpStats(upCount: 3, rankCount: 3, pulls: 60), fourStar: RankUpStats(upCount: 4, rankCount: 6, pulls: 60));
  await pumpPie(tester, const RarityPie(stats: _overall, upStats: allUp, animationDuration: Duration.zero));
  expect(sections(), 4); // 5★ 全是 UP，沒有非 UP 段
  await pumpPie(tester, const RarityPie(stats: _overall, animationDuration: Duration.zero));
  expect(sections(), 3);
});
```

`test/widgets/distribution_legend_test.dart`：

```dart
testWidgets('an entry with secondaryColor draws a two-tone swatch from the start side', (tester) async {
  const a = Color(0xFFD6A268), b = Color(0x6BD6A268);
  await pumpLegend(tester, const [DistributionEntry(color: a, secondaryColor: b, name: '5★', count: 1, rate: 0.5)]);
  final g = tester
      .widgetList<Container>(find.byType(Container))
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .map((d) => d.gradient)
      .whereType<LinearGradient>()
      .single;
  expect(g.colors, [a, a, b, b]);
  expect(g.stops, [0, 0.5, 0.5, 1]);
  expect(g.begin, AlignmentDirectional.centerStart);
  expect(g.end, AlignmentDirectional.centerEnd);
});

testWidgets('an entry without secondaryColor keeps a solid swatch', (tester) async {
  await pumpLegend(tester, const [DistributionEntry(color: Color(0xFFD6A268), name: '5★', count: 1, rate: 0.5)]);
  final gradients = tester.widgetList<Container>(find.byType(Container)).map((c) => c.decoration).whereType<BoxDecoration>().where((d) => d.gradient != null);
  expect(gradients, isEmpty);
});
```

（`pumpPie`／`pumpLegend` 是測試檔內的小 helper，用該檔現有的外殼寫法即可。）

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/rarity_pie_test.dart test/widgets/distribution_legend_test.dart`
Expected: FAIL（`rarityRingEntries`、`secondaryColor`、`kNonUpAlpha` 未定義）

- [ ] **Step 3: 實作**：色塊有 `secondaryColor` 時用 `BoxDecoration(gradient: LinearGradient(begin: AlignmentDirectional.centerStart, end: AlignmentDirectional.centerEnd, colors: [color, color, secondary, secondary], stops: [0, 0.5, 0.5, 1]))`，圓角不變；其餘照 Interfaces。物品類型圖例不傳 `secondaryColor`，畫面不變。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/widgets/rarity_pie_test.dart test/widgets/distribution_legend_test.dart test/widgets/pie_animation_param_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**（先跑三項檢查）

```bash
git add -- lib/widgets/rank_palette.dart lib/widgets/distribution_legend.dart lib/widgets/rarity_pie.dart test/widgets/rarity_pie_test.dart test/widgets/distribution_legend_test.dart
git commit -m "feat(stats): split the rarity ring and legend swatch into UP and non-UP" -- lib/widgets/rank_palette.dart lib/widgets/distribution_legend.dart lib/widgets/rarity_pie.dart test/widgets/rarity_pie_test.dart test/widgets/distribution_legend_test.dart
```

---

### Task 3: UP 統計字串（31 個 ARB）

**Files:**
- Modify: `lib/l10n/app_*.arb`（31 個；範本 `app_zh.arb`）

**Interfaces:**
- Produces（`AppLocalizations` getter／方法）：

| 鍵 | 參數 | zh | zh_Hans | en | ja |
| --- | --- | --- | --- | --- | --- |
| `statsUpStatsTitle` | — | UP 統計 | UP 统计 | UP stats | UP 統計 |
| `statsUpLimitedNote` | `pulls`（int） | （只計限時卡池，{pulls} 抽） | （只计限时卡池，{pulls} 抽） | `{pulls, plural, =1{(limited-time banners only, 1 pull)} other{(limited-time banners only, {pulls} pulls)}}` | （期間限定のみ、{pulls} 回） |
| `statsUpRowLabel` | `star`（String） | {star} UP | {star} UP | {star} UP | {star} UP |
| `statsUpShareOfRank` | `star`（String） | 佔 {star} | 占 {star} | {star} share | {star} 中 |
| `statsUpShareOfPulls` | — | 佔抽數 | 占抽数 | Pull share | 回数比 |
| `statsNonUp` | — | 非 UP | 非 UP | Non-UP | 非 UP |

- 比例的數字不在字串裡：畫面上是「標籤（淡色）＋數字（主色）」兩段，數字是 `'${formatPercent(rate)}%'` 或 `'—'`（和圖例一樣把 `%` 寫在程式裡）。
- 圓環說明的「UP」和 `UpTag` 一樣直接寫 `'UP'`，不進 ARB。

- [ ] **Step 1: 加到 31 個 ARB**。其餘 27 種語言的規則：「UP」維持拉丁字母不翻；「限時卡池」用該 ARB 裡 2001／3001 卡池名稱已用的「限時」說法加上該 ARB 對「卡池」的現有譯法；遊戲不支援的 19 種語言照 `docs/術語表.md`〈語言分組〉嵌入英文官方用語；需要單複數的語言比照 `pitySinceLastAny` 用整句 plural；不能出現「歪」的對應詞（例如 ja 的「すり抜け」）。

- [ ] **Step 2: 產生並檢查**

Run: `fvm flutter gen-l10n`
Expected: 沒有任何 untranslated 訊息

Run: `fvm flutter test test/l10n/`
Expected: PASS

- [ ] **Step 3: Commit**（先跑三項檢查）

```bash
git add -- lib/l10n/*.arb
git commit -m "feat(l10n): add the UP stats strings" -- lib/l10n/*.arb
```

---

### Task 4: UP 統計區元件

**Files:**
- Create: `lib/widgets/up_stats_section.dart`
- Modify: `lib/widgets/up_tag.dart`（可選 `label`）
- Test: `test/widgets/up_stats_section_test.dart`（新）、`test/widgets/up_tag_test.dart`（若已存在就加在裡面）

**Interfaces:**
- Consumes: Task 1 `UpStats`；Task 2 `kNonUpAlpha`；Task 3 字串；`CompactLegendRow`、`formatPercent`、`kTabularFigures`、`accentForRank`。
- Produces:
  - `UpTag({super.key, required int rank, String label = 'UP'})`，樣式不變。
  - `UpStatsSection({super.key, required UpStats upStats, bool showLimitedPoolNote = false})`。

版面（由上而下）：
1. `SizedBox(height: AppSpacing.m)`、`Divider(height: 1, thickness: 1, color: tokens.borderSubtle)`、`SizedBox(height: AppSpacing.s)`。
2. 標題列：`CompactLegendRow(name: 標題＋（showLimitedPoolNote 時）淡色的 statsUpLimitedNote(upStats.pulls), numbers: 圓環說明)`；說明是 `textMuted` 實色 10×10 方塊＋「UP」、`textMuted.withValues(alpha: kNonUpAlpha)` 方塊＋`statsNonUp`。
3. 5★、4★ 各一列：`CompactLegendRow(name: UpTag(rank, label: statsUpRowLabel(rarityStar(rank)))＋「UP 件數」主色粗字＋「 / 該星級件數」淡色小字, numbers: Wrap(alignment: WrapAlignment.end, spacing: AppSpacing.m, [statsUpShareOfRank(rarityStar(rank)) 淡色＋比例主色, statsUpShareOfPulls 淡色＋比例主色]))`，數字用 `kTabularFigures`；名稱側的文字要能 `Flexible` 縮，不可溢出。
4. 每列下方 `SizedBox(height: AppSpacing.xs)`＋比例條：高 6、圓角 3，`Row` 裡 UP 段 `Expanded(flex: upCount)`（星級主題色）、2px 間隔、非 UP 段 `Expanded(flex: rankCount - upCount)`（`withValues(alpha: kNonUpAlpha)`）。某段件數 0 就不畫那段也不畫間隔；`rankCount == 0` 時整條淡色。各段 key：`Key('upStatsBar${rank}Up')`、`Key('upStatsBar${rank}NonUp')`。
5. 沒有比例（null）時數字顯示 `'—'`。

- [ ] **Step 1: 寫失敗測試** `test/widgets/up_stats_section_test.dart`（外殼沿用 `test/widgets/distribution_legend_test.dart` 的 MaterialApp＋主題＋zh 語系寫法，包成 `pumpSection(tester, widget, {double width = 320, TextDirection dir = TextDirection.ltr})`）

```dart
UpStats _up(List<int> levels) => computeUpStats(recordsFromLevels(levels))!;

testWidgets('shows counts, both shares and the bars', (tester) async {
  await pumpSection(tester, UpStatsSection(upStats: _up([4, 3, 4, 2, 1, 1, 0, 0, 0, 0])));
  expect(find.text('UP 統計'), findsOneWidget);
  expect(find.text('5★ UP'), findsOneWidget);
  expect(find.text('2 / 3'), findsOneWidget); // 5★
  expect(find.text('1 / 3'), findsOneWidget); // 4★
  expect(find.textContaining('66.67%'), findsOneWidget);
  expect(find.textContaining('20.00%'), findsOneWidget);
  expect(find.textContaining('33.33%'), findsOneWidget);
  expect(find.textContaining('10.00%'), findsOneWidget);
  expect(find.byKey(const Key('upStatsBar5Up')), findsOneWidget);
  expect(find.byKey(const Key('upStatsBar5NonUp')), findsOneWidget);
  expect(find.textContaining('只計限時卡池'), findsNothing);
});

testWidgets('shows the limited-pool note only when asked', (tester) async {
  await pumpSection(tester, UpStatsSection(upStats: _up([4, 0, 0, 0, 0, 0, 0, 0, 0, 0]), showLimitedPoolNote: true));
  expect(find.textContaining('（只計限時卡池，10 抽）'), findsOneWidget);
});

testWidgets('a rarity with no records shows 0 / 0, dashes and a faint bar', (tester) async {
  await pumpSection(tester, UpStatsSection(upStats: _up([0, 0, 0])));
  expect(find.text('0 / 0'), findsNWidgets(2));
  expect(find.textContaining('—'), findsNWidgets(4));
  expect(find.byKey(const Key('upStatsBar5Up')), findsNothing);
  expect(find.byKey(const Key('upStatsBar5NonUp')), findsOneWidget);
});

testWidgets('all UP draws no non-UP segment', (tester) async {
  await pumpSection(tester, UpStatsSection(upStats: _up([4, 0])));
  expect(find.byKey(const Key('upStatsBar5Up')), findsOneWidget);
  expect(find.byKey(const Key('upStatsBar5NonUp')), findsNothing);
});

testWidgets('the UP segment sits on the start side in RTL', (tester) async {
  await pumpSection(tester, UpStatsSection(upStats: _up([4, 3, 0])), dir: TextDirection.rtl);
  expect(
    tester.getTopLeft(find.byKey(const Key('upStatsBar5Up'))).dx,
    greaterThan(tester.getTopLeft(find.byKey(const Key('upStatsBar5NonUp'))).dx),
  );
});

testWidgets('works under IntrinsicHeight and wraps the shares at large text', (tester) async {
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await pumpSection(tester, IntrinsicHeight(child: UpStatsSection(upStats: _up([4, 3, 4, 2, 1, 1, 0, 0, 0, 0]))), width: 240);
  expect(tester.takeException(), isNull);
  expect(
    tester.getTopLeft(find.textContaining('66.67%')).dy,
    greaterThanOrEqualTo(tester.getBottomLeft(find.text('5★ UP')).dy),
  );
});
```

`UpTag` 加一個：`UpTag(rank: 5, label: '5★ UP')` 顯示 `'5★ UP'`；不給 `label` 仍顯示 `'UP'`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/up_stats_section_test.dart`
Expected: FAIL（`UpStatsSection` 未定義）

- [ ] **Step 3: 實作** `UpStatsSection`（照上面的版面）與 `UpTag.label`。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/widgets/up_stats_section_test.dart test/widgets/up_tag_test.dart`
Expected: PASS（`up_tag_test.dart` 不存在就只跑前者，`UpTag` 的測試放進 `up_stats_section_test.dart`）

- [ ] **Step 5: Commit**（先跑三項檢查）

```bash
git add -- lib/widgets/up_stats_section.dart lib/widgets/up_tag.dart test/widgets/up_stats_section_test.dart
git commit -m "feat(stats): add the UP stats section widget" -- lib/widgets/up_stats_section.dart lib/widgets/up_tag.dart test/widgets/up_stats_section_test.dart
```

---

### Task 5: 卡池頁與綜合頁接上

**Files:**
- Modify: `lib/widgets/cards/chart_card.dart`（`footer`）
- Modify: `lib/widgets/rarity_pie.dart`（`RarityChartCard`）
- Modify: `lib/pages/banner_page.dart`（約 165、369～440 行）
- Modify: `lib/pages/overview_page.dart`（約 370 行）
- Test: `test/widgets/cards/chart_card_test.dart`、`test/pages/phone_layout_pages_test.dart`

**Interfaces:**
- Consumes: Task 1 `computeUpStats`、`OverviewSections.upStats`；Task 2 `RarityPie.upStats`、`rarityDistributionEntries(..., upStats:)`；Task 4 `UpStatsSection`。
- Produces:
  - `ChartCard({..., this.footer})`，`final Widget? footer;`：三種版面都放在整張卡內容區最下方、佔滿內容寬（`compactTitleBeside` 的 Row 外再包一層 Column）。標準版有 `footer` 時卡片改依內容高度（不套 `height`），圓環改放在 `SizedBox(height: layout.chartDiameter)` 裡；沒有 `footer` 時行為完全不變。
  - `RarityChartCard({..., UpStats? upStats, bool showLimitedPoolNote = false})`：`upStats` 非 null 時圓環、圖例都帶 `upStats`，`footer` 是 `UpStatsSection`。
  - 卡池頁：`final upStats = primary.upOnly ? computeUpStats(records) : null;`。綜合頁：`RarityChartCard(stats: …, upStats: sec.upStats, showLimitedPoolNote: true, layout: …)`。
  - **【我的判斷】** 卡池頁電腦版三欄（`wide`）時，稀有度卡、物品類型卡、時間軸卡改放進同一個 `IntrinsicHeight(Row(crossAxisAlignment: stretch))`，寬度與間距和現在相同；時間軸卡仍傳 `height: kChartCardHeight`，被撐到和稀有度卡同高。理由：現在時間軸卡在 `Wrap` 裡固定 380，稀有度卡變高後三張會一高一低，現有註解也寫著三欄同列要等高。非 `wide` 的排法不動。

- [ ] **Step 1: 寫失敗測試**

`test/widgets/cards/chart_card_test.dart`（三種版面各一個；`Key('chart')`、`Key('legend')`、`Key('footer')` 掛在傳入的 widget 上）：

```dart
testWidgets('standard card with a footer grows and keeps the ring size', (tester) async {
  await pumpCard(tester, ChartCard(title: 't', chart: const SizedBox.expand(key: Key('chart')), legend: const SizedBox(key: Key('legend'), height: 72), footer: const SizedBox(key: Key('footer'), height: 120)), width: 500);
  expect(tester.getSize(find.byKey(const Key('chart'))).height, kDefaultRingDiameter);
  expect(tester.getSize(find.byType(ChartCard)).height, greaterThan(kChartCardHeight));
  expect(tester.getTopLeft(find.byKey(const Key('footer'))).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const Key('legend'))).dy));
});

for (final layout in [ChartCardLayout.compact, ChartCardLayout.compactTitleBeside]) {
  testWidgets('$layout card puts the footer under the chart at full width', (tester) async {
    await pumpCard(tester, ChartCard(layout: layout, title: 't', chart: const SizedBox.expand(key: Key('chart')), legend: const SizedBox(height: 40), footer: const SizedBox(key: Key('footer'), height: 80)), width: 400);
    expect(tester.getSize(find.byKey(const Key('footer'))).width, 400 - AppSpacing.m * 2);
    expect(tester.getTopLeft(find.byKey(const Key('footer'))).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const Key('chart'))).dy));
  });
}
```

`test/pages/phone_layout_pages_test.dart` 新增一個 group（紀錄用 `recordsFromLevels`，經 `pump(..., pool: '2001', records: _upRecords())`）：

```dart
/// 限時劇目的測試紀錄：有 5★ UP、5★ 非 UP、4★ UP、4★ 非 UP。
List<GachaRecord> _upRecords({String pool = '2001'}) =>
    recordsFromLevels([4, 2, 0, 1, 0, 3, 2, 0, 0, 0, ...List.filled(50, 0)], pool: pool);

for (final (name, page) in [('overview', const OverviewPage() as Widget), ('banner', const BannerPage(cardPoolType: '2001'))]) {
  for (final (form, size, platform) in const [
    ('portrait phone', Size(360, 800), TargetPlatform.android),
    ('landscape phone', Size(800, 360), TargetPlatform.android),
    ('desktop', Size(1280, 800), TargetPlatform.windows),
  ]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$name shows UP stats without overflow ($form, text $scale)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester, size, page, pool: '2001', records: _upRecords());
        expect(find.byType(UpStatsSection, skipOffstage: false), findsOneWidget);
        expect(tester.takeException(), isNull);
        await scrollToEnd(tester);
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}

testWidgets('overview notes the limited-pool pull count, banner does not', (tester) async {
  await pump(tester, const Size(1280, 800), const OverviewPage(), pool: '2001', records: _upRecords());
  expect(find.textContaining('只計限時卡池，60 抽', skipOffstage: false), findsOneWidget);
}, variant: TargetPlatformVariant.only(TargetPlatform.windows));

testWidgets('a standard banner with level 2/4 records shows no UP part', (tester) async {
  await pump(tester, const Size(1280, 800), const BannerPage(cardPoolType: '1001'), pool: '1001', records: _upRecords(pool: '1001'));
  expect(find.byType(UpStatsSection, skipOffstage: false), findsNothing);
  expect(tester.widget<PieChart>(find.descendant(of: find.byType(RarityChartCard), matching: find.byType(PieChart))).data.sections.length, 3);
}, variant: TargetPlatformVariant.only(TargetPlatform.windows));

testWidgets('desktop limited banner keeps the pie cards and timeline one height', (tester) async {
  await pump(tester, const Size(1280, 800), const BannerPage(cardPoolType: '2001'), pool: '2001', records: _upRecords());
  final rarity = tester.getSize(find.byType(RarityChartCard)).height;
  expect(rarity, greaterThan(kChartCardHeight));
  expect(tester.getSize(find.byType(ItemTypeChartCard)).height, rarity);
  final timeline = find.ancestor(of: find.byType(TimelineHorizontal), matching: find.byType(ChartCard));
  expect(tester.getSize(timeline).height, rarity);
}, variant: TargetPlatformVariant.only(TargetPlatform.windows));

testWidgets('desktop overview keeps the two pie cards one height with UP stats', (tester) async {
  await pump(tester, const Size(1280, 800), const OverviewPage(), pool: '2001', records: _upRecords());
  expect(tester.getSize(find.byType(ItemTypeChartCard)).height, tester.getSize(find.byType(RarityChartCard)).height);
}, variant: TargetPlatformVariant.only(TargetPlatform.windows));
```

現有固定池（1001）的 `height == 380` 測試保留不改，它鎖住「沒有 UP 部分時和現在一樣」。

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/cards/chart_card_test.dart test/pages/phone_layout_pages_test.dart`
Expected: FAIL（`footer` 未定義、找不到 `UpStatsSection`）

- [ ] **Step 3: 實作** 照 Interfaces 改 `ChartCard`、`RarityChartCard`、兩頁。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/widgets/cards/chart_card_test.dart test/pages/phone_layout_pages_test.dart test/widgets/rarity_pie_test.dart`
Expected: PASS（含既有的 1001 版面測試）

- [ ] **Step 5: Commit**（先跑三項檢查）

```bash
git add -- lib/widgets/cards/chart_card.dart lib/widgets/rarity_pie.dart lib/pages/banner_page.dart lib/pages/overview_page.dart test/widgets/cards/chart_card_test.dart test/pages/phone_layout_pages_test.dart
git commit -m "feat(stats): show UP stats on the banner and overview pages" -- lib/widgets/cards/chart_card.dart lib/widgets/rarity_pie.dart lib/pages/banner_page.dart lib/pages/overview_page.dart test/widgets/cards/chart_card_test.dart test/pages/phone_layout_pages_test.dart
```

---

### Task 6: 分享圖接上

**Files:**
- Modify: `lib/widgets/share/share_card.dart`（`_Section.upStats`、`_PieBox.footer`、兩個 factory、`_SectionView`）
- Test: `test/widgets/share/share_card_test.dart`

**Interfaces:**
- Consumes: Task 1 `computeUpStats`、`OverviewSections.upStats`；Task 2 `RarityPie.upStats`、`rarityDistributionEntries(..., upStats:)`；Task 4 `UpStatsSection`。
- Produces（檔內私有）：`_Section({..., this.upStats})`；`_PieBox({..., this.footer})`，`footer` 接在圖例下方。`ShareCard.banner` 傳 `upStats: upOnly ? computeUpStats(records) : null`；`ShareCard.overview` 傳 `s.upStats`。稀有度 `_PieBox` 的 `footer` 是 `UpStatsSection(upStats: …, showLimitedPoolNote: section.isAcrossBanners)`；物品類型 `_PieBox` 不變；`animationDuration: Duration.zero` 不變。

- [ ] **Step 1: 寫失敗測試**（沿用檔內 `_pump`、`_img`；紀錄用 `recordsFromLevels`）

```dart
testWidgets('limited banner share shows UP stats without the pool note', (t) async {
  final l = await AppLocalizations.delegate.load(const Locale('zh'));
  final card = ShareCard.banner(l: l, appVersion: '1.0.0', appIcon: await _img(), options: const ShareImageOptions(), uid: '123456789', updatedAt: DateTime(2026, 5, 18), title: '限時劇目', records: recordsFromLevels([4, 2, 0, 3, 1, 0]), targetRank: 5, index: const ItemImageIndex.empty(), upOnly: true);
  await _pump(t, card, container);
  expect(t.takeException(), isNull);
  expect(find.byType(UpStatsSection), findsOneWidget);
  expect(find.textContaining('只計限時卡池'), findsNothing);
});

testWidgets('standard banner share has no UP stats', (t) async {
  // 同上，但 records 用 pool: '1001'、不傳 upOnly。
  expect(find.byType(UpStatsSection), findsNothing);
});

testWidgets('overview share shows UP stats with the limited-pool note', (t) async {
  // ShareCard.overview(banners: {'2001': recordsFromLevels([4, 2, 0, 0]), '1001': recordsFromLevels([3, 1], pool: '1001')}, …)
  expect(t.takeException(), isNull);
  expect(find.byType(UpStatsSection), findsOneWidget);
  expect(find.textContaining('只計限時卡池，4 抽'), findsOneWidget);
});
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/widgets/share/share_card_test.dart`
Expected: FAIL（找不到 `UpStatsSection`）

- [ ] **Step 3: 實作** 照 Interfaces。

- [ ] **Step 4: 跑測試確認通過**

Run: `fvm flutter test test/widgets/share/`
Expected: PASS（含既有的右欄等高、RTL 鏡像、無溢出測試）

- [ ] **Step 5: Commit**（先跑三項檢查）

```bash
git add -- lib/widgets/share/share_card.dart test/widgets/share/share_card_test.dart
git commit -m "feat(share): show UP stats on the share image" -- lib/widgets/share/share_card.dart test/widgets/share/share_card_test.dart
```

---

## 實機驗收（不是 TDD 任務，每個裝置動作前都先問使用者）

1. **Windows 版**（`fvm flutter run -d windows`，啟動前先問）：用使用者自己的資料看卡池頁（限時劇目、限時獨白、一個固定池）、綜合頁、分享圖，深色、淺色主題各一次。確認：
   - 圓環 UP、非 UP 兩段看得出來；看不清楚就調 `kNonUpAlpha`，重跑 Task 2 的測試。
   - UP 統計的數字和紀錄表手算一致。
   - 固定池畫面和改版前一樣。
2. **Android 手機**（安裝、啟動前先問）：直向、橫向各看卡池頁、綜合頁、分享圖，確認不溢出、窄欄時比例換到下一行。結束後確認 `adb shell settings get global http_proxy` 是 `null`。
3. 把 `kNonUpAlpha` 最後的值回填到下面這行，連同改動一起 commit（`docs(plan): record the final non-UP alpha`）：
   - 非 UP 色最後的做法：不用透明度，改成同星級主題色往白色混 35%（`nonUpColor()`，`rank_palette.dart`）。Windows 驗收時 0.42 的半透明在深色卡底把金、紫都壓成灰褐，分不出星級；改深色會讓非 UP 看起來比 UP 重要，所以深淺主題都用「淡一階」。
