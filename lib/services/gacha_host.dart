/// 抽卡網域的後綴，與 Rust `rust/src/mitm.rs` 的 `GACHA_HOST_SUFFIX` 相同。
const _gachaHostSuffix = '-gacha.silverpalacegame.com';

/// 破幕紀錄入口的路徑。
const _gachaRedirectPath = '/gacha/redirect';

/// 判斷 [host] 是否為抽卡網域（`*-gacha.silverpalacegame.com`，不分大小寫，前綴非空且不含 `.`）。
bool isGachaHost(String host) {
  final h = host.toLowerCase();
  if (!h.endsWith(_gachaHostSuffix)) return false;
  final prefix = h.substring(0, h.length - _gachaHostSuffix.length);
  return prefix.isNotEmpty && !prefix.contains('.');
}

/// 判斷 [uri] 是否為破幕紀錄入口：https、抽卡網域，且路徑剛好是 `/gacha/redirect`。
bool isGachaRedirectUri(Uri uri) =>
    uri.scheme == 'https' &&
    isGachaHost(uri.host) &&
    uri.path == _gachaRedirectPath;
