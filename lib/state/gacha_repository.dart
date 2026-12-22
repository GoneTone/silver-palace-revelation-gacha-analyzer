import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/models/alias_merge.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/android/overlay_prompt_store.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/accounts_bundle.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/concurrent_pool.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_service.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/lang_catalog_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/sp_page_parser.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/record_merge.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/uid_ordering.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/adb_pairing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/android_teardown.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/app_foreground.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/capture_collector.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_capture.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_language_converter.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_language_converter.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/item_image_index.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/lang_catalog.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/update_progress.dart';

export 'package:silver_palace_revelation_gacha_analyzer/state/update_progress.dart';

/// 抓到的卡池全部成功但 `data` 全空、本機也沒有資料（該帳號從未抽過）→ 轉成 [UpdateErrorNoRecords]。
class _NoRecordsException implements Exception {
  const _NoRecordsException();
}

/// 擷取失敗，由 [GachaRepository._runUpdate] 轉成 [UpdateErrorCapture]。
class _CaptureFailedException implements Exception {
  /// 建立 [_CaptureFailedException]。
  const _CaptureFailedException(this.kind);

  /// 失敗原因。
  final CaptureFailureKind kind;
}

/// 雲端同步請求匯入時，已有更新或匯入進行中而無法執行時拋出；呼叫端應稍後重試。
class CloudSyncBusyException implements Exception {
  /// 建立 [CloudSyncBusyException]。
  const CloudSyncBusyException();

  @override
  String toString() => 'CloudSyncBusyException';
}

/// 破幕資料整體狀態，包含帳號資料、更新進度與 bootstrap 旗標。
@immutable
class GachaState {
  /// 建立 [GachaState]。
  const GachaState({
    this.activeUid,
    this.byUid = const {},
    this.progress,
    this.isBootstrapping = true,
  });

  /// 目前作用中的帳號 UID；null 表示無帳號。
  final String? activeUid;

  /// UID → 該帳號存檔資料。
  final Map<String, BannerStorage> byUid;

  /// 目前更新進度；null 表示無進行中的更新。
  final UpdateProgress? progress;

  /// true 表示首次從本地存檔載入尚未完成。
  final bool isBootstrapping;

  /// 作用中帳號的存檔資料；無作用中帳號時為 null。
  BannerStorage? get activeData => activeUid == null ? null : byUid[activeUid];

  /// 所有已知 UID。
  Iterable<String> get knownUids => byUid.keys;

  /// 複製並選擇性覆蓋欄位；[clearActiveUid] / [clearProgress] 為 true 時強制清除對應欄位。
  GachaState copyWith({
    String? activeUid,
    bool clearActiveUid = false,
    Map<String, BannerStorage>? byUid,
    UpdateProgress? progress,
    bool clearProgress = false,
    bool? isBootstrapping,
  }) => GachaState(
    activeUid: clearActiveUid ? null : (activeUid ?? this.activeUid),
    byUid: byUid ?? this.byUid,
    progress: clearProgress ? null : (progress ?? this.progress),
    isBootstrapping: isBootstrapping ?? this.isBootstrapping,
  );
}

// ─── Providers ───

/// 必須在 main.dart 用 overrideWithValue 注入（baseDir 需要 async 取得）
final gachaStorageProvider = Provider<GachaStorage>((ref) {
  throw UnimplementedError('gachaStorageProvider must be overridden in main()');
});

/// 電腦版啟動時是否還原了上次擷取留下的系統代理；`main.dart` 依實際結果覆寫。
final startupProxyRestoredProvider = Provider<bool>((ref) => false);

/// [GachaCapture] 實作，預設為 [RustGachaCapture]。
final gachaCaptureProvider = Provider<GachaCapture>(
  (ref) => RustGachaCapture(),
);

/// [GachaFetcher] provider，負責從官方破幕 API 拉取破幕紀錄。
final gachaFetcherProvider = Provider<GachaFetcher>((ref) => GachaFetcher());

/// 每次 update 用一個獨立的 [CancellableHttpClient]（cancel 不會影響其他連線）。
final cancellableHttpClientFactoryProvider =
    Provider<CancellableHttpClientFactory>(
      (ref) => createIoCancellableHttpClient,
    );

/// [GachaRepository] 的 Riverpod provider。
final gachaRepositoryProvider = NotifierProvider<GachaRepository, GachaState>(
  GachaRepository.new,
);

// ─── Notifier ───

/// 破幕資料狀態管理，統一處理 bootstrap、更新、匯入與刪除。
class GachaRepository extends Notifier<GachaState> {
  static final _log = Logger('gacha.repo');

  /// 擷取流程的 logger。
  static final _captureLog = Logger('gacha.capture');

  /// Android 讀取方式與等待流程的 logger。
  static final _androidLog = Logger('capture.android');

  /// Logger 實例（force-refetch 流程，獨立子樹以利日誌過濾）。
  static final _refetchLog = Logger('gacha.itemimage.refetch');

  /// 非破壞性「更新物品資料」流程 logger。
  static final _refreshDetailsLog = Logger('gacha.itemimage.refreshDetails');

  /// Logger 實例（匯入流程，獨立子樹以利日誌過濾）。
  static final _importLog = Logger('gacha.import');

  /// Logger 實例（雲端同步觸發的靜默補圖，對齊 cloudsync.* 樹）。
  static final _cloudSyncLog = Logger('cloudsync.sync');

  /// build() 內 `_bootstrapLoad()` 完成的 future，供測試 await。
  Completer<void>? _bootstrapCompleter;

  /// 等待初次 bootstrap 完成（load 既有 UID 與 settings）。
  Future<void> waitForBootstrap() =>
      _bootstrapCompleter?.future ?? Future.value();

  @override
  GachaState build() {
    _teardown = ref.read(androidTeardownQueueProvider);
    _bootstrapLoad();
    return const GachaState();
  }

  /// 從本地存檔載入全部帳號資料，完成後設定 [GachaState.isBootstrapping] 為 false。
  Future<void> _bootstrapLoad() async {
    _bootstrapCompleter = Completer<void>();
    try {
      final storage = ref.read(gachaStorageProvider);
      final settingsNotifier = ref.read(settingsProvider.notifier);
      await settingsNotifier.waitForLoad();
      if (!ref.mounted) return;

      final uids = await storage.listKnownUids();
      if (!ref.mounted) return;

      final byUid = <String, BannerStorage>{};
      for (final uid in uids) {
        final data = await storage.load(uid);
        if (!ref.mounted) return;
        if (data != null) byUid[uid] = data;
      }

      if (byUid.isEmpty) {
        state = state.copyWith(byUid: byUid, isBootstrapping: false);
        return;
      }

      final settings = ref.read(settingsProvider);
      final ordered = mergeUidOrder(
        knownUids: byUid.keys,
        customOrder: settings.uidOrder,
        lastUpdatedOf: (u) => byUid[u]!.lastUpdated,
      );

      final saved = settings.lastActiveUid;
      final activeUid = (saved != null && byUid.containsKey(saved))
          ? saved
          : ordered.first;

      state = state.copyWith(
        byUid: byUid,
        activeUid: activeUid,
        isBootstrapping: false,
      );

      if (saved != activeUid) {
        await settingsNotifier.setLastActiveUid(activeUid);
        if (!ref.mounted) return;
      }

      // Bootstrap 自動播種：取既有帳號中 last_updated 最新者的語言
      // （落在 9 選項內才播；settings 已於上方 waitForLoad 就緒）。
      final seedLang = _latestLanguageOf(byUid.values);
      if (seedLang != null) {
        await settingsNotifier.seedDataLanguageIfUnset(seedLang);
        if (!ref.mounted) return;
      }
    } finally {
      _bootstrapCompleter?.complete();
    }
  }

  /// 切換作用中帳號並持久化 lastActiveUid。
  Future<void> setActiveUid(String uid) async {
    if (!state.byUid.containsKey(uid)) return;
    state = state.copyWith(activeUid: uid);
    await ref.read(settingsProvider.notifier).setLastActiveUid(uid);
  }

  /// 清除目前的更新進度狀態。
  void clearProgress() {
    state = state.copyWith(clearProgress: true);
    if (_imageFetchPending) {
      _cloudSyncLog.info('image fetch resumed: result dialog closed');
      unawaited(fetchItemImagesForCloudSync());
    }
  }

  /// 啟動破幕紀錄更新：擷取各卡池 token 後抓取、合併並存檔。
  ///
  /// [afterPairing] 為 true 表示剛完成無線偵錯配對、且開始設定前無線偵錯沒開：這次用完一律關閉（玩家照引導打開的也算 App 開的）。
  /// 電腦版沒有無線偵錯，忽略這個參數。
  Future<void> update({bool afterPairing = false}) async {
    await _runUpdate(forceRecapture: false, afterPairing: afterPairing);
  }

  /// 實際執行更新流程，錯誤轉成進度上的失敗；[forceRecapture] 時不讀已存 token，[afterPairing] 見 [update]。
  Future<void> _runUpdate({
    required bool forceRecapture,
    bool afterPairing = false,
  }) async {
    if (_isUpdating) return; // 防止重入
    _isUpdating = true;
    _runUpdateActive = true;
    _cancelTriggered = false;
    _updateRun++;
    _runCompleted = null;
    _afterPairing = afterPairing && ref.read(isAndroidProvider);
    _androidWaitRan = false;
    _wirelessLeftOn = false;
    _log.info('update start, forceRecapture=$forceRecapture');

    final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
    _activeCancellable = cancellable;

    // 立刻 set Preparing → ref.listen 立刻觸發 dialog。
    state = state.copyWith(progress: const Preparing());

    try {
      try {
        await _updateAccounts(
          forceRecapture: forceRecapture,
          fetcher: ref.read(gachaFetcherProvider),
          client: cancellable.client,
        );
      } on _NoRecordsException {
        if (!ref.mounted) return;
        state = state.copyWith(
          progress: const UpdateFailed(UpdateErrorNoRecords()),
        );
      } on http.ClientException catch (e) {
        if (!ref.mounted) return;
        if (_cancelTriggered) {
          _log.info('update cancelled (http client closed)');
          state = state.copyWith(clearProgress: true);
        } else {
          _log.warning(
            'http client error: ${e.message}'
            '${e.uri != null ? " uri=${sanitizeUrl(e.uri!.toString())}" : ""}',
          );
          state = state.copyWith(progress: UpdateFailed(_friendlyError(e)));
        }
      } on _CaptureFailedException {
        rethrow;
      } catch (e, st) {
        if (!ref.mounted) return;
        _log.severe('update unexpected error', e, st);
        state = state.copyWith(progress: UpdateFailed(_friendlyError(e)));
      }
    } on _CaptureFailedException catch (e) {
      if (!ref.mounted) return;
      _log.warning('update failed: capture ${e.kind.name}');
      state = state.copyWith(
        progress: UpdateFailed(UpdateErrorCapture(e.kind)),
      );
    } catch (e, st) {
      // 擷取出錯原本會逃出 update()、讓等待畫面卡住，在此轉成更新失敗。
      if (!ref.mounted) return;
      _log.severe('update failed while acquiring credential', e, st);
      state = state.copyWith(
        progress: const UpdateFailed(
          UpdateErrorCapture(CaptureFailureKind.startFailed),
        ),
      );
    } finally {
      final done = ref.mounted ? state.progress : null;
      _runCompleted = done is UpdateCompleted ? done : null;
      await _disableWirelessIfPairingUnused();
      _activeCancellable?.client.close();
      _activeCancellable = null;
      _cancelTriggered = false;
      _isUpdating = false;
      _runUpdateActive = false;
      if (_heldReleaseDeferred) {
        _heldReleaseDeferred = false;
        // 這次的擷取還在背景收尾時由它 release 完後處理，免得先關掉它還原代理要用的無線偵錯。
        if (_teardown.pending == null) _queueHeldShellsRelease();
      }
    }
  }

