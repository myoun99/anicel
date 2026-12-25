// The engine's Rust library carries the compressor (rust/src/lib.rs), and
// its names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gpu_engine_asset.dart';
import 'native_scratch.dart';

@Native<Int64 Function(Int64)>(symbol: 'qa_zstd_compress_bound')
external int _bound(int srcSize);

@Native<Int64 Function(Pointer<Uint8>, Int64, Pointer<Uint8>, Int64)>(
  symbol: 'qa_zstd_compress',
)
external int _compress(
  Pointer<Uint8> dst,
  int dstCapacity,
  Pointer<Uint8> src,
  int srcSize,
);

@Native<Pointer<Void> Function(Int64)>(symbol: 'qa_zstd_press_open')
external Pointer<Void> _pressOpen(int size);

@Native<Int64 Function(Pointer<Void>, Pointer<Uint8>, Int64)>(
  symbol: 'qa_zstd_press_push',
)
external int _pressPush(Pointer<Void> press, Pointer<Uint8> src, int size);

@Native<Void Function(Pointer<Void>, Pointer<Uint8>)>(
  symbol: 'qa_zstd_press_take',
)
external void _pressTake(Pointer<Void> press, Pointer<Uint8> dst);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'qa_zstd_press_close')
external int _pressClose(Pointer<Void> press);

@Native<Int64 Function(Pointer<Uint8>, Int64, Int64)>(
  symbol: 'qa_pcm16_predict',
)
external int _pcm16Predict(Pointer<Uint8> data, int size, int channels);

@Native<Int64 Function(Int64)>(symbol: 'qa_pcm16_filter_id')
external int _pcm16FilterId(int channels);

@Native<Int64 Function(Pointer<Uint8>, Int64)>(
  symbol: 'qa_zstd_decompressed_size',
)
external int _sizeOf(Pointer<Uint8> src, int srcSize);

@Native<Int64 Function(Pointer<Uint8>, Int64, Pointer<Uint8>, Int64)>(
  symbol: 'qa_zstd_decompress',
)
external int _decompress(
  Pointer<Uint8> dst,
  int dstCapacity,
  Pointer<Uint8> src,
  int srcSize,
);

/// zstd for cel blobs — the compressor whose DEcompression is on the frame
/// path, in the engine (native/compress, at its one level — which says
/// why there is one).
///
/// 🚨★★★**THE SPEED THAT MATTERS IS THE READ.** A cel is compressed once
/// per save, on a background isolate. It is DECOMPRESSED on the main
/// isolate, synchronously, every time a cold cel is promoted to hot —
/// which is the first time you scrub onto it. Measured on a real 22.8MB
/// project: the median cel takes 3.35ms with deflate and **0.11ms** with
/// zstd. At 60fps a frame is 16.7ms, so deflate was spending a fifth of
/// one on a single cel.
///
/// ⛔It does NOT replace deflate. `dart:io` has zlib and always works. The
/// blob carries a codec byte, both are read, and deflate is written where
/// zstd refuses ([compress] answers null). **A file this app writes must
/// never need a library that might not be there.** ↩️Until the connection
/// round (connection-round-checklist H, 2026-11-08) the compressor was the
/// C engine's, which a build could be without, and zstd was written only
/// where it loaded; the engine's ships with the app, so it is there
/// wherever a file is written or read.
abstract final class QaCelCompressor {
  /// Test hook: refuse every input, as the compressor refuses an empty one
  /// — what a save writes where zstd refuses is otherwise out of reach.
  static bool debugForceRefusal = false;

  /// Compresses [bytes], or null when the engine refused — null means
  /// "write deflate instead", never "lose the cel".
  static Uint8List? compress(Uint8List bytes) => _pressed(
    bytes,
    (dst, capacity, src) => _compress(dst, capacity, src, bytes.length),
  );

  /// [compress] of [bytes] as 16-bit PCM of [channels] channels, predicted
  /// first (the engine's `compress::pcm16`, which says why) — a conform's
  /// block, which its framed index names by [pcm16FilterOf]. Null where the
  /// engine refused, [channels] among the reasons.
  ///
  /// The prediction is made on the native copy [_pressed] presses
  /// ([withNativeBytes]), never on [bytes].
  static Uint8List? compressPcm16(Uint8List bytes, int channels) => _pressed(
    bytes,
    (dst, capacity, src) => _pcm16Predict(src, bytes.length, channels) == 0
        ? 0
        : _compress(dst, capacity, src, bytes.length),
  );

  /// The byte a framed index carries beside each block [compressPcm16]
  /// pressed for [channels] channels, or 0 where it can name none.
  static int pcm16FilterOf(int channels) => _pcm16FilterId(channels);

  /// What [press] wrote of [bytes] into room for the most they can take.
  static Uint8List? _pressed(
    Uint8List bytes,
    int Function(Pointer<Uint8> dst, int capacity, Pointer<Uint8> src) press,
  ) {
    if (debugForceRefusal || bytes.isEmpty) {
      return null;
    }
    final capacity = _bound(bytes.length);
    if (capacity <= 0) {
      return null;
    }
    final dst = malloc<Uint8>(capacity);
    try {
      final written = withNativeBytes(
        bytes,
        (src) => press(dst, capacity, src),
      );
      if (written <= 0) {
        return null;
      }
      return Uint8List.fromList(dst.asTypedList(written));
    } finally {
      malloc.free(dst);
    }
  }

