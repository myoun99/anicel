// The engine's Rust library carries the compressor (rust/src/lib.rs), and
// its names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gpu_engine_asset.dart';
import 'native_scratch.dart';

@Native<Pointer<Void> Function(Pointer<Uint8>, Int64)>(
  symbol: 'qa_zstd_unpress_open',
)
external Pointer<Void> _open(Pointer<Uint8> src, int srcSize);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'qa_zstd_unpress_left')
external int _left(Pointer<Void> unpress);

@Native<Int64 Function(Pointer<Void>, Int64)>(symbol: 'qa_zstd_unpress_room')
external int _room(Pointer<Void> unpress, int count);

@Native<Int64 Function(Pointer<Void>, Pointer<Uint8>, Int64, Pointer<Int64>)>(
  symbol: 'qa_zstd_unpress_fill',
)
external int _fill(
  Pointer<Void> unpress,
  Pointer<Uint8> out,
  int capacity,
  Pointer<Int64> at,
);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'qa_zstd_unpress_close')
external int _close(Pointer<Void> unpress);

/// One frame decompressed a stretch at a time into the caller's buffer —
/// the bytes `QaCelCompressor.takeFrame` answers whole (native/compress's
/// `Unpress`, which needs a window of them behind it and not them all).
final class QaCelUnpress {
  QaCelUnpress._(this._unpress);

  /// [frame], or null where the engine does not read it so: the caller
  /// decompresses it whole, or finds that it is none.
  static QaCelUnpress? open(Uint8List frame) {
    final unpress = withNativeBytes(frame, (src) => _open(src, frame.length));
    if (unpress == nullptr) {
      return null;
    }
    debugHeld += 1;
    return QaCelUnpress._(unpress);
  }

  /// 🧪How many of the engine's are held and not closed, on this isolate.
  @visibleForTesting
  static int debugHeld = 0;

  /// The engine's, till it is closed.
  Pointer<Void> _unpress;

  /// How far the buffer is read, and how far it is filled: what [fill] is
  /// told and answers.
  final Pointer<Int64> _at = malloc<Int64>(2);

  /// How much of what the frame holds is still to be decompressed.
  int get left => _left(_unpress);

  /// The room a buffer has for [fill] to leave [count] bytes not read yet
  /// in it, one after another, where the frame holds as many.
  int roomFor(int count) => _room(_unpress, count);

  /// Decompresses on into the [capacity] bytes at [out], as far as [have]
  /// what the last fill left there, and those before [read] read: they make
  /// room, and [out] is filled. Where the same are now, or null where the
  /// frame does not decode.
  ({int read, int have})? fill(
    Pointer<Uint8> out,
    int capacity, {
    required int read,
    required int have,
  }) {
    _at[0] = read;
    _at[1] = have;
    return _fill(_unpress, out, capacity, _at) == 0
        ? null
        : (read: _at[0], have: _at[1]);
  }

  /// Gives the engine's part of this back: whether all the frame holds was
  /// decompressed, and it was all there was. Nothing is left to give back
  /// after.
  bool close() {
    if (_unpress == nullptr) {
      return false;
    }
    final whole = _close(_unpress) != 0;
    _unpress = nullptr;
    malloc.free(_at);
    debugHeld -= 1;
    return whole;
  }
}
