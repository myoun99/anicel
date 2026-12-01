import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import '../../helpers/no_rooms_of_runs.dart';

/// A run that starts Anicel again lets its room's lock go first
/// ([SessionScratch.letTheRoomGo]): the run it starts takes what this one
/// left in its outbox only out of a room no lock holds, and this process
/// ends only after starting it (card
/// a-restart-save-with-strokes-lost-keeps-the-project-file).
///
/// ⚠️The lock is asked of by a second handle, as another run asks it. A
/// POSIX lock is the process's, not the handle's, so off Windows a handle
/// of this process is never refused — there the test says only that it is
/// not refused once let go.
void main() {
  eachTestStartsWithNoRoomsOfRuns();

  File lock() => File('${SessionScratch.thisRunsFolder()}/run.lock');

  /// Whether another handle is refused the lock — what another run's
  /// probe meets.
  bool refused() {
    RandomAccessFile? probe;
    try {
      probe = lock().openSync(mode: FileMode.append);
      probe.lockSync(FileLock.exclusive);
      probe.unlockSync();
      return false;
    } on Object {
      return true;
    } finally {
      try {
        probe?.closeSync();
      } on Object {
        // Never opened.
      }
    }
  }

  test('the lock goes and nothing in the room with it; a room not held '
      'is not let go twice', () {
    SessionScratch.ensureThisRunsFolder();
    final staged = File('${SessionScratch.stagedFolder()}/kept.bin')
      ..writeAsBytesSync([1]);
    if (Platform.isWindows) {
      expect(refused(), isTrue, reason: '⛔premise: held');
    }

    expect(SessionScratch.letTheRoomGo(), isTrue);

    expect(refused(), isFalse);
    expect(staged.readAsBytesSync(), [1]);
    expect(SessionScratch.letTheRoomGo(), isFalse);
  });
}
