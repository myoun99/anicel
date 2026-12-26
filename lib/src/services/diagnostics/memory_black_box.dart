import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/one_pass_at_a_time.dart';
import '../../native/app_file.dart';
import '../../native/qa_memory.dart';
import '../persistence/app_support_path.dart';

/// What the app was holding when it died.
///
/// 🚨A memory kill leaves NO TRACE, and that is the whole reason this
/// exists. iOS terminates an app that exceeds its allowance without an
/// exception, without a crash report, and without anything in App Store
/// Connect — memory terminations are not "crashes" and are never
/// collected there. On 2026-08-27 a save on an iPhone killed the app
/// three times over, the same file and the same press survived on an
/// iPad, and after all of it there was not one line of evidence anywhere
/// on the device or the server. The only instrument that survives a
/// silent kill is one that writes BEFORE the kill.
///
/// So this leaves a breadcrumb around the work most likely to be the
/// last thing the app ever does, written out as it goes. At the next
/// launch an unclosed entry says two things a crash report would have:
/// that the app died in the middle of that work, and how big it had
/// grown when it did.
///
/// ⚠️It measures rather than guesses. [QaMemory.processFootprintBytes]
/// is the number a jetsam report calls `rpages × pageSize`, and
/// [QaMemory.availableMemoryBytes] on iOS is what the OS will still
/// hand out — neither is the device's RAM, which is what the cel budget
/// has been scaled from and is why that budget may be twice what the
/// process is allowed.
abstract final class MemoryBlackBox {
  /// Where the log lives: the app's own container, because a file the user
  /// has to go and find is a file nobody reads. Kept out of the project so
  /// it survives moving or deleting it.
  ///
  /// ⛔**A LOOSE FILE AT THE CONTAINER ROOT, AND THAT IS THE HONEST
  /// ADDRESS.** The rooms beside it are named for LIFETIMES — `Settings/`
  /// lives for ever, `Sessions/<run>/` for one run — and this is neither:
  /// it is written by one run and read by the NEXT one, exactly once,
  /// before [reset] turns the page. It borrowed `Recovery/` until the
  /// snapshots that named that folder were deleted; one file does not earn
  /// a room of its own, so it says its own name instead.
  ///
  /// ⚠️Test-redirected like every other container path: a test run must
  /// not append to — or reset — the developer's own log.
  static String logPath() =>
      testRedirectedAppSupportPath('memory-log.txt', sandbox: 'diagnostics');

  /// Test seam for the platform numbers. ⚠️Reset in
  /// `test/flutter_test_config.dart`.
  static ({int? footprint, int? available}) Function()? debugReading;

  /// The disk half of a line, in place of the real one: what a test holds
  /// open to see what waits for it. Null puts the real write back.
  @visibleForTesting
  static Future<void> Function(String lines)? debugWrite;

  static ({int? footprint, int? available}) _read() {
    final override = debugReading;
    if (override != null) {
      return override();
    }
    return (
      footprint: QaMemory.processFootprintBytes,
      available: QaMemory.availableMemoryBytes,
    );
  }

  /// Notes that [what] is starting, and how much room there was.
  ///
  /// Completes once the line is the OS's: ⚠️the work it names begins AFTER
  /// that. A line still on its way when the process is killed records
  /// nothing, which is the one outcome this must not have.
  ///
  /// ↩️It was written before this returned till 2026-12-24, which held the
  /// UI isolate for as long as the disk had other work: 741 ms at a save's
  /// start, under the pen (main PC, beside another program's reading). The
  /// work waits for its line now, and the screen for nothing.
  ///
  /// ⛔Not flushed to the disk. A line written is the OS's, and the
  /// process's death does not take it (🔬20 of 20 processes killed right
  /// after the write left theirs, Surface, 2026-12-19) — only the machine's
  /// does, and that is no memory kill. ↩️Each line was flushed till that
  /// day, and a save's two held the UI isolate for as long as the disk had
  /// other work: 2 to 56 ms each beside another program's writing, 1 ms
  /// unflushed (card keep-every-save-light-and-every-file-small).
  static Future<void> begin(String what) => _append('BEGIN $what');

