import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';

import '../helpers/a_dab_laid_alone.dart';

/// asinh 1 = ln(1 + √2): the corner integral of a unit square.
final _asinhOfOne = math.log(1 + math.sqrt2);

/// What a byte of the engine's alpha may stand off a coverage: its
/// rounding, and the 16-bit pile's under it.
const _aByte = 1 / 255;

/// What one dab lays on the engine, alone over nothing (`aDabLaidAlone`).
///
/// ↩️Till 2026-12-17 these read a CPU walk of the dab's cascade
/// (`brushPixelCoveragesForDab`), a copy of the kernel's formula
/// (dab.wgsl `dab_source`) that the law keeps no copy of, not even as the
/// tests' oracle (rust `kernels/mod.rs`); the pins on the walk's own shape
/// (its list, its order, its visitor) went with it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BrushDab dab({
    double x = 10,
    double y = 10,
    double size = 4,
    double opacity = 1,
    double flow = 1,
    double hardness = 1,
    BrushTipShape tipShape = BrushTipShape.round,
    double roundness = 1.0,
    double angleDegrees = 0.0,
    BrushTipMask? tipMask,
    BrushAntiAlias antiAlias = BrushAntiAlias.high,
  }) {
    return BrushDab(
      center: CanvasPoint(x: x, y: y),
      color: 0xFF000000,
      size: size,
      opacity: opacity,
      flow: flow,
      hardness: hardness,
      tipShape: tipShape,
      pressure: 1,
      sequence: 0,
      roundness: roundness,
      angleDegrees: angleDegrees,
      tipMask: tipMask,
      antiAlias: antiAlias,
    );
  }

  // ↩️I-50: at 3단계 a nib smaller than the step's edge is all edge, so the
  // pins on a HARD nib's own disc read it at 없음 — the one step that adds
  // no edge and leaves full coverage full.
  const noEdge = BrushAntiAlias.none;

  // Left half fully opaque, right half transparent: orientation-revealing.
  final halfMask = BrushTipMask(
    id: 'half',
    size: 8,
    alpha: Uint8List.fromList([
      for (var y = 0; y < 8; y += 1)
        for (var x = 0; x < 8; x += 1)
          if (x < 4) 255 else 0,
    ]),
  );

  test('a dab of no size, no opacity or no flow lays nothing', () {
    for (final empty in [dab(size: 0), dab(opacity: 0), dab(flow: 0)]) {
      expect(aDabLaidAlone(empty), isEmpty, reason: '$empty');
    }
  });

  test('a square tip covers its whole square', () {
    expect(
      aDabLaidAlone(dab(x: 1, y: 1, size: 2, tipShape: BrushTipShape.square)),
      {(0, 0): 1.0, (1, 0): 1.0, (0, 1): 1.0, (1, 1): 1.0},
    );
  });

  test('a hard round tip lays nothing outside its radius', () {
    expect(
      aDabLaidAlone(dab(x: 1, y: 1, size: 1, hardness: 1, antiAlias: noEdge)),
      isEmpty,
    );
  });

  test('at a step, a pixel\'s square past the rim takes its share — a dot '
      'at four pixels\' corner, a quarter of its area each', () {
    // Q6 b: a small round tip is read under a pixel's WHOLE square, so a
    // dot lays its area wherever it lies. ↩️Read along the radius (Q4) a
    // pixel reached half a pixel past the rim and no further, and a dot
    // of 0.4 at the corner, its centres 0.707 out, laid nothing at all.
    final past = aDabLaidAlone(dab(x: 1, y: 1, size: 1, hardness: 1));
    expect(past, hasLength(4));
    expect(past.values.every((c) => c > 0 && c < 0.5), isTrue);
    final dot = aDabLaidAlone(dab(x: 1, y: 1, size: 0.4, hardness: 1));
    expect(dot, hasLength(4));
    expect(
      dot.values,
      everyElement(closeTo(math.pi * 0.2 * 0.2 / 4, _aByte)),
      reason: 'each square holds a quarter of the dot',
    );
  });

  test('a hard round tip lays whole inside its radius', () {
    for (final size in [2.0, 4.0]) {
      final laid = aDabLaidAlone(
        dab(x: 10, y: 10, size: size, hardness: 1, antiAlias: noEdge),
      );
      expect(laid, isNotEmpty, reason: 'size $size');
      expect(laid.values, everyElement(1.0), reason: 'size $size');
    }
  });

  test('a soft round tip lays less towards its edge', () {
    // 1단계's edge is narrower than this ramp, so the ramp is the
    // hardness's own (I-50: 「경도 램프가 더 넓으면 그쪽」).
    final laid = aDabLaidAlone(
      dab(x: 10, y: 10, size: 4, hardness: 0.5, antiAlias: BrushAntiAlias.low),
    );
    final nearCenter = laid[(9, 9)]!;
    final nearEdge = laid[(8, 9)]!;
    // The square of the pixel by the centre — (0, 0)–(1, 1) from it — is
    // whole where it lies within 1 of it and loses the ramp's (r − 1)
    // past that, out to the corner at √2: 2·∫₀^{π/4} ∫₁^{sec θ}
    // (r − 1) r dr dθ = 2·((√2 + asinh 1)/6 − 1/2 + π/24) of it (Q6 b).
    // ↩️0.979 while a pixel was read along the radius (Q4).
    expect(
      nearCenter,
      closeTo(
        1 - 2 * ((math.sqrt2 + _asinhOfOne) / 6 - 0.5 + math.pi / 24),
        _aByte,
      ),
    );
    expect(nearEdge, allOf(greaterThan(0), lessThan(nearCenter)));
  });

  test('a round tip of no hardness falls off from its centre', () {
    final laid = aDabLaidAlone(dab(x: 10, y: 10, size: 4, hardness: 0));
    // The cone 1 − r/2 over the pixel's square by the centre: one less
    // half the square's mean distance from its corner, (√2 + asinh 1)/3
    // (Q6 b). ↩️At its centre's distance alone, 1 − 0.707/2, while a pixel
    // was read along the radius (Q4).
    expect(
      laid[(9, 9)],
      closeTo(1 - (math.sqrt2 + _asinhOfOne) / 6, _aByte),
    );
    expect(laid[(8, 9)], lessThan(laid[(9, 9)]!));
  });

  test('an elliptical tip flattens its minor axis at angle 0', () {
    // Size 10 (radius 5), roundness 0.4 -> minor radius 2: pixels along
    // the horizontal major axis stay covered out to the full radius while
    // vertical pixels beyond the minor radius drop out.
    final laid = aDabLaidAlone(dab(x: 10.5, y: 10.5, size: 10, roundness: 0.4))
        .keys;
    expect(laid, contains((14, 10))); // dx=+4 along major axis
    expect(laid, contains((6, 10))); // dx=-4 along major axis
    expect(laid, isNot(contains((10, 14)))); // dy=+4 beyond minor radius
    expect(laid, isNot(contains((10, 6)))); // dy=-4 beyond minor radius
    expect(laid, contains((10, 11))); // dy=+1 within minor radius
  });

  test('an elliptical tip at angle 90 swaps the axes', () {
    final laid = aDabLaidAlone(
      dab(x: 10.5, y: 10.5, size: 10, roundness: 0.4, angleDegrees: 90),
    ).keys;
    expect(laid, contains((10, 14))); // vertical is now the major axis
    expect(laid, contains((10, 6)));
    expect(laid, isNot(contains((14, 10)))); // horizontal is now minor
    expect(laid, isNot(contains((6, 10))));
  });

  test('an elliptical tip at 45 degrees tilts its major axis up-right', () {
    // Visual counterclockwise angle in y-down screen coordinates: the
    // major axis at 45 degrees runs toward (+x, -y).
    final laid = aDabLaidAlone(
      dab(x: 10.5, y: 10.5, size: 12, roundness: 0.3, angleDegrees: 45),
    ).keys;
    expect(laid, contains((13, 7))); // up-right along the major axis
    expect(laid, contains((7, 13))); // down-left along the major axis
    expect(laid, isNot(contains((13, 13)))); // perpendicular: outside
    expect(laid, isNot(contains((7, 7))));
  });

  test('a whole roundness keeps the circle whatever the angle', () {
    expect(
      aDabLaidAlone(
        dab(x: 10.3, y: 9.8, size: 6, hardness: 0.5, angleDegrees: 73),
      ),
      aDabLaidAlone(dab(x: 10.3, y: 9.8, size: 6, hardness: 0.5)),
    );
  });

  test('a picture tip covers only where its picture has alpha', () {
    // Size 8 (radius 4), half-opaque mask at angle 0: pixels left of the
    // center are covered, pixels right of it are not.
    final laid = aDabLaidAlone(
      dab(x: 10.5, y: 10.5, size: 8, tipMask: halfMask),
    ).keys;
    expect(laid, contains((8, 10))); // dx=-2 -> opaque left half
    expect(laid, isNot(contains((13, 10)))); // dx=+3 -> transparent half
  });

  test('a picture tip turns with its angle', () {
    // At 90 degrees (visual CCW) the opaque half turns to face
    // downward in y-down screen coordinates: tipU = -dy for dx=0, so
    // pixels BELOW the center map to the mask's opaque (negative-u) half.
    final laid = aDabLaidAlone(
      dab(x: 10.5, y: 10.5, size: 8, tipMask: halfMask, angleDegrees: 90),
    ).keys;
    expect(laid, contains((10, 12))); // below center -> covered
    expect(laid, isNot(contains((10, 8)))); // above center -> transparent
  });

  test('a picture tip has no hardness', () {
    expect(
      aDabLaidAlone(
        dab(x: 10.5, y: 10.5, size: 8, tipMask: halfMask, hardness: 0.0),
      ),
      aDabLaidAlone(
        dab(x: 10.5, y: 10.5, size: 8, tipMask: halfMask, hardness: 1.0),
      ),
    );
  });

  // ↩️This said 「and tipShape」 from P17 (`faea21102`, 07-06), before a
  // mask under a square came to be a square baked into one
  // (`BrushTipStampCache`): a picture's step smooths it (H60, 11-15), a
  // baked square is laid as it was baked.
  test('a mask under a square is a square baked into one — laid as it was '
      'baked, as a picture is at 없음 alone', () {
    expect(
      aDabLaidAlone(
        dab(
          x: 10.5,
          y: 10.5,
          size: 8,
          tipMask: halfMask,
          tipShape: BrushTipShape.square,
        ),
      ),
      aDabLaidAlone(
        dab(x: 10.5, y: 10.5, size: 8, tipMask: halfMask, antiAlias: noEdge),
      ),
    );
  });

  test('its paper repeats every texture across, from the canvas\'s origin',
      () {
    // A paper of four texels a row, each its own, one pixel a texel: a
    // whole nib laid over it reads the texel under each pixel's centre.
    // ↩️Pinned on a Dart sampler of the paper
    // (`sampleBrushTipMaskTiledCoverage`) till 2026-12-17, which only the
    // CPU walk of a dab read.
    final paper = BrushTipMask(
      id: 'four',
      size: 4,
      alpha: Uint8List.fromList([
        for (var y = 0; y < 4; y += 1) ...[40, 100, 170, 240],
      ]),
    );
    final laid = aDabLaidAlone(
      dab(x: 64, y: 64, size: 40, antiAlias: noEdge).copyWith(
        textureMask: paper,
        textureDensity: 1,
      ),
    );
    for (var x = 52; x < 76; x += 1) {
      expect(laid[(x, 60)], closeTo(paper.alpha[x % 4] / 255, _aByte),
          reason: 'at $x');
    }
  });

  test('a fractional centre lays the pixels on its radius', () {
    expect(
      aDabLaidAlone(
        dab(x: 10.5, y: 10.5, size: 2, hardness: 1, antiAlias: noEdge),
      ).keys.toSet(),
      {(10, 9), (9, 10), (10, 10), (11, 10), (10, 11)},
    );
  });
}
