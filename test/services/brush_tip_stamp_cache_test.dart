import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';

/// R20-B tip-stamp cache (the CSP/PS brush architecture): a square resolves
/// to a prerendered, quantized raster mask consumed through the
/// unrotated-lattice fast path; a round tip is its profile and is only
/// quantized (Q4, 2026-10-25), and a raster tip is sampled as it is (F-251).
/// Resolution is idempotent and deterministic; the same key returns the same
/// mask object, so uploads and lattices amortize across a stroke.
void main() {
  BrushDab dab({
    double size = 12,
    double hardness = 1,
    double roundness = 1,
    double angle = 0,
    BrushTipShape shape = BrushTipShape.round,
    BrushTipMask? tipMask,
    double x = 16,
    double y = 16,
  }) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: 0xFF000000,
    size: size,
    opacity: 1,
    flow: 1,
    hardness: hardness,
    tipShape: shape,
    pressure: 1,
    sequence: 0,
    roundness: roundness,
    angleDegrees: angle,
    tipMask: tipMask,
  );

  test('a SQUARE resolves to an unrotated cached-mask dab, idempotent and '
      'deterministic (same mask OBJECT)', () {
    final cache = BrushTipStampCache();
    final resolved = cache.resolveDab(
      dab(size: 12.1, hardness: 0.5, shape: BrushTipShape.square),
    );

    expect(resolved.tipMask, isNotNull);
    expect(
      resolved.tipMask!.id,
      startsWith(BrushTipStampCache.resolvedIdPrefix),
    );
    expect(resolved.angleDegrees, 0.0);
    expect(resolved.roundness, 1.0);
    expect(resolved.size, closeTo(12.0, 0.3), reason: 'quantized size');

    final again = cache.resolveDab(
      dab(size: 12.1, hardness: 0.5, shape: BrushTipShape.square),
    );
    expect(
      identical(again.tipMask, resolved.tipMask),
      isTrue,
      reason: 'cache hit returns the identical mask object',
    );

    final rere = cache.resolveDab(resolved);
    expect(
      identical(rere, resolved),
      isTrue,
      reason: 'resolving a resolved dab is a no-op',
    );
  });

  // Q4 (board a-one-pixel-dab-drops-out-by-where-it-lies, 2026-10-25): a
  // round tip is its profile, read where it lies — a stamp blurred it a
  // second time.
  test('a ROUND dab is not baked — it resolves to its quantized self, its '
      'angle and roundness as they were, and idempotently', () {
    final cache = BrushTipStampCache();
    final resolved = cache.resolveDab(
      dab(size: 12.1, hardness: 0.503, roundness: 0.7, angle: 33.4),
    );

    expect(resolved.tipMask, isNull);
    expect(resolved.size, closeTo(12.0, 0.3), reason: 'quantized size');
    expect(resolved.hardness, 64 / 128, reason: 'quantized hardness');
    expect(resolved.roundness, 0.7);
    expect(resolved.angleDegrees, 33.4);
    expect(cache.entryCount, 0, reason: 'nothing was baked');
    expect(
      identical(cache.resolveDab(resolved), resolved),
      isTrue,
      reason: 'resolving a resolved dab is a no-op',
    );
  });

  test('stamp dabs (lift/fill pixels) bypass the cache untouched', () {
    final cache = BrushTipStampCache();
    final stampDab = dab().copyWith(
      stamp: BrushStampImage(
        id: 's',
        width: 1,
        height: 1,
        rgba: Uint8List.fromList([1, 2, 3, 4]),
      ),
    );
    expect(identical(cache.resolveDab(stampDab), stampDab), isTrue);
  });

  // The lift leaves a width of zero as it is (`markUnderAPixel`), and a dab
  // of no size lays nothing (`dirtyRegionForBrushDab`).
  test('a dab of no size is left as it is, whatever its tip — not made a '
      'speck of the smallest step', () {
    final cache = BrushTipStampCache();
    for (final shape in [BrushTipShape.round, BrushTipShape.square]) {
      final none = dab(size: 0, shape: shape);
      expect(identical(cache.resolveDab(none), none), isTrue, reason: '$shape');
    }
    expect(cache.entryCount, 0, reason: 'nothing was baked');
  });

  test('a hard round resolved dab covers the same disc: full alpha at the '
      'center, empty outside the radius', () {
    final cache = BrushTipStampCache();
    // At 없음: the disc itself, with no anti-alias edge grown inside it
    // (I-50 — at 3단계 the stamp carries a ramp in from the rim).
    final resolved = cache.resolveDab(
      dab(size: 16, x: 16, y: 16).copyWith(antiAlias: BrushAntiAlias.none),
    );
    final result = materializeBrushDabSequenceOnBitmapSurface(
      surface: BitmapSurface(
        canvasSize: const CanvasSize(width: 32, height: 32),
        tileSize: 128,
      ),
      sequence: BrushDabSequence([resolved]),
    );
    final tile = result.surface.tiles[TileCoord(x: 0, y: 0)]!;
    int alphaAt(int x, int y) =>
        tile.pixels[tile.byteOffsetForPixel(x: x, y: y) + 3];

    expect(alphaAt(16, 16), 255, reason: 'center is fully covered');
    expect(alphaAt(16, 9), greaterThan(200), reason: 'inside the disc');
    expect(alphaAt(16, 2), 0, reason: 'outside the radius stays empty');
    expect(alphaAt(2, 2), 0, reason: 'corner outside the disc stays empty');
  });

  // F-251 (2026-10-01): a raster tip is sampled where it is — baking one cost
  // its source's resolution per degree, and the baked mask lost the corners.
  group('a raster tip is not baked', () {
    BrushTipMask solid() => BrushTipMask(
      id: 'solid',
      size: 4,
      alpha: Uint8List(16)..fillRange(0, 16, 255),
    );

    int alphaAt(BitmapSurface surface, int x, int y) {
      final tile = surface.tiles[TileCoord(x: 0, y: 0)];
      return tile == null
          ? 0
          : tile.pixels[tile.byteOffsetForPixel(x: x, y: y) + 3];
    }

    BitmapSurface laid(BrushDab dab) =>
        materializeBrushDabSequenceOnBitmapSurface(
          surface: BitmapSurface(
            canvasSize: const CanvasSize(width: 64, height: 64),
            tileSize: 128,
          ),
          sequence: BrushDabSequence([BrushTipStampCache().resolveDab(dab)]),
        ).surface;

    test('it passes through as it is — its own mask, angle and roundness, '
        'and nothing in the cache', () {
      final cache = BrushTipStampCache();
      final raster = dab(
        size: 6,
        tipMask: solid(),
        angle: 117,
        roundness: 0.6,
      );
      expect(identical(cache.resolveDab(raster), raster), isTrue);
      expect(cache.entryCount, 0);
    });

    test('a rotated one keeps its corners', () {
      // A solid square turned 45° reaches its radius × √2 along the axes —
      // 14px from the centre of a 20px dab. The baked mask held only the
      // dab's own box and cut that off at 10.
      final turned = laid(
        dab(size: 20, tipMask: solid(), angle: 45, x: 32, y: 32),
      );
      expect(alphaAt(turned, 44, 32), greaterThan(0), reason: 'past the box');
      expect(alphaAt(turned, 32, 44), greaterThan(0), reason: 'past the box');
      expect(
        alphaAt(turned, 42, 42),
        0,
        reason: 'the box corner is outside the turned square',
      );
    });

    test('a 90° turn moves an asymmetric tip onto one side', () {
      // A 4x4 tip whose TOP half is opaque.
      final half = BrushTipMask(
        id: 'half',
        size: 4,
        alpha: Uint8List(16)..fillRange(0, 8, 255),
      );
      double mass(BitmapSurface surface, bool Function(int x, int y) keep) {
        var sum = 0.0;
        for (var y = 22; y < 42; y += 1) {
          for (var x = 22; x < 42; x += 1) {
            if (keep(x, y)) {
              sum += alphaAt(surface, x, y);
            }
          }
        }
        return sum;
      }

      final upright = laid(dab(size: 16, tipMask: half, x: 32, y: 32));
      expect(
        mass(upright, (_, y) => y < 32),
        greaterThan(mass(upright, (_, y) => y >= 32) * 4),
        reason: 'upright: the mass stays in the top half',
      );
      final turned = laid(
        dab(size: 16, tipMask: half, angle: 90, x: 32, y: 32),
      );
      final left = mass(turned, (x, _) => x < 32);
      final right = mass(turned, (x, _) => x >= 32);
      expect(
        (left - right).abs(),
        greaterThan((left + right) * 0.6),
        reason: '90°: the mass concentrates on one side',
      );
    });
  });

  test('no round dab is baked — a circle or an ellipse, at any angle', () {
    // ↩️A circle was one stamp at every angle and an ellipse one a degree
    // until 2026-10-25; neither is a stamp now.
    final cache = BrushTipStampCache();
    for (final round in [
      dab(size: 30),
      dab(size: 30, angle: 137),
      dab(size: 30, roundness: 0.5),
      dab(size: 30, roundness: 0.5, angle: 137),
    ]) {
      expect(cache.resolveDab(round).tipMask, isNull);
    }
    expect(cache.entryCount, 0);
  });

  test('🚨a size that grows evenly is laid growing evenly up to 64 px: no '
      'two next to each other more than a 16th of a pixel apart', () {
    // 🔬검증/서피스 2026-12-30: Clip Studio's widest step of a 10 px pen's
    // width was 0.06 px, and this one's 0.26 at a quarter of a pixel a step.
    final cache = BrushTipStampCache();
    for (final shape in [BrushTipShape.round, BrushTipShape.square]) {
      var before = 1.0;
      for (var size = 1.0; size <= 64; size += 0.01) {
        final laid = cache.resolveDab(dab(size: size, shape: shape)).size;
        expect(laid, closeTo(size, 1 / 32 + 1e-9));
        expect(laid - before, inInclusiveRange(0, 1 / 16), reason: '$size');
        before = laid;
      }
    }
  });

  test('size quantization: log steps past 64 px, going on from there, and '
      'round-trip stable', () {
    double laid(double size) => BrushTipStampCache.dequantizeSize(
      BrushTipStampCache.quantizeSizeStep(size),
    );
    expect(laid(64), 64);
    expect(laid(64.3), 64);
    expect(laid(64.5), closeTo(64.7, 0.01));
    final big = BrushTipStampCache.dequantizeSize(
      BrushTipStampCache.quantizeSizeStep(500),
    );
    expect(big, closeTo(500, 500 * 0.011), reason: '~1.1% steps at 500px');
    // Quantization is a projection: dequantize(quantize(x)) is a fixpoint.
    for (final size in [3.3, 64.0, 77.7]) {
      expect(laid(laid(size)), laid(size));
    }
  });

  // A square is all the cache still bakes.
  BrushDab square(double size) =>
      dab(size: size, shape: BrushTipShape.square);

  test('the LRU byte budget evicts oldest masks but keeps the newest', () {
    final cache = BrushTipStampCache(byteBudget: 1);
    final first = cache.resolveDab(square(10)).tipMask!;
    final second = cache.resolveDab(square(20)).tipMask!;
    expect(cache.entryCount, 1, reason: 'budget of 1 byte keeps only newest');
    expect(identical(cache.resolveDab(square(20)).tipMask, second), isTrue);
    expect(
      identical(cache.resolveDab(square(10)).tipMask, first),
      isFalse,
      reason: 'the evicted mask re-renders (deterministic bytes regardless)',
    );
  });

  test('a mask weighs its alpha and the engine\'s words of it: five bytes '
      'a texel (F-627)', () {
    final cache = BrushTipStampCache(byteBudget: 1 << 30);
    final mask = cache.resolveDab(square(20)).tipMask!;

    expect(cache.residentBytes, mask.size * mask.size * 5);
  });

  test('a resolve is a use: a mask asked for again outlives one asked for '
      'once since', () {
    final cache = BrushTipStampCache(byteBudget: 1 << 30);
    final small = cache.resolveDab(square(10)).tipMask!;
    final large = cache.resolveDab(square(20)).tipMask!;
    // Room for these two and no more.
    cache.byteBudget = cache.residentBytes;

    expect(identical(cache.resolveDab(square(10)).tipMask, small), isTrue);
    cache.resolveDab(square(15));

    expect(
      identical(cache.resolveDab(square(10)).tipMask, small),
      isTrue,
      reason: 'asked for again, so not the least recently used',
    );
    expect(
      identical(cache.resolveDab(square(20)).tipMask, large),
      isFalse,
      reason: 'the least recently used went',
    );
  });
}
