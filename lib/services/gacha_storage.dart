import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logging/logging.dart';

import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

/// 負責破幕紀錄與各卡池 token 的本地 JSON 讀寫。
///
/// 檔名規則改用顯式副檔名（spec D3）：記錄檔 `<playerId>.records.json`、憑證檔
/// `<playerId>.cred.json`，playerId 一律當不透明字串（不靠數字 regex 篩選）。
class GachaStorage {
  /// 建立 [GachaStorage]，需指定資料根目錄 [baseDir]。
  GachaStorage(this.baseDir);

  /// Logger 實例（gacha 儲存）。
  static final _log = Logger('gacha.storage');

  /// 記錄檔副檔名。
  static const _recordsSuffix = '.records.json';

  /// 憑證檔副檔名。
  static const _credSuffix = '.cred.json';

  /// `<applicationSupportDirectory>/gacha_data/`，main.dart 創建後傳入。
  final Directory baseDir;

  /// 回傳 [playerId] 對應的記錄檔路徑（雲端同步匯出會在背景 isolate 直接讀它）。
  File recordsFile(String playerId) =>
      File('${baseDir.path}/$playerId$_recordsSuffix');

  /// 回傳 [playerId] 對應的憑證檔路徑。
  File _credFile(String playerId) =>
      File('${baseDir.path}/$playerId$_credSuffix');

  /// 讀取 [playerId] 的破幕紀錄；不存在回 null。
  ///
  /// 不相容檔辨識：本 schema 每筆 record 必含 `level`（整數），鳴潮格式等不相容的
  /// 殘留檔則無。因此本 `load` 以「`GachaRecord.fromStorageJson` 解析時缺 `level`
  /// 而拋例外」作為偵測依據——不另在 `BannerStorage.toJson` 加版本欄位。遇此情形
  /// 時跳過該檔並 log warning、回 null，**不可 rethrow**（否則殘留舊檔會讓整個 App
  /// 開不起來）。
  Future<BannerStorage?> load(String playerId) async {
    final f = recordsFile(playerId);
    if (!await f.exists()) return null;
    try {
      return await _readRecordsFileInBackground(f.path);
    } catch (e, st) {
      _log.warning(
        'skip unparseable records file (legacy/incompatible schema) for '
        'playerId=${sanitizeUid(playerId)}',
        e,
        st,
      );
      return null;
    }
  }

  /// 將 [data] 寫回磁碟。
  Future<void> save(BannerStorage data) async {
    try {
      await _atomicWrite(
        recordsFile(data.playerId),
        await _encodeInBackground(data),
        data.playerId,
      );
      final total = data.banners.values.fold<int>(0, (a, b) => a + b.length);
      _log.fine('saved playerId=${sanitizeUid(data.playerId)} records=$total');
    } catch (e, st) {
      _log.severe(
        'save failed for playerId=${sanitizeUid(data.playerId)}',
        e,
        st,
      );
      rethrow;
    }
  }

  /// 回傳 [baseDir] 中所有已有記錄檔的 playerId 列表。
  ///
  /// 以 `.records.json` 副檔名辨識（spec D3），metadata（如 item_image 索引）與
  /// 憑證檔因副檔名不同而自然排除，不需數字 regex。
  Future<List<String>> listKnownUids() async {
    if (!await baseDir.exists()) return const [];
    final entries = await baseDir.list().toList();
    return entries
        .whereType<File>()
        .map((e) => e.uri.pathSegments.last)
        .where((name) => name.endsWith(_recordsSuffix))
        .map((name) => name.substring(0, name.length - _recordsSuffix.length))
        .toList();
  }

  /// 讀取 [playerId] 已存的各卡池憑證（key 為卡池 ID）；沒有檔案或整份損毀時回空 map。
  ///
  /// 損毀的檔案不刪，下次擷取會整份覆寫；不合法或 `role_id` 不是 [playerId] 的單筆略過。
  Future<Map<String, GachaCredential>> loadPoolCredentials(
    String playerId,
  ) async {
    final f = _credFile(playerId);
    if (!await f.exists()) return {};
    final Map<String, dynamic> raw;
    try {
      raw = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (e, st) {
      _log.warning(
        'ignoring unreadable credential file for '
        'playerId=${sanitizeUid(playerId)}',
        e,
        st,
      );
      return {};
    }
    final creds = <String, GachaCredential>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      final cred = value is Map<String, dynamic>
          ? GachaCredential.fromJson(value)
          : null;
      if (cred == null || cred.poolId != entry.key) {
        _log.warning(
          'skipping invalid credential entry pool_id=${entry.key} '
          'playerId=${sanitizeUid(playerId)}',
        );
        continue;
      }
      if (cred.roleId != playerId) {
        _log.warning(
          'skipping credential entry of another account pool_id=${entry.key} '
          'playerId=${sanitizeUid(playerId)} '
          'role_id=${sanitizeUid(cred.roleId)}',
        );
        continue;
      }
      creds[entry.key] = cred;
    }
    return creds;
  }