  /// 更新流程主體：先用目前帳號已存的 token 抓，有卡池被拒或從沒存過 token 才開擷取。
  ///
  /// [forceRecapture] 時不讀已存 token。第一輪只有連線類失敗時不擷取、直接顯示結果。
  /// 擷取到別的帳號時，先存原帳號第一輪的結果，再改更新擷取到的帳號；取消擷取時，
  /// 第一輪有結果就存檔並顯示，否則清掉進度；擷取失敗時先存第一輪的結果再顯示失敗。
  /// Android 擷取到的 token 先存檔，再由 [_waitForAppAfterCapture] 等 App 回到
  /// 前景才抓；等待中取消與取消擷取相同，已存的 token 保留。
  Future<void> _updateAccounts({
    required bool forceRecapture,
    required GachaFetcher fetcher,
    required http.Client client,
  }) async {
    final uid = forceRecapture ? null : state.activeUid;
    final needed = _neededPools(uid);
    final stored = uid == null
        ? const <String, GachaCredential>{}
        : await ref.read(gachaStorageProvider).loadPoolCredentials(uid);
    if (!ref.mounted) return;
    final reusable = {for (final p in needed) p: ?stored[p]};
    _log.info(
      'token reuse playerId=${uid == null ? '-' : sanitizeUid(uid)} '
      'stored=${stored.keys.join(',')} reused=${reusable.keys.join(',')} '
      'needed=${needed.join(',')}',
    );

    final firstRound = uid == null
        ? null
        : _AccountFetch(_existingFor(uid, ''));
    var acc = firstRound;
    if (firstRound != null && reusable.isNotEmpty) {
      await _fetchInto(firstRound, reusable, fetcher: fetcher, client: client);
      if (!ref.mounted) return;
    }
    final prefetched = {
      if (firstRound != null) ...needed.where(firstRound.merged.containsKey),
    };
    if (firstRound != null) {
      // 連線類失敗重新擷取也不會好；只有 token 被拒或從沒存過的卡池才需要回遊戲。
      final needsCapture = needed.any(
        (p) =>
            !prefetched.contains(p) &&
            (!reusable.containsKey(p) || firstRound.rejected.contains(p)),
      );
      final connectionDown =
          firstRound.merged.isEmpty &&
          firstRound.failed.isNotEmpty &&
          firstRound.rejected.isEmpty;
      if (!needsCapture || connectionDown) {
        await _completeAccount(firstRound, showResult: true);
        return;
      }
    }
    if (_cancelTriggered) {
      _log.info('update cancelled before capture');
      state = state.copyWith(clearProgress: true);
      return;
    }

    final Map<String, GachaCredential>? creds;
    try {
      creds = await _runCapture(uid: uid, prefetched: prefetched);
    } catch (e) {
      // 電腦版只有擷取失敗才先存第一輪；Android 判斷讀取方式出錯時也要存。
      if (e is! _CaptureFailedException && !ref.read(isAndroidProvider)) {
        rethrow;
      }
      if (firstRound != null && firstRound.merged.isNotEmpty && ref.mounted) {
        _log.warning(
          'capture failed, saving pools fetched with stored tokens '
          'playerId=${sanitizeUid(uid!)}',
        );
        try {
          await _completeAccount(firstRound, showResult: false);
        } catch (e, st) {
          _log.warning('saving round one after capture failure failed', e, st);
        }
      }
      rethrow;
    }
    if (!ref.mounted) return;

    /// 取消擷取：第一輪有結果就存檔並顯示，否則清掉進度。
    Future<void> keepRoundOneOrClear({required String stage}) async {
      if (acc == null || acc.merged.isEmpty) {
        _log.info('update aborted (user cancelled capture) stage=$stage');
        state = state.copyWith(clearProgress: true);
        return;
      }
      _log.info(
        'capture cancelled, keeping pools fetched with stored tokens '
        'stage=$stage',
      );
      await _completeAccount(acc, showResult: true);
    }

    if (creds == null) {
      await keepRoundOneOrClear(stage: 'capture');
      return;
    }

    // 只靠已抓好的卡池按完成時沒有新 token，此時 uid 一定有值。
    final roleId = creds.isEmpty ? uid! : creds.values.first.roleId;
    if (creds.isNotEmpty) {
      await _saveTokens(roleId, creds);
      if (!ref.mounted) return;
    }
    // token 先存好再等玩家切回 App：等待期間 App 可能被系統收掉，一次性的網址不能白費。
    if (ref.read(isAndroidProvider) && !await _waitForAppAfterCapture()) {
      if (!ref.mounted) return;
      await keepRoundOneOrClear(stage: 'app_return');
      return;
    }
    if (acc != null && roleId != uid) {
      _log.info(
        'captured another account, saving playerId=${sanitizeUid(uid!)} '
        'first, failed=${acc.failed.join(',')}',
      );
      if (acc.merged.isNotEmpty) {
        await _completeAccount(acc, showResult: false);
        if (!ref.mounted) return;
      }
      acc = null;
    }
    final target =
        acc ??
        _AccountFetch(_existingFor(roleId, creds.values.first.languageCode));
    await _fetchInto(
      target,
      {
        for (final e in creds.entries)
          if (!target.merged.containsKey(e.key)) e.key: e.value,
      },
      fetcher: fetcher,
      client: client,
    );
    if (!ref.mounted) return;
    await _completeAccount(target, showResult: true);
  }

  /// 等待畫面要列出的卡池：側欄順序的 5 個，帳號 [uid] 的首演劇目已抽滿保底門檻時排除。
  List<String> _neededPools(String? uid) {
    final debut = gachaTypeFor('4001');
    final debutCount = state.byUid[uid]?.banners[debut.key]?.length ?? 0;
    final skipDebut = debutCount >= debut.primaryPity.threshold;
    return [
      for (final t in gachaTypes)
        if (!(skipDebut && t.key == debut.key)) t.key,
    ];
  }

  /// 啟動擷取，等需要的卡池到齊、使用者按完成或取消；回傳已取得的憑證（key 為卡池 ID，
  /// 只靠 [prefetched] 按完成時為空），取消回 null，失敗丟 [_CaptureFailedException]。
  /// 結束前一律先停止擷取（還原代理）。
  ///
  /// 需要的卡池依帳號 [uid] 決定，[prefetched]（已用舊 token 抓好的）先打勾、不必等；
  /// 第一個 token 屬於別的帳號時改依該帳號重新決定，打勾清空。
  /// Android 先由 [_runAndroidWait] 判斷讀取方式再啟動擷取，判斷期間的完成與取消一樣生效。
  Future<Map<String, GachaCredential>?> _runCapture({
    required String? uid,
    Set<String> prefetched = const {},
  }) async {
    var needed = _neededPools(uid);
    _prefetched = prefetched;
    final collector = CaptureCollector([
      for (final p in needed)
        if (!prefetched.contains(p)) p,
    ]);
    // true＝完成、false＝取消、錯誤＝失敗；先結局者勝。
    final outcome = Completer<bool>();
    final android = ref.read(isAndroidProvider);
    state = state.copyWith(
      progress: WaitingForCapture(
        neededPools: needed,
        obtainedPools: prefetched,
        checkingLogAccess: android,
      ),
    );
    _captureLog.info(
      'capture started needed=${needed.join(',')} '
      'prefetched=${prefetched.join(',')}',
    );
    _collector = collector;
    _captureOutcome = outcome;
    _releaseInBackground = false;

    CaptureSession? session;
    String? game;
    StreamSubscription<GachaCredential>? sub;
    final bool finished;
    try {
      if (android) {
        final acquired = await _runAndroidWait(
          outcome: outcome,
          needed: needed,
          prefetched: prefetched,
        );
        session = acquired?.session;
        game = acquired?.game;
        if (!ref.mounted) return null;
      } else {
        try {
          session = ref.read(gachaCaptureProvider).start();
        } catch (e, st) {
          _captureLog.warning('capture start threw', e, st);
          throw const _CaptureFailedException(CaptureFailureKind.startFailed);
        }
      }

      // 判斷途中按了完成或取消時沒有擷取，直接看結局。
      sub = session?.credentials.listen(
        (cred) {
          final firstToken = collector.roleId == null;
          if (outcome.isCompleted || !ref.mounted || !collector.add(cred)) {
            return;
          }
          if (firstToken && cred.roleId != uid) {
            final forRole = _neededPools(cred.roleId);
            if (!listEquals(forRole, needed) || _prefetched.isNotEmpty) {
              _captureLog.info(
                'needed pools updated for the captured account '
                'needed=${forRole.join(',')}',
              );
            }
            needed = forRole;
            _prefetched = const {};
            collector.neededPools = needed;
          }
          _captureLog.info(
            'pool arrived pool_id=${cred.poolId} '
            'obtained=${collector.obtained.length}',
          );
          final shown = state.progress;
          state = state.copyWith(
            progress: WaitingForCapture(
              neededPools: needed,
              obtainedPools: {..._prefetched, ...collector.obtained.keys},
              logConnectionLost:
                  shown is WaitingForCapture && shown.logConnectionLost,
              gamePackage: game,
            ),
          );
          if (android) {
            // 通知與遊戲內提示要跟等待畫面用同一組卡池（帳號換了也一樣）；必須在完成之前送出，才會保留「已取得全部」的通知。
            final waitFor = needed.toSet();
            ref
                .read(androidCaptureProvider)
                .updateProgress(
                  needed: waitFor,
                  obtained: {
                    for (final p in {
                      ..._prefetched,
                      ...collector.obtained.keys,
                    })
                      if (waitFor.contains(p)) p,
                  },
                );
          }
          if (collector.isComplete) outcome.complete(true);
        },
        onError: (Object e, StackTrace st) {
          if (outcome.isCompleted) return;
          final kind = e is CaptureFailure
              ? e.kind
              : CaptureFailureKind.startFailed;
          outcome.completeError(_CaptureFailedException(kind));
        },
        onDone: () {
          if (outcome.isCompleted) return;
          outcome.completeError(
            const _CaptureFailedException(CaptureFailureKind.interrupted),
          );
        },
      );

      finished = await outcome.future;
      _captureLog.info(
        'capture ${finished ? 'finished' : 'cancelled'} '
        'obtained=${collector.obtained.length}',
      );
    } on _CaptureFailedException catch (e) {
      // 中斷時與取消一樣，release 可能卡在中斷連線，不能讓失敗畫面等它。
      _releaseInBackground = true;
      _captureLog.warning(
        'capture failed kind=${e.kind.name} '
        'obtained=${collector.obtained.length}',
      );
      rethrow;
    } finally {
      _collector = null;
      _captureOutcome = null;
      _prefetched = const {};
      if (ref.mounted && session != null) _showStopping();
      await sub?.cancel();
      await session?.stop();
    }
    if (!finished || !ref.mounted) return null;
    return collector.obtained;
  }

  /// Android 擷取完成時 App 若在背景（玩家還在遊戲裡），改顯示憑證已取得並等玩家切回本 App；回傳是否回到前景，取消時為 false。
  ///
  /// 背景時抓資料會被系統擋網路。呼叫時擷取已停、shell 已 release（代理要盡快還原，不等玩家回來），token 也已存檔。
  Future<bool> _waitForAppAfterCapture() async {
    final foreground = ref.read(appForegroundProvider);
    final shown = state.progress;
    if (foreground.isForeground || shown is! WaitingForCapture) return true;
    _androidLog.info('credentials ready, waiting for the app to return');
    state = state.copyWith(
      progress: WaitingForCapture(
        neededPools: shown.neededPools,
        obtainedPools: shown.obtainedPools,
        credentialReady: true,
        gamePackage: shown.gamePackage,
      ),
    );
    final cancelled = Completer<bool>();
    _appReturnCancel = cancelled;
    try {
      final resumed = await Future.any([
        foreground.untilForeground().then((_) => true),
        cancelled.future,
      ]);
      return resumed && ref.mounted;
    } finally {
      _appReturnCancel = null;
    }
  }

  /// Android 沒有自動讀取方式而等待時重新判斷（玩家打開了無線偵錯、授權了權限、切回 App 時呼叫）；其他時候為 no-op。
  Future<void> retryLogAccess() async {
    final retry = _logAccessRetry;
    if (retry == null || retry.isCompleted) return;
    _androidLog.info('log access retry requested');
    retry.complete();
  }

