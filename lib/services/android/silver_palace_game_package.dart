/// 白銀之城各版本共用的套件名稱開頭。
const silverPalacePackagePrefix = 'com.elementagames.silverpalace';

/// Google Play 版的套件名稱。
const silverPalaceGooglePlayPackage = '$silverPalacePackagePrefix.google';

/// 已知版本，manifest 的 `<queries>` 也逐一宣告；排序時排在前面。
const knownSilverPalacePackages = [silverPalaceGooglePlayPackage];

/// 套件名稱會組進 shell 指令，只接受開頭相符且只有英數、底線、點的名稱。
final _silverPalacePackagePattern = RegExp(
  r'^com\.elementagames\.silverpalace(\.[A-Za-z0-9_]+)*$',
);

/// [package] 是否為白銀之城的套件名稱。
bool isSilverPalacePackage(String package) =>
    _silverPalacePackagePattern.hasMatch(package);

/// 只留白銀之城套件並去重，已知版本依 [knownSilverPalacePackages] 順序排前面，其餘依字母排。
List<String> sortSilverPalacePackages(Iterable<String> packages) {
  int rank(String p) {
    final i = knownSilverPalacePackages.indexOf(p);
    return i < 0 ? knownSilverPalacePackages.length : i;
  }

  return packages.where(isSilverPalacePackage).toSet().toList()..sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    return byRank != 0 ? byRank : a.compareTo(b);
  });
}
