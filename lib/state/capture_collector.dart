import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

/// 收集一次擷取期間各卡池的憑證：同卡池以最新為準，只收第一個帳號的。
class CaptureCollector {
  /// 建立 [CaptureCollector]，[neededPools] 決定何時算收齊。
  CaptureCollector(this.neededPools);

  /// 等待畫面列出、到齊即自動結束的卡池；第一個憑證到達後依其帳號重新決定。
  List<String> neededPools;

  /// 本模組的 logger。
  static final _log = Logger('gacha.capture');

  /// 已接受的帳號；第一個憑證到達前為 null。
  String? get roleId => _roleId;

  /// [roleId] 的實際儲存欄位。
  String? _roleId;

  /// 已取得的憑證，key 為卡池 ID；不在 [neededPools] 的卡池也會收。
  Map<String, GachaCredential> get obtained => Map.unmodifiable(_obtained);

  /// [obtained] 的實際儲存欄位。
  final _obtained = <String, GachaCredential>{};

  /// 收下 [cred]，回傳狀態是否改變；其他帳號的憑證忽略。
  bool add(GachaCredential cred) {
    final accepted = _roleId ??= cred.roleId;
    if (cred.roleId != accepted) {
      _log.warning(
        'ignoring token from another role_id=${sanitizeUid(cred.roleId)} '
        'pool_id=${cred.poolId}',
      );
      return false;
    }
    _obtained[cred.poolId] = cred;
    return true;
  }

  /// [neededPools] 是否都已取得。
  bool get isComplete => neededPools.every(_obtained.containsKey);
}
