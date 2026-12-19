import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

/// Kotlin 擷取前景服務（`CaptureService`）的 Dart 包裝，擷取期間讓 App 在背景也能維持網路。
///
/// 方法遇到平台錯誤或沒有 plugin 時記 warning，不往外丟；`start` 失敗回 false。
///
/// 同時只能有一個實例：建構子會接管全域 channel 的回呼，後建的實例會蓋掉先前的。
class CaptureServicePlatform {
  /// 建立包裝並接上 Kotlin 端的回呼。
  CaptureServicePlatform() {
    _channel.setMethodCallHandler(_onCall);
  }

  /// 與 Kotlin 端約定的 channel 名稱。
  static const channelName = 'tw.reh.silverpalace.gacha/capture';

  /// 平台 channel。
  static const _channel = MethodChannel(channelName);

  /// 本包裝的 logger。
  static final _log = Logger('capture.android');

  /// 玩家按下通知上的「取消」時呼叫。
  void Function()? onCancelRequested;

  /// 服務被系統或玩家停止時呼叫（Dart 自己呼叫 [stop] 不算）。
  void Function()? onServiceStopped;

  /// 處理 Kotlin 端呼叫 Dart 的事件。
  Future<Object?> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'cancelRequested':
        onCancelRequested?.call();
      case 'serviceStopped':
        onServiceStopped?.call();
    }
    return null;
  }

  /// [_invoke] 失敗時的回傳值，與 Kotlin 端回傳的 null 區分。
  static const _failed = Object();

  /// 呼叫 [method] 並回傳 Kotlin 端的回傳值；失敗時記 warning 並回 [_failed]。
  Future<Object?> _invoke(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on PlatformException catch (e, st) {
      _log.warning('$method failed code=${e.code}', e, st);
    } on MissingPluginException catch (e, st) {
      _log.warning('$method unavailable: no platform implementation', e, st);
    }
    return _failed;
  }

  /// 呼叫 [method]，失敗時記 warning 並回 false。
  Future<bool> _call(String method, [Object? args]) async =>
      !identical(await _invoke(method, args), _failed);

  /// 啟動前景服務；[originalProxy] 是擷取前系統的代理設定（null 表示原本沒有），服務被殺時用來保底還原。
  Future<bool> start({
    required String notificationChannelName,
    required String title,
    required String text,
    required String cancelLabel,
    required int proxyPort,
    required String? originalProxy,
  }) => _call('start', {
    'notificationChannelName': notificationChannelName,
    'title': title,
    'text': text,
    'cancelLabel': cancelLabel,
    'proxyPort': proxyPort,
    'originalProxy': originalProxy,
  });

  /// 更新通知的標題與內容；[showCancel] 為 false 時拿掉取消按鈕（已經不能取消時）。
  Future<void> update({
    required String title,
    required String text,
    bool showCancel = true,
  }) =>
      _call('update', {'title': title, 'text': text, 'showCancel': showCancel});

  /// 在遊戲上方顯示提示（優先用懸浮視窗，不行就退回 Toast），[vibrate] 為 true 時再短震動一下；
  /// [spinner] 為 true 時是有轉圈的「讀取中」提示；[last] 為 true 表示兌換後確定已取得全部卡池，提示停留較久。
  /// 新的提示會取代還在顯示的上一則。
  ///
  /// 回傳原生端走的路徑：`overlay` 或 `toast:<原因>`；平台失敗時回 `toast:error`。
  Future<String> announce(
    String text, {
    bool vibrate = true,
    bool spinner = false,
    bool last = false,
  }) async {
    final route = await _invoke('announce', {
      'text': text,
      'vibrate': vibrate,
      'spinner': spinner,
      'last': last,
    });
    return route is String ? route : 'toast:error';
  }

  /// 讀取系統的全域代理原始值（`Settings.Global.HTTP_PROXY`），不需權限；沒設定時為 null。
  ///
  /// 與前景服務無關所以是靜態方法，不會接管 channel 回呼；平台錯誤照常丟出，由呼叫端決定怎麼處理。
  static Future<String?> readGlobalProxy() =>
      _channel.invokeMethod<String>('readGlobalProxy');

  /// 用 `WRITE_SECURE_SETTINGS` 把全域代理寫成 [value]（null 表示清除）；沒有權限或失敗回 false。
  static Future<bool> writeGlobalProxy(String? value) async {
    try {
      return await _channel.invokeMethod<bool>('writeGlobalProxy', {
            'value': value,
          }) ??
          false;
    } on PlatformException catch (e, st) {
      _log.warning('writeGlobalProxy failed code=${e.code}', e, st);
    } on MissingPluginException catch (e, st) {
      _log.warning(
        'writeGlobalProxy unavailable: no platform implementation',
        e,
        st,
      );
    }
    return false;
  }

  /// 取得本 App 的 APK 路徑（`applicationInfo.sourceDir`），常駐讀取程式以它當 CLASSPATH 啟動；失敗回 null。
  static Future<String?> apkPath() async {
    try {
      return await _channel.invokeMethod<String>('apkPath');
    } on PlatformException catch (e, st) {
      _log.warning('apk path failed', e, st);
    } on MissingPluginException catch (e, st) {
      _log.warning('apk path failed: no platform implementation', e, st);
    }
    return null;
  }

  /// 停止前景服務（不會觸發 [onServiceStopped]）；[keepNotification] 為 true 時把最後的通知留著
  ///（改成可滑掉、沒有取消按鈕，點了開啟本 App），App 回到前景或下次擷取時才收掉。
  Future<void> stop({bool keepNotification = false}) =>
      _call('stop', {'keepNotification': keepNotification});
}
