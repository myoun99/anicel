import 'dart:math' as math;
import 'dart:typed_data';

import '../models/brush_tip_mask.dart';

/// The bilinear blend of a texel quad, clamped to unit coverage — THE lerp
/// grouping both mask samplers in this file share (top row, bottom row,
/// then vertically), so neither groups it another way.
///
/// ↩️Two lattice samplers — the Dart dab loop's, which held the fractions
/// precomputed per axis pixel and handed them in (hence the one-minus
/// fractions as arguments) — were pinned byte for byte against these till
/// 2026-11-14, and went with that loop (board
/// `the-off-engine-cpu-commit-lives-only-for-tests`).
/// [vm:prefer-inline] keeps this a leaf, not a per-pixel call.
@pragma('vm:prefer-inline')
double bilinearMix({
  required double topLeft,
  required double topRight,
  required double bottomLeft,
  required double bottomRight,
  required double fractionX,
  required double oneMinusFractionX,
  required double fractionY,
  required double oneMinusFractionY,
}) =>
    ((topLeft * oneMinusFractionX + topRight * fractionX) * oneMinusFractionY +
            (bottomLeft * oneMinusFractionX + bottomRight * fractionX) *
                fractionY)
        .clamp(0.0, 1.0);

/// Bilinear coverage sample of a sampled brush tip at a tip-space offset.
///
/// [tipU]/[tipV] are the pixel-center offset rotated onto the tip axes with
/// the minor axis already stretched by `1/roundness` (the same tip-space
/// transform the parametric elliptical tips use), so the mask always maps
/// onto the square `[-radius, radius]^2`. Texels outside the mask read as
/// zero, so coverage fades out cleanly at the tip border.
///
/// This is THE single coverage implementation for sampled tips on the CPU
/// (`tipCoverageAt` — the brush swatch's, a stamp's tip); the engine's is
/// `dab.wgsl`'s. ↩️The commit and the live rasterizer read it too, till
/// the engine took them (the last of them 2026-11-14).
double sampleBrushTipMaskCoverage({
  required BrushTipMask mask,
  required double tipU,
  required double tipV,
  required double radius,
}) {
  final scale = mask.size / (2.0 * radius);
  final maskX = (tipU + radius) * scale - 0.5;
  final maskY = (tipV + radius) * scale - 0.5;
  final x0 = maskX.floor();
  final y0 = maskY.floor();
  final fractionX = maskX - x0;
  final fractionY = maskY - y0;

  final size = mask.size;
  final alpha = mask.alpha;
  double texel(int x, int y) {
    if (x < 0 || y < 0 || x >= size || y >= size) {
      return 0.0;
    }
    return alphaByteOnUnit[alpha[y * size + x]];
  }

  return bilinearMix(
    topLeft: texel(x0, y0),
    topRight: texel(x0 + 1, y0),
    bottomLeft: texel(x0, y0 + 1),
    bottomRight: texel(x0 + 1, y0 + 1),
    fractionX: fractionX,
    oneMinusFractionX: 1.0 - fractionX,
    fractionY: fractionY,
    oneMinusFractionY: 1.0 - fractionY,
  );
}

/// What a sampled tip lays at ([tipU], [tipV]) under its step's box
/// (`brushTipGeometry`, H60): the picture as [sampleBrushTipMaskCoverage]
/// reads it — linear between texels, nothing past its square — averaged
/// over a box [across] texels wide along its rows and [down] down its
/// columns, about where that read falls. Both are over 0.
///
/// The engine's is dab.wgsl's `dab_tip_boxed`, on integers, over the same
/// five parts of each way of the box: the texel it starts in and the next,
/// the whole ones between, the texel it ends in and the next. Each part
/// holds a sum of the tip's summed table ([_summedOf]); the box takes all
/// of a whole texel and of an end texel the integral over the box of the
/// tent it is read by.
double sampleBrushTipMaskBoxed({
  required BrushTipMask mask,
  required double tipU,
  required double tipV,
  required double radius,
  required double across,
  required double down,
}) {
  final size = mask.size;
  final scale = size / (2.0 * radius);
  final columns = _BoxWay((tipU + radius) * scale - 0.5, across, size);
  final rows = _BoxWay((tipV + radius) * scale - 0.5, down, size);
  final summed = _summedOf(mask);
  final width = size + 1;
  var sum = 0.0;
  for (var row = 0; row < 5; row += 1) {
    final above = rows.ends[row] * width;
    final below = rows.ends[row + 1] * width;
    var along = 0.0;
    for (var column = 0; column < 5; column += 1) {
      final left = columns.ends[column];
      final right = columns.ends[column + 1];
      final held =
          summed[below + right] -
          summed[below + left] -
          summed[above + right] +
          summed[above + left];
      along += columns.takes[column] * held;
    }
    sum += rows.takes[row] * along;
  }
  return (sum / (across * down) / 255.0).clamp(0.0, 1.0);
}

