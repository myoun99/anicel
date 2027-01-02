import 'dart:typed_data';

import '../../core/inflate_into.dart';
import '../../core/srgb_byte.dart';
import 'photoshop_byte_reader.dart';
import '../../models/import/import_warning.dart';

/// The pixel half of the document reader: channel planes in, straight RGBA
/// out. Kept apart from `psd_reader.dart` so the structure parse stays a
/// walk over records and the colour maths stays in one place.

/// Photoshop's colour modes, by the code stored in the file header.
enum PsdColorMode {
  bitmap(0),
  grayscale(1),
  indexed(2),
  rgb(3),
  cmyk(4),
  multichannel(7),
  duotone(8),
  lab(9);

  const PsdColorMode(this.code);

  final int code;

  static PsdColorMode fromCode(int code) {
    for (final mode in values) {
      if (mode.code == code) {
        return mode;
      }
    }
    throw FormatException('Unknown Photoshop colour mode $code.');
  }

  /// How many planes carry colour (the rest are alpha and masks).
  int get colorPlaneCount => switch (this) {
    PsdColorMode.bitmap ||
    PsdColorMode.grayscale ||
    PsdColorMode.indexed ||
    PsdColorMode.duotone ||
    PsdColorMode.multichannel => 1,
    PsdColorMode.rgb || PsdColorMode.lab => 3,
    PsdColorMode.cmyk => 4,
  };
}

/// Bytes one scanline of a [width]-wide plane occupies at [depth].
int psdBytesPerRow({required int width, required int depth}) =>
    depth == 1 ? (width + 7) >> 3 : width * (depth >> 3);

/// How a document stores the samples of its planes.
typedef PsdSamples = ({
  PsdColorMode mode,
  int depth,
  bool psb,
  Uint8List? palette,
});

/// A channel of a picture as its file holds it: a plane of [width] ×
/// [height], its rows under [data] by [compression] — and, by PackBits, how
/// long each is, in [lengths].
typedef PsdStoredPlane = ({
  int compression,
  Uint8List lengths,
  Uint8List data,
  int width,
  int height,
});

/// A channel as a LAYER keeps one: [stored] its own compression, then the
/// lengths of its rows where it has them, then the rows.
PsdStoredPlane psdLayerPlane(
  Uint8List stored, {
  required int width,
  required int height,
  required bool psb,
}) {
  final reader = PhotoshopByteReader(stored);
  // One too short to say has no row either: whoever reads it finds that.
  final compression = stored.length < 2 ? psdRaw : reader.readUint16();
  final table = compression == psdPackBits
      ? height * psdRowLengthBytes(psb: psb)
      : 0;
  return (
    compression: compression,
    lengths: reader.bytesAt(reader.offset, table),
    data: reader.bytesAt(reader.offset + table, stored.length),
    width: width,
    height: height,
  );
}

/// How many bytes a PackBits row's length is written in.
int psdRowLengthBytes({required bool psb}) => psb ? 4 : 2;

const int psdRaw = 0;
const int psdPackBits = 1;
const int _zip = 2;
const int _zipPredicted = 3;

/// A plane a row at a time, 8 bits a sample: [read] unpacks row `y` of it
/// into [row], ONE buffer for them all.
typedef PsdPlaneRows = ({Uint8List row, void Function(int y) read});

