import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../native/qa_cel_compressor.dart';

/// What [read] makes of [bytes] through the zstd engine — handed to it only
/// while it runs, freed once it returns ([takeZstdPayload]).
R readZstdPayload<R>(
  Uint8List bytes,
  String what,
  R Function(Uint8List bytes) read,
) {
  final (:block, :length) = takeZstdPayload(bytes, what);
  try {
    return read(block.asTypedList(length));
  } finally {
    malloc.free(block);
  }
}

/// [bytes] decompressed through the zstd engine into a block of their own,
/// the taker's to free ([QaCelCompressor.takeFrame]) — or a
/// FormatException naming [what] when they are no frame it can read.
///
/// ⛔Written once for the payloads that read zstd: the reader that forgot
/// the null check would hand a null on to a caller expecting bytes.
/// ↩️Until the connection round (connection-round-checklist H, 2026-11-08)
/// the engine was optional at runtime, and this exception said "no engine
/// is available"; the engine's compressor ships with the app now, so a
/// frame it cannot read is a frame that does not decode.
TakenBytes takeZstdPayload(Uint8List bytes, String what) =>
    QaCelCompressor.takeFrame(bytes) ?? (throw zstdThatDoesNotDecode(what));

/// What a reader of [what] says of one that is no frame the engine reads.
FormatException zstdThatDoesNotDecode(String what) =>
    FormatException('This $what is a zstd frame that does not decode.');
