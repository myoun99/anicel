/// A picture as an import lays it on cels — decoded by the engine, or, past
/// the side this device's engine hands a picture back at, read by the app
/// itself and never made one GPU image whole.
///
/// 🗣️유저 2026-10-18 (a-picture-past-the-texture-limit-is-decoded-squashed
/// -Q1): 「원본 해상도 그대로 — GPU 를 거치지 않는 디코더로 블록씩 읽는다」 ·
/// 「메모리/시간관련 대가는 최대한 개선하면서 해결」. 🔬Measured 10-18 on the
/// Surface (Impeller): the engine's decoder hands a picture past 16384 a
/// side back with each side past it cut to 16384 on its own — 20000×1080
/// came back 16384×1080, squashed — while the file's header says its own
/// size. A movie's frame is read where the movie is decoded, at every size
/// ([MovieFramePicture]).
///
/// 🗣️유저 2026-11-14 (a-raster-import-goes-gpu-cpu-gpu-cpu-Q1): 「프로파일
/// 대로 바꿔 읽는다(크기 상관없이)」 — a still PNG or JPEG whose colours
/// the app reads as the engine does is the app's at every size
/// (`readsTheColoursOf`), so the isolate that paints holds none of its
/// pixels. ↩️A picture within the side kept the engine's road; one the app
/// cannot read the colours of still does.
library;

import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:image/image.dart' as img;

import '../../core/made_once.dart';
import '../../core/on_a_worker.dart';
import '../../core/rgba_premultiply.dart';
import '../../models/canvas_size.dart';
import '../../native/qa_image_decoder.dart';
import '../../native/qa_video_decoder.dart' show QaVideoInfo;
import '../media/colour_profile.dart';
import '../media/jpeg_head.dart' show startsLikeJpeg;
import '../media/package_picture.dart';
import '../media/png_reading.dart';
import '../media/video_decode_worker.dart';
import '../persistence/brush_drawing_binary_codec.dart' show AnicelLaidCel;
import '../photoshop/psd_image.dart' show psdMergedPicture;
import '../photoshop/psd_reader.dart' show looksLikePsdBytes;
import '../straight_rgba_image.dart';
import 'picture_print.dart';
import 'tile_cutter.dart';

/// The longest side this device's engine hands a decoded picture back at:
/// a picture longer on either side is held off it ([FilePicture],
/// [PixelsPicture]). Measured once — one raw row too long for any engine,
/// uploaded, and the width it comes back at — as the 10-18 measurement
/// read it; a row the engine refuses measures no side at all.
///
/// 🧪The test engine cuts nothing (65536×1 comes back whole — measured
/// 10-20), so a test names the side ([debugPictureSideLimit]); every test
/// stands at that one (`flutter_test_config.dart`), as a `testWidgets`
/// clock never waits the measurement out.
///
/// ↩️A compose past it was held in pieces inside it too (`piecesOver`,
/// 🗣️유저 2026-10-21, a-cel-past-the-device-side-composes-smaller-Q1 「나눠
/// 든다」 — playback and export show the file's pixels as they are), the
/// side read once after the first frame for a compose inside a build, till
/// every row stood on the engine's tiles and the Flutter chain went
/// (the-flutter-fx-chain-is-a-second-chain).
Future<int> pictureSideLimit() {
  final named = debugPictureSideLimit;
  if (named != null) {
    return Future<int>.value(named);
  }
  return _measuredSide.of(_measureSide);
}

/// The side a test stands this device's engine at, in place of
/// [pictureSideLimit]'s measurement — or null.
@visibleForTesting
int? debugPictureSideLimit;

final _measuredSide = MadeOnce<int>();

/// Longer than any engine's side: a row this long that comes back whole
/// says the engine cuts nothing a picture could be.
const int _probeSide = 1 << 16;

Future<int> _measureSide() async {
  try {
    final row = await uploadRawRgba(
      Uint8List(_probeSide * 4),
      width: _probeSide,
      height: 1,
    );
    try {
      return row.width;
    } finally {
      row.dispose();
    }
  } on Object {
    return _probeSide;
  }
}

/// Whether a picture of [width] × [height] is past [side] — held off the
/// engine.
bool isPastTheSide(int width, int height, int side) =>
    width > side || height > side;

