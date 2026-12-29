import 'dart:io';

import '../../core/on_a_worker.dart';
import '../../native/app_file.dart';
import '../persistence/copy_out.dart';
import '../persistence/same_file.dart';
import '../persistence/worker_file_reads.dart';
import 'media_byte_source.dart';

/// [source]'s medium written at [destinationPath] as it is, byte for byte,
/// on a worker — [onProgress] told how much of it is out. Throws where it
/// did not come out, and leaves nothing of its own there.
///
/// 🚨**A FILE IS NEVER WRITTEN OVER ITSELF.** A medium the project points at
/// may be asked for in the very place it lies, and opening a file to write
/// it empties it: the user's original would be gone before a byte of it was
/// read. It is there already, so nothing is written ([writesOver]).
///
/// The caller holds [source] meanwhile (`readOnHeldBytes`).
Future<void> writeMediumAsItIs(
  MediaByteSource source,
  String destinationPath, {
  void Function(double fraction)? onProgress,
}) {
  Future<void> written() => onAWorkerReporting(
    onProgress,
    _writing(source, destinationPath),
  );
  final entry = MediaArchiveBytes.within(source);
  return entry == null
      ? written()
      : WorkerFileReads.whileReading(entry.archivePath, written);
}

/// The job that crosses, made of these two alone ([onAWorkerReporting]).
void Function(void Function(double fraction) report) _writing(
  MediaByteSource source,
  String destinationPath,
) => (report) => _write(source, destinationPath, report);

void _write(
  MediaByteSource source,
  String destinationPath,
  void Function(double fraction) report,
) {
  if (source.wholeFilePath case final original?
      when writesOver(destinationPath, original: original)) {
    return;
  }
  final length = source.lengthSync();
  // The medium first: one that will not open empties nothing.
  final reader = source.openWindowReader();
  try {
    final whole = writtenWhole(
      destinationPath,
      (out) => copyOut(
        out,
        (length: length, readInto: reader.readIntoSync),
        onCopied: report,
      ),
    );
    if (!whole) {
      throw FileSystemException(
        'the medium ends before its length',
        destinationPath,
      );
    }
  } finally {
    reader.close();
  }
}

/// The file at [path] as [write] writes it — or no file: what [write] left
/// half-way, answering false or throwing, is taken away again.
bool writtenWhole(String path, bool Function(AppFile out) write) {
  final out = AppFile.openSync(path, mode: FileMode.write);
  var whole = false;
  try {
    return whole = write(out);
  } finally {
    out.closeSync();
    if (!whole) {
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // What stopped the write is what the caller hears.
      }
    }
  }
}
