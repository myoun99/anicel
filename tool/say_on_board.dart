import 'dart:convert';
import 'dart:io';

import 'bash_executable.dart';

/// Writes [line] on the board this machine names (`board_say`), from the
/// checkout at [root] — or [say]s the line, for somebody to write it, where
/// no board is named or it was not taken.
void sayOnBoard(
  Map<String, Object> line,
  void Function(String) say, {
  String root = '.',
}) {
  final told = jsonEncode(line);
  final board = Platform.environment['ANICEL_BOARD'];
  if (board == null || board.isEmpty) {
    say('no board named here — record it with board_say: $told');
    return;
  }
  final lines = File('${Directory.systemTemp.path}/said-by-a-tool-$pid.jsonl')
    ..writeAsStringSync('$told\n');
  try {
    final said = Process.runSync(bashExecutable, [
      '$root/tool/run.sh', 'board_say', board, lines.path, //
    ]);
    if (said.exitCode != 0) {
      say('the board did not take it — record it with board_say: $told');
    }
  } finally {
    try {
      lines.deleteSync();
    } on FileSystemException {
      // The temp folder's to clear.
    }
  }
}
