/// 4×5 COLOR MATRICES — the math core of the color effects (R6).
///
/// The shape is exactly `ui.ColorFilter.matrix`'s: row-major, four rows of
/// five, the fifth column a translation in **0…255** space while the
/// multipliers are unit-scale (Skia's `MakeMatrixFilterRowMajor255`). Skia
/// UNPREMULTIPLIES before applying and re-premultiplies after, so a
/// brightness offset never lights up transparent pixels — the alpha row
/// decides visibility on its own.
///
/// Every builder here is a pure function of the effect's parameters, which
/// is the whole point: the composite routes only ever ask for a matrix, and
/// the matrices are unit-testable without a canvas.
library;

import 'dart:math' as math;

import 'alike_maths.dart';
import 'argb_channels.dart';

/// The 4×5 identity — "this effect changes nothing".
const List<double> identityColorMatrix = <double>[
  // dart format off
  1, 0, 0, 0, 0,
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, 1, 0,
  // dart format on
];

/// Rec. 709 luminance weights — the same ones `ui.ColorFilter.saturation`
/// uses, so our saturation and Flutter's agree to the bit.
///
/// 🚨HOW BRIGHT A COLOUR IS HAS THIS ONE ANSWER, whoever asks: a saturation,
/// a layer colour, a tint, a tritone, a track matte, a glow, a threshold, a
/// luma key, a lens blur's light. ↩️Those After Effects has too went by Rec.
/// 601's, as it was seen to weigh them (2026-12-20…24): one law since
/// 2026-12-26 (card effects-made-our-own-way).
const double luminanceR = 0.2126;
const double luminanceG = 0.7152;
const double luminanceB = 0.0722;

/// How bright a colour is, on the scale its channels are.
double luminanceOf(num red, num green, num blue) =>
    luminanceR * red + luminanceG * green + luminanceB * blue;

/// It in whole numbers, step for step with the engine's `luma`
/// (rust/src/kernels/shared/luma.wgsl): each channel 0…65535, rounded half
/// up.
int lumaOf(int red, int green, int blue) =>
    (lumaSumOf(red, green, blue) + lumaWhole ~/ 2) ~/ lumaWhole;

/// It [lumaWhole] times over, exact.
int lumaSumOf(int red, int green, int blue) =>
    2126 * red + 7152 * green + 722 * blue;

const int lumaWhole = 10000;

/// `outer ∘ inner`: the matrix that applies [inner] first and then
/// [outer]. Folding a multi-part effect (hue + saturation + lightness) into
/// ONE matrix keeps it to a single Skia filter — and, unlike chaining, it
/// skips the intermediate clamp, so a hue rotation cannot lose a channel
/// that saturation was about to bring back.
///
/// Composition treats each matrix as the affine map
/// `c' = M·c + t` with `t` in 0…255: the product's translation is
/// `outer.M · inner.t + outer.t`.
List<double> composeColorMatrices(List<double> outer, List<double> inner) {
  assert(outer.length == 20 && inner.length == 20);
  final result = List<double>.filled(20, 0);
  for (var row = 0; row < 4; row += 1) {
    for (var column = 0; column < 4; column += 1) {
      var sum = 0.0;
      for (var k = 0; k < 4; k += 1) {
        sum += outer[row * 5 + k] * inner[k * 5 + column];
      }
      result[row * 5 + column] = sum;
    }
    var translation = outer[row * 5 + 4];
    for (var k = 0; k < 4; k += 1) {
      translation += outer[row * 5 + k] * inner[k * 5 + 4];
    }
    result[row * 5 + 4] = translation;
  }
  return result;
}

/// [matrix] applied at STRENGTH [amount] (0 = identity, 1 = the matrix
/// itself): the elementwise blend with the identity.
///
/// This is exact, not an approximation — the map is affine, so
/// `((1−a)·I + a·M)·c` IS `(1−a)·c + a·(M·c)`. That is what lets an
/// adjustment layer's MIX fold into its own matrix and composite in ONE
/// pass: a crossfade drawn as two src-over passes would compound alpha and
/// make a translucent picture more opaque.
///
/// ⚠️A matrix that thins the picture — a [fillMatrix] at part of its
/// opacity, whose alpha row is that share alone — weighs less in the
/// crossfade of the two pictures: the colour it makes is there by what it
/// leaves of the alpha, so its three rows are blended by that much of what
/// the two leave together.
List<double> lerpColorMatrixFromIdentity(List<double> matrix, double amount) {
  final strength = amount.clamp(0.0, 1.0);
  final leaves = matrix[18];
  final both = 1 - strength + strength * leaves;
  final share = both == 0 ? strength : strength * leaves / both;
  return <double>[
    for (var index = 0; index < 20; index += 1)
      identityColorMatrix[index] +
          (matrix[index] - identityColorMatrix[index]) *
              (index < 15 ? share : strength),
  ];
}

