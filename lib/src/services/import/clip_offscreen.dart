import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/inflate_into.dart';
import '../../core/zero_bytes.dart';
import 'clip_container.dart' show ClipFormatException;

/// What a CLIP STUDIO PAINT picture is made of before its pixels: its size,
/// the grid of 256-pixel blocks it is stored in, and how many channels a
/// pixel has.
///
/// ## Format (memory `csp-clip-format-notes` §4 — `Offscreen.Attribute`)
///
/// Big-endian: `u32 16 · u32 size of 「Parameter」 · u32 size of 「InitColor」
/// · u32 size of 「BlockSize」`, then those sections in that order, each
/// opening with `u32 character count + UTF-16BE name`.
///
///   Parameter  u32 width · u32 height · u32 grid columns · u32 grid rows ·
///              sixteen u32 — the second and third are the channel bundles
///              (1 alpha + 4 colour = a picture, 5 bytes a pixel; a sum of
///              1 = one channel: a mask)
///   InitColor  u32 · u32 fill (not 0 = where no block is, it is filled)
final class ClipOffscreenShape {
  const ClipOffscreenShape({
    required this.width,
    required this.height,
    required this.columns,
    required this.rows,
    required this.alphaChannels,
    required this.colourChannels,
    required this.fill,
  });

  /// The stored picture's size — it can be larger than the canvas: it is
  /// the blocks' grid.
  final int width;
  final int height;
  final int columns;
  final int rows;
  final int alphaChannels;
  final int colourChannels;

  /// What stands where no block was stored: 0 = nothing.
  final int fill;

  /// A picture: an alpha plane and four colour bytes a pixel (B · G · R ·
  /// unused). Every raster layer of the measured files is one.
  bool get isColour => alphaChannels == 1 && colourChannels == 4;

  /// One byte a pixel — a mask.
  bool get isSingleChannel => alphaChannels + colourChannels == 1;

  /// An alpha plane and a gray one, a byte each a pixel — two of the sixteen
  /// brush tips measured; no raster layer of the measured files.
  bool get isGray => alphaChannels == 1 && colourChannels == 1;

  /// What a mask is where it stores no block, and past its edges: all shown
  /// for a [fill] that is not 0, else hidden (MoArt's reading — memory
  /// `csp-clip-format-notes` §2).
  int get maskOutside => fill != 0 ? 255 : 0;
}

/// The side of the square blocks a picture is stored in.
const clipBlockSide = 256;

/// [attribute] (`Offscreen.Attribute`) as the picture's shape.
ClipOffscreenShape parseClipOffscreenAttribute(Uint8List attribute) {
  final data = ByteData.sublistView(attribute);
  int u32(int at) {
    if (at + 4 > attribute.length) {
      throw const ClipFormatException('a picture\'s attribute ends early');
    }
    return data.getUint32(at);
  }

  final headerSize = u32(0);
  final parameterSize = u32(4);
  // Past a section's name: its character count, then two bytes a character.
  int pastName(int section) => section + 4 + u32(section) * 2;
  final parameter = pastName(headerSize);
  final initColour = headerSize + parameterSize;
  final fillAt = pastName(initColour) + 4;
  return ClipOffscreenShape(
    width: u32(parameter),
    height: u32(parameter + 4),
    columns: u32(parameter + 8),
    rows: u32(parameter + 12),
    alphaChannels: u32(parameter + 16 + 4),
    colourChannels: u32(parameter + 16 + 8),
    fill: u32(fillAt),
  );
}

/// The blocks an offscreen's external data holds, by block number — each
/// the zlib stream it is stored as, where it lies in [data], or null for a
/// block stored empty. None is inflated here: a picture's are as its rows
/// come to them, one at a time ([_eachBlockOf]).
///
/// A block record: `u32 record size · u32 19 · "BlockDataBeginChunk"
/// (UTF-16BE) · u32 block number · u32 inflated size · u32 256 · u32 256 ·
/// u32 has data · [u32 data length · u32 LE zlib length · zlib] · u32 17 ·
/// "BlockDataEndChunk"`. The records end where a section of another name
/// begins (「BlockStatus」, 「BlockCheckSum」).
Map<int, Uint8List?> clipBlocksOf(Uint8List data) {
  final view = ByteData.sublistView(data);
  final blocks = <int, Uint8List?>{};
  var at = 0;
  while (at + 8 <= data.length) {
    final recordSize = view.getUint32(at);
    final nameLength = view.getUint32(at + 4);
    if (nameLength != 19) {
      break;
    }
    if (recordSize == 0 || at + recordSize > data.length) {
      throw ClipFormatException('a block record at $at runs past its data');
    }
    final fields = at + 8 + nameLength * 2;
    final number = view.getUint32(fields);
    final hasData = view.getUint32(fields + 16);
    if (hasData == 0) {
      blocks[number] = null;
    } else {
      final zlibLength = view.getUint32(fields + 24, Endian.little);
      final zlibAt = fields + 28;
      if (zlibAt + zlibLength > at + recordSize) {
        throw ClipFormatException('block $number runs past its record');
      }
      blocks[number] = Uint8List.sublistView(
        data,
        zlibAt,
        zlibAt + zlibLength,
      );
    }
    at += recordSize;
  }
  return blocks;
}

