// The engine's Rust library carries the decoder (rust/src/lib.rs), and its
// names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'gpu_engine_asset.dart';

@Native<Int32 Function()>(symbol: 'qa_video_decode_supported')
external int _supported();

@Native<Int32 Function(Pointer<Utf8>)>(symbol: 'qa_video_decode_open')
external int _open(Pointer<Utf8> utf8Path);

@Native<Int32 Function(Pointer<Utf8>)>(symbol: 'qa_video_decode_open_nv12')
external int _openNv12(Pointer<Utf8> utf8Path);

@Native<Int32 Function(Int32, Pointer<Int32>)>(
  symbol: 'qa_video_decode_colours',
)
external int _colours(int handle, Pointer<Int32> colours);

@Native<Int32 Function(Pointer<Utf8>, Int64, Int64, Int32)>(
  symbol: 'qa_video_decode_open_span',
)
external int _openSpan(
  Pointer<Utf8> utf8Path,
  int offset,
  int length,
  int framed,
);

@Native<Int32 Function(Pointer<Utf8>, Int64, Int64, Int32)>(
  symbol: 'qa_video_decode_open_span_nv12',
)
external int _openSpanNv12(
  Pointer<Utf8> utf8Path,
  int offset,
  int length,
  int framed,
);

@Native<
  Int32 Function(
    Int32,
    Pointer<Int32>,
    Pointer<Int32>,
    Pointer<Int64>,
    Pointer<Int32>,
    Pointer<Int32>,
  )
>(symbol: 'qa_video_decode_info')
external int _info(
  int handle,
  Pointer<Int32> width,
  Pointer<Int32> height,
  Pointer<Int64> frames,
  Pointer<Int32> fpsNumerator,
  Pointer<Int32> fpsDenominator,
);

@Native<Int32 Function(Int32, Int64, Pointer<Uint8>, Int32)>(
  symbol: 'qa_video_decode_frame',
)
external int _frame(int handle, int index, Pointer<Uint8> rgba, int capacity);

@Native<Void Function(Int32)>(symbol: 'qa_video_decode_close')
external void _close(int handle);

@Native<Void Function()>(symbol: 'qa_video_decode_close_all')
external void _closeAll();

@Native<Pointer<Utf8> Function()>(symbol: 'qa_video_decode_last_error')
external Pointer<Utf8> _lastError();

/// The codec [reason] says nothing on this device decodes — as the app names
/// it, and whether it is HEVC, which a Windows PC can be given a decoder of
/// — or null when [reason], a reader's own sentence
/// ([QaVideoDecoder.lastError]), says something else.
///
/// The sentence is the engine's `NO_DECODER`, the codec in brackets
/// (native/video `decode/mod.rs`, `no_decoder_for`): a family and the four
/// letters the file writes it by, the letters alone, or Android's MIME.
({String name, bool hevc})? codecWithNoDecoder(String reason) {
  final named = RegExp(
    r"^no decoder on this device for this codec \((.+?)(?: '[^']+')?\)$",
  ).firstMatch(reason);
  final codec = named?.group(1);
  if (codec == null) {
    return null;
  }
  final hevc = codec == 'HEVC' || codec == 'video/hevc';
  return (name: hevc ? 'H.265 (HEVC)' : codec, hevc: hevc);
}

/// The OS video DECODER — a movie in, one RGBA frame out.
///
/// The export path's mirror ([QaVideoEncoder]): both go through the
/// operating system's own codec stack rather than an ffmpeg binary a
/// tablet does not have. Windows reads through Media Foundation's Source
/// Reader, Apple through AVAssetReader, Android through the NDK media
/// codecs; anything else answers [isSupported] false, and the app says "no
/// decoder in this build" instead of failing as a corrupt file.
///
/// 2026-08-25: this paragraph used to say the non-Windows readers were not
/// written yet. They were, and the stale note had readers believing in a
/// limit that no longer existed. Decision comments are never deleted here,
/// which only works if a wrong one is CORRECTED.
///
/// Wherever the app runs it is there — the engine's library ships with the
/// app, and `flutter test` builds it too — so [instance] is always one.
/// ↩️Until the connection round (connection-round-checklist H, 2026-11-08)
/// it was the C engine's (`qa_video_decode.c`), which a machine could be
/// without, and the instance was null there.
///
/// MANY documents at once, each a HANDLE the caller keeps. It held one at a
/// time while scrubbing a preview was the only caller; a movie kept as a
/// reference put three more in the room — the canvas, the playback warmer
/// and export — and one document means a re-open per switch (~111ms).
final class QaVideoDecoder {
  QaVideoDecoder._();

  /// The isolate's decoder: its documents are the engine's, its scratch
  /// its own.
  static final QaVideoDecoder instance = QaVideoDecoder._();

  /// Whether THIS build can decode at all. False is an answer the caller
  /// shows, never a crash it recovers from.
  bool get isSupported => _supported() != 0;

  /// What the last failure was, for the sentence the window shows.
  String get lastError {
    final pointer = _lastError();
    return pointer == nullptr ? '' : pointer.toDartString();
  }