/// The rows of [plane], each unpacked as it is read, and normalised to 8
/// bits per sample — a [colour]'s, or a coverage's: an alpha, a mask.
///
/// 🚨A PLANE IS NOT HELD UNPACKED: PackBits packs each row apart. A deflate
/// stream, which Photoshop writes its 16- and 32-bit layers as, is read
/// forward a row at a time, and from its start again for a row behind.
/// ↩️It was inflated whole first till 2027-01-02, when no document had such
/// a layer yet: a sheet of A3 is 139 MB of planes a layer, and as many
/// layers are cut at once as there are workers.
///
/// Everything above 8 bits comes down to 8: the cel store is 8-bit RGBA, so
/// a 16-bit document is not refused, it is stepped down (and the reader
/// says so out loud).
PsdPlaneRows psdPlaneRows(
  PsdStoredPlane plane,
  PsdSamples samples, {
  required bool colour,
}) {
  final (:compression, :lengths, :data, :width, :height) = plane;
  final depth = samples.depth;
  final bytesPerRow = psdBytesPerRow(width: width, depth: depth);
  final reader = PhotoshopByteReader(data);
  final raw = Uint8List(bytesPerRow);
  final void Function(int y) read;
  switch (compression) {
    case psdRaw:
      read = _rowsInto(raw, reader.readBytes(bytesPerRow * height));
    case psdPackBits:
      read = packBitsRowsInto(
        raw,
        reader,
        lengths: readScanlineLengths(
          PhotoshopByteReader(lengths),
          height,
          psdRowLengthBytes(psb: samples.psb),
        ),
      );
    case _zip:
      read = _inflatedRowsInto(raw, data);
    case _zipPredicted:
      final inflate = _inflatedRowsInto(raw, data);
      read = (y) {
        inflate(y);
        _undoPrediction(raw, width: width, depth: depth);
      };
    default:
      throw FormatException('Unknown Photoshop compression $compression.');
  }
  if (depth == 8) {
    return (row: raw, read: read);
  }
  final row = Uint8List(width);
  return (
    row: row,
    read: (y) {
      read(y);
      psdSamplesToEightBit(raw, row, depth: depth, colour: colour);
    },
  );
}

void Function(int y) _rowsInto(Uint8List row, Uint8List plane) =>
    (y) => row.setRange(0, row.length, plane, y * row.length);

/// What inflates row `y` of [plane], a zlib stream of all of them, into
/// [row].
void Function(int y) _inflatedRowsInto(Uint8List row, Uint8List plane) {
  var run = InflatedRun(plane);
  var next = 0;
  return (y) {
    if (y < next) {
      run = InflatedRun(plane);
      next = 0;
    }
    for (; next <= y; next += 1) {
      run.next(row);
    }
  };
}

/// ZIP-with-prediction stores each sample as its delta from the one before
/// it on the same [row].
///
/// At 32 bits it is the BYTES that are, all of the row's together, and they
/// stand there by their weight: every sample's first byte, then every one's
/// second. ↩️Left as they were till 2027-01-02, and said: noise.
void _undoPrediction(
  Uint8List row, {
  required int width,
  required int depth,
}) {
  switch (depth) {
    case 8:
      _stepBytes(row);
    case 16:
      final view = ByteData.sublistView(row);
      for (var at = 2; at < row.length; at += 2) {
        final sample = view.getUint16(at) + view.getUint16(at - 2);
        view.setUint16(at, sample & 0xFFFF);
      }
    case 32:
      _stepBytes(row);
      final byWeight = Uint8List.fromList(row);
      for (var at = 0; at < row.length; at += 1) {
        row[at] = byWeight[(at & 3) * width + (at >> 2)];
      }
  }
}

void _stepBytes(Uint8List row) {
  for (var at = 1; at < row.length; at += 1) {
    row[at] = (row[at] + row[at - 1]) & 0xFF;
  }
}

/// The samples [raw] holds at [depth] bits each, as 8 bits into [samples] —
/// as many as that is long, a [colour]'s or a coverage's.
void psdSamplesToEightBit(
  Uint8List raw,
  Uint8List samples, {
  required int depth,
  required bool colour,
}) {
  final count = samples.length;
  switch (depth) {
    case 1:
      for (var x = 0; x < count; x += 1) {
        final bit = (raw[x >> 3] >> (7 - (x & 7))) & 1;
        // Bitmap mode is ink coverage: a set bit is black.
        samples[x] = bit == 1 ? 0 : 255;
      }
    case 16:
      // The high byte of each, most significant first.
      for (var x = 0; x < count; x += 1) {
        samples[x] = raw[x * 2];
      }
    case 32:
      final view = ByteData.sublistView(raw);
      for (var x = 0; x < count; x += 1) {
        samples[x] = _eightBitOf(view.getFloat32(x * 4), colour: colour);
      }
    default:
      throw FormatException('Unsupported Photoshop bit depth $depth.');
  }
}

