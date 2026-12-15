import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/gacha_fetcher.dart';

import '../helpers/fake_gacha_fetcher.dart';

void main() {
  test('fetchPool is not implemented until phase 5', () {
    expect(
      GachaFetcher().fetchPool(
        cred: testCredential(),
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
      throwsUnimplementedError,
    );
  });
}
