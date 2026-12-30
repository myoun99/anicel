import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/bounded_memo.dart';
import 'brush_paper_levels.dart';

/// Longest mask side kept when an imported image becomes a mask; larger
/// sources are downscaled so the tip library stays a reasonable size on
/// disk. It lives with the mask rather than with any one decoder, so the
/// pure-Dart importers can honour it without dragging in `dart:ui`.
///
/// ↩️256 till 2026-12-27 (since 07-26, #734): a tip drawn to be laid at
/// 1000 px came in at a quarter of its own size and was laid blurred (card
/// a-big-tip-picture-is-kept-at-256-and-lays-blurred-at-its-own-size). Of
/// the 147 brushes of one Photoshop set 20 have a tip past 256, up to 1278
/// a side.
const int maxBrushTipMaskSide = 1024;

/// The side a larger tip is kept read down to as well, beside its own
/// ([BrushTipMask.lesser]).
///
/// 🚨A DAB NO LARGER THAN 256 px READS WHAT IT READ WHEN 256 WAS ALL THAT
/// WAS KEPT. A tip with no step reads four of its
/// texels a pixel whatever its size ([brushTipGeometry]): laid at 30 px from
/// 1024 a side it would be four of thirty-four each way, a speckle where the
/// picture's grey was.
const int brushTipReadDownSide = 256;

/// A coverage byte on 0..=1, at its own index: `byte / 255.0`, the value
/// every reader of a mask's texel takes — the engine's too, from the bytes
/// themselves (rust/src/kernels/dab/mod.rs `Texture::of_alphas`).
///
/// 🚨NO MASK IS HELD ON 0..=1 — F-627 (유저 12-01 「RAM에 남는 그림 항목?
/// 아직 뭐가 있는지 확인하고 vram으로 싹 이주가능한지」): ↩️till
/// 2026-12-03 a mask kept its texels on 0..=1 beside its bytes once any
/// reader asked, 8 bytes a texel to its alpha's 1, for as long as it lived;
/// till 2026-12-16 one was made anew for the engine at a brush's first dab
/// (`BrushTipMask.alphaOnUnit`), 8 MiB for a paper of 1024 a side, on the
/// thread frames are built on (card the-first-stroke-after-launch-holds-
/// one-screen-61-ms-on-the-surface).
final Float64List alphaByteOnUnit = Float64List.fromList([
  for (var byte = 0; byte < 256; byte += 1) byte / 255.0,
]);

/// Applies a paper texture's invert, brightness and contrast to [mask].
///
/// A mask holds COVERAGE — "how much paint" — which is the texture image
/// inverted, so the three controls do not translate one for one. Contrast
/// pivots on mid-grey and survives the inversion unchanged. Brightness does
/// not: lightening the paper means less paint.
///
/// Brightness is a lerp toward white (or black, going negative) rather than
/// an offset, which is what keeps it bounded — an offset of the size real
/// files carry (ウェット水彩 asks for 75) subtracts more than any texture
/// has, flattening the grain to nothing. Scaling cannot do that.
///
/// Baking these in keeps the samplers untouched: the tiled ones run off a
/// separable per-axis lattice, so anything that changed what a texel means
/// at sample time would cost every textured brush its fast path.
BrushTipMask brushTipMaskWithLevels(
  BrushTipMask mask, {
  bool invert = false,
  double brightness = 0.0,
  double contrast = 0.0,
  BrushPaperLevels by = BrushPaperLevels.scaled,
  BrushPaperStress? stress,
}) {
  final level = _levelOf(
    invert: invert,
    brightness: brightness,
    contrast: contrast,
    by: by,
    stress: stress,
  );
  return level == null ? mask : _levelled(mask, level);
}

/// How far a paper is spread about its own mean ([BrushPaperLevels.stressed]):
/// the [density] it is laid at and its [mean], and whether it is laid by
/// 通常, whose half goes to that mean.
typedef BrushPaperStress = ({double density, double mean, bool overHalf});

/// The mean of [mask]'s picture on 0..=1, whole bytes of it as Clip Studio
/// takes it — a paper's own, before anything changes it.
double brushPaperMeanOf(BrushTipMask mask) => _paperMeans[mask] ??= () {
  var sum = 0;
  for (var row = 0; row < mask.height; row += 1) {
    for (var column = 0; column < mask.width; column += 1) {
      sum += mask.alpha[row * mask.size + column];
    }
  }
  return (sum ~/ (mask.width * mask.height)) / 255.0;
}();

final Expando<double> _paperMeans = Expando('brushPaperMean');

