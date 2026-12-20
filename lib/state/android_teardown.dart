import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

/// Android 背景收尾的記錄器。
final _log = Logger('capture.android');

/// 還在背景做的 Android 收尾（停擷取、release shell）串成的一列：後一段接在前一段後面。
///
/// root shell 與無線偵錯是共用的：下一次等待若搶先開始，晚到的 release 會關掉它剛拿到的 `su` 或剛打開的無線偵錯，
/// 所以下一次擷取與設定頁的設定、解除配對都先等 [pending] 做完。
class AndroidTeardownQueue {
  /// 還沒做完的收尾鏈；全部做完時為 null。
  Future<void>? _tail;

  /// 還沒做完的收尾；沒有時為 null。
  Future<void>? get pending => _tail;

  /// 把 [teardown] 接到尾端（不取代還沒做完的前一段）；錯誤只記 warning（[what] 說明是哪一段），不讓下一次更新失敗。
  void add(Future<void> teardown, String what) {
    final chained = Future.wait<void>([
      ?_tail,
      teardown.catchError(
        (Object e, StackTrace st) => _log.warning('$what failed', e, st),
      ),
    ]);
    _tail = chained;
    unawaited(
      chained.then((_) {
        if (identical(_tail, chained)) _tail = null;
      }),
    );
  }
}

/// 整個 App 共用的 [AndroidTeardownQueue]：擷取的收尾與啟動時殘留代理還原的 release 都排在這裡。
final androidTeardownQueueProvider = Provider<AndroidTeardownQueue>(
  (ref) => AndroidTeardownQueue(),
);
