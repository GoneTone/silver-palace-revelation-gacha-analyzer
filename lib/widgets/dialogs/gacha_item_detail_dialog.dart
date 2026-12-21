import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_cache_usage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/layout.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/tokens.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/app_html.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/app_link.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/dialog_toast.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/gallery_chip_bar.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/item_image_actions.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/dialogs/zoomable_image_overlay.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/scroll/scroll_affordance.dart';

/// module-level logger，供 dialog 與其 tap target 共用。
final _log = Logger('gacha.itemimage.detail');

/// 判斷 [record] 是否有可點開的詳情（icon 已成功下載 → 可開圖片切換器）。
///
/// 無 icon（負取／未抓）回 false，呼叫端據此不包 [GachaItemTapTarget]（passthrough）。
bool hasItemDetailContent(WidgetRef ref, GachaRecord record) {
  final index = ref.watch(itemImageIndexProvider);
  final entry = index.lookupImage(record.resourceId);
  if (entry == null) return false;
  final iconUrl = entry.iconUrl;
  if (iconUrl == null || iconUrl.isEmpty) return false;
  final cacheDir = ref.watch(itemImageCacheDirProvider);
  return itemIconCacheFile(
    baseDir: cacheDir,
    resourceId: record.resourceId,
    url: iconUrl,
  ).existsSync();
}

/// 物品詳情 dialog：標題區為 icon、名稱、稱號、介紹與標籤；content 為圖庫 chip 切換器。
///
/// chip 順序固定「圖庫（網站詳情頁的圖片，依序）→ Icon（永遠最後）」。只有一個 chip
/// （例如沒有詳情只有 icon）時自動隱藏 chip 列、直接放大顯示該圖。
class GachaItemDetailDialog extends ConsumerStatefulWidget {
  /// 建立 [GachaItemDetailDialog]。
  const GachaItemDetailDialog({super.key, required this.record});

  /// 要顯示的破幕紀錄。
  final GachaRecord record;

  @override
  ConsumerState<GachaItemDetailDialog> createState() =>
      _GachaItemDetailDialogState();
}

/// [GachaItemDetailDialog] 的 state：維護 chip 選中索引與各圖 lazy 下載狀態。
class _GachaItemDetailDialogState extends ConsumerState<GachaItemDetailDialog> {
  /// 手機橫向兩欄時左欄的寬度。
  static const double _phoneDetailsWidth = 240;

  /// 電腦版兩欄時左欄的寬度。
  static const double _desktopDetailsWidth = 320;

  /// 電腦版改用兩欄的最小視窗寬度；更窄時左欄加圖片放不下，維持單欄。
  static const double _desktopTwoColumnMinWidth = 1000;

  /// 水平滑動換圖的放手門檻：位移（dp）。
  static const double _swipeDistance = 48;

  /// 水平滑動換圖的放手門檻：速度（dp/s）。
  static const double _swipeVelocity = 300;

  /// 單欄時裝說明的高度上限（名稱＋約四行介紹）；超過時說明自帶捲動。
  static const double _captionMaxHeight = 120;

  /// 單欄時裝說明最多佔圖片區的比例，矮視窗下仍留大部分高度給圖片。
  static const double _captionMaxFraction = 0.4;

  /// 單欄時簡介框的高度（行數，含底部漸層蓋住的部分）；超過時簡介自帶捲動，把高度留給圖片。
  static const int _introMaxLines = 4;

  /// 當前選中 chip 的 index；超出範圍由 `clampedIndex` 收斂。
  int _selectedIndex = 0;

  /// 本次水平拖曳累計的 dx。
  double _swipeDx = 0;

  /// 每張圖的下載／載入狀態，key 為該圖本地 cache 檔絕對路徑。
  final Map<String, _ImageLoadState> _loadStates = {};

  /// 已排程 precache 的本地圖檔路徑；避免每次 setState 重排。
  final Set<String> _precachedPaths = {};

  /// 是否已有 precache 排程於下一 frame。
  bool _precacheScheduled = false;

  /// http client（dispose 時 close 中斷 in-flight 請求）。
  late final http.Client _client;

