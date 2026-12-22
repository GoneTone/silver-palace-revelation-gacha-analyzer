import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../services/android/capture/capture_service_platform.dart';
import '../services/android/capture/proxy_residue.dart';
import '../services/android/capture/system_proxy.dart';
import '../services/android/log_access_resolver.dart';
import 'android_teardown.dart';
import 'settings.dart';

/// 啟動時檢查並還原代理殘留的記錄器。
final _log = Logger('app.startup');

/// 啟動時檢查代理殘留的結果。
sealed class ProxyResidueCheck {
  /// 建立結果。
  const ProxyResidueCheck();
}

/// 沒有殘留標記。
final class NoResidue extends ProxyResidueCheck {
  /// 建立結果。
  const NoResidue();
}

/// 有標記，但系統代理已不是本機代理（已還原或被玩家改過）；只清掉標記。
final class ResidueCleared extends ProxyResidueCheck {
  /// 建立結果。
  const ResidueCleared();
}

/// 系統代理仍指向本機代理，已用設定權限還原。
final class ResidueRestored extends ProxyResidueCheck {
  /// 建立結果。
  const ResidueRestored();
}

/// 系統代理仍指向本機代理，且沒有設定權限，需要玩家同意後用 shell 還原。
final class ResidueNeedsShell extends ProxyResidueCheck {
  /// 建立結果。
  const ResidueNeedsShell(this.residue);

  /// 待還原的標記。
  final ProxyResidue residue;
}

/// 檢查上次擷取有沒有留下代理：能用設定權限還原就直接還原，否則回報需要 shell。
Future<ProxyResidueCheck> checkProxyResidue(Ref ref) async {
  ProxyResidue? r;
  try {
    r = await ProxyResidueStore.load();
    if (r == null) return const NoResidue();
    final current = parseProxyValue(
      await CaptureServicePlatform.readGlobalProxy() ?? '',
    );
    if (current != '127.0.0.1:${r.port}') {
      await ProxyResidueStore.clear();
      _log.info('proxy residue found port=${r.port} action=cleared');
      return const ResidueCleared();
    }
    if (await CaptureServicePlatform.writeGlobalProxy(r.original)) {
      final after = parseProxyValue(
        await CaptureServicePlatform.readGlobalProxy() ?? '',
      );
      if (after == r.original) {
        await ProxyResidueStore.clear();
        _log.info('proxy residue found port=${r.port} action=restored');
        return const ResidueRestored();
      }
      // 不記讀回的值：可能是玩家自己設的代理位址。
      _log.warning('proxy residue write did not take effect port=${r.port}');
    }
  } catch (e, st) {
    _log.warning('proxy residue check failed port=${r?.port}', e, st);
    if (r == null) return const NoResidue();
  }
  _log.info('proxy residue found port=${r.port} action=needs-shell');
  return ResidueNeedsShell(r);
}

/// 啟動時的殘留檢查結果。
final proxyResidueCheckProvider = FutureProvider<ProxyResidueCheck>(
  checkProxyResidue,
);

/// 用 shell 還原殘留代理的函式，讓對話框（只有 `WidgetRef`）也能呼叫 [restoreProxyResidueWithShell]。
final proxyResidueRestorerProvider =
    Provider<Future<bool> Function(ProxyResidue)>((ref) {
      // 被擋時請玩家開過無線偵錯，下一次拿到 shell 用完就關回去（同擷取的規則）。
      var forceDisableAfterUse = false;
      return (r) => restoreProxyResidueWithShell(
        ref,
        r,
        forceDisableAfterUse: forceDisableAfterUse,
        onBlocked: (b) {
          if (b.asksWirelessOn) forceDisableAfterUse = true;
        },
        onReady: () => forceDisableAfterUse = false,
      );
    });

/// 用 root 或無線偵錯的 shell 還原 [r]；成功才清標記，被擋住或失敗回 false。
///
/// [forceDisableAfterUse] 為 true 時用完一律關閉無線偵錯；被擋住時呼叫 [onBlocked]，拿到 shell 時呼叫 [onReady]。
Future<bool> restoreProxyResidueWithShell(
  Ref ref,
  ProxyResidue r, {
  bool forceDisableAfterUse = false,
  void Function(LogAccessBlocked blocked)? onBlocked,
  void Function()? onReady,
}) async {
  LogAccessReady? ready;
  try {
    final outcome = await ref
        .read(logAccessResolverProvider)
        .resolve(
          preferred: ref.read(settingsProvider).logAccessMethod,
          forceDisableAfterUse: forceDisableAfterUse,
          requireGame: false,
        );
    if (outcome is! LogAccessReady) {
      _log.warning(
        'proxy residue restore blocked port=${r.port} '
        'asksWirelessOn=${outcome is LogAccessBlocked && outcome.asksWirelessOn}',
      );
      if (outcome is LogAccessBlocked) onBlocked?.call(outcome);
      return false;
    }
    onReady?.call();
    ready = outcome;
    final restored = await SystemProxyController(
      ready.exec,
    ).restoreIfOurs(r.port, r.original);
    if (restored) {
      await ProxyResidueStore.clear();
      _log.info('proxy residue restored with shell port=${r.port}');
    }
    return restored;
  } catch (e, st) {
    _log.warning('proxy residue restore failed port=${r.port}', e, st);
    return false;
  } finally {
    if (ready != null) {
      // release 可能卡在斷線的無線偵錯上：對話框只等 releaseBounded 的上限，沒做完的照樣排在背景收尾裡，
      // 下一次擷取與設定頁會先等它，晚到的 release 才不會關掉它們剛拿到的 shell。
      final releasing = ready.release();
      ref
          .read(androidTeardownQueueProvider)
          .add(releasing, 'proxy residue shell release');
      await releaseBounded(
        LogAccessReady(
          exec: ready.exec,
          method: ready.method,
          release: () => releasing,
        ),
      );
    }
  }
}
