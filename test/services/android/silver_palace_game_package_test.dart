import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/android/silver_palace_game_package.dart';

void main() {
  test('only silver palace package names are accepted', () {
    for (final ok in [
      silverPalaceGooglePlayPackage,
      '$silverPalacePackagePrefix.samsung',
      '$silverPalacePackagePrefix.store_2',
    ]) {
      expect(isSilverPalacePackage(ok), isTrue, reason: ok);
    }
    for (final bad in [
      'com.elementagames.other',
      'com.elementagames.silverpalaceX',
      "$silverPalacePackagePrefix.x'; rm -rf /",
      '$silverPalacePackagePrefix.x y',
      '$silverPalacePackagePrefix.x;y',
      '$silverPalacePackagePrefix.',
      '$silverPalacePackagePrefix.a/b',
      '',
    ]) {
      expect(isSilverPalacePackage(bad), isFalse, reason: bad);
    }
  });

  test('known versions come first, others sorted, duplicates dropped', () {
    expect(
      sortSilverPalacePackages([
        '$silverPalacePackagePrefix.zz',
        'com.example.other',
        '$silverPalacePackagePrefix.aa',
        silverPalaceGooglePlayPackage,
        '$silverPalacePackagePrefix.aa',
      ]),
      [
        silverPalaceGooglePlayPackage,
        '$silverPalacePackagePrefix.aa',
        '$silverPalacePackagePrefix.zz',
      ],
    );
  });
}
