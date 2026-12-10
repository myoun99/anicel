import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'poll_until.dart';

/// Empties [file], once nothing else holds it mapped.
///
/// ⚠️A file just written is read by the machine's virus scan, which maps
/// it: a write while the scan holds the map fails with
/// ERROR_USER_MAPPED_FILE (1224). 🔬2026-10-08: a cloud-wait test failed so
/// in a loaded run, then passed three times alone and in another lane's
/// run — and the window's own preview holding the file was measured and
/// ruled out (its viewer document open, the write went through). The
/// emptying is the fixture's, not what the test measures, so it waits —
/// by [waitPatience]. ↩️It gave up on its fiftieth try until 2026-10-19: a
/// count of rounds, which a busy machine runs out.
Future<void> emptyWhenFree(File file) async {
  final emptied = await pollUntil(
    () => _emptied(file),
    beat: const Duration(milliseconds: 100),
  );
  expect(emptied, isTrue, reason: 'still mapped: ${file.path}');
}

/// Whether [file] took the empty write — false while a map holds it.
Future<bool> _emptied(File file) async {
  try {
    await file.writeAsBytes(const <int>[]);
    return true;
  } on FileSystemException catch (error) {
    if (error.osError?.errorCode != 1224) {
      rethrow;
    }
    return false;
  }
}
