import 'dart:io';

/// Where `flutter test` puts the native libraries its testers load, in the
/// checkout at [root]. It empties this folder and fills it again as each
/// run starts (flutter_tools' `_copyNativeCodeAssetsForOS`).
Directory nativeAssetsOf(String root) =>
    Directory('$root/build/native_assets/${Platform.operatingSystem}');

/// Where a library no one can delete is moved to ([stepAsideIn]), from the
/// checkout's root — beside the folder it was in, so the move is a rename.
const kHeldAssets = 'build/held-by-a-dead-process';

Directory heldAssetsOf(String root) => Directory('$root/$kHeldAssets');

/// Deletes the native libraries `flutter test` left in the checkout at
/// [root] and moves aside each one that will not go: what is `moved`, and
/// what neither went nor moved (`stuck`), each by its name.
///
/// 🚨A LIBRARY A PROCESS HOLDS CANNOT BE DELETED ON WINDOWS, BUT IT CAN BE
/// RENAMED (관제 2026-12-26, card a-dead-tester-took-half-the-wide-check).
/// One flutter_tester had ended and would not go: no kill took it, and it
/// held gpu_engine_core.dll for an hour. `flutter test` deletes that file
/// before it starts anything, so every batch in that checkout died there
/// with not one test run. Under another name it is held just the same, and
/// in nobody's way.
///
/// ⛔ONLY AFTER A BATCH STARTED NOTHING, never before one that may start: in
/// a checkout where another run is going on, what is taken away here is
/// what its next tester loads.
({List<String> moved, List<String> stuck}) stepAsideIn(
  String root, {
  void Function(FileSystemEntity entity) delete = _delete,
}) {
  final moved = <String>[];
  final stuck = <String>[];
  final aside = heldAssetsOf(root);
  for (final entity in _entriesOf(nativeAssetsOf(root))) {
    try {
      delete(entity);
      continue;
    } on FileSystemException {
      // Held: it steps aside.
    }
    final name = entity.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
    try {
      aside.createSync(recursive: true);
      final now = DateTime.now().microsecondsSinceEpoch;
      entity.renameSync('${aside.path}/$now-$name');
      moved.add(name);
    } on FileSystemException {
      stuck.add(name);
    }
  }
  return (moved: moved, stuck: stuck);
}

/// Takes away what stepped aside in the checkout at [root] and is held no
/// more. What still is stays for the next run to ask.
void sweepHeldAssets(String root) {
  final aside = heldAssetsOf(root);
  for (final entity in _entriesOf(aside)) {
    try {
      _delete(entity);
    } on FileSystemException {
      // Still held.
    }
  }
  try {
    aside.deleteSync();
  } on FileSystemException {
    // Not there, or not empty.
  }
}

void _delete(FileSystemEntity entity) => entity.deleteSync(recursive: true);

List<FileSystemEntity> _entriesOf(Directory folder) {
  try {
    return folder.listSync(followLinks: false);
  } on FileSystemException {
    return const [];
  }
}