  /// 第一次擷取詢問遊戲內提示時按「前往設定」：記下已問過、打開系統設定，等玩家回到本 App（[overlayPromptReturned]）才繼續。
  ///
  /// 不在詢問或已在前往途中（連按兩次）時為 no-op；設定頁打不開時留在詢問，可以再按或略過。
  Future<void> overlayPromptOpenSettings() async {
    final answer = _overlayAnswer;
    if (answer == null || answer.isCompleted || _overlayAwaitingReturn) return;
    _overlayAwaitingReturn = true;
    await ref.read(overlayPromptStoreProvider).markAsked();
    // 等待途中玩家取消、或回到前景已讓詢問結束時，不再打開設定頁。
    if (_overlayAnswer != answer || answer.isCompleted) return;
    final opened = await ref
        .read(logAccessPlatformProvider)
        .openOverlaySettings();
    if (_overlayAnswer != answer || answer.isCompleted) return;
    _overlayAwaitingReturn = opened;
    if (opened) {
      _androidLog.info('overlay prompt opened settings source=capture');
    }
  }

  /// 等待畫面回到前景時呼叫：按過「前往設定」、還在詢問時記下權限結果並繼續擷取（沒開就用快顯訊息）；其他時候為 no-op。
  Future<void> overlayPromptReturned() async {
    final answer = _overlayAnswer;
    if (answer == null || answer.isCompleted || !_overlayAwaitingReturn) {
      return;
    }
    // 回到前景可能連續觸發兩次，先清掉才不會重複記錄。
    _overlayAwaitingReturn = false;
    final permission = await ref
        .read(logAccessPlatformProvider)
        .overlayPermission();
    // 查詢途中玩家取消了：這次詢問已結束，不再記錄結果。
    if (_overlayAnswer != answer) return;
    _androidLog.info(
      'overlay permission after settings '
      'granted=${permission == OverlayPermission.granted} source=capture',
    );
    if (!answer.isCompleted) answer.complete();
  }

  /// 第一次擷取詢問遊戲內提示時按「略過」：記下已問過（之後不再問）並繼續擷取；不在詢問時為 no-op。
  Future<void> overlayPromptSkip() async {
    final answer = _overlayAnswer;
    if (answer == null || answer.isCompleted) return;
    await ref.read(overlayPromptStoreProvider).markAsked();
    if (answer.isCompleted) return;
    _androidLog.info('overlay prompt skipped source=capture');
    answer.complete();
  }

  /// Android 的等待流程：決定讀取方式，拿到 shell 後啟動擷取；判斷或啟動途中 [outcome] 已有結局（完成或取消）時回 null。
  ///
  /// 上一次還沒做完的背景收尾先等它做完。沒有自動讀取方式時改顯示原因，[retryLogAccess] 可以重新判斷。
  /// 拿到讀取方式後、開始擷取前，沒有遊戲內提示權限也還沒問過時先問一次（[overlayPromptSkip]、[overlayPromptReturned] 繼續）。
  /// 回傳的會話 `stop` 會先停擷取再 release（中斷連線、依規則關閉無線偵錯）；使用者取消或擷取中斷時停擷取照樣等它做完，
  /// release 改在背景做、接到 [AndroidTeardownQueue]。沒啟動擷取就結束時整段收尾都在背景做，
  /// 取消才不會卡在 root 授權視窗或第一輪啟動。
  Future<({CaptureSession session, String? game})?> _runAndroidWait({
    required Completer<bool> outcome,
    required List<String> needed,
    required Set<String> prefetched,
  }) async {
    _androidWaitRan = true;
    // 擷取中斷時結局帶錯誤完成；交給 resolver 當 abort 的 future 不能把錯誤帶出去。
    final stop = outcome.future.catchError((Object _) => false);
    LogAccessReady? ready;
    Future<CaptureSession>? starting;
    var started = false;
    // 最後一次判斷沒有讀取方式、又沒權限關掉無線偵錯；之後拿到讀取方式就交給 release 決定。
    var blockedLeftOn = false;
    StreamSubscription<bool>? healthSub;
    try {
      final previous = _teardown.pending;
      if (previous != null) {
        _androidLog.info('waiting for the previous android teardown');
        await Future.any<Object?>([previous, stop]);
        if (outcome.isCompleted || !ref.mounted) return null;
      }
      var forceDisableAfterUse = _afterPairing;
      while (true) {
        final resolving = ref
            .read(logAccessResolverProvider)
            .resolve(
              preferred: ref.read(settingsProvider).logAccessMethod,
              forceDisableAfterUse: forceDisableAfterUse,
              abort: stop,
            );
        final first = await Future.any<Object?>([resolving, stop]);
        if (first is! LogAccessOutcome) {
          _androidLog.info('log access resolve abandoned');
          // 晚到的結果也要 release，否則連線或打開的無線偵錯會留著。
          _teardown.add(
            resolving.then((late) async {
              if (late is LogAccessReady) await late.release();
            }),
            'late log access release',
          );
          return null;
        }
        blockedLeftOn = first is LogAccessBlocked && first.wirelessLeftOn;
        if (first is LogAccessReady) {
          ready = first;
          break;
        }
        if (outcome.isCompleted || !ref.mounted) return null;
        final blocked = first as LogAccessBlocked;
        if (blocked.asksWirelessOn) forceDisableAfterUse = true;
        state = state.copyWith(
          progress: WaitingForCapture(
            neededPools: needed,
            obtainedPools: prefetched,
            logAccessUnavailable: blocked.reason,
            rootDenied: blocked.rootDenied,
          ),
        );
        final retry = Completer<void>();
        _logAccessRetry = retry;
        final next = await Future.any<Object?>([
          stop,
          retry.future.then((_) => retry),
        ]);
        _logAccessRetry = null;
        if (next is bool || !ref.mounted) return null;
        state = state.copyWith(
          progress: WaitingForCapture(
            neededPools: needed,
            obtainedPools: prefetched,
            checkingLogAccess: true,
          ),
        );
      }
      if (outcome.isCompleted || !ref.mounted) return null;
      // 沒有遊戲內提示權限、也還沒問過時，開始擷取前問一次（不分 root 或無線偵錯）。
      if (!await ref.read(overlayPromptStoreProvider).asked() &&
          await ref.read(logAccessPlatformProvider).overlayPermission() ==
              OverlayPermission.denied) {
        if (outcome.isCompleted || !ref.mounted) return null;
        _androidLog.info('overlay prompt shown source=capture');
        state = state.copyWith(
          progress: WaitingForCapture(
            neededPools: needed,
            obtainedPools: prefetched,
            gamePackage: ready.game,
            overlayPrompt: true,
          ),
        );
        final answer = Completer<void>();
        _overlayAnswer = answer;
        _overlayAwaitingReturn = false;
        final next = await Future.any<Object?>([
          stop,
          answer.future.then((_) => answer),
        ]);
        if (next is bool || !ref.mounted) return null;
      }
      if (outcome.isCompleted || !ref.mounted) return null;
      state = state.copyWith(
        progress: WaitingForCapture(
          neededPools: needed,
          obtainedPools: prefetched,
          gamePackage: ready.game,
        ),
      );
      await ref
          .read(settingsProvider.notifier)
          .setLogAccessMethod(ready.method);
      final game = ready.game;
      healthSub = ready.healthChanges.listen((healthy) {
        final p = state.progress;
        if (p is! WaitingForCapture ||
            p.stopping ||
            p.logConnectionLost == !healthy) {
          return;
        }
        _androidLog.info('log connection healthy=$healthy');
        state = state.copyWith(
          progress: WaitingForCapture(
            neededPools: p.neededPools,
            obtainedPools: p.obtainedPools,
            logConnectionLost: !healthy,
            gamePackage: game,
          ),
        );
      });
      // start 要等擷取真的開始才回傳；這段期間的完成與取消要立刻生效。
      final Object? session;
      try {
        final start = ref
            .read(androidCaptureProvider)
            .start(
              ready.exec,
              neededPools: needed.toSet(),
              obtainedPools: prefetched,
            );
        starting = start;
        session = await Future.any<Object?>([start, stop]);
      } catch (e, st) {
        _androidLog.warning('android capture start failed', e, st);
        // 啟動已失敗、沒有擷取可停；背景收尾不要再等它而把同一個錯誤記成停止失敗。
        starting = null;
        throw _CaptureFailedException(
          e is CaptureFailure ? e.kind : CaptureFailureKind.startFailed,
        );
      }
      if (session is! CaptureSession) {
        _androidLog.info('android capture start abandoned');
        return null;
      }
      if (!ref.mounted) return null;
      started = true;
      final r = ready;
      final inner = session;
      return (
        session: CaptureSession(
          credentials: inner.credentials,
          restorePending: inner.restorePending,
          retryRestore: inner.retryRestore,
          stop: () async {
            await healthSub?.cancel();
            if (!_releaseInBackground) {
              final leftOn = await _stopWatchThenRelease(
                starting,
                r,
                afterStop: () => _settleRestore(inner),
              );
              if (leftOn) _wirelessLeftOn = true;
              return;
            }
            // 取消或中斷時仍先停擷取（還原代理）才結束；release 可能卡在中斷連線，改在背景做。
            await _stopWatch(starting);
            final settled = await _settleRestore(inner);
            _queueStopWatchThenRelease(null, r, afterStop: () async => settled);
          },
        ),
        game: game,
      );
    } finally {
      _logAccessRetry = null;
      _overlayAnswer = null;
      _overlayAwaitingReturn = false;
      if (blockedLeftOn) _wirelessLeftOn = true;
      final r = ready;
      if (r != null && !started) {
        await healthSub?.cancel();
        _queueStopWatchThenRelease(starting, r);
      }
    }
  }

  /// 等背景還在做的 Android 收尾（停擷取、release）做完；沒有時立刻返回。
  ///
  /// 設定頁的設定與解除配對要先等它，否則晚到的 release 可能關掉剛為了配對打開的無線偵錯。
  Future<void> waitAndroidTeardown() async => _teardown.pending;

  /// 剛配對完、這次卻沒跑 Android 等待（已存 token 直接可用）時，關掉為了配對打開的無線偵錯；沒有權限關時讓完成畫面提示。
  ///
  /// 只做一次；有跑等待時改由無線偵錯的 release 依 [_afterPairing] 關閉，這裡不重複（等待改用 root 結束時不會關）。
  Future<void> _disableWirelessIfPairingUnused() async {
    if (!_afterPairing || _androidWaitRan || !ref.mounted) return;
    _afterPairing = false;
    final off = await ref
        .read(logAccessPlatformProvider)
        .setAdbWifiEnabled(false);
    _androidLog.info(
      'wireless debugging off after pairing without a wait ok=$off',
    );
    if (!off) _wirelessLeftOn = true;
  }

  /// 把 [_stopWatchThenRelease] 排進背景收尾；[starting] 為 null 表示擷取已經停好，只剩 release。
  void _queueStopWatchThenRelease(
    Future<CaptureSession>? starting,
    LogAccessReady ready, {
    Future<bool> Function()? afterStop,
  }) {
    final run = _updateRun;
    _teardown.add(
      _stopWatchThenRelease(starting, ready, afterStop: afterStop).then((
        leftOn,
      ) {
        if (!leftOn) return;
        _androidLog.info(
          'wireless debugging left on after a cancelled or interrupted wait',
        );
        _markWirelessLeftOnLater(run);
      }),
      'android teardown',
    );
  }

  /// 背景 release 晚到地回報無線偵錯留著開：更新 [run] 還在跑就交給完成畫面，已顯示完成就補上提示。
  void _markWirelessLeftOnLater(int run) {
    if (!ref.mounted || run != _updateRun) return;
    final shown = state.progress;
    if (_isUpdating) {
      _wirelessLeftOn = true;
    } else if (shown is UpdateCompleted && identical(shown, _runCompleted)) {
      final patched = shown.withWirelessDebuggingLeftOn();
      _runCompleted = patched;
      state = state.copyWith(progress: patched);
    }
  }

  /// 停掉 [starting] 的擷取（還在啟動時等它回來）再 release [ready]；回傳無線偵錯是否因沒有權限關而留著開。
  ///
  /// 擷取停下前就 release，停擷取（還原代理）要用的 shell 就沒了。[afterStop] 在停擷取之後、release 之前執行，
  /// 回傳是否可以 release；沒給時改為只重試一次。不能 release 時把 [ready] 留到 [_heldShells]。
  Future<bool> _stopWatchThenRelease(
    Future<CaptureSession>? starting,
    LogAccessReady ready, {
    Future<bool> Function()? afterStop,
  }) async {
    final stopped = await _stopWatch(starting);
    final canRelease = afterStop != null
        ? await afterStop()
        : await _restoreOnceForTeardown(stopped);
    if (!canRelease) {
      _heldShells.add(ready);
      return false;
    }
    final leftOn = await ready.release();
    _queueHeldShellsRelease();
    // 連上時可能順便補回授權，設定頁的配對狀態要重讀。
    if (ref.mounted) ref.invalidate(wirelessPairingStatusProvider);
    return leftOn;
  }

