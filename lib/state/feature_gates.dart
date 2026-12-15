import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 物品圖示、詳情與資料語言；子專案 D 改接 sp.csxylic.com 後打開。
final itemDataEnabledProvider = Provider<bool>((ref) => false);

/// Android 讀取紀錄的方式（自我 ADB）；子專案 C 打開。
final androidLogAccessEnabledProvider = Provider<bool>((ref) => false);
