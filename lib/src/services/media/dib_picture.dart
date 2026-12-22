import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package_picture.dart' show decodedByPackage;
import 'png_writing.dart';

/// The PNG file of [dib] — a picture as the Windows clipboard holds one
/// (`CF_DIB`: a bitmap file but for the file's own head) — of three
/// channels: a bitmap's fourth byte says nothing, whatever stands in it.
///
/// Made a PNG as it is brought in: it is kept inside the project as the
/// file it came in as, and a screen's bitmap is tens of megabytes.
Uint8List pngOfDib(Uint8List dib) {
  final picture = decodedByPackage(
    bmpFileOfDib(dib),
    frame: 0,
  ).convert(format: img.Format.uint8, numChannels: 3);
  return encodeStillPng(
    width: picture.width,
    height: picture.height,
    colourType: pngRgb,
    imageData: pngDeflated(
      pngUnfiltered(
        picture.getBytes(order: img.ChannelOrder.rgb),
        picture.width * 3,
      ),
    ),
  );
}

/// [dib] with the head a bitmap file opens with (`BITMAPFILEHEADER`), which
/// says where its pixels begin: after its header, the channel masks one of
/// the first kind is followed by, and its colours.
Uint8List bmpFileOfDib(Uint8List dib) {
  const fileHead = 14;
  final says = ByteData.sublistView(dib);
  final header = says.getUint32(0, Endian.little);
  final depth = says.getUint16(14, Endian.little);
  final masks = header != 40
      ? 0
      : switch (says.getUint32(16, Endian.little)) {
          _bitfields => 12,
          _alphaBitfields => 16,
          _ => 0,
        };
  final said = says.getUint32(32, Endian.little);
  final colours = said == 0 && depth <= 8 ? 1 << depth : said;
  final head = ByteData(fileHead)
    ..setUint16(0, 0x4D42, Endian.little)
    ..setUint32(2, fileHead + dib.length, Endian.little)
    ..setUint32(10, fileHead + header + masks + colours * 4, Endian.little);
  return (BytesBuilder(copy: false)
        ..add(head.buffer.asUint8List())
        ..add(dib))
      .takeBytes();
}

/// [rgba] — straight, top-down — as a PNG file of four channels.
Uint8List pngOfStraightRgba(Uint8List rgba, int width, int height) =>
    encodeStillPng(
      width: width,
      height: height,
      colourType: pngRgba,
      imageData: pngDeflated(pngUnfiltered(rgba, width * 4)),
    );

/// [rgba] — straight, top-down — as a DIB over white: for the programs that
/// take no PNG off the clipboard, what is clear shows as paper. Its fourth
/// byte is full, for the ones that read that as how solid a pixel is.
Uint8List dibOverWhite(Uint8List rgba, int width, int height) {
  final dib = Uint8List(40 + width * height * 4);
  ByteData.sublistView(dib)
    ..setUint32(0, 40, Endian.little)
    ..setInt32(4, width, Endian.little)
    ..setInt32(8, height, Endian.little)
    ..setUint16(12, 1, Endian.little)
    ..setUint16(14, 32, Endian.little);
  // A bitmap's rows go from the bottom up.
  for (var row = 0; row < height; row += 1) {
    var to = 40 + (height - 1 - row) * width * 4;
    var from = row * width * 4;
    for (var column = 0; column < width; column += 1) {
      final alpha = rgba[from + 3];
      final paper = 255 * (255 - alpha);
      dib[to] = (rgba[from + 2] * alpha + paper + 127) ~/ 255;
      dib[to + 1] = (rgba[from + 1] * alpha + paper + 127) ~/ 255;
      dib[to + 2] = (rgba[from] * alpha + paper + 127) ~/ 255;
      dib[to + 3] = 255;
      to += 4;
      from += 4;
    }
  }
  return dib;
}

/// `BI_BITFIELDS` · `BI_ALPHABITFIELDS` (wingdi.h).
const int _bitfields = 3;
const int _alphaBitfields = 6;