/// A 32-bit sample [value] (1.0 = full) as 8 bits, cut to 0…255 — past
/// white it is white, as Photoshop shows it unexposed.
///
/// 🚨A [colour] of a 32-bit document is LIGHT, which 8 bits keep by sRGB's
/// transfer; an alpha or a mask is a share, and stays as it is. ↩️Its light
/// was taken for what a screen is sent till 2027-01-02, and the picture came
/// in dark: half the light is 188, not 128.
///
/// 🧭관제 (gpu-export-path ③, 2026-11-05): a sample that is no number
/// stands at the end it leans to — NaN and −∞ 0, +∞ 255 — where `round`
/// used to throw and take the whole import with it.
int _eightBitOf(double value, {required bool colour}) {
  if (value.isNaN || value <= 0) {
    return 0;
  }
  if (value >= 1) {
    return 255;
  }
  return colour ? srgbByteOf(value) : (value * 255).round();
}

/// What a document of [mode] loses as it is read, or null.
///
/// A mode we cannot reproduce exactly is CONVERTED rather than refused —
/// the user's rule is "follow CSP", which opens these and changes their
/// colour rather than turning them away. This is where that gets said; the
/// import window shows it beside the file.
///
/// ↩️Said by each picture as it was unpacked, so once a layer, till
/// 2026-12-26: a layer is unpacked on a worker, which has no list to say it
/// into.
ImportWarning? psdModeWarning(PsdColorMode mode, {Uint8List? palette}) =>
    switch (mode) {
      PsdColorMode.duotone => const ImportWarning(
        'psdDuotone',
        'Duotone read as grayscale.',
      ),
      PsdColorMode.multichannel => const ImportWarning(
        'psdMultichannel',
        'Multichannel read as grayscale of its first channel.',
      ),
      PsdColorMode.indexed when _wholePalette(palette) == null =>
        const ImportWarning(
          'psdIndexedNoPalette',
          'Indexed colour without a palette read as grayscale.',
        ),
      PsdColorMode.cmyk => const ImportWarning(
        'psdCmyk',
        'CMYK converted to RGB without a profile — colour shifts.',
      ),
      PsdColorMode.lab => const ImportWarning(
        'psdLab',
        'Lab converted to RGB without a profile — colour shifts.',
      ),
      _ => null,
    };

/// [palette], or null where the file gave none or one short of its 768
/// bytes.
Uint8List? _wholePalette(Uint8List? palette) =>
    palette != null && palette.length >= 768 ? palette : null;

/// Planes unpacked — one a channel, [width] × [height] — packed into
/// straight (un-premultiplied) RGBA8 a run of pixels at a time
/// ([packInto]): a row of a picture as it is cut into tiles.
///
/// 🚨★★**A LAYER IS NEVER PACKED WHOLE TO BE CUT** (card
/// psd-planes-pack-on-the-engine, 2026-11-16): its rows go into the tile
/// cutter packed one at a time, as a PNG's and a JPEG's go in as they are
/// inflated (`cutFileInWorker`). 🔬Packing a layer whole was 27–29 % of
/// laying an 8K document of four layers out as cels (Surface, profile),
/// but what packing it a row at a time saves is the whole RGBA only: the
/// worker's pack and cut of three 8K layers and a small one went 1,136 →
/// 1,068 ms (−6 %, the two turn about in one process), the same tiles.
/// Of the rest the cutter is 772 ms, the pack about 300 — packing is not
/// where the time is. ⛔A pixel written as one word was SLOWER (110 ms an
/// 8K layer against 66–70 — its alpha asked through a closure), and four
/// a load faster by a fifth only.
/// ⛔Not on the engine, as the card first said: what this makes is cut on
/// the worker it runs on, which has no engine.
final class PsdPlanes {
  PsdPlanes({
    required this.mode,
    required List<Uint8List> colorPlanes,
    required Uint8List? alphaPlane,
    required this.width,
    required this.height,
    required Uint8List? palette,
  }) : _colour = colorPlanes,
       _alpha = alphaPlane,
       _palette = _wholePalette(palette);

