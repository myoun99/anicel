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

  /// [attempt] till it answers, tried again while it throws a
  /// [FileSystemException] [busy] takes for a file held this moment — the
  /// last throw thrown once [tries] are spent, or at once where [busy]
  /// says no.
  ///
  /// ⚠️THIS THREAD SLEEPS BETWEEN TRIES: for a caller that cannot hand the
  /// wait over — a save's read in its synchronous walk of the cels, its
  /// swap, which must stay microtask-tight. One that can awaits
  /// [retriedAwaited].
  static T retried<T>(
    T Function() attempt, {
    bool Function(FileSystemException) busy = _held,
  }) {
    for (var tried = 1; ; tried += 1) {
      try {
        return attempt();
      } on FileSystemException catch (refused) {
        if (!_triesAgain(tried, refused, busy)) {
          rethrow;
        }
        sleep(apart);
      }
    }
  }

  /// [retried], this isolate going on between tries.
  static Future<T> retriedAwaited<T>(
    T Function() attempt, {
    bool Function(FileSystemException) busy = _held,
  }) async {
    for (var tried = 1; ; tried += 1) {
      try {
        return attempt();
      } on FileSystemException catch (refused) {
        if (!_triesAgain(tried, refused, busy)) {
          rethrow;
        }
        await Future<void>.delayed(apart);
      }
    }
  }

  /// Whether a [tried]th try refused as [refused] is tried again.
  static bool _triesAgain(
    int tried,
    FileSystemException refused,
    bool Function(FileSystemException) busy,
  ) => tried < tries && busy(refused);

  static bool _held(FileSystemException _) => true;
}