  /// 把 [creds] 依卡池覆寫進 [playerId] 的憑證檔，其他卡池保留。
  Future<void> putPoolCredentials(
    String playerId,
    Map<String, GachaCredential> creds,
  ) async {
    final merged = {...await loadPoolCredentials(playerId), ...creds};
    await _atomicWrite(
      _credFile(playerId),
      jsonEncode({for (final e in merged.entries) e.key: e.value.toJson()}),
      playerId,
    );
    _log.fine(
      'saved pool credentials playerId=${sanitizeUid(playerId)} '
      'pools=${creds.keys.join(',')}',
    );
  }

  /// 刪除 [playerId] 的憑證檔（若存在）。
  Future<void> deleteCapturedCredential(String playerId) async {
    final f = _credFile(playerId);
    if (await f.exists()) {
      await f.delete();
      _log.fine(
        'deleted captured credential for playerId=${sanitizeUid(playerId)}',
      );
    }
  }

  /// 刪除 [playerId] 的所有本地資料（記錄檔 + 憑證檔）。
  Future<void> delete(String playerId) async {
    final f = recordsFile(playerId);
    if (await f.exists()) await retryWhileHeld(f.delete, playerId);
    await deleteCapturedCredential(playerId);
    _log.info('delete playerId=${sanitizeUid(playerId)}');
  }

  /// 清除 [baseDir] 內所有 `.json` 檔案。
  Future<void> clearAll() async {
    if (!await baseDir.exists()) return;
    final entries = await baseDir.list().toList();
    for (final e in entries) {
      if (e is File && e.path.endsWith('.json')) {
        await retryWhileHeld(
          e.delete,
          e.uri.pathSegments.last.split('.').first,
        );
      }
    }
    _log.info('clear all gacha data');
  }

  /// 先寫入 `.tmp` 再 rename，確保寫入的原子性。
  Future<void> _atomicWrite(
    File target,
    String content,
    String playerId,
  ) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(content);
    await retryWhileHeld(
      () => tmp.rename(target.path), // atomic on same volume
      playerId,
    );
  }
}

/// [retryWhileHeld] 的最多嘗試次數（等待 20、40、80、160 ms，合計約 300 ms）。
const _maxAttempts = 5;

/// 執行 [op]；Windows 上背景 isolate 讀檔會暫時占住檔案，遇 [PathAccessException] 時短暫退避重試。
///
/// 抽成 top-level 讓重試邏輯不需真的 Windows 檔案鎖就能測。
@visibleForTesting
Future<void> retryWhileHeld(
  Future<Object?> Function() op,
  String playerId,
) async {
  // Dart 開檔不帶 FILE_SHARE_DELETE，讀檔期間 rename／delete 會被擋；讀檔只持續毫秒級，不需要鎖。
  var delay = const Duration(milliseconds: 20);
  for (var attempt = 1; ; attempt++) {
    try {
      await op();
      if (attempt > 1) {
        GachaStorage._log.info(
          'file op succeeded after retry playerId=${sanitizeUid(playerId)} '
          'retries=${attempt - 1}',
        );
      }
      return;
    } on PathAccessException {
      if (attempt == _maxAttempts) rethrow;
      await Future<void>.delayed(delay);
      delay *= 2;
    }
  }
}

/// 在背景 isolate 把 [data] 編成 JSON：大帳號的 jsonEncode 在主 isolate 實機量到數十毫秒。
///
/// 送過去的物件複製仍在主 isolate，但比整份編碼便宜得多；寫成 top-level 讓閉包只抓參數。
Future<String> _encodeInBackground(BannerStorage data) =>
    Isolate.run(() => jsonEncode(data.toJson()));

/// 在背景 isolate 讀取並解析 [path] 的記錄檔；寫成 top-level 讓閉包只抓參數。
Future<BannerStorage> _readRecordsFileInBackground(String path) =>
    Isolate.run(() => readRecordsFileSync(path));

/// 同步讀取並解析 [path] 的記錄檔；只在背景 isolate 呼叫（匯出與 [GachaStorage.load] 共用）。
BannerStorage readRecordsFileSync(String path) => BannerStorage.fromJson(
  jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
);