  /// 擷取結束後才補上的代理還原成功時（例如前景服務被停掉後執行器自己重試）呼叫：沒有更新在跑就 release 保留的 shell。
  ///
  /// 「更新」進行中先不動（保留的 shell release 時可能關掉無線偵錯，擷取用的連線會斷），等它結束再處理；
  /// 補圖、雲端同步匯入等不用 shell 的更新不影響。正停在待還原畫面時代表代理已自動還原，直接繼續往下。
  void releaseHeldShells() {
    if (_runUpdateActive) {
      _heldReleaseDeferred = true;
      final pending = _restoreDone;
      // 玩家按的重試由 [retryRestore] 自己收尾。
      if (pending != null &&
          !pending.isCompleted &&
          !_restoreRetrying &&
          !_androidRestorePending()) {
        _androidLog.info('proxy restored automatically, leaving pending state');
        _showStopping();
        pending.complete();
      }
      return;
    }
    _queueHeldShellsRelease();
  }

  /// 已沒有待還原時把 [_heldShells] 的 release 排進背景收尾。
  ///
  /// 保留的 shell 多半已經斷線，release 可能卡住，所以不讓這次更新等它，每個最多等 [releaseBounded] 的上限。
  void _queueHeldShellsRelease() {
    if (_heldShells.isEmpty || _androidRestorePending()) return;
    final held = [..._heldShells];
    _heldShells.clear();
    _androidLog.info(
      'releasing shells held for a proxy restore count=${held.length}',
    );
    final run = _updateRun;
    _teardown.add(() async {
      var leftOn = false;
      for (final r in held) {
        if (await releaseBounded(r)) leftOn = true;
      }
      if (!leftOn) return;
      _androidLog.info('wireless debugging left on after a held shell release');
      _markWirelessLeftOnLater(run);
    }(), 'held shell release');
  }

  /// 執行器是否還有代理待還原；provider 已被釋放時視為沒有。
  bool _androidRestorePending() =>
      ref.mounted && ref.read(androidCaptureProvider).restorePending;

  /// 擷取停下後代理是否已處理好、可以 release：待還原時先顯示待還原畫面等玩家，沒有畫面可等時只重試一次。
  Future<bool> _settleRestore(CaptureSession session) async =>
      await _waitPendingRestore(session) ||
      await _restoreOnceForTeardown(session);

  /// 擷取停下後代理若還沒還原（Android），顯示待還原畫面並等 [retryRestore] 成功；回傳是否處理好（不用等也算），沒有畫面可等時回 false。
  ///
  /// 還原要靠 shell，所以成功前不能 release；這段期間取消與完成都不作用。
  Future<bool> _waitPendingRestore(CaptureSession session) async {
    final retry = session.retryRestore;
    if (retry == null || session.restorePending?.call() != true) return true;
    if (!ref.mounted || state.progress is! WaitingForCapture) return false;
    _androidLog.warning('proxy restore pending, keeping the shell for retries');
    final done = Completer<void>();
    _restoreRetry = retry;
    _restoreDone = done;
    _showRestorePending();
    try {
      await done.future;
    } finally {
      _restoreRetry = null;
      _restoreDone = null;
    }
    return true;
  }

  /// 玩家按「重試還原」：同一時間只跑一次；成功就讓 [_waitPendingRestore] 繼續往下 release，失敗則留在待還原畫面。
  Future<void> retryRestore() async {
    final retry = _restoreRetry;
    final done = _restoreDone;
    if (retry == null || done == null || done.isCompleted || _restoreRetrying) {
      return;
    }
    _restoreRetrying = true;
    final before = state.progress;
    // 失敗過的狀態留著，重試期間「關閉」才會照樣顯示（只是不能按）。
    _showRestorePending(
      retrying: true,
      failed: before is WaitingForCapture && before.restoreRetryFailed,
    );
    var ok = false;
    try {
      ok = await retry();
    } catch (e, st) {
      _androidLog.warning('proxy restore retry threw', e, st);
    }
    _restoreRetrying = false;
    _androidLog.info('proxy restore retry ok=$ok');
    if (ok) {
      if (ref.mounted) _showStopping();
      done.complete();
    } else if (ref.mounted) {
      _showRestorePending(failed: true);
    }
  }

  /// 玩家在重試還原失敗後按「關閉」：不再等還原，release shell 並照常存檔、抓資料；還沒失敗過或重試中時忽略。
  ///
  /// 執行器保留待還原的代理與服務，之後由服務結束時的保底還原、看門狗、啟動檢查或下一次啟動擷取補還原。
  void closeRestorePending() {
    final done = _restoreDone;
    final shown = state.progress;
    if (done == null ||
        done.isCompleted ||
        _restoreRetrying ||
        shown is! WaitingForCapture ||
        !shown.restoreRetryFailed) {
      return;
    }
    _androidLog.warning(
      'proxy restore pending closed by user, releasing the shell and continuing',
    );
    _showStopping();
    done.complete();
  }

  /// 把等待畫面換成「停止中」（保留卡池打勾與遊戲套件）；已不在等待畫面時不動。
  void _showStopping() {
    final shown = state.progress;
    if (shown is! WaitingForCapture) return;
    state = state.copyWith(
      progress: WaitingForCapture(
        neededPools: shown.neededPools,
        obtainedPools: shown.obtainedPools,
        stopping: true,
        gamePackage: shown.gamePackage,
      ),
    );
  }

  /// 把等待畫面換成待還原狀態（保留卡池打勾與遊戲套件）；[retrying]、[failed] 對應重試中與重試失敗。
  void _showRestorePending({bool retrying = false, bool failed = false}) {
    final shown = state.progress;
    if (shown is! WaitingForCapture) return;
    state = state.copyWith(
      progress: WaitingForCapture(
        neededPools: shown.neededPools,
        obtainedPools: shown.obtainedPools,
        gamePackage: shown.gamePackage,
        restorePending: true,
        restoreRetrying: retrying,
        restoreRetryFailed: failed,
      ),
    );
  }

  /// 停掉 [starting] 的擷取（還在啟動時等它回來）；錯誤只記 warning，照樣往下 release。
  Future<CaptureSession?> _stopWatch(Future<CaptureSession>? starting) async {
    try {
      final session = await starting;
      await session?.stop();
      return session;
    } catch (e, st) {
      _androidLog.warning('android capture stop failed', e, st);
      return null;
    }
  }

  /// 沒有畫面可等的背景收尾：停擷取後代理仍待還原時只重試一次；回傳是否可以 release。
  ///
  /// 還是失敗就保留 shell，讓下一次啟動擷取先用它重試還原。沒有會話（啟動或停止丟出例外）時無從重試，
  /// 只看執行器是否還有代理待還原。
  Future<bool> _restoreOnceForTeardown(CaptureSession? session) async {
    if (session == null) {
      if (!_androidRestorePending()) return true;
      _androidLog.severe(
        'proxy restore pending without a capture session, keeping the shell',
      );
      return false;
    }
    final retry = session.retryRestore;
    if (retry == null || session.restorePending?.call() != true) return true;
    var ok = false;
    try {
      ok = await retry();
    } catch (e, st) {
      _androidLog.warning('proxy restore retry threw', e, st);
    }
    if (!ok) {
      _androidLog.severe(
        'proxy restore still pending after teardown retry, keeping the shell',
      );
    }
    return ok;
  }

  /// 把 [creds] 存成 [playerId] 的卡池 token；寫檔失敗只記 log，不影響這次抓取。
  Future<void> _saveTokens(
    String playerId,
    Map<String, GachaCredential> creds,
  ) async {
    try {
      await ref.read(gachaStorageProvider).putPoolCredentials(playerId, creds);
    } catch (e, st) {
      _log.warning(
        'saving tokens failed playerId=${sanitizeUid(playerId)}',
        e,
        st,
      );
    }
  }

  /// [playerId] 目前的本機資料；沒有時回一份各卡池皆空的資料（語言用 [languageCode]）。
  BannerStorage _existingFor(String playerId, String languageCode) =>
      state.byUid[playerId] ??
      BannerStorage(
        playerId: playerId,
        languageCode: languageCode,
        lastUpdated: DateTime.utc(1970),
        banners: {for (final t in gachaTypes) t.key: <GachaRecord>[]},
      );

  /// 依側欄順序抓 [creds] 的卡池，翻完的卡池合併進 [acc]；單池失敗只記進 [acc]。
  ///
  /// 使用者取消（client 被關閉）造成的 [http.ClientException] 往上丟，其他錯誤只算該卡池失敗。
  Future<void> _fetchInto(
    _AccountFetch acc,
    Map<String, GachaCredential> creds, {
    required GachaFetcher fetcher,
    required http.Client client,
  }) async {
    final targets = [
      for (final t in gachaTypes)
        if (creds.containsKey(t.key)) t,
    ];
    final fetchStartedAt = DateTime.now().toUtc();
    for (var i = 0; i < targets.length; i++) {
      // 上一個卡池可能從 catch 分支結束，沒經過成功路徑的 mounted 檢查。
      if (i > 0 && !ref.mounted) return;
      final t = targets[i];
      final cred = creds[t.key]!;
      final latest = acc.latestCred;
      if (latest == null || cred.capturedAt.isAfter(latest.capturedAt)) {
        acc.latestCred = cred;
      }
      final base =
          acc.merged[t.key] ??
          acc.existing.banners[t.key] ??
          const <GachaRecord>[];
      acc.attempted.add(t.key);

      /// 把目前頁碼與這個卡池已抓到的新紀錄數反映到進度畫面；卡池抓完後以合併結果為準。
      void reportPage(int page, int fetched) {
        if (!ref.mounted) return;
        state = state.copyWith(
          progress: FetchingBanner(
            displayName: t.nameKey,
            poolIndex: i + 1,
            poolCount: targets.length,
            newRecordsSoFar: acc.newRecords + fetched,
            page: page,
            stopping: _cancelTriggered,
          ),
        );
      }

      try {
        final result = await fetcher.fetchPool(
          cred: cred,
          client: client,
          stopBefore: base.firstOrNull?.time,
          onPage: reportPage,
        );
        if (!ref.mounted) return;
        final merged = mergeOrderedRecords(result.records, base);
        if (hasRetentionGap(
          fresh: result.records,
          existing: base,
          lastSynced: acc.existing.lastUpdated,
          now: fetchStartedAt,
        )) {
          _log.warning(
            'pool ${t.key} retention gap: last sync ${acc.existing.lastUpdated} '
            'older than ${kOfficialRecordRetention.inDays}d and no overlap '
            '(existingTop=${base.first.time} '
            'freshOldest=${result.records.last.time})',
          );
          acc.retentionGaps.add(t.key);
        }
        acc.merged[t.key] = merged;
        acc.newRecords += merged.length - base.length;
        acc.rejected.remove(t.key);
      } on GachaApiException catch (e) {
        _log.warning('pool ${t.key} failed code=${e.code} desc=${e.desc}');
        acc.lastError = e;
        if (e.tokenRejected) acc.rejected.add(t.key);
      } on GachaHttpStatusException catch (e) {
        _log.warning('pool ${t.key} failed http status=${e.statusCode}');
        acc.lastError = e;
      } on http.ClientException catch (e, st) {
        if (_cancelTriggered) rethrow;
        _log.warning('pool ${t.key} failed: connection error', e, st);
        acc.lastError = e;
      } on TimeoutException catch (e, st) {
        _log.warning('pool ${t.key} failed: timeout', e, st);
        acc.lastError = e;
      } on TlsException catch (e, st) {
        _log.warning('pool ${t.key} failed: tls error', e, st);
        acc.lastError = e;
      } on FormatException catch (e, st) {
        _log.warning('pool ${t.key} failed: malformed response', e, st);
        acc.lastError = e;
      }
    }
  }

