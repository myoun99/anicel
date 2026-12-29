import 'dart:io';
import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import '../../core/progress_share.dart';
import '../../native/app_file.dart';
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
      (out) => copyOut(reader, out, length: length, onCopied: report),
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

/// [length] bytes of [reader] from [from], written on at the end of [out] a
/// piece at a time — false where the medium ends before them.
bool copyOut(
  MediaWindowReader reader,
  AppFile out, {
  int from = 0,
  required int length,
  void Function(double fraction)? onCopied,
}) {
  final buffer = Uint8List(_pieceBytes);
  var at = 0;
  while (at < length) {
    final want = length - at < _pieceBytes ? length - at : _pieceBytes;
    final got = reader.readIntoSync(buffer, from + at, want);
    if (got <= 0) {
      return false;
    }
    out.writeFromSync(buffer, 0, got);
    at += got;
    onCopied?.call(doneShare(at, length));
  }
  return true;
}

/// One piece of [copyOut].
const int _pieceBytes = 512 * 1024;