/// [matrix] applied to ONE colour, the way Skia applies it: STRAIGHT
/// (unpremultiplied) channels in 0…255, the translation column added, the
/// result clamped.
///
/// The paint routes never need this — Skia does it per pixel — but the
/// EYEDROPPER does: it answers "what colour is here" by walking bytes in
/// Dart, so it has to run the same arithmetic on the one pixel it read.
({double r, double g, double b, double a}) applyColorMatrixToStraightColor(
  List<double> matrix,
  double r,
  double g,
  double b,
  double a,
) {
  double row(int index) =>
      (matrix[index * 5] * r +
              matrix[index * 5 + 1] * g +
              matrix[index * 5 + 2] * b +
              matrix[index * 5 + 3] * a +
              matrix[index * 5 + 4])
          .clamp(0.0, 255.0);
  return (r: row(0), g: row(1), b: row(2), a: row(3));
}

/// Whether [matrix] is the identity (within [epsilon]) — the composite
/// routes drop such an effect instead of paying for a filter that does
/// nothing.
bool colorMatrixIsIdentity(List<double> matrix, {double epsilon = 1e-6}) {
  for (var index = 0; index < 20; index += 1) {
    if ((matrix[index] - identityColorMatrix[index]).abs() > epsilon) {
      return false;
    }
  }
  return true;
}

/// BRIGHTNESS then CONTRAST, folded into one matrix.
///
/// [brightness] and [contrast] are the UI's −100…100 (AE's Brightness &
/// Contrast range):
/// - brightness adds `b/100` of full scale to each channel, and
/// - contrast scales each channel around mid grey by
///   `f = (100 + contrast) / 100` — 0 at −100 (flat grey), 2 at +100.
///
/// Folded: `out = f·(in + b) + 127.5·(1 − f)`.
List<double> brightnessContrastMatrix({
  required double brightness,
  required double contrast,
}) {
  final factor = (100 + contrast) / 100;
  final offset = factor * (brightness / 100 * 255) + 127.5 * (1 - factor);
  return <double>[
    // dart format off
    factor, 0,      0,      0, offset,
    0,      factor, 0,      0, offset,
    0,      0,      factor, 0, offset,
    0,      0,      0,      1, 0,
    // dart format on
  ];
}

/// HUE ROTATION by [degrees] — the standard SVG `feColorMatrix
/// type="hueRotate"` construction (a rotation in the luma-preserving
/// chroma plane).
List<double> hueRotationMatrix(double degrees) {
  final radians = degrees * math.pi / 180;
  final cosine = alikeCos(radians);
  final sine = alikeSin(radians);
  double term(double weight, double cosineWeight, double sineWeight) =>
      weight + cosine * cosineWeight + sine * sineWeight;
  return <double>[
    // dart format off
    term(luminanceR,  1 - luminanceR, -luminanceR),
    term(luminanceG,     -luminanceG, -luminanceG),
    term(luminanceB,     -luminanceB, 1 - luminanceB),
    0, 0,

    term(luminanceR,     -luminanceR, 0.143),
    term(luminanceG, 1 - luminanceG, 0.140),
    term(luminanceB,     -luminanceB, -0.283),
    0, 0,

    term(luminanceR,     -luminanceR, -(1 - luminanceR)),
    term(luminanceG,     -luminanceG, luminanceG),
    term(luminanceB, 1 - luminanceB, luminanceB),
    0, 0,

    0, 0, 0, 1, 0,
    // dart format on
  ];
}

/// SATURATION, [saturation] in −100…100: −100 is fully desaturated
/// (luminance only), 0 leaves the picture alone, +100 doubles the distance
/// from grey. Identical construction to `ui.ColorFilter.saturation` with
/// `1 + saturation/100`.
List<double> saturationMatrix(double saturation) {
  final scale = 1 + saturation / 100;
  final inverse = 1 - scale;
  return <double>[
    // dart format off
    inverse * luminanceR + scale, inverse * luminanceG,         inverse * luminanceB,         0, 0,
    inverse * luminanceR,         inverse * luminanceG + scale, inverse * luminanceB,         0, 0,
    inverse * luminanceR,         inverse * luminanceG,         inverse * luminanceB + scale, 0, 0,
    0,                            0,                            0,                            1, 0,
    // dart format on
  ];
}

/// LIGHTNESS, [lightness] in −100…100: positive lerps the picture toward
/// white, negative toward black (Photoshop's 명도 slider behaviour), so
/// ±100 is a flat white/black wash and 0 is a no-op.
List<double> lightnessMatrix(double lightness) {
  final amount = (lightness / 100).clamp(-1.0, 1.0);
  final scale = 1 - amount.abs();
  final offset = amount > 0 ? 255 * amount : 0.0;
  return <double>[
    // dart format off
    scale, 0,     0,     0, offset,
    0,     scale, 0,     0, offset,
    0,     0,     scale, 0, offset,
    0,     0,     0,     1, 0,
    // dart format on
  ];
}