  @override
  void initState() {
    super.initState();
    _client = http.Client();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  /// 對立繪 [url] 做 lazy 下載；成功寫 cache 並 setState 為 ready，失敗為 failed。
  Future<void> _fetchAndCache({required String url, required File file}) async {
    final fetcher = ref.read(itemImageFetcherProvider);
    try {
      final bytes = await fetcher.downloadImage(url, _client);
      if (bytes == null) {
        if (!mounted) return;
        setState(() => _loadStates[file.path] = const _ImageFailed());
        _log.warning(
          'illustration download null rid=${widget.record.resourceId} '
          'url=${sanitizeUrl(url)}',
        );
        return;
      }
      await writeImageFileAtomic(file, bytes);
      if (!mounted) return;
      setState(() => _loadStates[file.path] = _ImageReady(file));
      ref.invalidate(itemImageCacheUsageProvider);
      _log.info(
        'illustration ok rid=${widget.record.resourceId} '
        'bytes=${bytes.length} path=${sanitizeFsPath(file.path)}',
      );
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _loadStates[file.path] = const _ImageFailed());
      _log.warning(
        'illustration failed rid=${widget.record.resourceId} '
        'url=${sanitizeUrl(url)}',
        e,
        st,
      );
    }
  }

  /// 重抓某 chip 的圖：先 evict 既有 ImageCache、切回 loading，再依類別重抓。
  ///
  /// 路徑不變的重抓必須 evict，否則 ready 圖重建後仍讀到舊快取（見檔頭策略）。
  /// 同時供失敗狀態的「重試」按鈕與圖片選單的「重抓圖片」共用。
  void _refetchEntry(_ImageChipEntry e) {
    PaintingBinding.instance.imageCache.evict(FileImage(e.file));
    _precachedPaths.remove(e.file.path);
    setState(() => _loadStates[e.file.path] = const _ImageLoading());
    switch (e.kind) {
      case _ChipKind.gallery:
        unawaited(_fetchAndCache(url: e.url, file: e.file));
      case _ChipKind.icon:
        unawaited(_refetchIcon(url: e.url, file: e.file));
    }
  }