/// A picture an import lays on cels ([layCelPicture]): its own size, its
/// pixels as straight RGBA ([straightRgba]) and the letting go of what it
/// holds.
sealed class CelPicture {
  const CelPicture();

  int get width;
  int get height;

  CanvasSize get size => CanvasSize(width: width, height: height);

  /// Every pixel, row after row, as straight RGBA.
  Future<Uint8List> straightRgba();

  void dispose();
}

/// A picture the engine holds: a file within its side the app does not
/// read ([FilePicture]), decoded by it, or a picture it drew (a text's
/// letters, a cel composed to be moved).
final class EnginePicture extends CelPicture {
  const EnginePicture(this.image);

  final ui.Image image;

  @override
  int get width => image.width;

  @override
  int get height => image.height;

  @override
  Future<Uint8List> straightRgba() => straightRgbaOf(image);

  @override
  void dispose() => image.dispose();
}

/// A still picture as its file — a PNG or a JPEG whose colours the app
/// reads or a Photoshop document, at any size, or any other past the
/// engine's side: read by the
/// app's own decoder when it is laid ([readFileRows]), so the picture is
/// never held — laid 1:1 its rows go straight into the cel's tiles
/// ([cutFileInWorker]).
final class FilePicture extends CelPicture {
  const FilePicture(this.bytes, {required this.width, required this.height});

  /// The file, as it was read.
  final Uint8List bytes;

  @override
  final int width;

  @override
  final int height;

  @override
  Future<Uint8List> straightRgba() async =>
      (await readFileInWorker(this)).rgba;

  @override
  void dispose() {}
}

/// A picture whose pixels are in hand — an animation's frame past the
/// engine's side, a file read whole to be resampled: straight RGBA, row
/// after row.
final class PixelsPicture extends CelPicture {
  const PixelsPicture(this.rgba, {required this.width, required this.height});

  final Uint8List rgba;

  @override
  final int width;

  @override
  final int height;

  @override
  Future<Uint8List> straightRgba() async => rgba;

  @override
  void dispose() {}

  /// Each row, top to bottom, handed to [row] where it lies.
  void rows(RowSink row) => eachRgbaRow(rgba, width, height, row);
}

/// Frame [index] of the movie [token] names on [backend] — [info] its
/// facts — read where the movie is decoded: a lay has it cut into tiles
/// there ([cut], [VideoDecodeBackend.cutFrame]) — the cel's own where it
/// copies the frame, the frame's own where it resamples them — so the frame
/// never comes to this isolate to be laid.
///
/// ONE read of a movie frame as a picture: a movie row's cel on the canvas
/// (`movie_cel_hydrator`) and the door that bakes a movie's frames
/// (`project_import_doors`) each asked for the straight frame and made
/// their picture of it here, premultiplying it on the isolate that paints.
///
/// 🚨★★★ONE ROAD AT EVERY SIZE (2026-11-14, card a-raster-import-goes-gpu-
/// cpu-gpu-cpu — 관제: 「가져오기에서 UI 가 그림 바이트를 만지는 일이 0」).
/// ↩️A frame within the engine's side was asked for premultiplied, uploaded
/// as an engine image and laid from it — a raster of it read back, cut
/// here, laid on the engine and read back again — every frame a movie row
/// shows; past the side it was read straight and cut here. Its bytes are
/// the decoder's either way: straight, the app's storage convention.
///
/// A frame the decoder does not give is said when it is laid
/// ([MovieFrameUnread]).
final class MovieFramePicture extends CelPicture {
  const MovieFramePicture(this.backend, this.token, this.index, this.info);

  final VideoDecodeBackend backend;
  final int token;
  final int index;
  final QaVideoInfo info;

  @override
  int get width => info.width;

  @override
  int get height => info.height;

  /// The frame cut into [cut]'s tiles where it is decoded.
  Future<AnicelLaidCel> cut(PictureCut cut) async {
    final tiles = await backend.cutFrame(token, index, tileCutOf(cut));
    if (tiles == null) {
      throw MovieFrameUnread(index);
    }
    return laidCelOf(cut.layout, tiles);
  }