/// What the levels make of one coverage, or null where they leave a paper as
/// it is.
double Function(double coverage)? _levelOf({
  required bool invert,
  required double brightness,
  required double contrast,
  required BrushPaperLevels by,
  required BrushPaperStress? stress,
}) {
  if (!invert && brightness == 0.0 && contrast == 0.0 && stress == null) {
    return null;
  }
  final shift = brightness.clamp(-1.0, 1.0);
  final spread = contrast.clamp(-1.0, 1.0);
  double lit(double coverage) {
    if (by == BrushPaperLevels.scaled) {
      final even = (coverage - 0.5) * (1.0 + spread) + 0.5;
      return shift >= 0.0
          ? even * (1.0 - shift)
          : 1.0 - (1.0 - even) * (1.0 + shift);
    }
    // 📏In the order Clip Studio takes them, which turns with the contrast's
    // sign: the brightness first under more, and the contrast under less.
    return spread < 0.0
        ? (coverage - 0.5) * (1.0 + spread) + 0.5 - shift / 2
        : (coverage - shift / 2 - 0.5) / math.max(1.0 - spread, 1 / 255) + 0.5;
  }

  return (coverage) {
    final level = lit(invert ? 1.0 - coverage : coverage);
    if (stress == null) {
      return level;
    }
    final mean = invert ? 1.0 - stress.mean : stress.mean;
    final apart = 10.0 * stress.density * (level.clamp(0.0, 1.0) - mean);
    return (mean + apart).clamp(0.0, 1.0) +
        (stress.overHalf ? 0.5 - mean : 0.0);
  };
}

BrushTipMask _levelled(
  BrushTipMask mask,
  double Function(double coverage) level,
) {
  final bytes = Uint8List.fromList([
    for (var byte = 0; byte < 256; byte += 1)
      (level(byte / 255.0) * 255.0).round().clamp(0, 255),
  ]);
  final adjusted = Uint8List(mask.alpha.length);
  for (var index = 0; index < adjusted.length; index += 1) {
    adjusted[index] = bytes[mask.alpha[index]];
  }
  final lesser = mask.lesser;
  return BrushTipMask(
    id: mask.id,
    size: mask.size,
    width: mask.width,
    height: mask.height,
    alpha: adjusted,
    lesser: lesser == null ? null : _levelled(lesser, level),
  );
}

/// [brushTipMaskWithLevels], baked at most once per (mask, levels).
///
/// 🚨THE LEVELS ARE A BRUSH SETTING NOW, so the bake moved out of the
/// importers and onto the path a dab is built on — and that path runs
/// thousands of times a stroke while a 256×256 texture is 65k pixels. This
/// is what keeps it at one bake.
///
/// The three cache questions, answered before it was written:
/// ① The key is the WHOLE identity — the mask instance plus all that
///    changes it — so nothing can change without changing the key.
/// ② A miss costs exactly one bake, which is what the uncached call always
///    paid. No amplification.
/// ③ It hangs off the mask itself, so an entry dies when its mask does and
///    there is no global table to grow or to sweep.
///
/// ⛔The mask is the key by IDENTITY, which is why this is an [Expando] and
/// not a map keyed by the mask. `BrushTipMask ==` walks the whole alpha
/// array, and the entries most likely to collide in a hash bucket are the
/// SAME texture at other levels — so a value-keyed map would compare 65k
/// bytes on the lookup this exists to make cheap.
///
/// ⚠️Neutral levels return the mask ITSELF and never touch the cache — the
/// overwhelmingly common brush has no levels at all.
BrushTipMask brushTipMaskWithCachedLevels(
  BrushTipMask mask, {
  bool invert = false,
  double brightness = 0.0,
  double contrast = 0.0,
  BrushPaperLevels by = BrushPaperLevels.scaled,
  BrushPaperStress? stress,
}) {
  if (!invert && brightness == 0.0 && contrast == 0.0 && stress == null) {
    return mask;
  }
  // A slider DRAG is a fresh value every frame and every one of them is a
  // real bake, so the only thing to bound here is what the drag leaves
  // behind afterwards.
  return _levelCache.resolve(
    mask,
    (
      invert: invert,
      brightness: brightness,
      contrast: contrast,
      by: by,
      stress: stress,
    ),
    () => brushTipMaskWithLevels(
      mask,
      invert: invert,
      brightness: brightness,
      contrast: contrast,
      by: by,
      stress: stress,
    ),
  );
}

const int _levelsPerMaskLimit = 4;

typedef _MaskLevels = ({
  bool invert,
  double brightness,
  double contrast,
  BrushPaperLevels by,
  BrushPaperStress? stress,
});

final BoundedMemoOn<_MaskLevels, BrushTipMask> _levelCache = BoundedMemoOn(
  'brushTipMaskLevels',
  _levelsPerMaskLimit,
);

