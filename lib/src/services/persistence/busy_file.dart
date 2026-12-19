import 'dart:async';
import 'dart:io';

/// How a file refused this moment is tried again — a sync client, a
/// scanner, an antivirus, the Files app's 「content unavailable」 holding
/// it: [tries] tries in all, [apart] apart. One law for every such try: a
/// save's read of a cel, its swap onto the project file, a cel read again
/// at the hand's asking.
abstract final class BusyFile {
  static const int tries = 4;
  static const Duration apart = Duration(milliseconds: 80);

  /// Whether a file stands at [path] — what tells a read of it refused
  /// this moment, held by another, from one of a file gone: the ONE
  /// judgment a save's read of a cel, a cel read again at the hand's
  /// asking, and the why a cel would not read (`CelReadMiss`) each ask.
  /// False where it cannot be asked.
  ///
  /// 🚨★★★**GONE IS NOT BUSY, AND BUSY IS NOT GONE** (F-72, 2026-09-11):
  /// a held file taken for one gone is left out of a save, and a full save
  /// then renames the short archive over the only copy of it. So gone is
  /// a file that does not stand, and no code the refusal carries says it
  /// alone: the platform's 「location gone」 (no drive, drive not ready,
  /// the network's) comes from a volume that blinked with the file still
  /// on it. ↩️Till 2026-12-16 the hand's read again took that code for
  /// gone and a save's read did not — the same question in two forms
  /// (검증/메인PC, 관제 ②).
  static bool stands(String path) {
    try {
      return File(path).existsSync();
    } on Object {
      return false;
    }
  }

  /// [read] of the file at [path] till it answers — tried again while it
  /// is refused and the file [stands], its last refusal thrown once
  /// [tries] are spent; at once where the file is gone, tried once
  /// (관제 12-16: tried four times, a gone cel held a save's walk 240 ms).
  ///
  /// ⚠️THIS THREAD SLEEPS BETWEEN TRIES: for a caller that cannot hand the
  /// wait over — a save's read in its synchronous walk of the cels, which
  /// must stay microtask-tight. One that can awaits [retriedAwaited].
  static T retried<T>(String path, T Function() read) =>
      _slept(read, () => stands(path));

  /// [retried], this isolate going on between tries.
  static Future<T> retriedAwaited<T>(String path, T Function() read) =>
      _awaited(read, () => stands(path));

  /// [read] answering its refusal ([R]) rather than throwing it — null
  /// once it reads —, tried as [retriedAwaited] tries a file: again while
  /// the refusal says its file stands, held by another ([busy]), at once
  /// given up where it does not; the last refusal answered.
  ///
  /// For a read whose file is its refusal's to name: a cel's tiles the
  /// engine let go read again from wherever each was kept
  /// (`BrushFrameStore.readAgain`).
  static Future<R?> refusalAwaited<R extends Object>(
    R? Function() read, {
    required bool Function(R refusal) busy,
  }) async {
    R? refused;
    try {
      await _awaited<void>(() {
        refused = read();
        if (refused case final refusal? when busy(refusal)) {
          throw FileSystemException('$refusal');
        }
      }, () => true);
    } on FileSystemException {
      // Its tries spent, held still: [refused] says so.
    }
    return refused;
  }

  static Future<T> _awaited<T>(
    T Function() attempt,
    bool Function() held,
  ) async {
    for (var tried = 1; ; tried += 1) {
      if (_answer(attempt, tried, held) case (final answer,)) {
        return answer;
      }
      await Future<void>.delayed(apart);
    }
  }

  /// [temp] renamed onto [to] — a save's swap —, tried again whatever
  /// refused it: a file held there refuses a rename as it refuses a read,
  /// and one not there is not what a rename can be refused for. Slept
  /// between tries, as [retried].
  static void renamed(File temp, String to) =>
      _slept(() => temp.renameSync(to), () => true);

  static T _slept<T>(T Function() attempt, bool Function() held) {
    for (var tried = 1; ; tried += 1) {
      if (_answer(attempt, tried, held) case (final answer,)) {
        return answer;
      }
      sleep(apart);
    }
  }

  /// [attempt]'s answer at its [tried]th try — none where it was refused
  /// and is tried again, the file [held] still; its refusal thrown where
  /// it is not.
  static (T,)? _answer<T>(
    T Function() attempt,
    int tried,
    bool Function() held,
  ) {
    try {
      return (attempt(),);
    } on FileSystemException {
      if (tried < tries && held()) {
        return null;
      }
      rethrow;
    }
  }
}