/// One way of a box [width] texels wide about [centre] — texel k's centre
/// at k — over a tip of [size]: where its five parts end, as the summed
/// table counts (its word k holds the texels before k), and what it takes
/// of each part's texels. Where the box ends in the texel it starts in or
/// the next, the parts past it are empty and the texels it reaches take
/// what both its ends give them.
final class _BoxWay {
  factory _BoxWay(double centre, double width, int size) {
    final low = centre - width / 2.0;
    final high = centre + width / 2.0;
    final first = low.floor();
    final last = high.floor();
    final (from, to) = (low - first, high - last);
    // Of a texel's tent, what a box ending f past its centre holds, and of
    // the next one's.
    double rising(double f) => 1.0 - (1.0 - f) * (1.0 - f) / 2.0;
    double next(double f) => f * f / 2.0;
    final takes = switch (last - first) {
      0 => [rising(to) - rising(from), next(to) - next(from), 1.0, 0.0, 0.0],
      1 => [1.0 - rising(from), rising(to) - next(from), 1.0, 0.0, next(to)],
      _ => [1.0 - rising(from), 1.0 - next(from), 1.0, rising(to), next(to)],
    };
    final between = math.max(last, first + 2);
    final end = math.max(last + 1, between);
    final ends = [first, first + 1, first + 2, between, end, last + 2];
    return _BoxWay._([
      for (final at in ends) at.clamp(0, size),
    ], takes);
  }

  _BoxWay._(this.ends, this.takes);

  final List<int> ends;
  final List<double> takes;
}

/// [mask]'s summed table, made once a mask: (size + 1)² sums, the one at
/// (column, row) of the alphas above and left of it — a row and a column
/// of 0 first —, as the engine's (`Texture::summed`).
Uint32List _summedOf(BrushTipMask mask) => _summed[mask] ??= _summing(mask);
final Expando<Uint32List> _summed = Expando('summed tips');

Uint32List _summing(BrushTipMask mask) {
  final size = mask.size;
  final width = size + 1;
  final sums = Uint32List(width * width);
  for (var row = 0; row < size; row += 1) {
    var along = 0;
    for (var column = 0; column < size; column += 1) {
      along += mask.alpha[row * size + column];
      final above = sums[row * width + column + 1];
      sums[(row + 1) * width + column + 1] = above + along;
    }
  }
  return sums;
}

/// Tiled (wrapping) bilinear coverage sample — the dual-brush texture.
///
/// [dx]/[dy] are the pixel-center offset from the dab center in canvas
/// pixels, [period] the tile size in canvas pixels, and [offsetU]/[offsetV]
/// the dab's random phase in tile fractions. Like [sampleBrushTipMaskCoverage]
/// this is THE single implementation on the CPU
/// (`forEachBrushPixelCoverage`).
double sampleBrushTipMaskTiledCoverage({
  required BrushTipMask mask,
  required double dx,
  required double dy,
  required double period,
  required double offsetU,
  required double offsetV,
}) {
  final size = mask.size;
  final alpha = mask.alpha;
  var u = dx / period + offsetU;
  var v = dy / period + offsetV;
  u -= u.floorToDouble();
  v -= v.floorToDouble();
  final maskX = u * size - 0.5;
  final maskY = v * size - 0.5;
  final x0 = maskX.floor();
  final y0 = maskY.floor();
  final fractionX = maskX - x0;
  final fractionY = maskY - y0;

  double texel(int x, int y) {
    final wrappedX = ((x % size) + size) % size;
    final wrappedY = ((y % size) + size) % size;
    return alphaByteOnUnit[alpha[wrappedY * size + wrappedX]];
  }

  return bilinearMix(
    topLeft: texel(x0, y0),
    topRight: texel(x0 + 1, y0),
    bottomLeft: texel(x0, y0 + 1),
    bottomRight: texel(x0 + 1, y0 + 1),
    fractionX: fractionX,
    oneMinusFractionX: 1.0 - fractionX,
    fractionY: fractionY,
    oneMinusFractionY: 1.0 - fractionY,
  );
}
