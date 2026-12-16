import 'dart:io' as io;

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// 包裝一個 [http.Client] 與「強制中斷其底層連線」的能力。
///
/// 用於需要在發出 HTTP request 後立刻取消的場景：
/// production 實作建立 [io.HttpClient] 並用 [IOClient] 包裝，
/// [cancel] 關閉 [IOClient]（底層 `HttpClient.close(force: true)`）強制中斷所有
/// in-flight request，之後的新請求也一律拋 [http.ClientException]。
class CancellableHttpClient {
  /// 建立 [CancellableHttpClient]。
  CancellableHttpClient({required this.client, required this.cancel});

  /// 用於發送請求的 HTTP client。
  final http.Client client;

  /// 取消當前進行中的請求；可重複呼叫安全。
  final void Function() cancel;
}

/// 建立 [CancellableHttpClient] 的 factory 函式類型，供測試注入 fake。
typedef CancellableHttpClientFactory = CancellableHttpClient Function();

/// Production factory：建立可強制中斷的 [CancellableHttpClient]。
CancellableHttpClient createIoCancellableHttpClient() {
  // 只關底層 HttpClient 的話，IOClient 之後的請求會拋 StateError 而不是 ClientException。
  final client = IOClient(io.HttpClient());
  return CancellableHttpClient(client: client, cancel: client.close);
}
