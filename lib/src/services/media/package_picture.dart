/// A picture as the app reads it itself — through the image package's
/// decoders, where the engine's codec, and the platform's decoders behind
/// it, read no such file: a TGA everywhere, a TIFF on Windows' release
/// engine ([byEngineElsePackage]).
///
/// 🗣️유저 2026-12-06 (F-663): 「임포트되는파일 최대한 확장」. Every door that
/// asks the engine's codec for a picture asks this when the codec refuses
/// it — the import (`decodeImageFrames`), the viewer and the import
/// window's rows (`ImageViewerDocument`), a brush tip
/// (`decodeBrushTipImage`). ⚠️What the engine reads stays the engine's:
/// it turns a file's colours by its profile, and this reads none.
library;

import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:image/image.dart' as img;

import '../../core/on_a_worker.dart';
import '../../core/rgba_premultiply.dart';
import 'tga_reading.dart';

/// What [byEngine] reads of a picture through the engine's codec — or,
/// where the codec refuses it ANYWHERE on that road, what [byPackage]
/// reads of it. ONE law for every door that asks the codec (the library's
/// note).
///
/// 🚨ANYWHERE, NOT AT ITS FIRST STEP. The codec refuses a file it has no
/// decoder for when it is asked to describe it, and a file it describes
/// but cannot decode when it is asked for a frame. ↩️Each door asked the
/// app's reader only on the first (2026-12-08), and 🔬검증/서피스 (12-15,
/// the Windows release 1111) found every TIFF refused at the second — four
/// the app wrote (LZW, uncompressed, two Deflate) and one System.Drawing
/// wrote, each 「Exception: Could not decompress image.」: the engine there
/// describes a TIFF and its Impeller decodes none. The 12-08 reading was
/// the Skia tester's (`flutter test`), which decodes one; 🔬12-15 the
/// Surface's Impeller tester (`--enable-impeller`) refuses the same bytes
/// at the same frame, with the same words.
///
/// A refusal is an [Exception], as the codec throws each; an [Error] is a
/// fault, never a file to read another way.
Future<T> byEngineElsePackage<T>(
  Future<T> Function() byEngine,
  Future<T> Function() byPackage,
) async {
  try {
    return await byEngine();
  } on Exception {
    return byPackage();
  }
}

/// [codec]'s next frame — where the engine refuses a picture it described
/// but cannot decode ([byEngineElsePackage]). Each door's road reads its
/// picture's frames here.
Future<ui.FrameInfo> engineFrameOf(ui.Codec codec) =>
    debugEngineFrameOf?.call(codec) ?? codec.getNextFrame();

/// What decodes a frame in place of the engine in a test ([engineFrameOf]),
/// or null. 🧪The tester every run uses (Skia) decodes a TIFF the release's
/// Impeller refuses at its frame (🔬12-15), so a test stands that refusal
/// here to see each door hand the picture to the app's reader.
@visibleForTesting
Future<ui.FrameInfo> Function(ui.Codec codec)? debugEngineFrameOf;

/// The picture file [bytes] through the image package — its [frame] alone,
/// or every frame; a true-colour TGA through the app's own reader
/// ([readTrueColourTga]).
img.Image decodedByPackage(Uint8List bytes, {int? frame}) {
  final decoder = _decoderFor(bytes);
  final decoded =
      (decoder is img.TgaDecoder ? readTrueColourTga(bytes) : null) ??
      decoder?.decode(bytes, frame: frame);
  if (decoded == null) {
    throw const FormatException('Not a picture this reads.');
  }
  if (decoder is img.TgaDecoder) {
    _standAsItsHeadSays(decoded, bytes[17]);
  }
  return decoded;
}

/// [tga] as the package decoded it, turned to stand as its file lays it:
/// the head's last byte, its [descriptor], names the corner the first
/// pixel is at — the top where bit 5 is up, the right where bit 4 is.
///
/// 🔬The package (4.9.1) reads the two bits and goes by neither: it lays
/// every file from the bottom left, and one written from the top down came
/// in upside down (검증/서피스 2026-12-22, card
/// a-tga-written-from-the-top-down-comes-in-upside-down).
void _standAsItsHeadSays(img.Image tga, int descriptor) {
  if (descriptor & 0x20 != 0) {
    _turnUpsideDown(tga);
  }
  if (descriptor & 0x10 != 0) {
    img.flipHorizontal(tga);
  }
}

