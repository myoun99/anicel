import 'dart:io';

import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:flutter_test/flutter_test.dart';

/// Each test of the suite that calls this starts with no room of any run —
/// the scratch root emptied, the starting position of a suite about the
/// rooms runs leave — and leaves none: this run's own and the root go after
/// it.
///
/// ⚠️A PREMISE, not a cleanup (`a_temp_dir_cleans_itself_up_in_one_place`):
/// the delete states the situation each test is about. One seat since a
/// third suite asked it (2026-11-26): a room swept, a save taken out of
/// one, and a launch asking about it.
void eachTestStartsWithNoRoomsOfRuns() {
  Directory root() => Directory(SessionScratch.rootFolder());
  setUp(() {
    // A suite before this one in the same bundle may have left the run's own
    // room standing, its lock still held: Windows deletes no such folder.
    SessionScratch.deleteThisRunsFolder();
    if (root().existsSync()) {
      root().deleteSync(recursive: true);
    }
  });
  tearDown(() {
    SessionScratch.deleteThisRunsFolder();
    try {
      root().deleteSync(recursive: true);
    } on Object {
      // A handle the test failed to release keeps Windows from deleting
      // the folder; the test that failed is the report.
    }
  });
}
