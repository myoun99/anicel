import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../core/on_a_worker.dart';
import '../../core/turns.dart';
import '../../models/canvas_size.dart';
import '../photoshop/psd_image.dart' show readPsdComposite;
import '../photoshop/psd_reader.dart'
    show looksLikePsdBytes, psdHeaderLength, readPsdCanvasSize;
import 'codec_walk.dart';
import 'media_byte_source.dart';
import 'package_picture.dart';
import 'straight_rgba_document.dart';
import 'viewer_document.dart';

/// A still or animated image, as a [ViewerDocument]: one page per frame,
/// each rendered at the size the viewer will draw it.
///
/// 🚨★★★**THE ENCODED FILE IS THE DOCUMENT — the decoded picture is not.**
/// 유저 2026-08-29 asked whether a single-frame image just has to be held
/// whole (「한장짜리면 결국 그대로 올라가는건 어쩔수없는거지?」). It does
/// not: the memory is set by the pixels on SCREEN, not by the file.
///
/// 🧪Measured on an 8000×6000 PNG: file ≈20MB · decoded at original size
/// **183MB** · decoded at a 1920×1440 view **10.5MB** — 17×. The old path
/// paid both, reading the bytes whole and then decoding every frame at
/// full resolution, and kept the big one for as long as the viewer was
/// open.
///
/// ⛔It does not decode big and scale down. `instantiateCodec` takes the
/// target size, so the large image is never made at all — which is the
/// difference between peak memory and a smaller peak.
///
/// The encoded bytes stay (as an [ui.ImageDescriptor]) because they are
/// what makes a second, sharper render possible when the user zooms in.
/// That is the same trade PDF makes by keeping its native handle open.
final class ImageViewerDocument implements ViewerDocument {
  ImageViewerDocument._(this._descriptor, this._frameCount, this._frameGap);

  /// Opens the image [source] holds. A whole file never enters the Dart
  /// heap: the buffer goes straight to the descriptor and is released here.
  /// Bytes that are not one — a carried image inside the project file, or
  /// its framed copy — are read once and handed over the same way.
  ///
  /// A picture the codec refuses is the app's to read
  /// ([StraightRgbaDocument.readByPackage]), wherever on its road the codec
  /// refuses it ([byEngineElsePackage]) — a TGA, a TIFF on Windows (F-663,
  /// 2026-12-08; ↩️one it described but did not decode was refused till
  /// 12-15).
  ///
  /// 🚨A PHOTOSHOP DOCUMENT IS ASKED FOR FIRST, and opens as its composite
  /// ([StraightRgbaDocument.readPsd]): no platform codec reads one, and
  /// every image entry point asks ([readPsdComposite]'s note). 🪦The viewer
  /// read its images through the import's reader, which asks, until this
  /// document replaced it (#1364, 2026-08-29) without asking — from then on
  /// the viewer's own picker offered a `.psd` the viewer could not open, and
  /// a PSD from the pool stamped nothing onto an envelope (found 2026-09-30,
  /// moving the import preview onto the viewer's door).
  ///
  /// Everything is read before this returns, so whoever holds [source]
  /// can let go as soon as it does.
  static Future<ViewerDocument> open(MediaByteSource source) async {
    final file = source.wholeFilePath;
    if (file == null) {
      final bytes = await source.read();
      if (looksLikePsdBytes(bytes)) {
        return StraightRgbaDocument.readPsd(bytes);
      }
      return byEngineElsePackage<ViewerDocument>(
        () async => _decoded(await ui.ImmutableBuffer.fromUint8List(bytes)),
        () => StraightRgbaDocument.readByPackage(bytes),
      );
    }
    if (looksLikePsdBytes(await _frontOf(source, 4))) {
      return StraightRgbaDocument.readPsd(await File(file).readAsBytes());
    }
    return byEngineElsePackage<ViewerDocument>(
      () async => _decoded(await ui.ImmutableBuffer.fromFilePath(file)),
      () async =>
          StraightRgbaDocument.readByPackage(await File(file).readAsBytes()),
    );
  }

  /// How big the picture in [source] is and how many pictures it holds, from
  /// its header alone: what [open] would show, never decoded — what a list of
  /// files asks of every row (the import window's resolution, F-375, and
  /// whether a row is ONE picture, F-429).
  ///
  /// ⛔Not [open] and its page size: [open] decodes a frame to count the
  /// frames — the whole picture, for a codec that cannot decode small — and
  /// reads a Photoshop document whole ([StraightRgbaDocument.readPsd]).
  /// Here the codec reads its header, and a Photoshop document gives its
  /// first [psdHeaderLength] bytes — inside the project file too, where
  /// reading it whole would hold every byte of it. A Photoshop document is
  /// ONE picture: merged, its composite. A picture the codec refuses gives
  /// its header to the app's own reader ([packagePictureFacts], F-663).
  static Future<({CanvasSize size, int pictures})> factsOf(
    MediaByteSource source,
  ) async {
    final head = await _frontOf(source, psdHeaderLength);
    if (looksLikePsdBytes(head)) {
      return (size: _psdSize(head), pictures: 1);
    }
    final file = source.wholeFilePath;
    final fromCodec = await _codecFacts(
      file == null
          ? await ui.ImmutableBuffer.fromUint8List(await source.read())
          : await ui.ImmutableBuffer.fromFilePath(file),
    );
    if (fromCodec != null) {
      return fromCodec;
    }
    final facts = packagePictureFacts(await source.read());
    return (
      size: CanvasSize(width: facts.width, height: facts.height),
      pictures: facts.pictures,
    );
  }

