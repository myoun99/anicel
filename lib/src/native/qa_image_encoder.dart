// The engine's Rust library carries the encoder (rust/src/lib.rs), and its
// names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'gpu_engine_asset.dart';
import 'native_scratch.dart';

@Native<
  Int32 Function(
    Pointer<Uint8>,
    Int32,
    Int32,
    Int32,
    Pointer<Pointer<Uint8>>,
    Pointer<Int32>,
  )
>(symbol: 'qa_image_encode_jpg')
external int _encodeJpg(
  Pointer<Uint8> rgb,
  int width,
  int height,
  int quality,
  Pointer<Pointer<Uint8>> outData,
  Pointer<Int32> outSize,
);

@Native<
  Int32 Function(
    Pointer<Uint8>,
    Int32,
    Int32,
    Int32,
    Int32,
    Pointer<Pointer<Uint8>>,
    Pointer<Int32>,
  )
>(symbol: 'qa_image_encode_webp')
external int _encodeWebp(
  Pointer<Uint8> pixels,
  int width,
  int height,
  int channels,
  int quality,
  Pointer<Pointer<Uint8>> outData,
  Pointer<Int32> outSize,
);

@Native<Void Function(Pointer<Uint8>)>(symbol: 'qa_image_encode_free')
external void _free(Pointer<Uint8> data);

/// The still-image encoder (EX4): baseline JPEG as stb_image_write v1.16
/// writes one, in the engine (native/image_encode) — memory to memory,
/// byte-deterministic, no ffmpeg, no pub dependency.
///
/// Wherever the app runs it is there: the engine's library ships with the
/// app, and `flutter test` builds it too. ↩️Until the connection round
/// (connection-round-checklist H, 2026-11-08) it was the C engine's, which a
/// machine could be without, and a JPG row stood off there.
abstract final class QaImageEncoder {
  /// Test hook: refuse every picture, as the encoder refuses a degenerate
  /// one — what a save that makes no file shows is otherwise out of reach.
  static bool debugForceRefusal = false;

  /// Encodes top-down RGB24 into JPEG bytes; null on refusal (a degenerate
  /// size).
  static Uint8List? encodeJpg({
    required Uint8List rgb,
    required int width,
    required int height,
    required int quality,
  }) {
    if (debugForceRefusal ||
        rgb.length < width * height * 3 ||
        width <= 0 ||
        height <= 0) {
      return null;
    }
    return _handedOver(
      (outData, outSize) => withNativeBytes(
        rgb,
        (input) => _encodeJpg(input, width, height, quality, outData, outSize),
      ),
    );
  }

  /// Encodes [picture], top-down straight RGB (3 channels) or RGBA (4),
  /// into lossy WebP bytes at [quality] (1–100) through libwebp; null on
  /// refusal (a degenerate size, a side past libwebp's 16383).
  static Uint8List? encodeWebp(
    ({Uint8List pixels, int width, int height, int channels}) picture, {
    required int quality,
  }) {
    final (:pixels, :width, :height, :channels) = picture;
    if (debugForceRefusal ||
        (channels != 3 && channels != 4) ||
        width <= 0 ||
        height <= 0 ||
        pixels.length < width * height * channels) {
      return null;
    }
    return _handedOver(
      (outData, outSize) => withNativeBytes(
        pixels,
        (input) => _encodeWebp(
          input,
          width,
          height,
          channels,
          quality,
          outData,
          outSize,
        ),
      ),
    );
  }

  /// The bytes an export hands over through its two outs — copied out and
  /// the buffer given back; null where it answered 0 or nothing.
  static Uint8List? _handedOver(
    int Function(Pointer<Pointer<Uint8>> outData, Pointer<Int32> outSize)
    encode,
  ) {
    final outData = calloc<Pointer<Uint8>>();
    final outSize = calloc<Int32>();
    try {
      final ok = encode(outData, outSize);
      if (ok == 0 || outSize.value <= 0) {
        return null;
      }
      final bytes = Uint8List.fromList(
        outData.value.asTypedList(outSize.value),
      );
      _free(outData.value);
      return bytes;
    } finally {
      calloc.free(outData);
      calloc.free(outSize);
    }
  }
}
