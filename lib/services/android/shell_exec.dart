import 'dart:convert';
import 'dart:typed_data';

/// 在手機上執行一條 shell 指令並回傳 stdout 位元組（root 與無線偵錯共用）。
typedef ShellExec = Future<Uint8List> Function(String command);

/// 把 shell 輸出解成文字，遇到壞位元組不丟例外。
String shellText(Uint8List bytes) => utf8.decode(bytes, allowMalformed: true);