  /// 把 [acc] 合併進帳號資料並存檔；[showResult] 為 true 時發出完成或失敗的進度。
  ///
  /// 送出請求的卡池全部失敗時不存檔，依最後一個錯誤顯示失敗；沒有失敗、合併後與既有資料
  /// 全空時丟 [_NoRecordsException]。[showResult] 為 false（換帳號前先存原帳號）時只存檔。
  Future<void> _completeAccount(
    _AccountFetch acc, {
    required bool showResult,
  }) async {
    final playerId = acc.existing.playerId;
    // 強制關閉 client 時進行中的請求不一定丟 ClientException，取消後的失敗一律當成取消。
    if (_cancelTriggered) {
      _log.info('update cancelled playerId=${sanitizeUid(playerId)}');
      state = state.copyWith(clearProgress: true);
      return;
    }
    final failed = [
      for (final t in gachaTypes)
        if (acc.failed.contains(t.key)) t,
    ];
    if (acc.merged.isEmpty && failed.isNotEmpty) {
      _log.warning(
        'all ${failed.length} fetched pools failed '
        'playerId=${sanitizeUid(playerId)}',
      );
      if (showResult) {
        state = state.copyWith(
          progress: UpdateFailed(_friendlyError(acc.lastError ?? 'unknown')),
        );
      }
      return;
    }
    // 僅在「無任何池失敗」時才能斷定帳號從未抽過；有池失敗時失敗池可能其實有紀錄。
    if (failed.isEmpty &&
        acc.merged.values.every((l) => l.isEmpty) &&
        acc.existing.banners.values.every((l) => l.isEmpty)) {
      if (showResult) throw const _NoRecordsException();
      return;
    }

    final storage = ref.read(gachaStorageProvider);
    final cred = acc.latestCred;
    final languageCode = cred?.languageCode ?? acc.existing.languageCode;
    final updatedAt = DateTime.now().toUtc();
    var newData = BannerStorage(
      playerId: playerId,
      languageCode: languageCode,
      lastUpdated: updatedAt,
      banners: {
        for (final t in gachaTypes)
          t.key:
              acc.merged[t.key] ??
              acc.existing.banners[t.key] ??
              const <GachaRecord>[],
      },
      serverUtcOffset: cred?.timeOffset ?? acc.existing.serverUtcOffset,
    );
    final totalNew = acc.newRecords;
    // 資料語言轉換（已設定時）：轉失敗回原樣，不中斷更新（D11）。
    newData = await _convertAccountToDataLanguage(newData);
    if (!ref.mounted) return;
    if (_cancelTriggered) {
      _log.info(
        'update cancelled before saving playerId=${sanitizeUid(playerId)}',
      );
      state = state.copyWith(clearProgress: true);
      return;
    }
    await storage.save(newData);
    if (!ref.mounted) return;

    final newByUid = Map<String, BannerStorage>.from(state.byUid)
      ..[playerId] = newData;
    _log.info(
      'update completed: playerId=${sanitizeUid(playerId)} totalNew=$totalNew',
    );
    state = state.copyWith(byUid: newByUid, activeUid: playerId);
    if (!ref.mounted) return;
    await ref.read(settingsProvider.notifier).setLastActiveUid(playerId);
    if (!ref.mounted) return;
    // 首次更新自動播種資料語言（以本次擷取語言；落在 9 選項外則 no-op）。
    await ref
        .read(settingsProvider.notifier)
        .seedDataLanguageIfUnset(languageCode);
    if (!ref.mounted || !showResult) return;

    // 圖片補抓階段（best-effort，不影響 UpdateCompleted）。
    var itemImagesDownloaded = 0;
    final client = _activeCancellable?.client;
    try {
      if (client != null) {
        itemImagesDownloaded = (await _fetchItemImages(
          client,
        )).imagesDownloaded;
      }
    } catch (e, st) {
      _log.warning('image stage threw (ignored)', e, st);
    }
    if (!ref.mounted) return;
    if (_cancelTriggered) {
      state = state.copyWith(clearProgress: true);
      return;
    }
    await _disableWirelessIfPairingUnused();
    if (!ref.mounted) return;
    state = state.copyWith(
      progress: UpdateCompleted(
        totalNewRecords: totalNew,
        failedBanners: [for (final t in failed) t.nameKey],
        updatedAt: updatedAt,
        itemImagesDownloaded: itemImagesDownloaded,
        wirelessDebuggingLeftOn: _wirelessLeftOn,
        fromRecordUpdate: true,
        retentionGapBanners: [
          for (final t in gachaTypes)
            if (acc.retentionGaps.contains(t.key)) t.nameKey,
        ],
      ),
    );
  }

  /// 防 re-entrancy 旗標，update 進行中為 true。
  bool _isUpdating = false;

  /// [_runUpdate]（會用到 Android 擷取 shell 的「更新」）進行中。
  bool _runUpdateActive = false;

  /// [_runUpdate] 進行中收到 [releaseHeldShells] 而延後；該次更新結束時補做。
  bool _heldReleaseDeferred = false;

  /// 雲端同步合併時結果視窗還開著而延後的補圖；視窗關閉（[clearProgress]）時補跑一次。
  bool _imageFetchPending = false;

  /// 使用者觸發取消時設為 true，避免將 ClientException 誤判為錯誤。
  bool _cancelTriggered = false;

  /// 擷取中的收集器；擷取以外為 null。
  CaptureCollector? _collector;

  /// 擷取中已用舊 token 抓好、等待畫面先打勾的卡池；擷取以外為空。
  Set<String> _prefetched = const {};

  /// 擷取中的結局（true＝完成、false＝取消）；擷取以外為 null。
  Completer<bool>? _captureOutcome;

  /// Android 擷取完成後等 App 回到前景時，[cancelCapture] 以 false 完成它；其他時候為 null。
  Completer<bool>? _appReturnCancel;

  /// 本次擷取被使用者取消或中斷；Android 據此把 release 改在背景做。
  bool _releaseInBackground = false;

  /// 本次更新是否剛完成配對、且設定前無線偵錯沒開（用完一律關閉無線偵錯）。
  bool _afterPairing = false;

  /// 本次更新讀完後無線偵錯是否因沒有權限而留著開（完成畫面要提示）。
  bool _wirelessLeftOn = false;

  /// 本次更新是否跑過 Android 等待（[_afterPairing] 已交給它處理）。
  bool _androidWaitRan = false;

  /// 還在背景做的 Android 收尾（停擷取、release）；下一次等待開始前先等它做完。
  late AndroidTeardownQueue _teardown;

  /// 代理還沒還原而先不 release 的 shell（下一次啟動擷取要靠它重試還原）。
  ///
  /// 等之後某次收尾 release 自己的 shell、且已沒有待還原時再一併 release；不能更早：
  /// root shell 與無線偵錯是共用的，下一次擷取進行中就 release 會斷掉它的 shell。
  final _heldShells = <LogAccessReady>[];

  /// 更新流程的執行序號；背景收尾靠它確認結果還屬於這一次更新。
  int _updateRun = 0;

  /// 最近一次更新結束時顯示的 [UpdateCompleted]；背景 release 晚到時只在這個實例上補提示。
  UpdateCompleted? _runCompleted;

  /// 待還原期間用來重試還原代理的函式；不在待還原時為 null。
  Future<bool> Function()? _restoreRetry;

  /// 待還原期間，還原成功時完成它，讓停擷取的流程繼續 release；不在待還原時為 null。
  Completer<void>? _restoreDone;

  /// 是否有一次重試還原正在進行（同一時間只跑一次）。
  bool _restoreRetrying = false;

  /// Android 沒有自動讀取方式而等待時，[retryLogAccess] 會完成它以重新判斷。
  Completer<void>? _logAccessRetry;

  /// 第一次擷取詢問遊戲內提示時，玩家選了「略過」或從設定回來就完成它以繼續擷取；不在詢問時為 null。
  Completer<void>? _overlayAnswer;

  /// 詢問中按過「前往設定」、還沒回到本 App；[overlayPromptReturned] 只在這時才繼續。
  bool _overlayAwaitingReturn = false;

  /// 目前 HTTP 請求的可取消 client，取消後關閉所有連線。
  CancellableHttpClient? _activeCancellable;

  /// 取消準備或抓取中的 HTTP 請求（關閉 client）；抓取中取消時這次抓到的都不存。
  void cancelPreparing() {
    _cancelTriggered = true;
    _activeCancellable?.cancel();
    final p = state.progress;
    if (p is FetchingBanner && !p.stopping) {
      state = state.copyWith(
        progress: FetchingBanner(
          displayName: p.displayName,
          poolIndex: p.poolIndex,
          poolCount: p.poolCount,
          newRecordsSoFar: p.newRecordsSoFar,
          page: p.page,
          stopping: true,
        ),
      );
    }
  }

  /// 使用者按「完成」：用目前取得的卡池開始抓取；一個都沒打勾時忽略。
  void finishCapture() {
    final outcome = _captureOutcome;
    if (outcome == null ||
        outcome.isCompleted ||
        ((_collector?.obtained.isEmpty ?? true) && _prefetched.isEmpty)) {
      return;
    }
    _captureLog.info('capture finished by user');
    outcome.complete(true);
  }

  /// 使用者按「取消」：停止擷取或等 App 回到前景、不抓取；兩者都已結束時忽略。
  Future<void> cancelCapture() async {
    final outcome = _captureOutcome ?? _appReturnCancel;
    if (outcome == null || outcome.isCompleted) return;
    _captureLog.info('capture cancelled by user');
    _releaseInBackground = true;
    outcome.complete(false);
  }

  /// 不讀已存 token，直接擷取並更新（新增帳號、重新擷取）。
  Future<void> forceRecaptureAndUpdate() async {
    await _runUpdate(forceRecapture: true);
  }

  /// 強制重抓所有帳號物品的角色圖片。
  ///
  /// 流程：
  ///   1. 互斥檢查：`state.progress != null` 時直接 no-op（UI 應已 disable 按鈕）。
  ///   2. emit `Preparing`、建 cancellable client。
  ///   3. `itemImageIndexProvider.notifier.resetAll()` 清 index + 刪 cache 目錄。
  ///   4. 呼叫 [_fetchItemImages] 跑單階段補圖管線。
  ///   5. 結束依取消狀態 emit `UpdateCompleted` 或清 progress。
  ///   6. 清檔失敗時 emit `UpdateFailed(UpdateErrorWipeItemImageCache)`。
  Future<void> forceRefetchAllItemImages() async {
    if (state.progress != null) {
      _refetchLog.info('skip: another progress in-flight');
      return;
    }
    if (_isUpdating) return;
    _isUpdating = true;
    _cancelTriggered = false;

    final totalUids = state.byUid.length;
    _refetchLog.info('start, totalUids=$totalUids');

    final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
    _activeCancellable = cancellable;
    state = state.copyWith(progress: const Preparing());

    try {
      try {
        await ref.read(itemImageIndexProvider.notifier).resetAll();
        if (!ref.mounted) return;
        _refetchLog.info('wiped (index+cache cleared)');
      } catch (e, st) {
        _refetchLog.severe('wipeFailed', e, st);
        if (!ref.mounted) return;
        state = state.copyWith(
          progress: UpdateFailed(
            UpdateErrorWipeItemImageCache(sanitizeFsPath(e.toString())),
          ),
        );
        return;
      }

      var itemImagesDownloaded = 0;
      try {
        itemImagesDownloaded = (await _fetchItemImages(
          cancellable.client,
          forceDetailRefetch: true,
        )).imagesDownloaded;
      } catch (e, st) {
        _refetchLog.warning('item image stage threw (ignored)', e, st);
      }
      if (!ref.mounted) return;

      if (_cancelTriggered) {
        _refetchLog.warning('cancelled');
        state = state.copyWith(clearProgress: true);
        return;
      }

      _refetchLog.info('done');
      state = state.copyWith(
        progress: UpdateCompleted(
          totalNewRecords: 0,
          failedBanners: const [],
          updatedAt: DateTime.now().toUtc(),
          itemImagesDownloaded: itemImagesDownloaded,
        ),
      );
    } finally {
      _activeCancellable?.client.close();
      _activeCancellable = null;
      _cancelTriggered = false;
      _isUpdating = false;
    }
  }

