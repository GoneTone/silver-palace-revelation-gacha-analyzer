import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:silver_palace_revelation_gacha_analyzer/services/cancellable_http_client.dart';

void main() {
  // 取消常發生在頁與頁之間的等待；之後的請求要丟 ClientException 才會被當成取消，不能是 StateError。
  test('requests after cancel throw ClientException', () async {
    final cancellable = createIoCancellableHttpClient();
    cancellable.cancel();

    await expectLater(
      cancellable.client.get(Uri.parse('http://127.0.0.1:9/')),
      throwsA(isA<http.ClientException>()),
    );
  });
}