  /// Opens [path] as a DOCUMENT a caller keeps — and it STAYS open.
  ///
  /// 🚨★★★**THE DOCUMENT IS A NATIVE HANDLE NOW.** It used to be a note
  /// saying which movie the one native document ought to be holding, and
  /// [frameOf] put yours back whenever somebody else's was loaded. That was
  /// the honest fix while the native side had room for one — a viewer going
  /// quietly blank is worse than a re-open — but re-opening measured ~111ms
  /// at 1080p, and the callers stopped being two people scrubbing: a movie
  /// kept as a reference decodes where the canvas stands, the playback
  /// warmer fills the frames ahead of it, and export walks a whole cut. Any
  /// two of those interleaving paid that price per switch.
  ///
  /// ⛔A caller still cannot ask for a frame without saying WHICH movie —
  /// that shape is what made forgetting impossible, and it is unchanged.
  ///
  /// [span] opens a MOVIE THAT LIVES INSIDE [path] rather than the file
  /// itself — the shape a carried video has, since its bytes are a stretch
  /// of the `.anicel` or a staged copy and no path points at the movie. The
  /// stretch holds the movie as it is, or FRAMED (compressed in blocks),
  /// which every decoder is fed decoded a block at a time.
  QaVideoDocument? openDocument(
    String path, {
    ({int offset, int length, bool framed})? span,
  }) => _opened(path, span, QaVideoPixels.rgba);

  /// Opens [path] as [openDocument] does, for the movie's own 4:2:0
  /// ([QaVideoPixels.nv12]): [frameOf] hands each frame as the decoder
  /// made it, with no sum, and [QaVideoDocument.colours] says what the
  /// movie calls it — what a trimmed piece is written of (🗣️유저
  /// 2026-11-14, trimmed-movie-decodes-to-nv12-Q1: 「원본의 색을 그대로 따라
  /// 쓴다」).
  QaVideoDocument? openNv12Document(
    String path, {
    ({int offset, int length, bool framed})? span,
  }) => _opened(path, span, QaVideoPixels.nv12);

  /// The movie [path] is — or the one [span] of it holds — for its
  /// [pixels].
  QaVideoDocument? _opened(
    String path,
    ({int offset, int length, bool framed})? span,
    QaVideoPixels pixels,
  ) {
    final (whole, inside) = switch (pixels) {
      QaVideoPixels.rgba => (_open, _openSpan),
      QaVideoPixels.nv12 => (_openNv12, _openSpanNv12),
    };
    final utf8Path = path.toNativeUtf8(allocator: malloc);
    final int handle;
    try {
      handle = span == null
          ? whole(utf8Path)
          : inside(utf8Path, span.offset, span.length, span.framed ? 1 : 0);
    } finally {
      malloc.free(utf8Path);
    }
    return _documentOf(handle, path, span, pixels);
  }

  /// The document [handle] holds, as it says itself — or none, and the
  /// handle let go, when it opened nothing or will not say.
  QaVideoDocument? _documentOf(
    int handle,
    String path,
    ({int offset, int length, bool framed})? span,
    QaVideoPixels pixels,
  ) {
    if (handle == 0) {
      return null;
    }
    final info = _infoOf(handle);
    final colours = _coloursOf(handle);
    if (info == null || colours == null) {
      _close(handle);
      return null;
    }
    return QaVideoDocument._(
      handle: handle,
      path: path,
      span: span,
      info: info,
      pixels: pixels,
      colours: colours,
    );
  }

  /// The frame at [index] OF [document], in its [QaVideoDocument.pixels].
  /// Null when it could not be read — [lastError] says why.
  Uint8List? frameOf(QaVideoDocument document, int index, {Uint8List? into}) {
    final bytes = document.frameBytes;
    if (bytes <= 0) {
      return null;
    }
    if (_scratchBytes < bytes) {
      if (_scratchBytes > 0) {
        malloc.free(_scratch);
      }
      _scratch = malloc<Uint8>(bytes);
      _scratchBytes = bytes;
    }
    if (_frame(document.handle, index, _scratch, bytes) == 0) {
      return null;
    }
    final view = _scratch.asTypedList(bytes);
    final out = (into != null && into.length == bytes)
        ? into
        : Uint8List(bytes);
    out.setRange(0, bytes, view);
    return out;
  }

  /// Closes [document] — and only it. ⛔A close that took the OTHER
  /// consumer's movie with it is the bug the handle exists to make
  /// unthinkable.
  void closeDocument(QaVideoDocument document) => _close(document.handle);

  /// What a document says about itself.
  QaVideoInfo? _infoOf(int handle) {
    final width = malloc<Int32>();
    final height = malloc<Int32>();
    final frames = malloc<Int64>();
    final fpsNum = malloc<Int32>();
    final fpsDen = malloc<Int32>();
    try {
      if (_info(handle, width, height, frames, fpsNum, fpsDen) == 0) {
        return null;
      }
      return QaVideoInfo(
        width: width.value,
        height: height.value,
        frameCount: frames.value,
        fpsNumerator: fpsNum.value,
        fpsDenominator: fpsDen.value,
      );
    } finally {
      malloc
        ..free(width)
        ..free(height)
        ..free(frames)
        ..free(fpsNum)
        ..free(fpsDen);
    }
  }

