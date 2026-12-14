// The engine's Rust library carries the dialogue reader (native/reading,
// rust/src/lib.rs), and its names are found in that code asset — no
// library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../models/dialogue_reading.dart';
import 'gpu_engine_asset.dart';

@Native<Int64 Function(Pointer<Uint8>, Int64, Pointer<Uint8>, Int64)>(
  symbol: 'qa_reading_draft',
)
external int _draft(
  Pointer<Uint8> line,
  int lineLength,
  Pointer<Uint8> out,
  int outCapacity,
);

@Native<Void Function()>(symbol: 'qa_reading_release')
external void _release();

/// [line] cut into its words, each kanji word with its reading drafted
/// (I-217) — the engine's IPADIC, held from the first line read till
/// [releaseDialogueReader].
List<DialogueWord> draftDialogueReading(String line) {
  if (line.isEmpty) {
    return const [];
  }
  final bytes = utf8.encode(line);
  return using((arena) {
    final input = arena<Uint8>(bytes.length);
    input.asTypedList(bytes.length).setAll(0, bytes);
    var capacity = bytes.length * 3;
    var out = arena<Uint8>(capacity);
    var said = _draft(input, bytes.length, out, capacity);
    if (said > capacity) {
      capacity = said;
      out = arena<Uint8>(capacity);
      said = _draft(input, bytes.length, out, capacity);
    }
    if (said < 0) {
      return [(surface: line, reading: null)];
    }
    return [
      for (final word in utf8.decode(out.asTypedList(said)).split('\u001E'))
        if (word.isNotEmpty)
          switch (word.split('\u001F')) {
            [final surface, final reading] => (
              surface: surface,
              reading: reading.isEmpty ? null : reading,
            ),
            _ => (surface: word, reading: null),
          },
    ];
  });
}

/// Lets the engine's dictionary go (28 MB while held) — read again the next
/// time a line is drafted.
void releaseDialogueReader() => _release();