  /// How many bytes off the front of a file [sizeOf] reads a size from.
  static const sizeFront = 64 * 1024;

  /// How big the picture in [source] is, and nothing more: read off the
  /// first [sizeFront] bytes of its file — by the codec, or by the app's
  /// own reader where the codec has none ([_packageSizeIn]) — and off the
  /// whole, as [factsOf] reads it, only where neither finds a header there
  /// (a JPEG whose metadata runs past them).
  ///
  /// 🗣️F-679 (유저 2026-12-09, a run of 84 TGAs: 「처음 임포트하는중의
  /// 0%가 김」): a TGA, which no codec reads, was read whole for its size —
  /// every picture of its run, before its row stood and before the import
  /// went on; from the cloud, the run came down for it.
  ///
  /// 🗣️F-637 (2026-12-02): a numbered run's row stands once the sizes of
  /// its pictures are read, so a picture beside the row is asked its size
  /// alone — never the count of pictures [factsOf] reads its whole file for.
  /// 🔬Surface Pro 11, a 7 MB PNG already cached: the whole 4.0 ms, the
  /// front 0.17 ms.
  static Future<CanvasSize> sizeOf(MediaByteSource source) async {
    final front = await _frontOf(source, sizeFront);
    if (looksLikePsdBytes(front)) {
      return _psdSize(front);
    }
    CanvasSize? fromFront;
    try {
      fromFront = await _described(
        await ui.ImmutableBuffer.fromUint8List(front),
        (descriptor) async => _sizeIn(descriptor),
      );
    } on Object {
      fromFront = null;
    }
    return fromFront ??
        _packageSizeIn(front) ??
        (await factsOf(source)).size;
  }

  /// The size the app's own reader finds in the header at the [front] of
  /// a file ([packagePictureFacts]) — null where it finds none there.
  static CanvasSize? _packageSizeIn(Uint8List front) {
    try {
      final facts = packagePictureFacts(front);
      return CanvasSize(width: facts.width, height: facts.height);
    } on Object {
      return null;
    }
  }

  static CanvasSize _psdSize(Uint8List header) {
    final size = readPsdCanvasSize(header);
    return CanvasSize(width: size.width, height: size.height);
  }

  /// The size and the count of pictures the codec reads off the head of
  /// [buffer]; null where it reads no such file.
  static Future<({CanvasSize size, int pictures})?> _codecFacts(
    ui.ImmutableBuffer buffer,
  ) => _described(
    buffer,
    (descriptor) async =>
        (size: _sizeIn(descriptor), pictures: await picturesIn(descriptor)),
  );