  /// 非破壞性更新所有物品詳細資料：重抓 detail 偵測新增 skins／頁籤，保留已下載的圖、
  /// 新圖維持 lazy。與破壞性 [forceRefetchAllItemImages] 區隔——**不** `resetAll()`。
  ///
  /// 流程：互斥檢查 → emit `Preparing` → `_fetchItemImages(forceDetailRefetch: true,
  /// pruneStaleLangs: true)` → 依取消狀態 emit `UpdateCompleted`（帶 itemDetailsRefreshed／
  /// staleItemsPruned）或清 progress。
  Future<void> refreshAllItemDetails() async {
    if (state.progress != null) {
      _refreshDetailsLog.info('skip: another progress in-flight');
      return;
    }
    if (_isUpdating) return;
    _isUpdating = true;
    _cancelTriggered = false;

    final totalUids = state.byUid.length;
    _refreshDetailsLog.info('start, totalUids=$totalUids');

    final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
    _activeCancellable = cancellable;
    state = state.copyWith(progress: const Preparing());

    try {
      var result = (
        imagesDownloaded: 0,
        itemsRefreshed: 0,
        staleItemsPruned: 0,
      );
      try {
        result = await _fetchItemImages(
          cancellable.client,
          forceDetailRefetch: true,
          pruneStaleLangs: true,
        );
      } catch (e, st) {
        _refreshDetailsLog.warning('item detail stage threw (ignored)', e, st);
      }
      if (!ref.mounted) return;

      if (_cancelTriggered) {
        _refreshDetailsLog.warning('cancelled');
        state = state.copyWith(clearProgress: true);
        return;
      }

      _refreshDetailsLog.info(
        'done refreshed=${result.itemsRefreshed} '
        'images=${result.imagesDownloaded} pruned=${result.staleItemsPruned}',
      );
      state = state.copyWith(
        progress: UpdateCompleted(
          totalNewRecords: 0,
          failedBanners: const [],
          updatedAt: DateTime.now().toUtc(),
          itemImagesDownloaded: result.imagesDownloaded,
          itemDetailsRefreshed: result.itemsRefreshed,
          staleItemsPruned: result.staleItemsPruned,
        ),
      );
    } finally {
      _activeCancellable?.client.close();
      _activeCancellable = null;
      _cancelTriggered = false;
      _isUpdating = false;
    }
  }

  /// 匯入帳號 bundle，並接續以增量方式補抓物品角色圖片。
  ///
  /// 流程：
  ///   1. 互斥檢查：`state.progress != null` 直接 no-op。
  ///   2. emit `Preparing`、建 cancellable client。
  ///   3. 跑 [_runImport] 寫入 storage 與更新 settings。
  ///   4. 跑 [_fetchItemImages] 單階段（best-effort，例外 warn-log）。
  ///   5. 結束一律 emit `UpdateCompleted(importSummary: ...)`，不論取消與否。
  ///      取消時 import 已寫入 storage 無法回滾，仍透過 dialog 告知使用者
  ///      「資料已匯入、圖片下載被略過」。
  Future<ImportResult> importAccountsAndFetchItemImages(
    String bundleJson,
  ) async {
    const emptyResult = ImportResult(
      successAccounts: 0,
      addedRecords: 0,
      duplicateRecords: 0,
      failedUids: [],
    );
    if (state.progress != null) {
      _importLog.info('skip: another progress in-flight');
      return emptyResult;
    }
    if (_isUpdating) {
      return emptyResult;
    }
    _isUpdating = true;
    _cancelTriggered = false;

    AccountsBundle bundle;
    try {
      final decoded = jsonDecode(bundleJson) as Map<String, dynamic>;
      bundle = AccountsBundle.fromJson(decoded);
    } catch (e, st) {
      _importLog.warning('bundle parse failed', e, st);
      _isUpdating = false;
      return emptyResult;
    }

    _importLog.info('start, accounts=${bundle.accounts.length}');

    final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
    _activeCancellable = cancellable;
    state = state.copyWith(progress: const Preparing());

    try {
      final result = await _runImport(bundle);
      if (!ref.mounted) return result;
      _importLog.info(
        'import done: success=${result.successAccounts} '
        'failed=[${result.failedUids.map(sanitizeUid).join(",")}] '
        'added=${result.addedRecords} duplicate=${result.duplicateRecords}',
      );

      if (result.successAccounts == 0) {
        // 無帳號匯入成功（拒絕路徑），不觸發補圖。
        state = state.copyWith(
          progress: UpdateCompleted(
            totalNewRecords: 0,
            failedBanners: const [],
            updatedAt: DateTime.now().toUtc(),
            itemImagesDownloaded: 0,
            importSummary: result,
          ),
        );
        return result;
      }

      var itemImagesDownloaded = 0;
      try {
        itemImagesDownloaded = (await _fetchItemImages(
          cancellable.client,
        )).imagesDownloaded;
      } catch (e, st) {
        _importLog.warning('item image stage threw (ignored)', e, st);
      }
      if (!ref.mounted) return result;

      if (_cancelTriggered) {
        _importLog.info(
          'cancelled during item image fetch, still emitting completed',
        );
      }
      state = state.copyWith(
        progress: UpdateCompleted(
          totalNewRecords: 0,
          failedBanners: const [],
          updatedAt: DateTime.now().toUtc(),
          itemImagesDownloaded: itemImagesDownloaded,
          importSummary: result,
        ),
      );
      _importLog.info('done, images=$itemImagesDownloaded');
      return result;
    } finally {
      _activeCancellable?.client.close();
      _activeCancellable = null;
      _cancelTriggered = false;
      _isUpdating = false;
    }
  }

  /// 雲端同步專用的靜默匯入：純資料合併（寫入 storage＋整併偏好），
  /// 不啟動 progress UI、不抓物品圖片。
  ///
  /// bootstrap 未完成、已有更新或匯入進行中時拋 [CloudSyncBusyException]，由雲端同步層重排。
  /// 進度停在 [UpdateCompleted]／[UpdateFailed] 只是結果視窗還沒關，不算忙碌：
  /// 否則視窗開著期間同步會每輪重下載雲端檔再被擋下。
  Future<ImportResult> importBundleForCloudSync(AccountsBundle bundle) async {
    final progress = state.progress;
    final inFlight =
        progress != null &&
        progress is! UpdateCompleted &&
        progress is! UpdateFailed;
    if (state.isBootstrapping || inFlight || _isUpdating) {
      _importLog.info('cloud sync import rejected: busy');
      throw const CloudSyncBusyException();
    }
    _isUpdating = true;
    try {
      _importLog.info(
        'cloud sync import start, accounts=${bundle.accounts.length}',
      );
      return await _runImport(bundle);
    } finally {
      _isUpdating = false;
      if (_imageFetchPending && state.progress == null) {
        unawaited(fetchItemImagesForCloudSync());
      }
    }
  }

  /// 刪除目前作用中帳號的所有資料。
  Future<void> clearActive() async {
    final uid = state.activeUid;
    if (uid == null) return;
    await removeUid(uid);
  }

  /// 刪除所有帳號資料並重置設定。
  Future<void> clearAll() async {
    final storage = ref.read(gachaStorageProvider);
    await storage.clearAll();
    if (!ref.mounted) return;
    await ref.read(settingsProvider.notifier).clearAllUidPreferences();
    if (!ref.mounted) return;
    state = const GachaState(isBootstrapping: false);
    _log.info('cleared all gacha data');
  }

  /// 批次匯入 [AccountsBundle]，合併現有帳號資料與偏好設定。
  ///
  /// 純資料層操作，**不**啟動 progress 或物品圖片抓取。
  /// 對外入口請用 [importAccountsAndFetchItemImages]。
  Future<ImportResult> _runImport(AccountsBundle bundle) async {
    final storage = ref.read(gachaStorageProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);

    final newByUid = Map<String, BannerStorage>.from(state.byUid);
    final failed = <String>[];
    var addedRecords = 0;
    var duplicateRecords = 0;
    var successCount = 0;

    for (final account in bundle.accounts) {
      final incoming = account.data;
      try {
        final localBefore = newByUid[incoming.playerId];
        var toSave = localBefore == null
            ? incoming
            : localBefore.mergeWith(incoming);
        toSave = await _convertAccountToDataLanguage(toSave);
        // 合併後與本機完全相同（例如雲端同步重抓到同一份）就沿用原物件、不重寫檔案：
        // 寫檔的 JSON 編碼在主 isolate 實機量到數十毫秒。
        if (localBefore != null && toSave.sameContentAs(localBefore)) {
          toSave = localBefore;
        } else {
          await storage.save(toSave);
        }
        final added =
            toSave.allRecords.length - (localBefore?.allRecords.length ?? 0);
        addedRecords += added;
        duplicateRecords += incoming.allRecords.length - added;
        newByUid[incoming.playerId] = toSave;
        successCount++;
        if (!ref.mounted) {
          return ImportResult(
            successAccounts: successCount,
            addedRecords: addedRecords,
            duplicateRecords: duplicateRecords,
            failedUids: failed,
          );
        }
      } catch (e, st) {
        Logger('accounts.io').warning(
          'import account failed playerId=${sanitizeUid(incoming.playerId)}',
          e,
          st,
        );
        failed.add(incoming.playerId);
      }
    }

    final currentSettings = ref.read(settingsProvider);
    final mergedAliases = Map<String, String>.from(currentSettings.uidAliases);
    final mergedAliasTimes = Map<String, DateTime>.from(
      currentSettings.uidAliasUpdatedAt,
    );
    var aliasesTaken = 0;
    var aliasesCleared = 0;
    for (final account in bundle.accounts) {
      final uid = account.data.playerId;
      if (failed.contains(uid)) continue;
      final incomingAlias = account.alias?.trim();
      if (!incomingAliasWins(
        localAlias: mergedAliases[uid],
        localUpdatedAt: mergedAliasTimes[uid],
        incomingAlias: incomingAlias,
        incomingUpdatedAt: account.aliasUpdatedAt,
      )) {
        continue;
      }
      if (incomingAlias != null && incomingAlias.isNotEmpty) {
        if (mergedAliases[uid] != incomingAlias) aliasesTaken++;
        mergedAliases[uid] = incomingAlias;
      } else if (mergedAliases.remove(uid) != null) {
        aliasesCleared++;
      }
      if (account.aliasUpdatedAt case final t?) mergedAliasTimes[uid] = t;
    }
    if (aliasesTaken > 0 || aliasesCleared > 0) {
      _log.info('import aliases: taken=$aliasesTaken cleared=$aliasesCleared');
    }

    final localOrder = currentSettings.uidOrder;
    final localSet = localOrder.toSet();
    final appended = bundle.accounts
        .where((a) => !failed.contains(a.data.playerId))
        .map((a) => a.data.playerId)
        .where((uid) => !localSet.contains(uid))
        .toList(growable: false);
    final newOrder = [...localOrder, ...appended];

    final localActive = state.activeUid;
    final desiredActive = bundle.lastActiveUid;
    final newActive = (localActive != null && newByUid.containsKey(localActive))
        ? localActive
        : (desiredActive != null && newByUid.containsKey(desiredActive))
        ? desiredActive
        : (newByUid.isEmpty
              ? null
              : (newOrder.isEmpty ? newByUid.keys.first : newOrder.first));

    await settingsNotifier.applyImportedPreferences(
      aliases: mergedAliases,
      aliasUpdatedAt: mergedAliasTimes,
      uidOrder: newOrder,
      lastActiveUid: newActive,
    );
    if (!ref.mounted) {
      return ImportResult(
        successAccounts: successCount,
        addedRecords: addedRecords,
        duplicateRecords: duplicateRecords,
        failedUids: failed,
      );
    }

    // 首次匯入自動播種資料語言：取 bundle 中 last_updated 最新帳號的語言。
    final seedLang = _latestLanguageOf(bundle.accounts.map((a) => a.data));
    if (seedLang != null) {
      await settingsNotifier.seedDataLanguageIfUnset(seedLang);
      if (!ref.mounted) {
        return ImportResult(
          successAccounts: successCount,
          addedRecords: addedRecords,
          duplicateRecords: duplicateRecords,
          failedUids: failed,
        );
      }
    }

    // 沒有任何帳號換物件就保留原 Map：頁面與「本機資料變動」監聽都不必重跑。
    final byUidChanged =
        newByUid.length != state.byUid.length ||
        newByUid.entries.any((e) => !identical(state.byUid[e.key], e.value));
    state = state.copyWith(
      byUid: byUidChanged ? newByUid : null,
      activeUid: newActive,
      clearActiveUid: newActive == null,
    );

    _log.info(
      'import: success=$successCount '
      'failed=[${failed.map(sanitizeUid).join(",")}] '
      'added=$addedRecords duplicate=$duplicateRecords',
    );
    return ImportResult(
      successAccounts: successCount,
      addedRecords: addedRecords,
      duplicateRecords: duplicateRecords,
      failedUids: failed,
    );
  }