  @override
  Future<Uint8List> straightRgba() async {
    final rgba = await backend.frame(token, index);
    if (rgba == null) {
      throw MovieFrameUnread(index);
    }
    return rgba;
  }

  @override
  void dispose() {}
}

/// A movie frame its decoder did not give ([MovieFramePicture]).
final class MovieFrameUnread implements Exception {
  const MovieFrameUnread(this.index);

  final int index;

  @override
  String toString() => 'Movie frame $index did not decode.';
}

/// [picture]'s file read on a worker and cut into tile blocks there — the
/// cel-thaw's road (`layCelInWorker`): the main isolate copies nothing and
/// the picture is never held whole, only its tiles and the row of them
/// under way.
Future<AnicelLaidCel> cutFileInWorker(FilePicture picture, PictureCut cut) {
  final sent = TransferableTypedData.fromList([picture.bytes]);
  final width = picture.width;
  final height = picture.height;
  final where = tileCutOf(cut);
  return onAWorker(
    () => laidCelOf(
      cut.layout,
      TileCutter.cutting(
        where,
        width,
        (row) => readFileRows(
          sent.materialize().asUint8List(),
          width: width,
          height: height,
          row: row,
        ),
      ),
    ),
  );
}

/// [picture]'s file read on a worker as [cutFileInWorker] reads it, and off
/// that one read what its pixels print as ([printOf]) — with the tiles [cut]
/// makes of it, or none where it is not cut.
Future<({PicturePrint print, AnicelLaidCel? cel})> printFileInWorker(
  FilePicture picture, {
  PictureCut? cut,
}) {
  final sent = TransferableTypedData.fromList([picture.bytes]);
  final width = picture.width;
  final height = picture.height;
  return onAWorker(() {
    final printer = PicturePrinter();
    void read(RowSink row) => readFileRows(
      sent.materialize().asUint8List(),
      width: width,
      height: height,
      row: (y, rgba) {
        printer.add(y, rgba);
        row(y, rgba);
      },
    );
    if (cut == null) {
      read((_, _) {});
      return (print: printer.print, cel: null);
    }
    final tiles = TileCutter.cutting(tileCutOf(cut), width, read);
    return (print: printer.print, cel: laidCelOf(cut.layout, tiles));
  });
}

/// What says [picture] is another one again, and folds into its hold: every
/// byte of its pixels ([PicturePrinter]), a row at a time as a file's are read
/// — so one picture prints one way, whichever reader its file has.
///
/// 🐛One pixel of every four was read — on a picture a multiple of four
/// wide, the same columns of every row — so a picture that differed only
/// between them was taken for the one before and never came in, with
/// nothing said (검증 2026-12-22).
Future<PicturePrint> printOf(CelPicture picture) async {
  if (picture is FilePicture) {
    return (await printFileInWorker(picture)).print;
  }
  final printer = PicturePrinter();
  eachRgbaRow(
    await picture.straightRgba(),
    picture.width,
    picture.height,
    printer.add,
  );
  return printer.print;
}

/// [picture]'s file read whole on a worker — every pixel of it, for a lay
/// that resamples it.
Future<PixelsPicture> readFileInWorker(FilePicture picture) {
  final sent = TransferableTypedData.fromList([picture.bytes]);
  final width = picture.width;
  final height = picture.height;
  return onAWorker(() {
    final rgba = Uint8List(width * height * 4);
    final stride = width * 4;
    readFileRows(
      sent.materialize().asUint8List(),
      width: width,
      height: height,
      row: (y, row) => rgba.setRange(y * stride, (y + 1) * stride, row),
    );
    return PixelsPicture(rgba, width: width, height: height);
  });
}

/// [picture]'s pixels cut into tile blocks here — for pixels already in
/// hand ([cutFileInWorker]'s cut, by the same [TileCutter]).
AnicelLaidCel cutPixels(PixelsPicture picture, PictureCut cut) => laidCelOf(
  cut.layout,
  cutRgbaRows(
    picture.rgba,
    width: picture.width,
    height: picture.height,
    cut: tileCutOf(cut),
  ),
);

