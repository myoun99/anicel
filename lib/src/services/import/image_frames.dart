import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../core/turns.dart';
import '../media/colour_profile.dart' show readsTheColoursOf, startsLikeJpeg;
import '../media/image_viewer_document.dart' show ImageViewerDocument;
import '../media/package_picture.dart'
    show byEngineElsePackage, engineFrameOf, packagePictureFacts;
import '../photoshop/psd_image.dart';
import '../photoshop/psd_reader.dart' show looksLikePsdBytes;
import 'cel_picture.dart';

/// One decoded source frame (GIF frames carry their delay; stills have
/// [duration] zero).
typedef DecodedImageFrame = ({CelPicture picture, Duration duration});

/// A picture file's frames, open — read as each is asked for ([at]), and
/// none kept.
///
/// 🚨★★★**A FILE'S FRAMES ARE NEVER HELD TOGETHER.** ↩️Till 2026-12-30 every
/// door had them all decoded into a list first: 🔬a GIF of 300 frames of
/// 960×540 (the Surface, profile) took the app from 1,342 to 3,087 MB, the
/// GPU's share from 632 to 2,015, as the count and the size of its frames
/// grow — and an IN/OUT of ten of them as much (card an-animated-picture-is-
/// unrolled-whole-as-it-comes-in).
abstract interface class ImageFrames {
  /// How many the file says it holds.
  int get count;

  /// The [index]th, its picture whoever asks's own to let go of. Asked in
  /// the file's order, each is decoded once; one before the last asked for
  /// has the file read from its first again. Throws where it does not read.
  Future<DecodedImageFrame> at(int index);

  /// Lets go of the file, once nothing is asked for any more.
  void dispose();
}

/// [bytes]' frames, open (PNG/JPEG = one, GIF = many) — through the platform
/// codec, the repo's established recipe (decodeBrushTipImage does the
/// single-frame version). Its first is read as it opens: a file that does
/// not read says so here. The caller's to let go of ([ImageFrames.dispose]).
///
/// A Photoshop document takes the one detour: no platform decodes it (iOS
/// appearing to was an accident of Apple's picker and Apple's codec), so it
/// is the app's to read, and arrives as the one frame its merged picture
/// makes, laid where its file is read ([FilePicture]).
///
/// A picture the engine's codec refuses — no decoder of its own, nor of
/// the platform's it hands such a file to, reads it — is the app's to read
/// ([_framesReadByTheApp]), wherever on its road the codec refuses it
/// ([byEngineElsePackage]): a TGA, a TIFF on Windows (F-663). ↩️Such a
/// file failed the import until 2026-12-08, and one the codec described
/// but did not decode until 2026-12-15.
///
/// A picture longer on a side than this device's engine hands back
/// ([pictureSideLimit]) never reaches the codec: it is the app's to read,
/// at its own size ([_readWithoutTheCodec]).
///
/// Nor does a still PNG or JPEG, at any size ([readsTheColoursOf]): its
/// colours turned as the engine turns them (`colour_profile.dart`), it is
/// laid where its file is read ([FilePicture]) and the isolate that paints
/// holds none of its pixels. 🗣️유저 2026-11-14
/// (a-raster-import-goes-gpu-cpu-gpu-cpu-Q1): 「프로파일대로 바꿔 읽는다
/// (크기 상관없이)」 — the one law the engine's road and the app's were
/// split on, by size. ↩️One within the side was the engine's: decoded,
/// rastered back and cut on the isolate that paints.
/// ⚠️The image package decodes a JPEG several times slower than the engine
/// (🔬12 MP on the Surface, 2026-11-14: 750–940 ms against 110–210 ms) —
/// on a worker, so nothing stops, but such an import ends later.
Future<ImageFrames> openImageFrames(Uint8List bytes) =>
    _open(bytes, byTheApp: _framesReadByTheApp);

/// The first picture of the file [bytes] — a numbered run's cel is a still —
/// as [openImageFrames] reads it, but one the engine's codec refuses is left
/// as its file too, to be read where it is laid ([FilePicture]): a run lands
/// once each of its pictures has read, so one that breaks off is said in time
/// there, as a PNG that does is. Null where the file holds none.
///
/// 🔬A run of 83 TGAs of 2340×1652 (2026-12-23, Surface Pro 11, `flutter
/// test`) took 3.2–3.4 s at three, four, six and eight read at once: each
/// crossed whole from its worker, 15 MB, to be printed and cut on the isolate
/// that paints.
Future<CelPicture?> decodeStillPicture(Uint8List bytes) async {
  final frames = await _open(bytes, byTheApp: _stillLeftAsItsFile);
  try {
    return frames.count == 0 ? null : (await frames.at(0)).picture;
  } finally {
    frames.dispose();
  }
}

/// [openImageFrames], a file the engine's codec refuses read [byTheApp].
Future<ImageFrames> _open(
  Uint8List bytes, {
  required Future<ImageFrames> Function(Uint8List bytes) byTheApp,
}) async {
  if (looksLikePsdBytes(bytes)) {
    final (left: _, top: _, :width, :height) = psdMergedPicture(bytes).at;
    return _asItsFile(bytes, width: width, height: height);
  }
  return byEngineElsePackage(
    () => _framesOnTheEnginesRoad(bytes),
    () => byTheApp(bytes),
  );
}