  final PsdColorMode mode;
  final int width;
  final int height;
  final List<Uint8List> _colour;
  final Uint8List? _alpha;

  final Uint8List? _palette;

  Uint8List _plane(int index) => index < _colour.length
      ? _colour[index]
      : Uint8List(width * height);

  /// Pixels [from] to [from] + [count] — counted row after row across the
  /// planes — packed into [rgba] from its first byte.
  void packInto(Uint8List rgba, {required int from, required int count}) {
    final end = from + count;
    void grey(Uint8List v) {
      for (var i = from, o = 0; i < end; i += 1, o += 4) {
        rgba[o] = v[i];
        rgba[o + 1] = v[i];
        rgba[o + 2] = v[i];
      }
    }

    switch (mode) {
      case PsdColorMode.rgb:
        final r = _plane(0);
        final g = _plane(1);
        final b = _plane(2);
        for (var i = from, o = 0; i < end; i += 1, o += 4) {
          rgba[o] = r[i];
          rgba[o + 1] = g[i];
          rgba[o + 2] = b[i];
        }
      case PsdColorMode.grayscale:
      case PsdColorMode.duotone:
      case PsdColorMode.bitmap:
      case PsdColorMode.multichannel:
        grey(_plane(0));
      case PsdColorMode.indexed:
        final index = _plane(0);
        final palette = _palette;
        if (palette == null) {
          grey(index);
        } else {
          for (var i = from, o = 0; i < end; i += 1, o += 4) {
            final entry = index[i];
            rgba[o] = palette[entry];
            rgba[o + 1] = palette[256 + entry];
            rgba[o + 2] = palette[512 + entry];
          }
        }
      case PsdColorMode.cmyk:
        // Photoshop stores CMYK inverted: 255 means no ink.
        final c = _plane(0);
        final m = _plane(1);
        final y = _plane(2);
        final k = _plane(3);
        for (var i = from, o = 0; i < end; i += 1, o += 4) {
          final ink = 255 - k[i];
          rgba[o] = _clampByte(255 - (255 - c[i]) - ink);
          rgba[o + 1] = _clampByte(255 - (255 - m[i]) - ink);
          rgba[o + 2] = _clampByte(255 - (255 - y[i]) - ink);
        }
      case PsdColorMode.lab:
        final l = _plane(0);
        final a = _plane(1);
        final b = _plane(2);
        for (var i = from, o = 0; i < end; i += 1, o += 4) {
          final rgb = _labToRgb(l[i] * 100 / 255, a[i] - 128.0, b[i] - 128.0);
          rgba[o] = rgb.$1;
          rgba[o + 1] = rgb.$2;
          rgba[o + 2] = rgb.$3;
        }
    }

    final alpha = _alpha;
    if (alpha == null) {
      for (var o = 3; o < count * 4; o += 4) {
        rgba[o] = 255;
      }
    } else {
      for (var i = from, o = 3; i < end; i += 1, o += 4) {
        rgba[o] = alpha[i];
      }
    }
  }
}

int _clampByte(int value) => value < 0 ? 0 : (value > 255 ? 255 : value);

/// Lab is defined against a white point; sRGB against D65. The conversion
/// below uses D65 straight through, which is the "no profile" answer the
/// warning beside it announces.

(int, int, int) _labToRgb(double l, double a, double b) {
  final fy = (l + 16) / 116;
  final fx = fy + a / 500;
  final fz = fy - b / 200;
  double inverse(double t) =>
      t > 6 / 29 ? t * t * t : 3 * (6 / 29) * (6 / 29) * (t - 4 / 29);
  // D65, the white point sRGB is defined against.
  final x = 0.95047 * inverse(fx);
  final y = 1.00000 * inverse(fy);
  final z = 1.08883 * inverse(fz);
  return (
    srgbByteOf(3.2406 * x - 1.5372 * y - 0.4986 * z),
    srgbByteOf(-0.9689 * x + 1.8758 * y + 0.0415 * z),
    srgbByteOf(0.0557 * x - 0.2040 * y + 1.0570 * z),
  );
}