/// Every row of the picture file [bytes] — [width] × [height], as its
/// header said — as straight RGBA8, top to bottom: a PNG's as they are
/// inflated ([readPngRows]); a JPEG's by the engine's own decoder
/// ([QaImageDecoder.readJpegRows]), turned by its EXIF as the engine turns
/// it; a Photoshop document's merged picture as it is unpacked
/// ([psdMergedPicture]), in the colours it has; any other picture's through
/// the image package — each row turned to
/// sRGB's colours by what the file says of its own ([toSrgbOf]), as the
/// engine's decoder turns them.
///
/// 🗣️유저 2026-11-15 (a-raster-import-goes-gpu-cpu-gpu-cpu-Q2) 「빠른 JPEG
/// 디코더를 들인다」. ↩️A JPEG went through the image package too, which
/// turned it by its EXIF as the engine does (measured 10-20) — 0.80–0.83 s
/// for 4000×3000 on the Surface.
///
/// Throws when the file reads to another size than it said.
void readFileRows(
  Uint8List bytes, {
  required int width,
  required int height,
  required void Function(int y, Uint8List rgba) row,
}) {
  if (looksLikePsdBytes(bytes)) {
    final merged = psdMergedPicture(bytes);
    _expectSize(merged.at.width, merged.at.height, width, height);
    merged.rows(merged.all, row: row);
    return;
  }
  final toSrgb = toSrgbOf(bytes);
  final turned = toSrgb == null
      ? row
      : (int y, Uint8List rgba) {
          toSrgb.row(rgba);
          row(y, rgba);
        };
  final png = readPngHeader(bytes);
  if (png != null && !png.interlaced) {
    _expectSize(png.width, png.height, width, height);
    readPngRows(bytes, turned);
    return;
  }
  if (startsLikeJpeg(bytes)) {
    QaImageDecoder.readJpegRows(
      bytes,
      sized: (shownWidth, shownHeight) =>
          _expectSize(shownWidth, shownHeight, width, height),
      row: turned,
    );
    return;
  }
  final frame = decodedByPackage(bytes, frame: 0);
  _expectSize(frame.width, frame.height, width, height);
  _rowsOf(frame, turned);
}

void _expectSize(int width, int height, int saidWidth, int saidHeight) {
  if (width != saidWidth || height != saidHeight) {
    throw FormatException(
      'A picture said ${saidWidth}x$saidHeight and read ${width}x$height.',
    );
  }
}

/// [frame]'s rows as straight RGBA8, top to bottom. An eight-bit RGB or
/// RGBA picture — a BMP — is read a row at a time where the package
/// decoded it, so it is held once; any other is converted whole first.
void _rowsOf(img.Image frame, void Function(int y, Uint8List rgba) row) {
  if (frame.format != img.Format.uint8 ||
      frame.hasPalette ||
      frame.numChannels < 3) {
    PixelsPicture(
      straightRgba8(frame),
      width: frame.width,
      height: frame.height,
    ).rows(row);
    return;
  }
  final channels = frame.numChannels;
  final bytes = frame.toUint8List();
  final rgba = Uint8List(frame.width * 4)..fillRange(0, frame.width * 4, 255);
  for (var y = 0; y < frame.height; y += 1) {
    final at = y * frame.rowStride;
    if (channels == 4) {
      rgba.setRange(0, rgba.length, bytes, at);
      zeroFullyClearPixels(rgba);
    } else {
      for (var to = 0, from = at; to < rgba.length; to += 4, from += 3) {
        rgba[to] = bytes[from];
        rgba[to + 1] = bytes[from + 1];
        rgba[to + 2] = bytes[from + 2];
      }
    }
    row(y, rgba);
  }
}

/// The frames of the picture file [bytes] read by the app itself, on a
/// worker ([readFramesByPackage]) — an animation past the engine's side,
/// or a picture the engine's codec refused.
Future<List<({PixelsPicture picture, Duration duration})>>
readFramesInWorker(Uint8List bytes) {
  final sent = TransferableTypedData.fromList([bytes]);
  return onAWorker(
    () => [
      for (final frame in readFramesByPackage(
        sent.materialize().asUint8List(),
      ))
        (
          picture: PixelsPicture(
            frame.rgba,
            width: frame.width,
            height: frame.height,
          ),
          duration: frame.duration,
        ),
    ],
  );
}