/// The rows of a picture of colour ([ClipOffscreenShape.isColour]) or gray
/// ([ClipOffscreenShape.isGray]), top to bottom, as straight RGBA
/// [ClipOffscreenShape.width] across, each handed to [row] with its index —
/// a buffer this goes on writing into, so what [row] keeps it copies.
/// Whether it is such a picture: none is handed on of another channel
/// bundle, which this reader does not turn into colour.
///
/// A block inflates to an alpha plane (one byte a pixel, not premultiplied)
/// followed by the colour (B · G · R · unused) or the gray (one byte).
///
/// 🚨NEVER HELD WHOLE, and a row with no block on it is not handed on: it is
/// clear. ↩️Till 2026-12-20 every block was inflated into a list of its own
/// and the picture laid out of them whole, for its rows to be read off it —
/// some nineteen bytes a pixel the collector's, where this is one block and
/// a strip of them a picture (card opening-a-clip-stalls-the-ui-at-its-two-
/// ends).
bool clipRgbaRows(
  ClipOffscreenShape shape,
  Map<int, Uint8List?> blocks,
  void Function(int y, Uint8List rgba) row,
) {
  final places = switch (shape) {
    ClipOffscreenShape(isColour: true) => (stride: 4, red: 2, green: 1, blue: 0),
    ClipOffscreenShape(isGray: true) => (stride: 1, red: 0, green: 0, blue: 0),
    _ => null,
  };
  if (places == null) {
    return false;
  }
  final (:stride, :red, :green, :blue) = places;
  const side = clipBlockSide;
  const plane = side * side;
  final width = shape.width;
  final block = Uint8List(plane * (1 + stride));
  final strip = Uint8List(width * side * 4);
  for (var top = 0; top < shape.height; top += side) {
    zeroBytes(strip);
    final any = _eachBlockOf(shape, blocks, top, block, (left, columns, rows) {
      for (var y = 0; y < rows; y += 1) {
        for (var x = 0; x < columns; x += 1) {
          final pixel = y * side + x;
          final colour = plane + pixel * stride;
          final out = (y * width + left + x) * 4;
          strip[out] = block[colour + red];
          strip[out + 1] = block[colour + green];
          strip[out + 2] = block[colour + blue];
          strip[out + 3] = block[pixel];
        }
      }
    });
    for (var y = 0; any && y < math.min(side, shape.height - top); y += 1) {
      row(
        top + y,
        Uint8List.sublistView(strip, y * width * 4, (y + 1) * width * 4),
      );
    }
  }
  return true;
}

/// The picture [clipRgbaRows] hands on, whole — null where it hands on none
/// for its channel bundle: what a brush tip's coverage is read off.
Uint8List? clipRgba(ClipOffscreenShape shape, Map<int, Uint8List?> blocks) {
  final stride = shape.width * 4;
  final rgba = Uint8List(stride * shape.height);
  final laid = clipRgbaRows(
    shape,
    blocks,
    (y, row) => rgba.setRange(y * stride, (y + 1) * stride, row),
  );
  return laid ? rgba : null;
}

/// The blocks of the grid row whose first pixel row is [top], left to
/// right: each inflated into [block], and [put] told the picture's column
/// its first pixel is in and how many columns and rows of it lie inside the
/// picture. Whether there was one.
///
/// Block n stands at column `n mod columns`, row `n ÷ columns` of
/// [shape]'s grid. One that is not there, or holds another size than
/// [block]'s — a whole one of the picture's channels — is none.
bool _eachBlockOf(
  ClipOffscreenShape shape,
  Map<int, Uint8List?> blocks,
  int top,
  Uint8List block,
  void Function(int left, int columns, int rows) put,
) {
  const side = clipBlockSide;
  var any = false;
  for (var column = 0; column < shape.columns; column += 1) {
    final left = column * side;
    final stored = blocks[top ~/ side * shape.columns + column];
    if (stored == null ||
        left >= shape.width ||
        inflateInto(stored, block) != block.length) {
      continue;
    }
    put(
      left,
      math.min(side, shape.width - left),
      math.min(side, shape.height - top),
    );
    any = true;
  }
  return any;
}

/// A one-channel picture ([ClipOffscreenShape.isSingleChannel]) — a layer
/// mask — as one byte a pixel, [ClipOffscreenShape.width] ×
/// [ClipOffscreenShape.height]; null for a picture of another channel
/// bundle.
///
/// A block inflates to the plane itself. Where no block is, or one holds
/// another size than a whole block, stands
/// [ClipOffscreenShape.maskOutside].
Uint8List? clipMaskPlane(
  ClipOffscreenShape shape,
  Map<int, Uint8List?> blocks,
) {
  if (!shape.isSingleChannel) {
    return null;
  }
  const side = clipBlockSide;
  final width = shape.width;
  final height = shape.height;
  final plane = Uint8List(width * height)
    ..fillRange(0, width * height, shape.maskOutside);
  final block = Uint8List(side * side);
  for (var top = 0; top < height; top += side) {
    _eachBlockOf(shape, blocks, top, block, (left, columns, rows) {
      for (var y = 0; y < rows; y += 1) {
        final out = (top + y) * width + left;
        plane.setRange(out, out + columns, block, y * side);
      }
    });
  }
  return plane;
}