  /// What [read] asks of the codec's description of [buffer]; null where
  /// the codec reads no such file. The buffer and the description are
  /// released here, whichever way this ends.
  static Future<T?> _described<T>(
    ui.ImmutableBuffer buffer,
    Future<T> Function(ui.ImageDescriptor descriptor) read,
  ) async {
    final ui.ImageDescriptor descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
    } on Exception {
      return null;
    } finally {
      buffer.dispose();
    }
    try {
      return await read(descriptor);
    } finally {
      descriptor.dispose();
    }
  }

  static CanvasSize _sizeIn(ui.ImageDescriptor descriptor) =>
      CanvasSize(width: descriptor.width, height: descriptor.height);

  /// How many pictures [descriptor]'s file holds — the codec's to say, from
  /// the file's head: nothing is decoded to count them.
  ///
  /// ⛔ONE count: the import's still-or-animation question
  /// (`openImageFrames`) asks it here too.
  static Future<int> picturesIn(ui.ImageDescriptor descriptor) async {
    final counting = await descriptor.instantiateCodec(
      targetWidth: 1,
      targetHeight: 1,
    );
    try {
      return counting.frameCount;
    } finally {
      counting.dispose();
    }
  }

  /// Up to [length] bytes off the front of [source] — so a Photoshop
  /// document is known, and an image the codec takes still never enters
  /// the heap.
  ///
  /// 🚨SYNCHRONOUS ON PURPOSE: open, read and close in one breath
  /// ([MediaByteSource.readIntoSync]), so the file is never held open
  /// across an event. An awaited open left a handle standing between
  /// turns, and on Windows a file with a handle on it cannot be deleted — a
  /// Drive pick replaced while the import preview was reading it kept its
  /// copy's folder (`ProviderDocuments.letGo` gave up in silence). A few
  /// bytes cost nothing on the thread that asks.
  ///
  /// ↩️ON A WORKER, STILL IN ONE BREATH (F-678, 2026-12-12). 「A few bytes
  /// cost nothing on the thread that asks」 is false for a file a cloud
  /// drive has not brought down: the drive brings it down INSIDE the read.
  /// 🔬검증/서피스, Google Drive for desktop streaming a numbered run of ten
  /// 15.5 MB TGAs: the window stood frozen about 12 s — every picture's
  /// size read here, one after another — and the OS called the app 「応答
  /// なし」. On a worker the screen paints, and the row's wait turns, while
  /// the drive brings them down. The open, read and close are still one
  /// breath — on the worker, with nothing between them; a local file's
  /// front costs about 0.1 ms there (here 0.04 ms, 🔬this Surface, AOT).
  static Future<Uint8List> _frontOf(MediaByteSource source, int length) =>
      onAWorker(() {
        final front = Uint8List(length);
        final landed = source.readIntoSync(front, 0, length);
        return Uint8List.sublistView(front, 0, landed);
      });

  /// [buffer] through the platform codec; throws where it refuses the file
  /// — describing it, or decoding its first frame ([byEngineElsePackage]).
  /// The buffer is released here, whichever way this ends.
  static Future<ImageViewerDocument> _decoded(ui.ImmutableBuffer buffer) async {
    final ui.ImageDescriptor descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
    } finally {
      buffer.dispose();
    }
    // The frame count needs a codec, and a codec needs a size; ask for the
    // smallest legal one so counting an animation costs nothing.
    //
    // 🚨★★★**AND EVERY ROAD OUT OF HERE RELEASES WHAT IT TOOK.** The buffer
    // above already had its `finally`; the descriptor and the probe did not,
    // so an image the engine refused to make a codec for — or whose first
    // frame it refused to decode — leaked BOTH. This is the biggest one of
    // its kind in the app: the header two paragraphs up measures the
    // retained descriptor at 20 MB for an 8000×6000 PNG, against the 256 KB
    // a tile holds. Found by the 2026-09-09 audit of the round that closed
    // the same shape in the decode paths and claimed the family with it.
    ui.Codec? probe;
    try {
      probe = await descriptor.instantiateCodec(targetWidth: 1, targetHeight: 1);
      final frameCount = probe.frameCount;
      // The probe is already going to decode a 1×1 frame; reading its stated
      // duration on the way past is what tells an animation from a still.
      final first = await engineFrameOf(probe);
      final frameGap = first.duration;
      first.image.dispose();
      return ImageViewerDocument._(descriptor, frameCount, frameGap);
    } on Object {
      // ⚠️The descriptor is disposed ONLY on this road. On the other one it
      // becomes the document's own, and disposing it here would hand the
      // caller a handle to nothing.
      descriptor.dispose();
      rethrow;
    } finally {
      probe?.dispose();
    }
  }

  final ui.ImageDescriptor _descriptor;
  final int _frameCount;

  /// The first frame's own duration — an animated image states one per
  /// frame, and this reads frame 0's. ⚠️A GIF whose frames differ will
  /// play at ITS rate rather than each frame's; the alternative is a
  /// per-page schedule, which nothing has asked for.
  final Duration _frameGap;

  @override
  double? get framesPerSecond =>
      _frameCount <= 1 || _frameGap <= Duration.zero
      ? null
      : 1000000 / _frameGap.inMicroseconds;

  @override
  int get pageCount => _frameCount;

  @override
  ui.Size pageSize(int pageIndex) => ui.Size(
    _descriptor.width.toDouble(),
    _descriptor.height.toDouble(),
  );

  @override
  bool get drawnAtAnySize => false;

  /// Where an animation's pages have been read to ([renderPage]).
  late final _walk = CodecWalk(_descriptor);

  /// An animation's pages are read one at a time, in the order asked for
  /// ([CodecWalk]).
  final _reading = Turns(1);

  /// ⚠️An animated codec only walks FORWARD, so reaching frame N means
  /// decoding the ones before it — once: the next page is read on from there
  /// ([CodecWalk]), so a run that plays pays one frame a page. One before it
  /// is read from the first. ↩️Each page was, till 2026-12-30, and a long GIF
  /// played slower the further it went.
  ///
  /// ⚠️Its pages are of the file's own size, whatever is asked for: the
  /// engine scales a still as it decodes it, and no animation (🔬2026-12-30,
  /// a GIF of 6×4 asked for at 3×2 and at 12×8).
  @override
  Future<ui.Image> renderPage(
    int pageIndex, {
    required int width,
    required int height,
  }) async {
    if (_frameCount > 1) {
      return _reading.run(() async => (await _walk.at(pageIndex)).image);
    }
    final codec = await _descriptor.instantiateCodec(
      targetWidth: width,
      targetHeight: height,
    );
    try {
      return (await engineFrameOf(codec)).image;
    } finally {
      codec.dispose();
    }
  }

  /// ⚠️A codec decodes WHOLE images, so a box costs the page at its own
  /// size — the full decode this document otherwise never makes (see the
  /// header). The viewer bills that before it asks.
  @override
  Future<Uint8List> readRegionRgba(
    int pageIndex,
    ({int left, int top, int width, int height}) box,
  ) => readRegionByRenderingPage(this, pageIndex, box);

  @override
  Future<void> dispose() => _reading.run(() async {
    _walk.dispose();
    _descriptor.dispose();
  });
}
