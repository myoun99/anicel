// The engine's Rust library carries the encoder (rust/src/lib.rs), and its
// names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:convert' show utf8;
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'encoder_patience.dart';
import 'gpu_engine_asset.dart';
import 'native_scratch.dart';
import 'qa_video_decoder.dart' show MovieColours, QaVideoDocument;

@Native<Int32 Function()>(symbol: 'qa_video_export_supported')
external int _supported();

@Native<
  Int32 Function(
    Pointer<Utf8>,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Pointer<Int32>,
  )
>(symbol: 'qa_video_export_open')
external int _open(
  Pointer<Utf8> utf8Path,
  int width,
  int height,
  int fpsNumerator,
  int fpsDenominator,
  int sampleRate,
  int channels,
  int container,
  int codec,
  int alpha,
  int bitrateBps,
  Pointer<Int32> colours,
);

@Native<Int32 Function(Int32, Int32)>(symbol: 'qa_video_export_probe')
external int _probe(int container, int codec);

@Native<Int32 Function(Pointer<Uint8>)>(symbol: 'qa_video_export_write_frame')
external int _writeFrame(Pointer<Uint8> rgba);

@Native<Int32 Function(Pointer<Int32>)>(symbol: 'qa_video_export_nv12_shape')
external int _nv12Shape(Pointer<Int32> shape);

@Native<Int32 Function(Pointer<Uint8>, Int64)>(
  symbol: 'qa_video_export_write_nv12',
)
external int _writeNv12(Pointer<Uint8> bytes, int stride);

@Native<Int32 Function(Pointer<Int16>, Int32)>(
  symbol: 'qa_video_export_write_audio',
)
external int _writeAudio(Pointer<Int16> interleaved, int frames);

@Native<Int32 Function()>(symbol: 'qa_video_export_audio_lead')
external int _audioLead();

@Native<Int32 Function(Pointer<Int16>, Int32)>(
  symbol: 'qa_video_export_write_lead',
)
external int _writeLead(Pointer<Int16> interleaved, int frames);

@Native<Int32 Function()>(symbol: 'qa_video_export_takes')
external int _takes();

@Native<Int32 Function()>(symbol: 'qa_video_export_finish')
external int _finish();

@Native<Void Function()>(symbol: 'qa_video_export_abort')
external void _abort();

@Native<Int32 Function(Pointer<Utf8>, Int32)>(symbol: 'qa_video_export_error')
external int _error(Pointer<Utf8> out, int capacity);

/// The OS video encoder (AUDIO-PRO R7): frames + mixed PCM in, an
/// H.264/AAC MP4 out through the operating system's own codec stack —
/// Media Foundation on Windows, AVAssetWriter on Apple, NDK MediaCodec on
/// Android. No ffmpeg.
///
/// Absence is graceful: a platform with no OS encoder (Linux) leaves
/// [isSupported] false and the caller on the ffmpeg fallback — chosen, not
/// crashed into. The engine itself is wherever the app runs — its library
/// ships with the app, and `flutter test` builds it too — so [instance] is
/// always one. ↩️Until the connection round (connection-round-checklist H,
/// 2026-11-08) it was the C engine's (`qa_video_encode.c`), which a machine
/// could be without, and the instance was null there.
final class QaVideoEncoder {
  QaVideoEncoder._();

  /// The process's one writer, as the engine keeps one job at a time.
  static final QaVideoEncoder instance = QaVideoEncoder._();

  /// Whether THIS build and OS can encode (Android answers by actually
  /// resolving the NDK media symbols).
  bool get isSupported => _supported() != 0;

  /// Whether this platform could take the [container]/[codec] pair
  /// (ABI v21) — the format picker grays what the machine cannot write.
  bool probe({required int container, required int codec}) =>
      _probe(container, codec) != 0;

  /// Opens the output at [path]. [channels] 0 = silent video;
  /// [container]/[codec] follow the ABI v21 values ([alpha] only matters
  /// for ProRes 4444, [bitrateBps] 0 = the encoder's own budget).
  /// Returns false with [lastError] readable on any refusal.
  ///
  /// [colours]: none for pictures the app made, written in its colour law
  /// (the GPU engine's NV12); a piece's movie's ([QaVideoDocument.colours])
  /// for that movie's own NV12, handed to [writeNv12] as its decoder made
  /// it and named as the movie names it.
  bool open({
    required String path,
    required int width,
    required int height,
    required int fpsNumerator,
    required int fpsDenominator,
    int sampleRate = 0,
    int channels = 0,
    int container = 0,
    int codec = 0,
    bool alpha = false,
    int bitrateBps = 0,
    MovieColours? colours,
  }) => using((arena) {
    final codes = colours == null ? nullptr : arena<Int32>(4);
    if (colours != null) {
      codes
        ..[0] = colours.primaries
        ..[1] = colours.transfer
        ..[2] = colours.matrix
        ..[3] = colours.range;
    }
    return _open(
          path.toNativeUtf8(allocator: arena),
          width,
          height,
          fpsNumerator,
          fpsDenominator,
          sampleRate,
          channels,
          container,
          codec,
          alpha ? 1 : 0,
          bitrateBps,
          codes,
        ) !=
        0;
  });