/// A sampled (bitmap) brush tip: a square grayscale alpha mask.
///
/// This is the engine primitive Photoshop ABR "sampled brush" tips map onto:
/// coverage comes from bilinear-sampling the mask in tip space instead of
/// the parametric circle/square tests. Masks are square by design — ABR
/// import pads arbitrary tip bitmaps to square with transparent border.
///
/// Immutable; committed dabs reference the mask object directly, so a
/// stroke keeps rendering identically even if the tip is later removed from
/// the library.
class BrushTipMask {
  BrushTipMask({
    required this.id,
    required this.size,
    required Uint8List alpha,
    int? width,
    int? height,
    this.lesser,
  }) : assert(lesser == null || lesser.size < size, 'read down'),
       width = width ?? size,
       height = height ?? size,
       alpha = Uint8List.fromList(alpha) {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'BrushTipMask.id must not be empty.');
    }
    if (size <= 0) {
      throw ArgumentError.value(
        size,
        'size',
        'BrushTipMask.size must be greater than 0.',
      );
    }
    if (this.width <= 0 || this.width > size) {
      throw ArgumentError.value(width, 'width', 'its picture is in the square');
    }
    if (this.height <= 0 || this.height > size) {
      throw ArgumentError.value(height, 'height', 'its picture is in the square');
    }
    if (this.alpha.length != size * size) {
      throw ArgumentError.value(
        alpha.length,
        'alpha',
        'BrushTipMask.alpha must hold size * size bytes.',
      );
    }
  }

  /// Stable identifier (e.g. `builtin-chalk`, an ABR sampled-tip UUID).
  final String id;

  /// Edge length of the square mask in mask pixels.
  final int size;

  /// Row-major alpha bytes (0 = transparent, 255 = full coverage).
  final Uint8List alpha;

  /// The sides of the picture that lies in the square's middle
  /// ([BrushTipMask.square]): the square's own, but for one that was padded.
  final int width;
  final int height;

  /// The picture's own bytes, [width] by [height], with none of what squared
  /// it: what tiles as a paper, and what is written to a file.
  Uint8List get picture {
    if (width == size && height == size) {
      return alpha;
    }
    final own = Uint8List(width * height);
    for (var y = 0; y < height; y += 1) {
      own.setRange(y * width, (y + 1) * width, alpha, _rowOf(y));
    }
    return own;
  }

  /// Where the picture's row [y] starts in [alpha].
  int _rowOf(int y) =>
      ((size - height) ~/ 2 + y) * size + (size - width) ~/ 2;

  /// This picture read down to [brushTipReadDownSide], where it is larger.
  final BrushTipMask? lesser;

  /// The one of the two that a dab [size] canvas pixels across reads: the
  /// one read down where that has a texel for each of them.
  BrushTipMask readAt(double size) => switch (lesser) {
    final lesser? when lesser.size >= size => lesser,
    _ => this,
  };

  /// This picture turned a quarter, clockwise — as large, under the same
  /// [id].
  BrushTipMask get turnedAQuarter {
    final own = picture;
    final turned = BrushTipMask.square(
      id: id,
      width: height,
      height: width,
      pixels: Uint8List.fromList([
        for (var x = 0; x < width; x += 1)
          for (var y = height - 1; y >= 0; y -= 1) own[y * width + x],
      ]),
    );
    final lesser = this.lesser;
    return lesser == null
        ? turned
        : BrushTipMask(
            id: id,
            size: turned.size,
            width: turned.width,
            height: turned.height,
            alpha: turned.alpha,
            lesser: lesser.turnedAQuarter,
          );
  }

  /// The smaller there is of it.
  BrushTipMask get least => lesser ?? this;

  /// This picture under [id].
  BrushTipMask named(String id) => id == this.id
      ? this
      : BrushTipMask(
          id: id,
          size: size,
          width: width,
          height: height,
          alpha: alpha,
          lesser: lesser?.named(id),
        );

  Map<String, dynamic> toJson() => {
    'id': id,
    'size': size,
    if (width != size) 'width': width,
    if (height != size) 'height': height,
    'alpha': base64Encode(alpha),
    if (lesser != null) 'lesser': lesser!.toJson(),
  };

  /// A mask of [width] × [height] coverage bytes padded to the centred
  /// square the engine's samplers require.
  ///
  /// 🚨ONE padding for the image decoder, the cut-piece tip and the ABR
  /// sampled tip (the audit's clone scan, 2026-09-03).
  factory BrushTipMask.square({
    required String id,
    required Uint8List pixels,
    required int width,
    required int height,
  }) {
    final side = math.max(width, height);
    final mask = BrushTipMask(
      id: id,
      size: side,
      width: width,
      height: height,
      alpha: Uint8List(side * side),
    );
    for (var y = 0; y < height; y += 1) {
      final row = mask._rowOf(y);
      mask.alpha.setRange(row, row + width, pixels, y * width);
    }
    return mask;
  }

  factory BrushTipMask.fromJson(Map<String, dynamic> json) {
    return BrushTipMask(
      id: json['id'] as String,
      size: json['size'] as int,
      width: json['width'] as int?,
      height: json['height'] as int?,
      alpha: base64Decode(json['alpha'] as String),
      lesser: switch (json['lesser']) {
        final Map<String, dynamic> lesser => BrushTipMask.fromJson(lesser),
        _ => null,
      },
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! BrushTipMask ||
        other.id != id ||
        other.size != size ||
        other.width != width ||
        other.height != height) {
      return false;
    }
    for (var index = 0; index < alpha.length; index += 1) {
      if (other.alpha[index] != alpha[index]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(id, size, alpha.length);

  @override
  String toString() => 'BrushTipMask(id: $id, size: $size)';
}
