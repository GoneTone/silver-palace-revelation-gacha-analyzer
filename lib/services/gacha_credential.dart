import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/data/gacha_types.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

/// 破幕紀錄頁 `lang` 參數對應的資料語言碼。
const _languageCodes = {
  'c_zhtw': 'zh-Hant',
  'c_zh': 'zh-Hans',
  'c_en': 'en',
  'c_ja': 'ja',
  'c_ko': 'ko',
  'c_id': 'id',
  'c_th': 'th',
  'c_de': 'de',
  'c_fr': 'fr',
  'c_es': 'es',
  'c_pt': 'pt',
  'c_ru': 'ru',
};

/// 入口頁 HTML 裡的單池 token。
final _accessTokenPattern = RegExp(
  r'window\.GACHA_ACCESS_TOKEN\s*=\s*"([^"]*)"',
);

/// 入口頁 HTML 裡的紀錄 API 路徑。
final _listUrlPattern = RegExp(r'window\.GACHA_LIST_URL\s*=\s*"([^"]*)"');

/// 擷取記錄用的 logger。
final _log = Logger('gacha.capture');

/// 把破幕紀錄頁的 `lang`（如 `c_zhtw`）轉成資料語言碼；不在對照表內的退回 `en`。
String languageCodeForGachaLang(String lang) {
  final code = _languageCodes[lang];
  if (code == null) {
    _log.warning('unknown gacha lang=$lang, falling back to en');
    return 'en';
  }
  return code;
}

/// 從單一卡池破幕紀錄入口頁取得的憑證：token 只對 [poolId] 有效。
class GachaCredential {
  /// 建立 [GachaCredential]。
  const GachaCredential({
    required this.poolId,
    required this.roleId,
    required this.region,
    required this.worldId,
    required this.lang,
    required this.timeOffset,
    required this.origin,
    required this.listPath,
    required this.accessToken,
    required this.capturedAt,
  });

  /// 卡池 ID（`gachaTypes` 的 key）。
  final String poolId;

  /// 遊戲角色 ID，即玩家 UID。
  final String roleId;

  /// 伺服器區域（如 `asia`），只用於 log；缺少時為空字串。
  final String region;

  /// 世界 ID，只用於 log；缺少時為空字串。
  final String worldId;

  /// 紀錄頁語言參數（如 `c_zhtw`）。
  final String lang;

  /// 伺服器時區相對 UTC 的偏移。
  final Duration timeOffset;

  /// 入口頁的 origin（scheme＋host，不含預設埠），紀錄 API 一律送回這裡。
  final String origin;

  /// 紀錄 API 的路徑（以 `/` 開頭、同 origin）。
  final String listPath;

  /// 單池存取 token。
  final String accessToken;

  /// 擷取到的時間。
  final DateTime capturedAt;

  /// 存檔身分，等同 [roleId]。
  String get playerId => roleId;

  /// 資料語言碼（如 `zh-Hant`）。
  String get languageCode => languageCodeForGachaLang(lang);

  /// 轉成憑證檔的 JSON。
  Map<String, Object> toJson() => {
    'pool_id': poolId,
    'role_id': roleId,
    'region': region,
    'world_id': worldId,
    'lang': lang,
    'time_offset_seconds': timeOffset.inSeconds,
    'origin': origin,
    'list_path': listPath,
    'access_token': accessToken,
    'captured_at': capturedAt.toUtc().toIso8601String(),
  };

  /// 從憑證檔的 JSON 還原；缺欄位、型別不對或卡池不在 [gachaTypes] 時回 null。
  static GachaCredential? fromJson(Map<String, dynamic> json) {
    try {
      final poolId = json['pool_id'] as String;
      if (!gachaTypes.any((t) => t.key == poolId)) return null;
      return GachaCredential(
        poolId: poolId,
        roleId: json['role_id'] as String,
        region: json['region'] as String,
        worldId: json['world_id'] as String,
        lang: json['lang'] as String,
        timeOffset: Duration(seconds: json['time_offset_seconds'] as int),
        origin: json['origin'] as String,
        listPath: json['list_path'] as String,
        accessToken: json['access_token'] as String,
        capturedAt: DateTime.parse(json['captured_at'] as String).toUtc(),
      );
    } on Object {
      return null;
    }
  }

  /// 從入口頁網址與 HTML 解析憑證；缺必要欄位、token 為空或 API 路徑離開原網域時回 null。
  static GachaCredential? fromRedirect({
    required String url,
    required String html,
    required DateTime capturedAt,
  }) {
    final uri = Uri.parse(url);
    final q = uri.queryParameters;
    final poolId = q['pool_id'];

    /// 記下未採用的原因後回 null。
    GachaCredential? ignore(String reason) {
      _log.warning('redirect ignored: $reason pool_id=${poolId ?? '-'}');
      return null;
    }

    if (poolId == null || !gachaTypes.any((t) => t.key == poolId)) {
      return ignore('unknown pool_id');
    }
    final roleId = q['role_id'] ?? '';
    if (roleId.isEmpty) return ignore('missing role_id');
    final lang = q['lang'] ?? '';
    if (lang.isEmpty) return ignore('missing lang');
    final offsetSeconds = int.tryParse(q['timeoffset'] ?? '');
    if (offsetSeconds == null) return ignore('missing timeoffset');
    final token = _accessTokenPattern.firstMatch(html)?.group(1) ?? '';
    if (token.isEmpty) return ignore('empty access token');
    final listPath = _listUrlPattern.firstMatch(html)?.group(1) ?? '';
    if (listPath.isEmpty) return ignore('missing list url');
    if (!listPath.startsWith('/') || listPath.startsWith('//')) {
      return ignore('list url leaves origin');
    }

    final cred = GachaCredential(
      poolId: poolId,
      roleId: roleId,
      region: q['region'] ?? '',
      worldId: q['world_id'] ?? '',
      lang: lang,
      timeOffset: Duration(seconds: offsetSeconds),
      origin: uri.origin,
      listPath: listPath,
      accessToken: token,
      capturedAt: capturedAt,
    );
    _log.info(
      'token captured pool_id=$poolId role_id=${sanitizeUid(roleId)} '
      'region=${cred.region} world_id=${cred.worldId} lang=$lang',
    );
    return cred;
  }
}
