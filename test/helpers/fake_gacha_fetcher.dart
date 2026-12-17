import 'package:http/http.dart' as http;
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_credential.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';

/// 測試用抓取器：不打網路，每次 [fetchPool] 先記下卡池再交給 [onFetch]。
class FakeGachaFetcher extends GachaFetcher {
  /// 建立 [FakeGachaFetcher]，[onFetch] 決定每個卡池的結果。
  FakeGachaFetcher(this.onFetch) : super(rateLimit: Duration.zero);

  /// 依憑證回傳該卡池的結果或丟例外。
  final Future<FetchedPoolResult> Function(GachaCredential cred) onFetch;

  /// 依呼叫順序記下被抓的卡池 ID。
  final List<String> fetchedPools = [];

  /// 每個卡池最近一次收到的 `stopBefore`。
  final Map<String, DateTime?> stopBeforeByPool = {};

  /// 每個卡池開始時回報給 `onPage` 的（頁碼, 之前各頁的新紀錄數）。
  (int, int) pageReport = (1, 0);

  @override
  Future<FetchedPoolResult> fetchPool({
    required GachaCredential cred,
    required http.Client client,
    DateTime? stopBefore,
    void Function(int page, int fetched)? onPage,
  }) {
    fetchedPools.add(cred.poolId);
    stopBeforeByPool[cred.poolId] = stopBefore;
    onPage?.call(pageReport.$1, pageReport.$2);
    return onFetch(cred);
  }
}

/// 測試用單池憑證；UID 為假值。
GachaCredential testCredential({
  String poolId = '2001',
  String roleId = '123456789',
  String lang = 'c_zhtw',
}) => GachaCredential(
  poolId: poolId,
  roleId: roleId,
  region: 'asia',
  worldId: '976',
  lang: lang,
  timeOffset: const Duration(hours: 8),
  origin: 'https://pd-release-asia-gacha.silverpalacegame.com',
  listPath: '/server/index.php/gacha/get_list',
  accessToken: 'tok',
  capturedAt: DateTime.utc(2026, 12, 15),
);