  /// 測試用：暴露 [_runImport] 給單元測試（驗證純 import 邏輯，
  /// 不必 mock 物品圖片 fetcher）。生產勿用。
  @visibleForTesting
  Future<ImportResult> debugImportOnly(AccountsBundle bundle) =>
      _runImport(bundle);

  /// 依 uidOrder 與最後更新時間挑選 fallback 作用中 UID。
  String? _pickFallbackActive(Map<String, BannerStorage> byUid) {
    if (byUid.isEmpty) return null;
    final order = ref.read(settingsProvider).uidOrder;
    return mergeUidOrder(
      knownUids: byUid.keys,
      customOrder: order,
      lastUpdatedOf: (u) => byUid[u]!.lastUpdated,
    ).first;
  }

  /// 刪除指定 UID 的帳號資料並更新設定。
  Future<void> removeUid(String uid) async {
    final storage = ref.read(gachaStorageProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);

    await storage.delete(uid);
    if (!ref.mounted) return;
    await settingsNotifier.removeUidFromSettings(uid);
    if (!ref.mounted) return;

    final newByUid = Map<String, BannerStorage>.from(state.byUid)..remove(uid);
    if (state.activeUid == uid) {
      final next = _pickFallbackActive(newByUid);
      state = next == null
          ? state.copyWith(byUid: newByUid, clearActiveUid: true)
          : state.copyWith(byUid: newByUid, activeUid: next);
      if (!ref.mounted) return;
      await settingsNotifier.setLastActiveUid(next);
    } else {
      state = state.copyWith(byUid: newByUid);
    }
    _log.info('cleared uid=${sanitizeUid(uid)}');
  }

  /// 回傳 [stores] 中 `lastUpdated` 最新者的帳號級語言；空集合回 null。
  String? _latestLanguageOf(Iterable<BannerStorage> stores) {
    BannerStorage? latest;
    for (final s in stores) {
      if (latest == null || s.lastUpdated.isAfter(latest.lastUpdated)) {
        latest = s;
      }
    }
    return latest?.languageCode;
  }

  /// 將所有已知帳號的資料統一成目前設定的資料語言，存檔並刷新 state 與圖片。
  ///
  /// 未設定資料語言時直接回零結果（呼叫端按鈕應已禁用），正在更新或匯入時丟 [StateError]。逐帳號轉換，單一帳號
  /// 轉換失敗（吞例外）回原樣、不中斷其他帳號；最後 best-effort 補抓目標語言的
  /// icon／詳情。
  Future<LangConvertResult> unifyDataLanguage() async {
    final target = ref.read(dataLanguageProvider);
    if (target == null) return const LangConvertResult();
    if (_isUpdating) {
      Logger(
        'gacha.langconvert',
      ).info('unify rejected: another update running');
      throw StateError('another update is running');
    }
    _isUpdating = true;
    _cancelTriggered = false;

    // 立刻設 Preparing：讓 app_shell 的進度 dialog 即時彈出，覆蓋「轉換 + 補圖
    // catalog 抓取」這段在第一個 FetchingItemImages emit 之前的空窗（否則點按鈕後
    // 要等數秒 dialog 才出現）。結尾統一 clearProgress 收尾。
    state = state.copyWith(progress: const Preparing());
    try {
      final storage = ref.read(gachaStorageProvider);
      final converter = ref.read(gachaLanguageConverterProvider);
      var agg = const LangConvertResult();
      final newByUid = Map<String, BannerStorage>.from(state.byUid);
      for (final entry in state.byUid.entries) {
        if (_cancelTriggered) break;
        agg = agg + const LangConvertResult(accounts: 1);
        try {
          final out = await converter.convert(entry.value, target);
          // 沒有任何紀錄需要轉換時不重寫檔案：寫檔的 JSON 編碼在主 isolate 實機量到數十毫秒。
          if (!out.data.sameContentAs(entry.value)) {
            await storage.save(out.data);
            newByUid[entry.key] = out.data;
          }
          agg = agg + out.result;
        } catch (e, st) {
          agg = agg + const LangConvertResult(failedAccounts: 1);
          Logger('gacha.langconvert').warning(
            'unify skip playerId=${sanitizeUid(entry.key)} target=$target',
            e,
            st,
          );
        }
        if (!ref.mounted) return agg;
      }
      if (newByUid.entries.any(
        (e) => !identical(state.byUid[e.key], e.value),
      )) {
        state = state.copyWith(byUid: newByUid);
      }
      if (!ref.mounted) return agg;

      // best-effort 補抓目標語言 icon／詳情；全部失敗（多半是沒有網路）或已取消就不用抓。
      if (!agg.allFailed && !_cancelTriggered) {
        final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
        _activeCancellable = cancellable;
        try {
          await _fetchItemImages(cancellable.client);
        } catch (e, st) {
          Logger(
            'gacha.langconvert',
          ).warning('unify image fetch failed', e, st);
        } finally {
          _activeCancellable = null;
          cancellable.client.close();
        }
      }

      _log.info(
        'unifyDataLanguage target=$target total=${agg.total} '
        'converted=${agg.converted} fromTitle=${agg.fromTitle} '
        'unresolved=${agg.unresolved} accounts=${agg.accounts} '
        'failedAccounts=${agg.failedAccounts}',
      );
      return agg;
    } finally {
      _isUpdating = false;
      _cancelTriggered = false;
      // unify 不是 update，沒有 UpdateCompleted 終止狀態；不清空的話 app_shell 的進度 dialog
      // 會卡在非終止的狀態，結果改由設定頁的 dialog 回報。
      if (ref.mounted) state = state.copyWith(clearProgress: true);
    }
  }

  /// 若已設定資料語言，將 [data] 轉成該語言後回傳；未設定或轉換失敗則回原樣。
  ///
  /// 轉換失敗（如 catalog 補抓網路錯）不可中斷更新／匯入：吞例外、記 warning、
  /// 回傳未轉資料（D11）。
  Future<BannerStorage> _convertAccountToDataLanguage(
    BannerStorage data,
  ) async {
    final target = ref.read(dataLanguageProvider);
    if (target == null) return data;
    try {
      final converter = ref.read(gachaLanguageConverterProvider);
      final out = await converter.convert(data, target);
      return out.data;
    } catch (e, st) {
      Logger('gacha.langconvert').warning(
        'convert failed for playerId=${sanitizeUid(data.playerId)} '
        'target=$target, keeping original data',
        e,
        st,
      );
      return data;
    }
  }