  /// 重抓 icon：重新下載 [url] 覆蓋 [file]，成功後 evict + bump cache revision，
  /// 讓 dialog 標題縮圖與記錄列表 [GachaItemIcon] 同步顯示新 icon。
  ///
  /// 失敗時保留磁碟既有 icon（writeImageFileAtomic 只在成功時 rename 覆蓋），
  /// 但 chip 狀態轉 failed（沿用既有失敗 UI 的重試按鈕）。
  Future<void> _refetchIcon({required String url, required File file}) async {
    final fetcher = ref.read(itemImageFetcherProvider);
    try {
      final bytes = await fetcher.downloadImage(url, _client);
      if (bytes == null) {
        if (!mounted) return;
        setState(() => _loadStates[file.path] = const _ImageFailed());
        _log.warning(
          'icon refetch null rid=${widget.record.resourceId} '
          'url=${sanitizeUrl(url)}',
        );
        return;
      }
      await writeImageFileAtomic(file, bytes);
      if (!mounted) return;
      PaintingBinding.instance.imageCache.evict(FileImage(file));
      setState(() => _loadStates[file.path] = _ImageReady(file));
      ref.read(itemImageCacheRevisionProvider.notifier).bump();
      ref.invalidate(itemImageCacheUsageProvider);
      _log.info(
        'icon refetch ok rid=${widget.record.resourceId} '
        'bytes=${bytes.length} path=${sanitizeFsPath(file.path)}',
      );
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _loadStates[file.path] = const _ImageFailed());
      _log.warning(
        'icon refetch failed rid=${widget.record.resourceId} '
        'url=${sanitizeUrl(url)}',
        e,
        st,
      );
    }
  }

  /// 只 precache ready 的圖檔。
  void _precacheImages(BuildContext context, List<_ImageChipEntry> entries) {
    for (final e in entries) {
      final st = _loadStates[e.file.path];
      if (st is! _ImageReady) continue;
      if (_precachedPaths.add(e.file.path)) {
        precacheImage(FileImage(e.file), context);
      }
    }
  }

  /// 圖片選單項目（共用的複製／儲存／分享 + --- + 重抓圖片）；右上角按鈕與右鍵選單共用。
  List<PopupMenuEntry<String>> _imageMenuItems(AppLocalizations l) => [
    ...itemImageMenuItems(l, share: ref.read(isAndroidProvider)),
    const PopupMenuDivider(),
    PopupMenuItem(
      value: 'refetch',
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.refresh, size: 20),
        title: Text(l.actionRefetchImage),
      ),
    ),
  ];

  /// 分派圖片選單選擇（按鈕與右鍵選單共用）：重抓自己處理，其餘交給共用動作。
  void _onImageMenuSelected(String value, _ImageChipEntry current) {
    if (value == 'refetch') {
      _refetchEntry(current);
      return;
    }
    unawaited(
      runItemImageAction(
        value,
        file: current.file,
        suggestedName: _suggestedFileName(current),
        l: AppLocalizations.of(context)!,
        toast: (message) {
          if (mounted) _showSnack(message);
        },
      ),
    );
  }

  /// 圖片區右上角的溢出選單按鈕：共用圖片動作 / --- / 重抓圖片。
  /// 沿用 lightbox X 鈕的半透明黑底圓鈕視覺；僅在圖片 ready 時疊在圖上顯示。
  Widget _buildImageMenu(BuildContext context, _ImageChipEntry current) {
    final l = AppLocalizations.of(context)!;
    return Material(
      color: Colors.black.withValues(alpha: 0.4),
      shape: const CircleBorder(),
      child: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white),
        tooltip: '',
        onSelected: (value) => _onImageMenuSelected(value, current),
        itemBuilder: (_) => _imageMenuItems(l),
      ),
    );
  }

  /// 右鍵在圖片上叫出與右上角按鈕相同的選單，位置跟著游標。
  Future<void> _showImageContextMenu(
    BuildContext context,
    Offset globalPosition,
    _ImageChipEntry current,
  ) async {
    final l = AppLocalizations.of(context)!;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: _imageMenuItems(l),
    );
    if (selected == null || !mounted) return;
    _onImageMenuSelected(selected, current);
  }

  /// 把 record 名稱與 chip 標籤組成存檔建議檔名，並去掉檔名非法字元。
  String _suggestedFileName(_ImageChipEntry e) {
    final raw = '${widget.record.name}_${e.fileLabel}';
    // Windows 檔名非法字元（< > : " / \ | ? *）一律換 _，避免存檔對話框拒絕。
    final safe = raw.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    return '$safe.png';
  }

  /// 以共用 [showDialogToast] 在 dialog 之上顯示一則 toast（overlay entry，
  /// 不被 dialog 的 modal barrier 蓋住）。
  void _showSnack(String message) {
    showDialogToast(context, message);
  }

  /// 放手時依位移（優先）或速度判斷左右滑換圖；到頭不循環，放手後直接換圖不跟手。
  void _onSwipeEnd(DragEndDetails details, int index, int count) {
    final velocity = details.velocity.pixelsPerSecond.dx;
    final direction = _swipeDx.abs() >= _swipeDistance
        ? _swipeDx.sign
        : (velocity.abs() >= _swipeVelocity ? velocity.sign : 0);
    // 往左滑看下一張，往右滑回上一張。
    final next = index - direction.toInt();
    if (direction == 0 || next < 0 || next >= count) return;
    setState(() => _selectedIndex = next);
  }

  /// 圖片區：依當前 chip 狀態顯示內容（ready→可縮放圖／loading→spinner／failed→重試），
  /// 外包左右滑換圖手勢（跨時裝連續滑），多於一張時底部疊頁點；[index]／[count] 為
  /// 目前張數位置。
  Widget _buildCurrentImageArea(
    BuildContext context,
    _ImageChipEntry current, {
    required int index,
    required int count,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _swipeDx = 0,
      onHorizontalDragUpdate: (d) => _swipeDx += d.delta.dx,
      onHorizontalDragEnd: (d) => _onSwipeEnd(d, index, count),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildImageState(context, current),
          if (count > 1)
            Positioned(
              left: AppSpacing.s,
              right: AppSpacing.s,
              bottom: AppSpacing.s,
              child: IgnorePointer(
                // 圖多時（角色連時裝二十多張）手機直向放不下，整排等比縮小。
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _PageDots(count: count, index: index),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 時裝說明：時裝名稱（粗體）＋服裝介紹 HTML；[scrollable] 為 true（單欄、外層限高）
  /// 時整段自帶捲動提示，false（兩欄）時完整展開、交給左欄整欄捲動。
  Widget _buildGroupCaption(
    ThemeData theme,
    String name,
    String description, {
    required bool scrollable,
  }) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.gacha.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _detailHtml(theme, description),
      ],
    );
    return Padding(
      key: const ValueKey('gallery-caption'),
      padding: const EdgeInsets.only(top: AppSpacing.m),
      child: scrollable ? _ScrollHintBox(child: body) : body,
    );
  }

  /// 依當前 chip 狀態顯示內容（ready→可縮放圖／loading→spinner／failed→重試）。
  Widget _buildImageState(BuildContext context, _ImageChipEntry current) {
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final l = AppLocalizations.of(context)!;
    final state = _loadStates[current.file.path] ?? const _ImageLoading();
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: switch (state) {
        _ImageReady(:final file) => Stack(
          children: [
            Positioned.fill(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _log.info('open zoom path=${sanitizeFsPath(file.path)}');
                    showZoomableImageOverlay(
                      context,
                      imageFile: file,
                      suggestedFileName: _suggestedFileName(current),
                    );
                  },
                  onSecondaryTapDown: (details) => unawaited(
                    _showImageContextMenu(
                      context,
                      details.globalPosition,
                      current,
                    ),
                  ),
                  // 觸控沒有右鍵，長按叫出同一個選單；滑鼠長按不算，放開仍是開啟看圖。
                  child: GestureDetector(
                    supportedDevices: kTouchLikeDevices,
                    onLongPressStart: (details) => unawaited(
                      _showImageContextMenu(
                        context,
                        details.globalPosition,
                        current,
                      ),
                    ),
                    child: Image.file(
                      file,
                      key: ValueKey(file.path),
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                      gaplessPlayback: true,
                      errorBuilder: (_, e, st) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: AppSpacing.s,
              end: AppSpacing.s,
              child: _buildImageMenu(context, current),
            ),
          ],
        ),
        _ImageLoading() => Center(
          child: SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: tokens.textSecondary,
            ),
          ),
        ),
        _ImageFailed() => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_outlined,
                size: 48,
                color: tokens.textMuted,
              ),
              const SizedBox(height: AppSpacing.s),
              Text(
                l.galleryLazyLoadFailed,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.s),
              TextButton.icon(
                onPressed: () => _refetchEntry(current),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l.actionRetry),
              ),
            ],
          ),
        ),
      },
    );
  }

  /// 詳情 dialog 簡介用的 HTML 樣式：body 字級 bodyMedium、弱色、
  /// margin/padding 歸零；`<p>` margin 歸零。
  Map<String, Style> _detailHtmlStyle(ThemeData theme) => {
    'body': Style(
      fontSize: FontSize(theme.textTheme.bodyMedium?.fontSize ?? 14),
      color: theme.gacha.textSecondary,
      margin: Margins.zero,
      padding: HtmlPaddings.zero,
    ),
    'p': Style(margin: Margins.zero),
  };

  /// 詳情 dialog 簡介用的 HTML 區塊：套 [_detailHtmlStyle]，並以
  /// [DefaultTextStyle] 把環境字級重置為 bodyMedium。
  ///
  /// flutter_html 會以 `DefaultTextStyle.of(context)` 當作 root 行高來源。簡介位於
  /// AlertDialog 的 title 區，環境 [DefaultTextStyle] 是大行高的 titleTextStyle，
  /// 會讓單行說明文字在第一行上方多塞約 8px leading、換行時卻貼齊，造成「換行／不換
  /// 行」與標題的間距不一致。改用 bodyMedium 當 root 後，單行與多行皆貼齊（間距一致）。
  ///
  /// 內容是網站的遊戲資料（中、英、日、韓等皆由左往右），固定由左往右排；否則在
  /// 由右往左的介面語言下，句末標點會跑到行首。
  Widget _detailHtml(ThemeData theme, String data) => Directionality(
    textDirection: TextDirection.ltr,
    child: DefaultTextStyle(
      style: theme.textTheme.bodyMedium ?? const TextStyle(),
      child: AppHtml(data: data, style: _detailHtmlStyle(theme)),
    ),
  );

  /// 詳情 HTML 區塊；[constrainHeight] 為 true 時限高 [maxHeight] 並自帶內層捲動（附捲動
  /// 提示），false（兩欄）時完整展開、交給左欄整欄捲動。
  Widget _detailHtmlBlock(
    ThemeData theme,
    String data, {
    required double maxHeight,
    required bool constrainHeight,
  }) {
    final html = _detailHtml(theme, data);
    if (!constrainHeight) return html;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: _ScrollHintBox(child: html),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final record = widget.record;

    final index = ref.watch(itemImageIndexProvider);
    final cacheDir = ref.watch(itemImageCacheDirProvider);
    final entry = index.lookupImage(record.resourceId);
    final cacheRevision = ref.watch(itemImageCacheRevisionProvider);

    // per-lang 詳情：優先取 record 擷取語言；該 lang 未抓時 fallback 第一筆已抓
    // 語言（總比空白好）。
    final lang = record.languageCode;
    final detail =
        (lang.isEmpty ? null : entry?.detailByLang[lang]) ??
        (entry?.detailByLang.isNotEmpty == true
            ? entry!.detailByLang.values.first
            : null);
    // 紀錄存的是稱號（尚未統一資料語言）時，稱號就是名稱，不再重複顯示。
    final rawTitle = detail?.title ?? '';
    final title = rawTitle == record.name ? '' : rawTitle;
    final intro = detail?.intro ?? '';
    final tags = detail?.tags ?? const <String>[];
    final galleryImages = detail?.gallery ?? const <ItemGalleryImage>[];

    // icon cache 檔（已於更新階段下載 → 永遠 ready）。
    File? iconFile;
    final iconUrl = entry?.iconUrl;
    if (iconUrl != null && iconUrl.isNotEmpty) {
      final f = itemIconCacheFile(
        baseDir: cacheDir,
        resourceId: record.resourceId,
        url: iconUrl,
      );
      if (f.existsSync()) iconFile = f;
    }

    // chip 順序：圖庫（依序）→ Icon（永遠最後）。所有圖攤平成一串供連續滑動；
    // 相鄰同時裝的圖歸成一組當第一列頁籤，沒有時裝的圖與 Icon 各自一組。
    final chipEntries = <_ImageChipEntry>[];
    final groups = <_ChipGroup>[];
    for (final image in galleryImages) {
      if (image.url.isEmpty) continue;
      // 網站圖片沒有標題時用第幾張當 chip 文字。
      final label = image.label.isNotEmpty
          ? image.label
          : '${chipEntries.length + 1}';
      if (image.group.isEmpty || groups.lastOrNull?.name != image.group) {
        groups.add(
          _ChipGroup(
            name: image.group,
            label: image.group.isEmpty ? label : image.group,
            start: chipEntries.length,
          ),
        );
      }
      final f = itemIllustrationCacheFile(
        baseDir: cacheDir,
        resourceId: record.resourceId,
        url: image.url,
      );
      chipEntries.add(
        _ImageChipEntry(
          label: label,
          url: image.url,
          file: f,
          kind: _ChipKind.gallery,
          group: groups.length - 1,
          fileLabel: image.group.isEmpty || image.group == label
              ? label
              : '${image.group}_$label',
        ),
      );
    }
    if (iconFile != null) {
      groups.add(
        _ChipGroup(
          name: '',
          label: l.galleryIconLabel,
          start: chipEntries.length,
        ),
      );
      chipEntries.add(
        _ImageChipEntry(
          label: l.galleryIconLabel,
          url: iconUrl ?? '',
          file: iconFile,
          kind: _ChipKind.icon,
          group: groups.length - 1,
        ),
      );
    }

    // 同步 _loadStates：icon 永遠 ready；圖庫圖本地有檔→ready，否則 loading + 背景取圖。
    for (final ce in chipEntries) {
      if (_loadStates.containsKey(ce.file.path)) continue;
      switch (ce.kind) {
        case _ChipKind.icon:
          _loadStates[ce.file.path] = _ImageReady(ce.file);
        case _ChipKind.gallery:
          if (ce.file.existsSync()) {
            _loadStates[ce.file.path] = _ImageReady(ce.file);
          } else {
            _loadStates[ce.file.path] = const _ImageLoading();
            final theUrl = ce.url;
            final theFile = ce.file;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              unawaited(_fetchAndCache(url: theUrl, file: theFile));
            });
          }
      }
    }

    final clampedIndex = chipEntries.isEmpty
        ? -1
        : _selectedIndex.clamp(0, chipEntries.length - 1);
    final current = clampedIndex >= 0 ? chipEntries[clampedIndex] : null;

    if (chipEntries.isNotEmpty && !_precacheScheduled) {
      _precacheScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _precacheScheduled = false;
        if (!mounted) return;
        _precacheImages(context, chipEntries);
      });
    }

    final size = MediaQuery.sizeOf(context);
    final phoneLandscape =
        phoneOrientationOf(context) == PhoneOrientation.landscape;
    // 手機橫向高度不夠、電腦版寬度夠時都改左右兩欄，避免立繪被標題區擠扁。
    final twoColumn =
        phoneLandscape ||
        (!isCompactLayout(context) && size.width >= _desktopTwoColumnMinWidth);

    final nameColor = switch (record.qualityLevel) {
      5 => tokens.fiveStar,
      4 => tokens.fourStar,
      _ => tokens.textPrimary,
    };

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (iconFile != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Image.file(
              iconFile,
              key: ValueKey('${iconFile.path}#$cacheRevision'),
              width: 64,
              height: 64,
              fit: BoxFit.cover,
              errorBuilder: (_, e, st) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(width: AppSpacing.m),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                record.name,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: nameColor,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (title.isNotEmpty)
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              if (intro.trim().isNotEmpty)
                Padding(
                  // 名稱與簡介間留一點間距，避免兩者貼齊（2dp，無對應 token 故用字面值）。
                  padding: const EdgeInsets.only(top: 2),
                  child: _detailHtmlBlock(
                    theme,
                    intro,
                    maxHeight:
                        MediaQuery.textScalerOf(
                          context,
                        ).scale(theme.textTheme.bodyMedium!.fontSize!) *
                        theme.textTheme.bodyMedium!.height! *
                        _introMaxLines,
                    constrainHeight: !twoColumn,
                  ),
                ),
              if (_tagsFor(l, record, tags).isNotEmpty) ...[
                const SizedBox(height: AppSpacing.s),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in _tagsFor(l, record, tags))
                      Chip(
                        label: Text(t),
                        backgroundColor: tokens.textPrimary.withValues(
                          alpha: 0.15,
                        ),
                        side: BorderSide.none,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(AppRadius.sm),
                          ),
                        ),
                        labelStyle: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
    // 兩層頁籤：第一列是時裝（含 Icon），第二列是目前這套的各張圖。
    final groupIndex = current?.group ?? 0;
    final groupStart = groups.isEmpty ? 0 : groups[groupIndex].start;
    final groupEnd = groupIndex + 1 < groups.length
        ? groups[groupIndex + 1].start
        : chipEntries.length;
    final groupBar = groups.length > 1
        ? GalleryChipBar(
            key: const ValueKey('gallery-group-bar'),
            labels: [for (final g in groups) g.label],
            selectedIndex: groupIndex,
            onSelected: (i) => setState(() => _selectedIndex = groups[i].start),
          )
        : null;
    // 只要有一組多於一張（組數少於張數）就固定顯示第二列，切換時裝時圖片區高度不跳動。
    final imageBar = groups.length < chipEntries.length
        ? GalleryChipBar(
            key: const ValueKey('gallery-image-bar'),
            secondary: true,
            labels: [
              for (final e in chipEntries.sublist(groupStart, groupEnd))
                e.label,
            ],
            selectedIndex: clampedIndex - groupStart,
            onSelected: (i) => setState(() => _selectedIndex = groupStart + i),
          )
        : null;
    final chipBars = [?groupBar, ?imageBar];
    final groupName = groups.isEmpty ? '' : groups[groupIndex].name;
    final groupDescription = detail?.groupDescriptions[groupName] ?? '';
    final caption = groupName.isNotEmpty && groupDescription.trim().isNotEmpty
        ? _buildGroupCaption(
            theme,
            groupName,
            groupDescription,
            scrollable: !twoColumn,
          )
        : null;
    final imageArea = current == null
        ? null
        : _buildCurrentImageArea(
            context,
            current,
            index: clampedIndex,
            count: chipEntries.length,
          );
    final gallery = Column(
      mainAxisSize: current != null ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 第一列自帶 48 觸控高度、第二列是較矮的子頁籤列，列間不再另外留白。
        for (final (i, bar) in chipBars.indexed) ...[
          // 兩欄時沒有標題列，✕ 改放右欄頂列、接在第一列頁籤的 › 之後。
          if (twoColumn && i == 0)
            Row(
              children: [
                Expanded(child: bar),
                const AppDialogCloseButton(),
              ],
            )
          else
            bar,
        ],
        if (twoColumn && chipBars.isEmpty)
          const Row(children: [Spacer(), AppDialogCloseButton()]),
        if (chipBars.isNotEmpty) const SizedBox(height: AppSpacing.m),
        if (current != null)
          Expanded(
            child: caption == null || twoColumn
                ? imageArea!
                : LayoutBuilder(
                    builder: (context, constraints) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: imageArea!),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: math.min(
                              _captionMaxHeight,
                              constraints.maxHeight * _captionMaxFraction,
                            ),
                          ),
                          child: caption,
                        ),
                      ],
                    ),
                  ),
          ),
      ],
    );
    final sourceId = entry?.sourceId;
    final kind = entry?.kind;
    final actions = <Widget>[
      // 對不到網站物品時沒有頁面可開。
      if (sourceId != null && kind != null)
        TextButton.icon(
          icon: const Icon(Icons.open_in_new, size: 18),
          label: Text(l.actionViewOnSite),
          onPressed: () {
            _log.info('open site page kind=$kind sourceId=$sourceId');
            openExternalUrl(
              Uri.parse(spItemPageUrl(sourceId: sourceId, kind: kind)),
            );
          },
        ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(l.actionClose),
      ),
    ];

    if (twoColumn) {
      return AppDialog(
        size: phoneLandscape ? AppDialogSize.lg : AppDialogSize.xl,
        maxHeight: 880,
        showCloseButton: false,
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('detail-info-column'),
              width: phoneLandscape ? _phoneDetailsWidth : _desktopDetailsWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    // 左欄全部內容同一個捲動區。
                    child: _ScrollHintBox(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          header,
                          if (caption != null) ...[
                            // 上方留白與 caption 自帶的 top padding 對稱。
                            Padding(
                              padding: const EdgeInsets.only(top: AppSpacing.m),
                              child: Divider(
                                height: 1,
                                color: tokens.borderSubtle,
                              ),
                            ),
                            caption,
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppSpacing.s,
                    runSpacing: AppSpacing.xs,
                    children: actions,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.l),
            Expanded(child: gallery),
          ],
        ),
      );
    }

    return AppDialog(
      size: AppDialogSize.md,
      maxHeight: 880,
      title: header,
      content: gallery,
      actions: actions,
    );
  }
}