/// LAYER COLOUR — black to [main], white to [sub], opaque ARGB both, and
/// what lies between to the mix of the two its luminance says: how CLIP
/// STUDIO's レイヤーカラー shows a layer, and what fx Tint makes of one. Alpha
/// is left as it is.
List<double> layerColorMatrix({required int main, required int sub}) {
  List<double> channel(int from, int to) {
    final reach = (to - from) / 255;
    return [
      reach * luminanceR,
      reach * luminanceG,
      reach * luminanceB,
      0,
      from.toDouble(),
    ];
  }

  return <double>[
    ...channel(argbRed(main), argbRed(sub)),
    ...channel(argbGreen(main), argbGreen(sub)),
    ...channel(argbBlue(main), argbBlue(sub)),
    0, 0, 0, 1, 0, //
  ];
}

/// MIXED: red, green and blue each so much of the three and of white, by its
/// row of [shares].
///
/// ↩️Till 2026-12-26 it said here: 「🔬As After Effects' Channel Mixer mixes
/// them (검증 2026-12-23, 32,768 colours, on what-reads-round-a-pixel-joins-
/// the-fx-list): within 0.01 of 255.」 The sums are the same still: they are
/// what the lanes say (card effects-made-our-own-way).
List<double> mixedChannelsMatrix(List<List<double>> shares) => [
  for (final [red, green, blue, constant] in shares) ...[
    red, green, blue, 0, constant * 255, //
  ],
  0, 0, 0, 1, 0,
];

/// INVERTED: red, green or blue as far from white as it was from black —
/// each of [channels], 0 its red — and the rest as they were.
List<double> invertedChannelsMatrix(Set<int> channels) {
  double scale(int channel) => channels.contains(channel) ? -1 : 1;
  final (red, green, blue) = (scale(0), scale(1), scale(2));
  double from(double scale) => scale < 0 ? 255 : 0;
  return <double>[
    red, 0, 0, 0, from(red), //
    0, green, 0, 0, from(green),
    0, 0, blue, 0, from(blue),
    0, 0, 0, 1, 0,
  ];
}

/// NTSC's YIQ, each part by what of a colour it is and what of it each
/// channel holds: Rec. 601's luminance Y, and I and Q, 0.8773 of R − Y and
/// 0.4921 of B − Y turned 33 degrees (SMPTE 170M; 47 CFR §73.682 has them to
/// two places).
///
/// ↩️Till 2026-12-26 the two chrominances' figures were a hair otherwise,
/// 「🔬As After Effects' Invert holds them (검증 2026-12-23, 32,768 colours a
/// part, on eleven-colour-effects-join-the-fx-list): within 0.012 of 255」.
/// They are the standard's own since (card effects-made-our-own-way).
enum YiqPart {
  luminance([0.299, 0.587, 0.114], [1, 1, 1], middle: 0.5),
  inPhase(
    [0.5959, -0.27456, -0.32134],
    [0.95599, -0.27201, -1.10674],
    middle: 0,
  ),
  quadrature(
    [0.21154, -0.52274, 0.3112],
    [0.62082, -0.6472, 1.70423],
    middle: 0,
  );

  const YiqPart(this.weights, this.held, {required this.middle});

  final List<double> weights;
  final List<double> held;

  /// What of it is as far from its lowest as from its highest.
  final double middle;
}

/// INVERTED in YIQ: as much of [part] as lay on the one side of its middle
/// on the other, the other two as they were.
List<double> invertedYiqMatrix(YiqPart part) => <double>[
  for (var row = 0; row < 3; row += 1) ...[
    for (var column = 0; column < 3; column += 1)
      (row == column ? 1 : 0) - 2 * part.held[row] * part.weights[column],
    0,
    2 * part.held[row] * part.middle * 255,
  ],
  0, 0, 0, 1, 0, //
];

/// FILL — every channel the one of [color], an ARGB read as opaque, and the
/// alpha [opacity] of what it was: so much of one colour in the picture's
/// place (Porter and Duff's `in`, 1984), and none of what was there.
///
/// ↩️Till 2026-12-26 it said here: 「After Effects' Fill at an opacity shows
/// none of what it fills (measured there, 관제 2026-12-22).」 The sums are the
/// same still; what they stand on is told anew since (card
/// effects-made-our-own-way).
List<double> fillMatrix(int color, {required double opacity}) => <double>[
  0, 0, 0, 0, argbRed(color).toDouble(), //
  0, 0, 0, 0, argbGreen(color).toDouble(),
  0, 0, 0, 0, argbBlue(color).toDouble(),
  0, 0, 0, opacity, 0,
];

/// FADED: every colour as it is, and [opacity] of its alpha.
List<double> fadingMatrix(double opacity) => <double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, opacity, 0,
];

/// HUE / SATURATION / LIGHTNESS as ONE matrix, applied in that order — the
/// single effect the UI shows as three lanes.
List<double> hueSaturationMatrix({
  required double hueDegrees,
  required double saturation,
  required double lightness,
}) {
  var matrix = hueRotationMatrix(hueDegrees);
  matrix = composeColorMatrices(saturationMatrix(saturation), matrix);
  return composeColorMatrices(lightnessMatrix(lightness), matrix);
}