  /// Notes that [what] finished. An entry with no END is the signature of
  /// a kill — nothing else in the app leaves one.
  ///
  /// ⚠️Waited for as [begin] is: an app that closes on the work it was
  /// asked for would leave its entry open, which says a kill.
  static Future<void> end(String what) => _append('END   $what');

  /// [work] between its [begin] and its [end]. A stop or a throw is not a
  /// kill, and an entry left open says one: it is closed after either.
  static Future<T> during<T>(String what, Future<T> Function() work) async {
    await begin(what);
    try {
      return await work();
    } finally {
      await end(what);
    }
  }

  /// The lines waiting for the write on its way, and who waits for them.
  static final List<String> _waiting = [];
  static Completer<void>? _waitingWritten;

  /// One write at a time: two tabs' saves at once each write their lines
  /// whole, in the order they were said.
  static final _writes = OnePassAtATime(
    due: () => _waiting.isNotEmpty,
    pass: _writeTheWaiting,
  );

  static Future<void> _append(String line) {
    final reading = _read();
    final stamp = DateTime.now().toUtc().toIso8601String();
    final footprint = _mb(reading.footprint);
    final available = _mb(reading.available);
    _waiting.add('$stamp $line footprint=$footprint available=$available\n');
    // In no one's zone, as a settings file's writes are
    // (`saveVersionedSettings`).
    final written = _waitingWritten ??= Zone.root.run<Completer<void>>(
      Completer.new,
    );
    unawaited(Zone.root.run(_writes.ask));
    return written.future;
  }

  static Future<bool> _writeTheWaiting() async {
    final lines = _waiting.join();
    final written = _waitingWritten!;
    _waiting.clear();
    _waitingWritten = null;
    try {
      await (debugWrite ?? _writeToTheLog)(lines);
    } on Object {
      // A diagnostic that can fail a save is worse than no diagnostic.
    }
    written.complete();
    return true;
  }

  static Future<void> _writeToTheLog(String lines) async {
    final file = File(logPath());
    await file.parent.create(recursive: true);
    await file.writeAsString(lines, mode: FileMode.append);
  }

  static String _mb(int? bytes) =>
      bytes == null ? '?' : '${(bytes / (1024 * 1024)).round()}MB';

  /// What the PREVIOUS launch was doing when it stopped, read once at
  /// startup and held for whoever shows it. Null on a clean start.
  static String? lastUnfinished;

  /// The last entry that never got its END, or null when the log is clean
  /// — read at launch, which is the only moment anybody can be told.
  static String? unfinishedEntry() {
    try {
      final file = File(logPath());
      if (!file.existsSync()) {
        return null;
      }
      final lines = AppFile.readAsLinesSync(
        file.path,
      ).where((l) => l.isNotEmpty).toList();
      // Walk backwards: the last BEGIN with no END after it is the work
      // that was interrupted. Anything older has already been answered.
      for (var i = lines.length - 1; i >= 0; i -= 1) {
        if (lines[i].contains(' END   ')) {
          return null;
        }
        if (lines[i].contains(' BEGIN ')) {
          return lines[i];
        }
      }
    } on Object {
      // Unreadable: the same as having nothing to report.
    }
    return null;
  }

  /// Starts a fresh page, so a launch's log is about THIS launch.
  ///
  /// Called at startup, AFTER [unfinishedEntry] has been read — the
  /// previous page has said what it had to say by then, and keeping it
  /// would make every later launch re-report a kill that was already
  /// reported once.
  static void reset() {
    try {
      final file = File(logPath());
      if (file.existsSync()) {
        file.deleteSync();
      }
    } on Object {
      // Nothing to clear, or a file we may not touch.
    }
  }
}