/// 組詳情 tag：★（app UI 語系）＋網站的標籤（空者略過）。
List<String> _tagsFor(
  AppLocalizations l,
  GachaRecord record,
  List<String> tags,
) => [
  l.rarityStar(record.qualityLevel),
  for (final t in tags)
    if (t.isNotEmpty) t,
];

/// 可直向捲動的詳情區塊，附捲動提示：常駐捲軸，下方還有內容時疊底部漸層與「往下捲」圓鈕。
///
/// 兩欄的左欄與單欄限高的簡介共用。高度跟著內容走（不撐滿上限），所以短內容
/// 不會多出空白。
class _ScrollHintBox extends StatefulWidget {
  /// 建立 [_ScrollHintBox]。
  const _ScrollHintBox({required this.child});

  /// 要捲動的內容。
  final Widget child;

  @override
  State<_ScrollHintBox> createState() => _ScrollHintBoxState();
}

/// [_ScrollHintBox] 的狀態：持有捲動控制器並追蹤是否還沒捲到底。
class _ScrollHintBoxState extends State<_ScrollHintBox> {
  /// 底部漸層提示的高度；需蓋得住其上的往下捲箭頭圓鈕。
  static const double _fadeHeight = 40;

  /// 內容的捲動控制器。
  final ScrollController _controller = ScrollController();

