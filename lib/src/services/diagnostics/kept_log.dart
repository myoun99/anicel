import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/build_stamp.dart';
import '../persistence/app_support_path.dart';

/// A diagnostic's file at the app's container root, kept across runs: a
/// block a happening — its time, its title, the build, then its lines —, the
/// newest [kept] of them.
///
/// ⛔NOT `MemoryBlackBox`'s page, which the next launch reads once and
/// deletes: what these say is asked for days later. They sit beside that
/// one, loose files at the root, for the same reason that one does.
///
/// ↩️It was `GpuLossLog`'s alone till 2026-12-24, when what a standing
/// thread leaves ([standLog]) came to be kept the same way.
final class KeptLog {
  const KeptLog(this.fileName);

  final String fileName;

  /// How many blocks the file keeps, the newest last.
  static const int kept = 20;

  /// The line each block starts with — what a write counts blocks by.
  static const String opening = '=== ';

  /// Where it lives — test-redirected like every container path.
  String get path =>
      testRedirectedAppSupportPath(fileName, sandbox: 'diagnostics');

  /// Writes one block: [title] after its time, the build, then [lines] —
  /// and lets the oldest go past [kept].
  ///
  /// Synchronous and flushed: a machine that goes down next must not take a
  /// queued write with it.
  void write(String title, List<String> lines) {
    final block = _blockOf(title, lines);
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      final before = file.existsSync()
          ? file.readAsLinesSync()
          : const <String>[];
      file.writeAsStringSync(_after(before, block), flush: true);
    } on Object {
      // A diagnostic that can fail the save after it is worse than none.
    }
  }

  /// [write] with the disk waited for by no one — for a happening the app
  /// goes on after, told while a hand is on it: a synchronous write there
  /// stood 0.5 s behind another program's (main PC, 2026-12-24).
  Future<void> writeBehind(String title, List<String> lines) {
    final block = _blockOf(title, lines);
    late final Future<void> written;
    written = _written(_behind[fileName], block).whenComplete(() {
      if (identical(_behind[fileName], written)) {
        _behind.remove(fileName);
      }
    });
    return _behind[fileName] = written;
  }

  /// The last write under way of each file: the next reads what it wrote.
  static final Map<String, Future<void>> _behind = {};

  /// Every write under way, landed.
  @visibleForTesting
  static Future<void> get debugLanded => Future.wait(_behind.values);

  Future<void> _written(Future<void>? before, List<String> block) async {
    await before;
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      final lines = await file.exists()
          ? await file.readAsLines()
          : const <String>[];
      await file.writeAsString(_after(lines, block));
    } on Object {
      // As in [write].
    }
  }

  static List<String> _blockOf(String title, List<String> lines) {
    final stamp = DateTime.now();
    return [
      '$opening${stamp.toIso8601String()} '
          '(${stamp.toUtc().toIso8601String()}) $title',
      'build $buildStamp',
      ...lines,
    ];
  }

  /// The file with [block] after the newest of what it held [before].
  static String _after(List<String> before, List<String> block) =>
      '${[..._newest(before, kept - 1), ...block].join('\n')}\n';

  /// [lines] from the start of their newest [blocks] blocks.
  static List<String> _newest(List<String> lines, int blocks) {
    if (blocks <= 0) {
      return const [];
    }
    var seen = 0;
    for (var index = lines.length - 1; index >= 0; index -= 1) {
      if (lines[index].startsWith(opening)) {
        seen += 1;
        if (seen == blocks) {
          return lines.sublist(index);
        }
      }
    }
    return lines;
  }
}

/// What the app was doing where a thread of it stood under a hand
/// (`StandWatch`), in the builds made on this machine alone.
const KeptLog standLog = KeptLog('stand-log.txt');