  /// What a document says its pictures are.
  static MovieColours? _coloursOf(int handle) => using((arena) {
    final codes = arena<Int32>(4);
    if (_colours(handle, codes) == 0) {
      return null;
    }
    return (
      primaries: codes[0],
      transfer: codes[1],
      matrix: codes[2],
      range: codes[3],
    );
  });

  /// 🚨★★★**NOTHING IS MINTED PER FRAME.** Playing a 4K movie at 24fps used
  /// to allocate a 32MB native buffer AND a 32MB Dart list every frame —
  /// 1.5GB of churn a second, on the device class this app promises to run
  /// on ([[old-device-support-policy]]). Both are reused: [frameOf] keeps
  /// one native scratch for as long as this decoder lives, and its `into`
  /// lets the caller own one Dart buffer for the same span.
  ///
  /// ⛔The native scratch is NEVER handed out. That is the whole of
  /// [[native-tile-pixel-lifetime]]: the mistake was a pointer whose
  /// lifetime the receiver could not see, not a buffer the owner keeps and
  /// frees in [close].
  ///
  /// ⚠️Reusing `into` is safe because every consumer copies it
  /// SYNCHRONOUSLY — the two that pass it write each frame out before they
  /// read the next: `movie_span` to its encoder, the decode worker's frame
  /// arm into its transfer (`_frameInTheRoom`). ↩️So did
  /// `decodeStraightRgbaImage`, premultiplying into its own scratch before
  /// its async decode began. A consumer that held this buffer across an
  /// await would read the NEXT frame.
  Pointer<Uint8> _scratch = nullptr;
  int _scratchBytes = 0;

  /// Closes EVERY document — what a teardown wants, and the only close a
  /// caller holding no handle can honestly make.
  void close() {
    _closeAll();
    if (_scratchBytes > 0) {
      malloc.free(_scratch);
      _scratch = nullptr;
      _scratchBytes = 0;
    }
  }
}

/// A movie a caller has opened — the native document itself, by handle.
///
/// 🚨It exists because more than one part of the app wants a movie open at
/// the same time: the canvas showing a reference movie, the warmer filling
/// the frames ahead, export walking a cut, the viewer, the placement
/// window. Asking for a frame without saying WHICH movie is not
/// expressible, which is the only shape where forgetting is impossible.
///
/// ⛔Compared by IDENTITY, not by path: two consumers looking at the same
/// file still each own their document, and「my document」is a question about
/// who opened it, not about which bytes it is.
final class QaVideoDocument {
  const QaVideoDocument._({
    required this.handle,
    required this.path,
    required this.span,
    required this.info,
    required this.pixels,
    required this.colours,
  });

  /// The native document. ⛔Never 0: that is how the native side spells
  /// 「no document」, and a handle that reads it never leaves [openDocument].
  final int handle;

  final String path;
  final ({int offset, int length, bool framed})? span;
  final QaVideoInfo info;

  /// What [QaVideoDecoder.frameOf] hands of this document.
  final QaVideoPixels pixels;

  /// What the movie says its pictures are.
  final MovieColours colours;

  /// The bytes of one frame in [pixels]: RGBA at the shown size, or NV12
  /// of it padded even — the Y rows, then the CbCr pairs side by side,
  /// every row the padded width apart.
  int get frameBytes {
    final (width, height) = (info.width, info.height);
    return switch (pixels) {
      QaVideoPixels.rgba => width * height * 4,
      QaVideoPixels.nv12 =>
        (width + width % 2) * (height + height % 2) * 3 ~/ 2,
    };
  }
}

/// What a document hands for a frame: straight RGBA — what every surface
/// shows — or the movie's own 4:2:0 as NV12, for a piece written of it
/// with no sum ([QaVideoDecoder.openNv12Document]).
enum QaVideoPixels { rgba, nv12 }

/// What a movie says its pictures are, in the code points containers and
/// bitstreams spell them in (ITU-T H.273): its primaries, transfer curve
/// and YCbCr matrix, and its range — 0 studio, 1 full; 2 for each it does
/// not name. A piece of the movie is written naming the same
/// ([QaVideoEncoder.open]'s `colours`).
typedef MovieColours = ({int primaries, int transfer, int matrix, int range});

/// What a document says about itself.
class QaVideoInfo {
  const QaVideoInfo({
    required this.width,
    required this.height,
    required this.frameCount,
    required this.fpsNumerator,
    required this.fpsDenominator,
  });

  final int width;
  final int height;

  /// Frames the file holds, as duration × rate. A container with no
  /// duration answers 1 rather than 0 — a movie always has a picture.
  final int frameCount;

  /// The rate as a FRACTION, because 30000/1001 is not 29.97 and rounding
  /// it is how a frame index drifts a second out over a long take.
  final int fpsNumerator;
  final int fpsDenominator;

  double get fps => fpsDenominator == 0 ? 0 : fpsNumerator / fpsDenominator;
}