  /// true 時下方還有內容，疊底部漸層與往下捲圓鈕。
  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_update);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 依捲動位置更新 [_hasMore]：還沒捲到底才顯示提示。
  void _update() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final hasMore = pos.pixels < pos.maxScrollExtent - 1;
    if (hasMore != _hasMore) setState(() => _hasMore = hasMore);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    // 內容尺寸變動（切換圖片、Html 排版完成）不會觸發 controller listener，改靠
    // metrics 通知重算。
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _update();
        return false;
      },
      child: Stack(
        children: [
          // 捲軸常駐才看得出可捲；關掉預設捲軸，免得電腦版再疊一條只在 hover／捲動時
          // 才出現的。內容放不下時才畫 thumb。
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: Scrollbar(
              controller: _controller,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _controller,
                // 右側讓出捲軸位置，thumb 不壓在文字上。
                padding: const EdgeInsetsDirectional.only(end: AppSpacing.m),
                child: widget.child,
              ),
            ),
          ),
          if (_hasMore) ...[
            // 往下多伸 1px（超出部分由 Stack 裁掉）：底邊落在半個像素上時，漸層的
            // 抗鋸齒邊只蓋到一部分，捲動內容的硬邊裁切卻畫滿那一列，會漏出一條細線。
            const Positioned(
              left: 0,
              right: 0,
              bottom: -1,
              height: _fadeHeight + 1,
              child: IgnorePointer(
                child: ScrollEdgeFade(side: ScrollSide.bottom),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Center(
                child: ScrollArrowButton(
                  icon: Icons.expand_more,
                  tooltip: AppLocalizations.of(context)!.detailScrollDown,
                  tokens: tokens,
                  largeHitArea: true,
                  onPressed: () => _controller.animateBy(
                    _controller.position.viewportDimension * 0.8,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 圖片區底部的頁點：選中者寬 18、主色，其餘 6x6、白色；墊在半透明黑底膠囊上。
class _PageDots extends StatelessWidget {
  /// 建立 [_PageDots]。
  const _PageDots({required this.count, required this.index});

  /// 頁點總數（圖片張數）。
  final int count;

  /// 選中的頁點索引。
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 頁點直接疊在圖上，深淺圖都要看得清楚：比照圖上 ⋮ 鈕用半透明黑底，不跟主題變。
    return Center(
      child: DecoratedBox(
        key: const ValueKey('page-dots-scrim'),
        decoration: ShapeDecoration(
          color: Colors.black.withValues(alpha: 0.4),
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < count; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: AnimatedContainer(
                    key: ValueKey('page-dot-$i'),
                    duration: const Duration(milliseconds: 150),
                    width: i == index ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == index
                          ? theme.colorScheme.primary
                          : Colors.white70,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// chip 類別 — icon 永遠 ready（已快取），圖庫圖走 lazy。
enum _ChipKind {
  /// 網站詳情頁的圖片（URL 取自 per-lang 詳情 [ItemDetailL10n.gallery]，lazy 下載）。
  gallery,

  /// entry.iconUrl（已預下載，永遠 ready，永遠排最後）。
  icon,
}

/// 內部：單一 chip 條目。
class _ImageChipEntry {
  /// 建立 [_ImageChipEntry]。
  const _ImageChipEntry({
    required this.label,
    required this.url,
    required this.file,
    required this.kind,
    required this.group,
    String? fileLabel,
  }) : fileLabel = fileLabel ?? label;

  /// chip 顯示文字。
  final String label;

  /// 存檔檔名用的文字：有時裝名時是「時裝名_標題」，避免不同時裝的同名圖片撞名。
  final String fileLabel;

  /// 該 chip 對應的遠端 URL。
  final String url;

  /// 該 chip 對應的本地 cache 檔（圖庫圖可能尚未存在）。
  final File file;

  /// chip 類別。
  final _ChipKind kind;

  /// 所屬第一列頁籤（[_ChipGroup]）的索引。
  final int group;
}

/// 內部：第一列頁籤的一組圖（同一套時裝、動機的初始／心謎揭示，或單張圖、Icon）。
class _ChipGroup {
  /// 建立 [_ChipGroup]。
  const _ChipGroup({
    required this.name,
    required this.label,
    required this.start,
  });

  /// 網站的分組名稱（時裝名稱等）；沒有分組的單張圖與 Icon 為空字串。
  final String name;

  /// 第一列頁籤文字：分組名稱，沒有分組時用該張圖的標籤。
  final String label;

  /// 這組第一張圖在攤平 chip 清單中的索引。
  final int start;
}

/// 顯示 [GachaItemDetailDialog]。
Future<void> showGachaItemDetailDialog(
  BuildContext context,
  GachaRecord record,
) {
  _log.info(
    'open rid=${record.resourceId} name=${record.name} '
    'quality=${record.qualityLevel}',
  );
  return showDialog<void>(
    context: context,
    builder: (_) => GachaItemDetailDialog(record: record),
  );
}

/// 把任意 [child] 包成可點區塊；[hasItemDetailContent] 為 false 時 passthrough。
class GachaItemTapTarget extends ConsumerWidget {
  /// 建立 [GachaItemTapTarget]。
  const GachaItemTapTarget({
    super.key,
    required this.record,
    required this.child,
  });

  /// 對應 record。
  final GachaRecord record;

  /// 子 widget。
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!hasItemDetailContent(ref, record)) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showGachaItemDetailDialog(context, record),
        child: child,
      ),
    );
  }
}

/// 圖片的下載／載入狀態。
sealed class _ImageLoadState {
  /// 建立 [_ImageLoadState]。
  const _ImageLoadState();
}

/// 下載中。
class _ImageLoading extends _ImageLoadState {
  /// 建立 [_ImageLoading]。
  const _ImageLoading();
}

/// 本地已有 cache 檔，可直接 `Image.file` 顯示。
class _ImageReady extends _ImageLoadState {
  /// 建立 [_ImageReady]。
  const _ImageReady(this.file);

  /// 對應的本地 cache 檔。
  final File file;
}

/// 下載失敗。
class _ImageFailed extends _ImageLoadState {
  /// 建立 [_ImageFailed]。
  const _ImageFailed();
}
