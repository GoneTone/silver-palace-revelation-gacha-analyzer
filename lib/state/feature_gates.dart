import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Android 讀取紀錄的方式（自我 ADB）；子專案 C 打開。
final androidLogAccessEnabledProvider = Provider<bool>((ref) => false);
