import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/accounts_bundle.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/accounts_import.dart';

void main() {
  test('parses a minimal valid bundle', () {
    const text = '''
{
  "schema_version": 2,
  "app": "silver_palace_revelation_gacha_analyzer",
  "exported_at": "2026-05-12T08:30:00.000Z",
  "app_version": "1.0.0",
  "last_active_uid": null,
  "accounts": []
}
''';
    final bundle = importAccounts(text);
    expect(bundle.schemaVersion, 2);
    expect(bundle.accounts, isEmpty);
  });

  test('not JSON → FormatException("Invalid JSON")', () {
    expect(
      () => importAccounts('definitely not json'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Invalid JSON'),
        ),
      ),
    );
  });

  test('top-level array → FormatException', () {
    expect(
      () => importAccounts('[]'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('object'),
        ),
      ),
    );
  });

  test('schema_version older than current is accepted', () {
    const text =
        '{"schema_version": 1, "app": "silver_palace_revelation_gacha_analyzer", '
        '"accounts": []}';
    final bundle = importAccounts(text);
    expect(bundle.accounts, isEmpty);
  });

  test(
    'schema_version newer than current → UnsupportedSchemaVersionException',
    () {
      const text =
          '{"schema_version": 3, "app": "silver_palace_revelation_gacha_analyzer", '
          '"accounts": []}';
      expect(
        () => importAccounts(text),
        throwsA(isA<UnsupportedSchemaVersionException>()),
      );
    },
  );

  test('bundle with matching app identifier is imported', () {
    const text = '''
{
  "schema_version": 2,
  "app": "silver_palace_revelation_gacha_analyzer",
  "exported_at": "2026-05-12T08:30:00.000Z",
  "app_version": "1.0.0",
  "last_active_uid": null,
  "accounts": [
    {
      "player_id": "100000001",
      "language_code": "zh-Hant",
      "last_updated": "2026-05-12T08:30:00.000Z",
      "banners": {"1": []}
    }
  ]
}
''';
    final bundle = importAccounts(text);
    expect(bundle.accounts.single.data.playerId, '100000001');
  });

  test('bundle with foreign app identifier → ForeignBundleException', () {
    const text = '''
{
  "schema_version": 2,
  "app": "genshin_impact_wish_gacha_analyzer",
  "accounts": []
}
''';
    expect(() => importAccounts(text), throwsA(isA<ForeignBundleException>()));
  });

  test('Wuthering Waves bundle → ForeignBundleException', () {
    const text = '''
{
  "schema_version": 2,
  "app": "wuthering_waves_convene_gacha_analyzer",
  "accounts": []
}
''';
    expect(() => importAccounts(text), throwsA(isA<ForeignBundleException>()));
  });

  test(
    'legacy bundle without app (old Wuthering Waves) → ForeignBundleException',
    () {
      // 本軟體匯出的檔一定帶 app；沒有 app 的舊格式只會來自鳴潮舊版。
      const text = '''
{
  "schema_version": 2,
  "exported_at": "2026-05-12T08:30:00.000Z",
  "app_version": "1.0.0",
  "last_active_uid": null,
  "accounts": [
    {
      "player_id": "100000001",
      "language_code": "zh-Hant",
      "last_updated": "2026-05-12T08:30:00.000Z",
      "banners": {"1": [], "2": []}
    }
  ]
}
''';
      expect(
        () => importAccounts(text),
        throwsA(isA<ForeignBundleException>()),
      );
    },
  );

  test('duplicate playerId 的 log 不含完整 playerId', () {
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(sub.cancel);
    const account = '''
{
      "player_id": "800000001",
      "language_code": "zh-Hant",
      "last_updated": "2026-05-12T08:30:00.000Z",
      "banners": {"1": []}
    }''';
    const text =
        '''
{
  "schema_version": 2,
  "app": "silver_palace_revelation_gacha_analyzer",
  "exported_at": "2026-05-12T08:30:00.000Z",
  "app_version": "1.0.0",
  "last_active_uid": null,
  "accounts": [$account, $account]
}
''';

    expect(() => importAccounts(text), throwsA(isA<FormatException>()));

    final warning = records.singleWhere((r) => r.level == Level.WARNING);
    expect(warning.message, contains('Duplicate playerId'));
    expect(warning.message, isNot(contains('800000001')));
  });
}
