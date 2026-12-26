import 'package:anicel/src/services/persistence/folder_grant.dart';

import 'moved_as_the_platform_moves_it.dart';

/// 🚨★★★EVERY TEST STARTS WITH THE FILE COORDINATOR STOOD IN FOR, whatever
/// the test before it left: called as each test starts
/// (test/flutter_test_config.dart), so what a test installs of its own
/// goes with it and no tearDown of its file's has to take it out.
///
/// The native file coordinator does not exist under `flutter test`, and
/// since 2026-09-13 every save on a platform that has one goes through it —
/// so a test that fakes an Apple OS, or runs on one, needs a stand-in or
/// every whole write it makes fails at the swap. These do what the native
/// side does on one volume (a move) and say yes to the rest. A test that
/// wants to watch, refuse or stage installs its own; one that wants「no
/// coordinator」fakes a platform without one.
///
/// ↩️Stood once a file till 2026-12-26, and seven files' tearDowns set what
/// they had installed back to null — the way to the real channel, not to
/// the stand-in. No other machine showed it: only an Apple OS asks. 🔬The
/// Mac's suite (run 51868108640) was red in six saves of
/// a_save_asks_no_disk_on_the_thread_that_draws_test.dart, each behind the
/// first test's tearDown, 「the coordinated replace onto this location
/// failed」. ⛔Never null in a test:
/// test/architecture/a_test_keeps_the_coordinators_stand_ins_test.dart.
void standInForTheFileCoordinator() {
  FolderPicker.debugCoordinatedReplacer =
      ({required String sourcePath, required String destinationPath}) async {
        movedAsThePlatformMovesIt(sourcePath, destinationPath);
        return true;
      };
  FolderPicker.debugCoordinatedInPlaceReader = (_) async => true;
  FolderPicker.debugCoordinatedToucher = (_) async => true;
}
