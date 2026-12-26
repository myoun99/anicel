import 'dart:convert';
import 'dart:typed_data';

import '../../core/piece_read.dart';
import '../../native/app_file.dart';

/// Thrown when a file cannot be read as a CLIP STUDIO PAINT document.
class ClipFormatException implements Exception {
  const ClipFormatException(this.message);

  final String message;

  @override
  String toString() => 'ClipFormatException: $message';
}

/// Where a run of bytes lies in a file.
typedef ClipPlace = ({int offset, int length});

/// Where a CLIP STUDIO PAINT file (.clip) keeps its parts — found by walking
/// its chunks once, so the pictures can be read one at a time instead of the
/// whole file at once (a cut's file holds every cel's pixels).
///
/// ## Format (measured 2026-10-06 on five files, memory `csp-clip-format-notes`)
///
/// Big-endian throughout:
///
///   "CSFCHUNK" · u64 file size · u64 offset of the first chunk (24)
///   chunk := 8-character kind · u64 body size · body
///     CHNKHead  u64 0x100 · u64 where CHNKSQLi stands · u64 16 · 16-byte id
///     CHNKExta  u64 id length · id ("extrnlid" + 32 hex) · u64 size · data
///     CHNKSQLi  a whole SQLite 3 database — the document's structure
///     CHNKFoot  (empty)
///
/// Walked to its end, the chain lands exactly on the end of the file.
final class ClipContainer {
  const ClipContainer._({required this.database, required this.externals});

  /// The embedded database: the layers, the timelines, where each external
  /// chunk is.
  final ClipPlace database;

  /// Every external chunk's data — pixels, a track's animation, a sound —
  /// by the id the database names it with.
  final Map<String, ClipPlace> externals;

  static const _magic = 'CSFCHUNK';

  /// The chunks of the file at [path], opened for this alone.
  static ClipContainer at(String path) {
    final file = AppFile.openSync(path);
    try {
      return indexOf(file);
    } finally {
      file.closeSync();
    }
  }

  /// [file]'s chunks, walked from the head to the end.
  static ClipContainer indexOf(AppFile file) {
    final length = file.lengthSync();
    final head = _read(file, 0, 24, length);
    if (ascii.decode(head.sublist(0, 8), allowInvalid: true) != _magic) {
      throw const ClipFormatException('not a CLIP STUDIO PAINT file');
    }
    final view = ByteData.sublistView(head);
    var at = view.getUint64(16);
    ClipPlace? database;
    final externals = <String, ClipPlace>{};
    while (at < length) {
      final chunk = ByteData.sublistView(_read(file, at, 16, length));
      final kind = ascii.decode(
        Uint8List.sublistView(chunk, 0, 8),
        allowInvalid: true,
      );
      final size = chunk.getUint64(8);
      final body = at + 16;
      if (body + size > length) {
        throw ClipFormatException('the $kind chunk at $at runs past the end');
      }
      switch (kind) {
        case 'CHNKSQLi':
          database = (offset: body, length: size);
        case 'CHNKExta':
          final idLength = ByteData.sublistView(
            _read(file, body, 8, length),
          ).getUint64(0);
          final id = ascii.decode(
            _read(file, body + 8, idLength, length),
            allowInvalid: true,
          );
          final dataAt = body + 8 + idLength + 8;
          final dataSize = ByteData.sublistView(
            _read(file, body + 8 + idLength, 8, length),
          ).getUint64(0);
          if (dataAt + dataSize > body + size) {
            throw ClipFormatException('the data of $id runs past its chunk');
          }
          externals[id] = (offset: dataAt, length: dataSize);
      }
      at = body + size;
    }
    if (database == null) {
      throw const ClipFormatException('the file holds no database');
    }
    return ClipContainer._(database: database, externals: externals);
  }

  static Uint8List _read(AppFile file, int at, int count, int end) {
    if (at + count > end) {
      throw ClipFormatException('the file ends inside a chunk at $at');
    }
    file.setPositionSync(at);
    return file.readSync(count);
  }
}

/// The bytes at [place] in [file], read a piece at a time — [onRead] told
/// how much of them is in ([PieceRead]) — into [into], as long as they
/// are, or a list of their own.
///
/// 🗣️F-608-Q2 (유저 2026-11-17: 「내려받는중에 퍼센테이지가 조금이라도
/// 안느는게 문제」): a file in the cloud comes down inside this read — the
/// database alone is tens of megabytes — so the window's bar is told as
/// it does.
Uint8List readClipPlace(
  AppFile file,
  ClipPlace place, {
  Uint8List? into,
  void Function(double fraction)? onRead,
}) {
  final read = PieceRead.into(into ?? Uint8List(place.length), onRead: onRead);
  file.setPositionSync(place.offset);
  while (!read.done) {
    if (!read.took(file.readIntoSync(read.bytes, read.from, read.to))) {
      throw ClipFormatException(
        'the file ends inside the data at ${place.offset}',
      );
    }
  }
  return read.bytes;
}