/// [picture]'s rows in the other order, moved whole — 🔬an A4 sheet at
/// 300 dpi: 12 ms, where the package's `flipVertical` moves each pixel's
/// channels apart and takes 0.4 s, four times the file's own reading.
void _turnUpsideDown(img.Image picture) {
  final bytes = picture.toUint8List();
  final stride = picture.rowStride;
  final held = Uint8List(stride);
  var top = 0;
  var bottom = (picture.height - 1) * stride;
  while (top < bottom) {
    held.setRange(0, stride, bytes, top);
    bytes
      ..setRange(top, top + stride, bytes, bottom)
      ..setRange(bottom, bottom + stride, held);
    top += stride;
    bottom -= stride;
  }
}

/// How big the picture file [bytes] is and how many pictures it holds,
/// off its header — never decoded. Throws where the package reads no such
/// file, as [decodedByPackage] does.
({int width, int height, int pictures}) packagePictureFacts(
  Uint8List bytes,
) {
  final info = _decoderFor(bytes)?.startDecode(bytes);
  if (info == null) {
    throw const FormatException('Not a picture this reads.');
  }
  return (width: info.width, height: info.height, pictures: info.numFrames);
}

/// The frames of the picture file [bytes] through the image package, each
/// straight RGBA8 with how long it shows.
List<({Uint8List rgba, int width, int height, Duration duration})>
readFramesByPackage(Uint8List bytes) => [
  for (final frame in decodedByPackage(bytes).frames)
    (
      rgba: straightRgba8(frame),
      width: frame.width,
      height: frame.height,
      duration: Duration(milliseconds: frame.frameDuration),
    ),
];

/// The first picture of the file [bytes] as straight RGBA8, read through
/// the image package on a worker.
Future<({Uint8List rgba, int width, int height})> readPictureByPackage(
  Uint8List bytes,
) {
  final sent = TransferableTypedData.fromList([bytes]);
  return onAWorker(() {
    final picture = decodedByPackage(
      sent.materialize().asUint8List(),
      frame: 0,
    );
    return (
      rgba: straightRgba8(picture),
      width: picture.width,
      height: picture.height,
    );
  });
}

/// The image package's decoder for [bytes], of the ones the app reads
/// with — each that knows its file by a signature, then a TGA, only where
/// its header says one ([_saysTga]).
///
/// 🚨⛔NOT THE PACKAGE'S OWN SEARCH (`findDecoderForData`). It takes any
/// file whose seventeenth byte reads as a bit depth for a TGA, which
/// carries no signature, and an all-zero head for an icon (🔬12-08) — so
/// a PPM whose pixels fall so, a JPEG XL codestream on a device that reads
/// none, a broken file, would be laid as noise or sized at nothing rather
/// than refused. What this leaves out the app never reads here: an icon
/// is the engine's on every platform, a Photoshop document has its own
/// reader, and the media pool names no EXR or PVR.
img.Decoder? _decoderFor(Uint8List bytes) {
  for (final decoder in <img.Decoder>[
    img.JpegDecoder(),
    img.PngDecoder(),
    img.GifDecoder(),
    img.WebPDecoder(),
    img.TiffDecoder(),
    img.BmpDecoder(),
    img.PnmDecoder(),
  ]) {
    if (decoder.isValidFile(bytes)) {
      return decoder;
    }
  }
  final tga = img.TgaDecoder();
  return _saysTga(bytes) && tga.isValidFile(bytes) ? tga : null;
}

/// Whether [bytes] begin as a TGA's header does: no colour map or one,
/// and a kind of picture TGA names — colour-mapped, true-colour or grey,
/// plain or run-length.
bool _saysTga(Uint8List bytes) =>
    bytes.length >= 18 &&
    bytes[1] <= 1 &&
    const {1, 2, 3, 9, 10, 11}.contains(bytes[2]);

/// [frame] as straight RGBA8 — the package's own bytes where they are that
/// already, a converted copy's where not; this changes them either way: a
/// pixel left fully clear is all zero, as the engine hands one back.
Uint8List straightRgba8(img.Image frame) {
  final rgba =
      frame.format == img.Format.uint8 &&
          frame.numChannels == 4 &&
          !frame.hasPalette
      ? frame
      : frame.convert(format: img.Format.uint8, numChannels: 4, alpha: 255);
  final bytes = rgba.getBytes(order: img.ChannelOrder.rgba);
  zeroFullyClearPixels(bytes);
  return bytes;
}
