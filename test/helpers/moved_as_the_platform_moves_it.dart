import 'dart:io';

/// The file at [from] moved over the one at [to], as a coordinator of a
/// platform that has one swaps a file in on one volume — whoever holds it,
/// as a save does (`replaceProjectFileCoordinated`). Windows moves no file
/// that is held and has no coordinator: copied there, and [from] left, which
/// a coordinator may do too.
void movedAsThePlatformMovesIt(String from, String to) {
  final file = File(from);
  if (Platform.isWindows) {
    file.copySync(to);
    return;
  }
  file.renameSync(to);
}