  /// How many bytes [frame] says it holds, or null where it does not say.
  static int? sizeOf(Uint8List frame) {
    if (frame.isEmpty) {
      return null;
    }
    // Its header, and not all of it, crosses.
    final head = Uint8List.sublistView(frame, 0, math.min(frame.length, 18));
    final size = withNativeBytes(head, (src) => _sizeOf(src, head.length));
    return size < 0 ? null : size;
  }

  /// The bytes a frame written by [compress] holds, in a native block of
  /// their own — the taker's to free ([TakenBytes]) — or null, nothing
  /// asked for, when the frame cannot be read: the caller turns that into
  /// the same failure a corrupt deflate stream already produces
  /// (`takeZstdPayload`).
  ///
  /// 🚨★★★**THE BYTES ARE NATIVE AND NEVER COPIED HERE** — a reader that
  /// keeps none of them frees them once it is done (`readZstdPayload`); one
  /// that hands them on where they lie frees them once the last of them is
  /// read there (a look's cel laid in place, `AnicelCelBlob.laidInPlace`).
  /// ↩️They were copied onto the Dart heap (`Uint8List.fromList`) and the
  /// native block freed at once: every cel a thaw, a pre-bake or an undo
  /// decoded left its whole picture there, past 256KB so straight into old
  /// space, garbage once its tiles were laid. 🔬Opening S5_BA to a cut's
  /// pre-bake (타임라인/콘티, profile build, 2026-11-05): ~825MB of it, 92%
  /// of the old garbage in that run — the collections that stop a frame
  /// 10–26ms (a-collection-stops-a-frame, 유저 「열 때 생기는 쓰레기를
  /// 줄인다」).
  ///
  /// ⚠️The size comes from the FRAME, not from our own header: zstd
  /// records it, and storing it a second time would be two numbers that
  /// can disagree.
  static TakenBytes? takeFrame(Uint8List frame) {
    if (frame.isEmpty) {
      return null;
    }
    return withNativeBytes(frame, (src) {
      final size = _sizeOf(src, frame.length);
      if (size <= 0) {
        return null;
      }
      final dst = malloc<Uint8>(size);
      if (_decompress(dst, size, src, frame.length) != size) {
        malloc.free(dst);
        return null;
      }
      return (block: dst, length: size);
    });
  }
}

/// One frame of bytes that come a piece at a time — what
/// [QaCelCompressor.compress] writes of them held whole, byte for byte
/// (native/compress's `Press`, which holds a window of them and not them
/// all: 8 MB, however long the input is).
final class QaCelPress {
  QaCelPress._(this._press);

  /// The frame of an input of [length] bytes, or null when the engine
  /// refused ([QaCelCompressor.compress]).
  static QaCelPress? open(int length) {
    if (QaCelCompressor.debugForceRefusal) {
      return null;
    }
    final press = _pressOpen(length);
    if (press == nullptr) {
      return null;
    }
    debugHeld += 1;
    return QaCelPress._(press);
  }

  /// 🧪How many of the engine's are held and not let go, on this isolate.
  @visibleForTesting
  static int debugHeld = 0;

  /// The engine's, till it is closed.
  Pointer<Void> _press;

  /// The frame as far as it is taken off the engine, and how much more of
  /// it is written there.
  final List<Uint8List> _taken = [];
  int _written = 0;

  /// How much of the frame is left with the engine before it is taken.
  static const int _taking = 1 << 20;

  /// The input's next [length] bytes, at [bytes]: read before this returns.
  void add(Pointer<Uint8> bytes, int length) {
    _written = _pressPush(_press, bytes, length);
    if (_written < 0) {
      throw StateError('more came to be pressed than was said to');
    }
    if (_written >= _taking) {
      _take();
    }
  }

  /// The frame, in the pieces it was taken in, the input having come whole.
  List<Uint8List> close() {
    _take();
    if (!letGo()) {
      throw StateError('less came to be pressed than was said to');
    }
    return _taken;
  }

  void _take() {
    if (_written == 0) {
      return;
    }
    final block = malloc<Uint8>(_written);
    _pressTake(_press, block);
    _taken.add(block.asTypedList(_written, finalizer: malloc.nativeFree));
    _written = 0;
  }

  /// Gives the engine's part of this back, and says whether the frame was
  /// whole. Nothing is left to give back after [close].
  bool letGo() {
    if (_press == nullptr) {
      return false;
    }
    final whole = _pressClose(_press) != 0;
    _press = nullptr;
    debugHeld -= 1;
    return whole;
  }
}

/// Bytes in a native block of their own ([malloc]), [length] of them at
/// [block]: the taker's to free with [malloc] once nothing reads them —
/// on whichever isolate that is, the allocator being the process's.
typedef TakenBytes = ({Pointer<Uint8> block, int length});