  /// What the open writer says of the next write — the engine's own answer,
  /// or a test's for an encoder that is busy or has stopped, which no test
  /// machine's is when asked to be.
  EncoderStep _asksTheWriter() =>
      debugTakes?.call() ?? EncoderStep.values[_takes()];

  /// See [_asksTheWriter]. Null is the writer's own.
  @visibleForTesting
  EncoderStep Function()? debugTakes;

  /// What [finish] is answered in the writer's stead, as [debugTakes] is.
  @visibleForTesting
  EncoderStep Function()? debugFinishes;

  /// [handed], and the encoder ready for what comes next — each write below
  /// ends here, so none is handed on top of another
  /// ([untilTheEncoderIsDone], which [leaveOff] is for).
  Future<bool> _andTaken(bool handed, bool Function()? leaveOff) async =>
      handed && await untilTheEncoderIsDone(_asksTheWriter, leaveOff: leaveOff);

  /// Writes one top-down RGBA frame of the size [open] was given, from where
  /// it lies, to a ProRes writer, which converts it itself: H.264 and H.265
  /// refuse it, and say so — they take [writeNv12]'s. ↩️Till 2026-11-15
  /// they took RGBA too, made NV12 on the CPU (board
  /// trimmed-movie-decodes-to-nv12-Q2).
  Future<bool> writeFrame(
    Pointer<Uint8> rgba, {
    bool Function()? leaveOff,
  }) => _andTaken(_writeFrame(rgba) != 0, leaveOff);

  /// The frame the open writer takes as NV12 ([writeNv12]) — the encoder's,
  /// padded even — or none where it takes RGBA ([writeFrame]). Every
  /// H.26x writer takes the GPU engine's NV12 (gpu-export-path ⑶; Media
  /// Foundation's since 2026-11-14); ProRes converts for itself.
  ({int width, int height})? get nv12Frame => using((arena) {
    final shape = arena<Int32>(2);
    if (_nv12Shape(shape) == 0) {
      return null;
    }
    return (width: shape[0], height: shape[1]);
  });

  /// Writes one frame as the engine made it NV12: [nv12Frame]'s height of
  /// Y rows, then half of it of CbCr rows, each [stride] bytes after the
  /// last.
  Future<bool> writeNv12(
    Uint8List bytes, {
    required int stride,
    bool Function()? leaveOff,
  }) => withNativeBytes(
    bytes,
    (lies) => writeNv12At(lies, stride: stride, leaveOff: leaveOff),
  );

  /// [writeNv12] of a frame from where it lies: copied as this is called,
  /// and read no more once it has returned.
  Future<bool> writeNv12At(
    Pointer<Uint8> lies, {
    required int stride,
    bool Function()? leaveOff,
  }) => _andTaken(_writeNv12(lies, stride) != 0, leaveOff);

  /// Writes interleaved int16 PCM ([frames] per channel) — call in chunks
  /// alongside the frames so neither side buffers the whole track.
  Future<bool> writeAudio(
    Int16List interleaved,
    int frames, {
    bool Function()? leaveOff,
  }) => _andTaken(_hand(interleaved, frames, _writeAudio), leaveOff);

  /// The frames of sound this build's writer puts before the mix, for the
  /// caller to fill ([writeLead]) — 0 where it puts none. Windows' writer
  /// puts one AAC frame there and says so in the movie
  /// (`export/windows.rs`, `AUDIO_LEAD`).
  int get audioLead => _audioLead();

  /// Hands the sound just before the mix — [audioLead] frames of it,
  /// interleaved as the mix is, before any [writeAudio]. Silence goes there
  /// when none is handed; false, with [lastError] readable, for any other
  /// count or once sound has gone in.
  Future<bool> writeLead(Int16List interleaved, int frames) =>
      _andTaken(_hand(interleaved, frames, _writeLead), null);

  /// THE copy of int16 sound into the engine's reach, for whichever call
  /// [take]s it (`native_scratch.dart`: the Int16 copy stays here until
  /// that type has three sites — this is still its one).
  static bool _hand(
    Int16List interleaved,
    int frames,
    int Function(Pointer<Int16> interleaved, int frames) take,
  ) {
    final buffer = calloc<Int16>(interleaved.length);
    try {
      buffer.asTypedList(interleaved.length).setAll(0, interleaved);
      return take(buffer, frames) != 0;
    } finally {
      calloc.free(buffer);
    }
  }

  /// Finalizes the MP4 — a cancelled run finalizes a playable partial,
  /// matching the ffmpeg path's behavior.
  ///
  /// Waited for as a write is, and told by nothing to leave off: a Cancel
  /// leads here, to the part that is kept. One given up is let go of.
  Future<bool> finish() async {
    final done = await untilTheEncoderIsDone(
      () => debugFinishes?.call() ?? EncoderStep.values[_finish()],
    );
    if (!done) {
      abort();
    }
    return done;
  }

  /// Discards an export that failed partway.
  void abort() => _abort();

  /// The last failure, for the export dialog to show verbatim.
  String get lastError {
    final buffer = calloc<Uint8>(256);
    try {
      final length = _error(buffer.cast<Utf8>(), 256);
      if (length <= 0) {
        return '';
      }
      return utf8.decode(buffer.asTypedList(length));
    } finally {
      calloc.free(buffer);
    }
  }
}
