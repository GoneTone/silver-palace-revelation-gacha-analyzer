import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 殘留標記存取的記錄器。
final _log = Logger('capture.system_proxy');

/// 擷取期間系統代理被改成本機代理、尚未確認還原的標記。
class ProxyResidue {
  /// 建立標記。
  const ProxyResidue({required this.port, required this.original});

  /// 本機代理的連接埠。
  final int port;

  /// 擷取前的系統代理值（null 表示原本沒有）。
  final String? original;
}

/// [ProxyResidue] 的 SharedPreferences 存取：App 被殺或手機重開機後，下次啟動靠它還原代理。
abstract final class ProxyResidueStore {
  /// SharedPreferences key。
  static const _key = 'pref.captureProxyResidue';

  /// 讀出標記；沒有或內容壞掉時回 null。
  static Future<ProxyResidue?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return ProxyResidue(
        port: json['port'] as int,
        original: json['original'] as String?,
      );
    } catch (e, st) {
      _log.warning('proxy residue marker is corrupt, ignoring it', e, st);
      return null;
    }
  }

  /// 寫入標記。
  static Future<void> save(ProxyResidue r) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({'port': r.port, 'original': r.original}),
    );
  }

  /// 清除標記。
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
