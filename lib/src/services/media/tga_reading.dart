/// A true-colour TGA read by the app itself — the counterpart of what
/// `still_file_writing.dart` writes.
///
/// 🗣️F-679 (유저 2026-12-09, a run of 84 TGAs): 「임포트하는중도 빠르게
/// 할수있으면 좋고」. 🔬The image package lays one through a call for each
/// channel of each pixel: 32 ms for 2340×1652 of 32 bits, 9 ms here (AOT,
/// Surface Pro 11, 2026-12-23).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const int _headBytes = 18;
const int _plain = 2;
const int _runLength = 10;

/// The picture [tga] holds, a file whose head the image package takes for a
/// TGA's — laid from the bottom left whatever corner that head names, as the
/// package lays each. Null where its pixels are not colours of 24 or 32
/// bits, which are the package's to read.
///
/// Read as the package reads it to the last case: a file that ends inside a
/// pixel throws, and one that ends between two packets leaves what is past
/// it clear.
img.Image? readTrueColourTga(Uint8List tga) {
  final kind = tga[2];
  final depth = tga[16] >> 3;
  if ((kind != _plain && kind != _runLength) || (depth != 3 && depth != 4)) {
    return null;
  }
  final width = tga[12] | tga[13] << 8;
  final height = tga[14] | tga[15] << 8;
  final picture = img.Image(width: width, height: height, numChannels: 4);
  final bytes = picture.toUint8List();
  final laying = _Laying(
    tga,
    depth: depth,
    pixels: bytes.buffer.asUint32List(bytes.offsetInBytes, width * height),
    width: width,
  );
  final at = _headBytes + tga[0];
  kind == _runLength ? laying.packets(at) : laying.rows(at);
  return picture;
}

/// The colours of [tga] — blue first, [depth] bytes each — laid as RGBA on
/// [pixels], rows of [width] from the bottom one up.
final class _Laying {
  _Laying(
    this.tga, {
    required this.depth,
    required this.pixels,
    required this.width,
  });

  final Uint8List tga;
  final int depth;
  final Uint32List pixels;
  final int width;

  /// The rows that lie from [at] on, one after another.
  void rows(int at) {
    var from = at;
    for (var end = pixels.length; end > 0; end -= width) {
      _lay(from, end - width, width);
      from += width * depth;
    }
  }

  /// The packets that lie from [at] on. One may run past its row's end,
  /// though no writer should let it.
  void packets(int at) {
    var from = at;
    var row = pixels.length - width;
    var x = 0;
    while (pixels.isNotEmpty && row >= 0 && from < tga.length) {
      final packet = tga[from];
      from += 1;
      final repeats = packet & 0x80 != 0;
      for (var left = (packet & 0x7F) + 1; left > 0 && row >= 0;) {
        final span = math.min(left, width - x);
        final to = row + x;
        _lay(from, to, repeats ? 1 : span);
        if (repeats) {
          pixels.fillRange(to + 1, to + span, pixels[to]);
        } else {
          from += span * depth;
        }
        left -= span;
        x += span;
        if (x == width) {
          x = 0;
          row -= width;
        }
      }
      if (repeats) {
        from += depth;
      }
    }
  }

  /// [count] colours from [at], laid from [to].
  void _lay(int at, int to, int count) {
    var from = at;
    for (var pixel = to; pixel < to + count; pixel += 1) {
      final alpha = depth == 4 ? tga[from + 3] : 0xFF;
      pixels[pixel] =
          tga[from + 2] | tga[from + 1] << 8 | tga[from] << 16 | alpha << 24;
      from += depth;
    }
  }
}
