/// What a disk is asked before anything of a file is read: whether it is
/// there, when it was written, how long it is, what a folder holds.
///
/// 🚨★★★ASKED ON A WORKER, EACH OF THEM. A path may lie on another machine,
/// and one that does not answer is waited for — 🔬21 s before Windows says
/// no, the first time (서피스 2026-12-27, card a-file-on-a-machine-that-does-
/// not-answer-stands-the-app). ↩️The thread that draws asked, and the app
/// stood still for all of them.
library;

import 'dart:io';

import '../../core/on_a_worker.dart';

/// When each of [paths]' files was last written, by its path, for those that
/// are there — null for one whose date the disk will not say, as a share's
/// that is coming back.
Future<Map<String, DateTime?>> filesThere(List<String> paths) =>
    onAWorker(_there(paths));

/// Whether a file is at [path].
Future<bool> fileIsThere(String path) async =>
    (await filesThere([path])).isNotEmpty;

/// What a disk says of a file: how long it is, and when it was written.
typedef FileWeight = ({int bytes, DateTime written});

/// The [FileWeight] of each of [paths]' files, by its path, for those that
/// are there.
Future<Map<String, FileWeight>> filesWeighed(List<String> paths) =>
    onAWorker(_weighed(paths));

/// Which of [paths] are folders.
Future<Set<String>> foldersAmong(List<String> paths) =>
    onAWorker(_folders(paths));

/// The files directly inside [folder], in the order the disk lists them —
/// null where it cannot be listed.
Future<List<String>?> filesListedIn(String folder) =>
    onAWorker(_listed(folder));

/// When the file at [path] was last written, or null where the disk will not
/// say — asked here, by whoever may wait for it.
DateTime? lastWrittenHere(String path) {
  try {
    return File(path).lastModifiedSync();
  } on Object {
    return null;
  }
}

/// The [FileWeight] of the file at [path], or null where there is none —
/// asked here, by whoever may wait for it.
FileWeight? fileWeighedHere(String path) => switch (FileStat.statSync(path)) {
  final stat when stat.type == FileSystemEntityType.file => (
    bytes: stat.size,
    written: stat.modified,
  ),
  _ => null,
};

/// The files directly inside [folder], in the order the disk lists them, or
/// null where it cannot be listed — asked here, by whoever may wait for it.
List<String>? filesListedHere(String folder) {
  try {
    return [
      for (final entry in Directory(folder).listSync())
        if (entry is File) entry.path,
    ];
  } on FileSystemException {
    return null;
  }
}

// What crosses to the worker, each made in a function of its own
// (`onAWorkerReporting`'s 🚨).

Map<String, DateTime?> Function() _there(List<String> paths) => () => {
  for (final path in paths)
    if (File(path).existsSync()) path: lastWrittenHere(path),
};

Map<String, FileWeight> Function() _weighed(List<String> paths) => () => {
  for (final path in paths)
    path: ?fileWeighedHere(path),
};

Set<String> Function() _folders(List<String> paths) => () => {
  for (final path in paths)
    if (FileSystemEntity.isDirectorySync(path)) path,
};

List<String>? Function() _listed(String folder) =>
    () => filesListedHere(folder);