  /// 補齊所有帳號破幕紀錄聯集物品的 icon 與詳情（資料來自 sp.csxylic.com）。
  ///
  /// 流程：
  ///   1. 逐筆收集 `resourceId → 語言 → (名稱, 類型字串)`。
  ///   2. 工作閘：icon 未就緒、kind 未分類、或某個用到的語言沒有詳情 → 需處理；
  ///      全無 → early return（不抓目錄）。
  ///   3. 比對：各語言取 [LangCatalogService.ensure] 的目錄，用 [LangCatalog.match]
  ///      對到網站 `id`；有對不到的語言時呼叫一次 [LangCatalogService.refreshIfStale]
  ///      再比一次。同一 `resourceId` 在不同語言對到不同 `id` 時視為對不到，
  ///      並清掉先前對到的 icon 與詳情。
  ///   4. 寫索引：對到的寫 [mergeIcon]（icon、kind、sourceId）並排入下載；對不到且
  ///      需要 icon 的寫負取。
  ///   5. **取得物品資料階段**：以網站 `id` 去重並行抓詳情頁，解析後只寫入各
  ///      `resourceId` 用到的語言；emit `phase: checking`（total＝去重後的頁數）。
  ///   6. **下載階段**：下載排入的 icon（圖庫大圖走 dialog lazy）；emit
  ///      `phase: downloading`。
  ///
  /// 每筆獨立 try/catch，單筆失敗不終止整段。取消（`_cancelTriggered` 或
  /// `!ref.mounted`）早退。回傳包含三個欄位的 record：`imagesDownloaded`（本次新下載
  /// 成功的 icon 張數）、`itemsRefreshed`（本次寫入詳情的相異物品數）、
  /// `staleItemsPruned`（清理殘留語言的物品數）。
  ///
  /// [forceDetailRefetch]：true 時即使詳情已存在也強制重抓，物品目錄也一併重抓
  /// （網站剛收錄新物品時手動更新就能對到）；重抓失敗時退回已存的目錄。
  /// [pruneStaleLangs]：true 時在抓取前先清除不再被任何紀錄使用的殘留語言詳情。
  Future<({int imagesDownloaded, int itemsRefreshed, int staleItemsPruned})>
  _fetchItemImages(
    http.Client client, {
    bool forceDetailRefetch = false,
    bool pruneStaleLangs = false,
  }) async {
    var downloaded = 0;
    var staleItemsPruned = 0;
    final refreshedIds = <int>{};
    ({int imagesDownloaded, int itemsRefreshed, int staleItemsPruned})
    result() => (
      imagesDownloaded: downloaded,
      itemsRefreshed: refreshedIds.length,
      staleItemsPruned: staleItemsPruned,
    );
    final fetcher = ref.read(itemImageFetcherProvider);
    final indexNotifier = ref.read(itemImageIndexProvider.notifier);
    final cacheDir = ref.read(itemImageCacheDirProvider);
    await indexNotifier.waitForLoad();

    // (1) 逐筆收集 id → 語言 → (名稱, 類型字串)。名稱只由 id 算出，同 id 同名。
    final recordsById = <int, Map<String, ({String name, String type})>>{};
    for (final data in state.byUid.values) {
      for (final list in data.banners.values) {
        for (final r in list) {
          final lang = r.languageCode;
          if (lang.isEmpty) continue;
          recordsById.putIfAbsent(r.resourceId, () => {})[lang] = (
            name: r.name,
            type: r.resourceType,
          );
        }
      }
    }
    if (recordsById.isEmpty) return result();

    // 殘留語言清理：移除 index 中已不再被任何紀錄使用的語言詳情（資料語言轉換後遺留）。
    // 必須在讀 idx0 快照前做，使後續階段看到清理後的 index。recordLangs 空時不清（防呆）。
    if (pruneStaleLangs) {
      final recordLangs = {for (final m in recordsById.values) ...m.keys};
      if (recordLangs.isNotEmpty) {
        staleItemsPruned = await indexNotifier.pruneLanguages(recordLangs);
      }
    }

    // (2) gate：icon 未就緒、kind 未分類、或某個用到的語言沒有詳情 → 需處理。
    final idx0 = ref.read(itemImageIndexProvider);
    bool needsWork(int id) {
      if (forceDetailRefetch) return true;
      final existing = idx0.lookupImage(id);
      if (needsItemImageFetch(
        existing: existing,
        cacheDir: cacheDir,
        resourceId: id,
      )) {
        return true;
      }
      if (existing?.kind == null) return true;
      return recordsById[id]!.keys.any(
        (lang) => !existing!.detailByLang.containsKey(lang),
      );
    }

    final workIds = recordsById.keys.where(needsWork).toSet();
    if (workIds.isEmpty) return result();

    bool isAborted() => !ref.mounted || _cancelTriggered;

    // (3) 比對：各語言目錄 → 網站 id。目錄拿不到的語言，其紀錄一律當作對不到。
    final catalogService = ref.read(langCatalogServiceProvider);
    final catalogs = <String, LangCatalog>{};
    final allLangs = {for (final id in workIds) ...recordsById[id]!.keys};
    for (final lang in allLangs) {
      if (isAborted()) return result();
      try {
        catalogs[lang] = await catalogService.ensure(
          lang,
          forceRefresh: forceDetailRefetch,
        );
      } catch (e, st) {
        _log.warning('item catalog unavailable lang=$lang', e, st);
        if (!forceDetailRefetch) continue;
        // 手動更新時網站連不上：退回已存的目錄。
        try {
          catalogs[lang] = await catalogService.ensure(lang);
        } catch (e, st) {
          _log.warning('item catalog cache unavailable lang=$lang', e, st);
        }
      }
    }
    CatalogMatch? matchIn(String lang, ({String name, String type}) rec) =>
        catalogs[lang]?.match(rec.name, rec.type);
    final missLangs = {
      for (final id in workIds)
        for (final e in recordsById[id]!.entries)
          if (catalogs.containsKey(e.key) && matchIn(e.key, e.value) == null)
            e.key,
    };
    for (final lang in missLangs) {
      if (isAborted()) return result();
      try {
        catalogs[lang] = await catalogService.refreshIfStale(lang);
      } catch (e, st) {
        _log.warning('item catalog refresh failed lang=$lang', e, st);
      }
    }

    final matchById = <int, ({CatalogMatch match, String iconUrl})>{};
    final conflictIds = <int>{};
    for (final id in workIds) {
      ({CatalogMatch match, String iconUrl})? found;
      var conflict = false;
      for (final e in recordsById[id]!.entries) {
        final m = matchIn(e.key, e.value);
        if (m == null) {
          if (catalogs.containsKey(e.key)) {
            _log.info(
              'item unmatched lang=${e.key} name=${e.value.name} '
              'type=${e.value.type} titles=${catalogs[e.key]!.titleIds.length}',
            );
          }
          continue;
        }
        if (found == null) {
          found = (match: m, iconUrl: catalogs[e.key]!.byId[m.id]!.iconUrl);
        } else if (found.match.id != m.id) {
          conflict = true;
        }
      }
      if (conflict) {
        conflictIds.add(id);
        _log.warning(
          'item name maps to different site ids across languages, '
          'skipped id=$id langs=${recordsById[id]!.keys.join(',')}',
        );
      } else if (found != null) {
        matchById[id] = found;
      }
    }
    _log.info(
      'item match langs=${allLangs.join(',')} work=${workIds.length} '
      'matched=${matchById.length} catalogs=${catalogs.length}',
    );

    // (4) 寫索引：對到的寫 icon、kind、sourceId；對不到且需要 icon 的寫負取。
    final toDownload = <(int id, String iconUrl)>[];
    for (final id in workIds) {
      if (isAborted()) return result();
      var existing = ref.read(itemImageIndexProvider).lookupImage(id);
      // 衝突表示先前對到的網站物品不再可信：清掉舊的 icon 與詳情，下面改寫負取。
      if (conflictIds.contains(id) && existing?.sourceId != null) {
        _log.info(
          'item conflict clears earlier match id=$id '
          'sourceId=${existing!.sourceId}',
        );
        await indexNotifier.removeEntry(id);
        existing = null;
      }
      final iconNeeded = needsItemImageFetch(
        existing: existing,
        cacheDir: cacheDir,
        resourceId: id,
      );
      final found = matchById[id];
      if (found != null) {
        if (iconNeeded) {
          await indexNotifier.mergeIcon(
            resourceId: id,
            iconUrl: found.iconUrl,
            kind: found.match.kind,
            sourceId: found.match.id,
            noImage: false,
          );
          if (found.iconUrl.isNotEmpty) toDownload.add((id, found.iconUrl));
        } else if (existing!.kind != found.match.kind ||
            existing.sourceId != found.match.id) {
          await indexNotifier.mergeIcon(
            resourceId: id,
            iconUrl: existing.iconUrl,
            kind: found.match.kind,
            sourceId: found.match.id,
            noImage: existing.noImage,
          );
        }
      } else if (iconNeeded) {
        await indexNotifier.mergeIcon(
          resourceId: id,
          iconUrl: null,
          noImage: true,
        );
      }
    }

    // (5) 取得物品資料階段：以網站 id 去重，每頁只抓一次，寫入各 resourceId 用到的語言。
    final idsBySource = <int, List<int>>{};
    final kindBySource = <int, String>{};
    for (final MapEntry(key: id, value: found) in matchById.entries) {
      final existing = ref.read(itemImageIndexProvider).lookupImage(id);
      final missingDetail = recordsById[id]!.keys.any(
        (lang) => !(existing?.detailByLang.containsKey(lang) ?? false),
      );
      if (!forceDetailRefetch && !missingDetail) continue;
      idsBySource.putIfAbsent(found.match.id, () => []).add(id);
      kindBySource[found.match.id] = found.match.kind;
    }
    var checkedDone = 0;
    await runConcurrent<int>(
      items: idsBySource.keys.toList(),
      concurrency: fetcher.downloadConcurrency,
      shouldAbort: isAborted,
      worker: (sourceId) async {
        final kind = kindBySource[sourceId]!;
        try {
          final html = await fetcher.fetchItemPage(
            sourceId: sourceId,
            kind: kind,
            client: client,
          );
          if (html != null) {
            final details = parseItemPage(html, kind: kind);
            if (details.isEmpty) {
              _log.warning(
                'item page parsed empty sourceId=$sourceId kind=$kind',
              );
            }
            for (final id in idsBySource[sourceId]!) {
              for (final lang in recordsById[id]!.keys) {
                final detail = details[lang];
                if (detail == null) continue;
                await indexNotifier.mergeItemDetail(
                  resourceId: id,
                  lang: lang,
                  detail: detail,
                );
                refreshedIds.add(id);
              }
            }
          }
        } catch (e, st) {
          _log.warning('item page fetch failed sourceId=$sourceId', e, st);
        }
        if (!ref.mounted) return;
        checkedDone++;
        state = state.copyWith(
          progress: FetchingItemImages(
            phase: ItemImagePhase.checking,
            doneCount: checkedDone,
            totalCount: idsBySource.length,
          ),
        );
      },
    );

    // (6) 下載階段：只下載 icon（圖庫大圖走 dialog lazy）。
    if (toDownload.isEmpty || isAborted()) return result();
    var downloadedDone = 0;
    await runConcurrent<(int, String)>(
      items: toDownload,
      concurrency: fetcher.downloadConcurrency,
      shouldAbort: isAborted,
      worker: (item) async {
        final (id, iconUrl) = item;
        try {
          final iconBytes = await fetcher.downloadImage(iconUrl, client);
          if (iconBytes != null) {
            final file = itemIconCacheFile(
              baseDir: cacheDir,
              resourceId: id,
              url: iconUrl,
            );
            await writeImageFileAtomic(file, iconBytes);
            indexNotifier.bumpCacheRevision();
            downloaded++;
          }
        } catch (e, st) {
          _log.warning('item icon download failed id=$id', e, st);
        }
        if (!ref.mounted) return;
        downloadedDone++;
        state = state.copyWith(
          progress: FetchingItemImages(
            phase: ItemImagePhase.downloading,
            doneCount: downloadedDone,
            totalCount: toDownload.length,
          ),
        );
      },
    );
    return result();
  }

  /// 雲端同步合併出新紀錄後的補圖：補抓缺漏的物品圖示與詳情，走與
  /// 「更新物品資料」相同的 progress 呈現，結束顯示物品資料／補圖張數
  /// 摘要（不帶 importSummary，避免顯示成手動匯入的結果文案）。
  ///
  /// 刻意**不**先 emit `Preparing`：合併進來的物品若本機圖示／詳情皆已
  /// 齊全，整段沒有工作可做，不該彈任何視窗——有工作時 `_fetchItemImages`
  /// 會自行 emit 進度（對話框屆時才彈出）；結束時三個計數全零就靜默清掉
  /// progress，不顯示「更新完成」。
  ///
  /// best-effort：補圖失敗僅記 log，仍照常收尾；更新／匯入進行中或
  /// bootstrap 未完成時直接略過，缺圖留待下次「更新」自然補齊。
  Future<void> fetchItemImagesForCloudSync() async {
    final progress = state.progress;
    if (progress != null) {
      // 只是結果視窗還開著（合併可在此時進行）：等視窗關閉（[clearProgress]）再補。
      if ((progress is UpdateCompleted || progress is UpdateFailed) &&
          !_isUpdating &&
          !state.isBootstrapping) {
        _imageFetchPending = true;
        _cloudSyncLog.info('image fetch deferred: result dialog still open');
        return;
      }
    }
    if (state.isBootstrapping || progress != null || _isUpdating) {
      _cloudSyncLog.info(
        'image fetch skipped: progress=${progress?.runtimeType} '
        'updating=$_isUpdating bootstrapping=${state.isBootstrapping}',
      );
      return;
    }
    _imageFetchPending = false;
    _isUpdating = true;
    _cancelTriggered = false;
    final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
    _activeCancellable = cancellable;
    var result = (imagesDownloaded: 0, itemsRefreshed: 0, staleItemsPruned: 0);
    try {
      try {
        result = await _fetchItemImages(cancellable.client);
      } catch (e, st) {
        _cloudSyncLog.warning('image fetch failed (ignored)', e, st);
      }
      if (!ref.mounted) return;
      final didWork =
          result.imagesDownloaded > 0 ||
          result.itemsRefreshed > 0 ||
          result.staleItemsPruned > 0;
      if (didWork) {
        state = state.copyWith(
          progress: UpdateCompleted(
            totalNewRecords: 0,
            failedBanners: const [],
            updatedAt: DateTime.now().toUtc(),
            itemImagesDownloaded: result.imagesDownloaded,
            itemDetailsRefreshed: result.itemsRefreshed,
            staleItemsPruned: result.staleItemsPruned,
          ),
        );
      } else {
        // 沒有實際成果：清掉過程中可能已 emit 的進度，讓對話框自動關閉。
        state = state.copyWith(clearProgress: true);
      }
      _cloudSyncLog.info(
        'image fetch done, items=${result.itemsRefreshed} '
        'images=${result.imagesDownloaded} dialog=${didWork ? 'shown' : 'suppressed'}',
      );
    } finally {
      _activeCancellable?.client.close();
      _activeCancellable = null;
      _cancelTriggered = false;
      _isUpdating = false;
    }
  }

  /// 測試用：略過 banner fetch 直接跑 item image 階段（用既有 state.byUid）。
  @visibleForTesting
  Future<void> debugRunItemImagesOnly({
    bool forceDetailRefetch = false,
    bool pruneStaleLangs = false,
  }) async {
    _cancelTriggered = false;
    final cancellable = ref.read(cancellableHttpClientFactoryProvider)();
    try {
      await _fetchItemImages(
        cancellable.client,
        forceDetailRefetch: forceDetailRefetch,
        pruneStaleLangs: pruneStaleLangs,
      );
    } finally {
      cancellable.client.close();
    }
  }

  /// 測試用：直接塞一筆帳號到 state.byUid（不走 bootstrap/storage）。生產勿用。
  @visibleForTesting
  void debugSeedAccount(BannerStorage data) {
    final next = Map<String, BannerStorage>.from(state.byUid)
      ..[data.playerId] = data;
    state = state.copyWith(byUid: next, activeUid: data.playerId);
  }

  /// 將各種 exception 轉換成對應的 [UpdateError] 子類，供 UI 顯示。
  UpdateError _friendlyError(Object e) => switch (e) {
    _NoRecordsException() => const UpdateErrorNoRecords(),
    GachaApiException(:final code, :final desc) => UpdateErrorGachaFailed(
      code,
      desc,
    ),
    http.ClientException() ||
    TimeoutException() ||
    TlsException() ||
    GachaHttpStatusException() => const UpdateErrorNetwork(),
    _ => const UpdateErrorUnexpected(),
  };

  /// 強制覆寫 progress 狀態，僅供測試使用。
  @visibleForTesting
  void debugSetProgress(UpdateProgress p) {
    state = state.copyWith(progress: p);
  }
}

/// 一個帳號這次更新的累計結果。
class _AccountFetch {
  /// 建立 [_AccountFetch]，[existing] 為更新前的本機資料。
  _AccountFetch(this.existing);

  /// 更新前的本機資料。
  final BannerStorage existing;

  /// 已翻完並合併的卡池（key 為卡池 ID）。
  final merged = <String, List<GachaRecord>>{};

  /// 這次送出過請求的卡池。
  final attempted = <String>{};

  /// 最近一次結果是 token 被拒的卡池。
  final rejected = <String>{};

  /// 有缺口提示的卡池 ID。
  final retentionGaps = <String>{};

  /// 合併後新增的紀錄數。
  int newRecords = 0;

  /// 最後一個卡池失敗的錯誤。
  Object? lastError;

  /// 用到的憑證中 capturedAt 最新的一個（決定存檔的語言與伺服器時差）。
  GachaCredential? latestCred;

  /// 送出過請求、但沒合併成功的卡池。
  Set<String> get failed => attempted.difference(merged.keys.toSet());
}