/// [bytes]' frames as the engine's codec describes them — decoded by it,
/// or as their file where the app reads it ([openImageFrames]). Throws
/// where the codec refuses the file, or its first frame.
Future<ImageFrames> _framesOnTheEnginesRoad(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final ui.ImageDescriptor descriptor;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
  } finally {
    buffer.dispose();
  }
  try {
    final count = await ImageViewerDocument.picturesIn(descriptor);
    final read = await _readWithoutTheCodec(bytes, descriptor, count);
    if (read == null) {
      final frames = _CodecFrames(bytes, descriptor, count);
      await frames._readTheFirst();
      return frames;
    }
    descriptor.dispose();
    return read;
  } on Object {
    descriptor.dispose();
    rethrow;
  }
}

/// The frames of [bytes] — [count] of them, as [descriptor] describes it —
/// where the app reads them though the codec knows the file: a still whose
/// colours it reads ([readsTheColoursOf]) and any picture past the engine's
/// side, a still laid where its file is read ([FilePicture]), an animation
/// read now. Null where they are the codec's to decode.
Future<ImageFrames?> _readWithoutTheCodec(
  Uint8List bytes,
  ui.ImageDescriptor descriptor,
  int count,
) async {
  final ui.ImageDescriptor(:width, :height) = descriptor;
  final past = isPastTheSide(width, height, await pictureSideLimit());
  if (count <= 1 && (past || readsTheColoursOf(bytes))) {
    return _asItsFile(bytes, width: width, height: height);
  }
  return past ? await _framesReadByTheApp(bytes) : null;
}

/// The frames of [_descriptor]'s picture through the engine's codec, at its
/// own size: one is decoded as it is asked for, those before it on the way
/// — a frame says only what changed from the last — and let go of. From one
/// the codec refuses on they are the app's reader's ([_byTheApp]).
final class _CodecFrames implements ImageFrames {
  _CodecFrames(this._bytes, this._descriptor, this.count);

  final Uint8List _bytes;
  final ui.ImageDescriptor _descriptor;

  @override
  final int count;

  ui.Codec? _codec;

  /// The frame [_codec] hands out next.
  int _next = 0;

  /// The file's first, read as it opened ([_readTheFirst]), till it is asked
  /// for or passed.
  DecodedImageFrame? _first;

  ImageFrames? _byTheApp;

  /// The codec hands out one frame at a time: two asked for at once are
  /// read in the order they were.
  final _reading = Turns(1);

  Future<void> _readTheFirst() async => _first = await _decoded(0);

  @override
  Future<DecodedImageFrame> at(int index) => _reading.run(() async {
    if (_byTheApp case final frames?) {
      return frames.at(index);
    }
    final first = _first;
    _first = null;
    if (first != null && index == 0) {
      return first;
    }
    first?.picture.dispose();
    try {
      return await _decoded(index);
    } on Exception {
      return (_byTheApp = await _framesReadByTheApp(_bytes)).at(index);
    }
  });

  Future<DecodedImageFrame> _decoded(int index) async {
    if (index < _next) {
      _codec?.dispose();
      _codec = null;
      _next = 0;
    }
    final codec = _codec ??= await _descriptor.instantiateCodec();
    while (true) {
      final frame = await engineFrameOf(codec);
      _next += 1;
      if (_next > index) {
        return (
          picture: EnginePicture(frame.image),
          duration: frame.duration,
        );
      }
      frame.image.dispose();
    }
  }

  @override
  void dispose() {
    _first?.picture.dispose();
    _codec?.dispose();
    _descriptor.dispose();
  }
}

/// Frames that hold nothing of the engine's — a file laid where it is read,
/// pixels the app read itself: handed out as often as they are asked for.
///
/// ⚠️A file that breaks off may say it holds more than the app reads of it
/// (🔬a GIF of six cut at a third: the codec says three and decodes two, the
/// image package reads two). A frame past them is refused, as the file is
/// where it breaks off elsewhere: never fewer frames than it said, unsaid.
final class _FramesInHand implements ImageFrames {
  const _FramesInHand(this._frames);

  final List<DecodedImageFrame> _frames;

  @override
  int get count => _frames.length;

  @override
  Future<DecodedImageFrame> at(int index) async => index < _frames.length
      ? _frames[index]
      : throw FormatException('The picture breaks off before frame $index.');

  @override
  void dispose() {}
}

/// [bytes]' frames read by the app itself, on a worker
/// ([readFramesInWorker]).
///
/// ⚠️All of them, held in hand: the image package reads an animation whole.
/// What comes here is what the engine reads none of.
Future<ImageFrames> _framesReadByTheApp(Uint8List bytes) async =>
    _FramesInHand([
      for (final frame in await readFramesInWorker(bytes))
        (picture: frame.picture, duration: frame.duration),
    ]);

/// [bytes]' first picture as its file, at the size its head says — but a
/// JPEG's read now ([_framesReadByTheApp]): its EXIF may stand it off that
/// size.
Future<ImageFrames> _stillLeftAsItsFile(Uint8List bytes) async {
  if (startsLikeJpeg(bytes)) {
    return _framesReadByTheApp(bytes);
  }
  final said = packagePictureFacts(bytes);
  return _asItsFile(bytes, width: said.width, height: said.height);
}

/// The still picture [bytes] as its file, read when it is laid
/// ([FilePicture]).
ImageFrames _asItsFile(
  Uint8List bytes, {
  required int width,
  required int height,
}) => _FramesInHand([
  (
    picture: FilePicture(bytes, width: width, height: height),
    duration: Duration.zero,
  ),
]);
