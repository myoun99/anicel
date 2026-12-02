import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/services/brush_tip_mask_defaults.dart';
import 'package:anicel/src/services/brush_tip_mask_sampling.dart';

void main() {
  group('BrushTipMask', () {
    test('validates id, size, and byte count', () {
      expect(
        () => BrushTipMask(id: '', size: 2, alpha: Uint8List(4)),
        throwsArgumentError,
      );
      expect(
        () => BrushTipMask(id: 'tip', size: 0, alpha: Uint8List(0)),
        throwsArgumentError,
      );
      expect(
        () => BrushTipMask(id: 'tip', size: 2, alpha: Uint8List(3)),
        throwsArgumentError,
      );
    });

    test('json round-trips content', () {
      final mask = BrushTipMask(
        id: 'tip',
        size: 2,
        alpha: Uint8List.fromList([0, 64, 128, 255]),
      );
      expect(BrushTipMask.fromJson(mask.toJson()), mask);
    });

    test('equality compares content, not identity', () {
      final a = BrushTipMask(
        id: 'tip',
        size: 2,
        alpha: Uint8List.fromList([0, 64, 128, 255]),
      );
      final b = BrushTipMask(
        id: 'tip',
        size: 2,
        alpha: Uint8List.fromList([0, 64, 128, 255]),
      );
      final c = BrushTipMask(
        id: 'tip',
        size: 2,
        alpha: Uint8List.fromList([0, 64, 128, 254]),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
    });

    test('stores a defensive copy of the alpha bytes', () {
      final source = Uint8List.fromList([1, 2, 3, 4]);
      final mask = BrushTipMask(id: 'tip', size: 2, alpha: source);
      source[0] = 99;
      expect(mask.alpha[0], 1);
    });

    test('a texel on 0..=1 is its byte over 255 — made anew at each ask, '
        'kept by none (F-627)', () {
      final mask = BrushTipMask(
        id: 'tip',
        size: 16,
        alpha: Uint8List.fromList([
          for (var byte = 0; byte < 256; byte++) byte,
        ]),
      );

      final onUnit = mask.alphaOnUnit();

      expect(onUnit, [for (var byte = 0; byte < 256; byte++) byte / 255.0]);
      expect(alphaByteOnUnit, onUnit);
      expect(identical(mask.alphaOnUnit(), onUnit), isFalse);
    });
  });

  group('sampleBrushTipMaskCoverage', () {
    // 2x2 mask over radius 1: mask pixel centers land exactly on tip-space
    // offsets (-0.5, -0.5), (0.5, -0.5), etc., so samples are hand-checkable.
    final mask = BrushTipMask(
      id: 'test',
      size: 2,
      alpha: Uint8List.fromList([255, 0, 0, 255]),
    );

    double sample(double tipU, double tipV) => sampleBrushTipMaskCoverage(
      mask: mask,
      tipU: tipU,
      tipV: tipV,
      radius: 1.0,
    );

    test('samples texel centers exactly', () {
      expect(sample(-0.5, -0.5), 1.0); // top-left texel = 255
      expect(sample(0.5, -0.5), 0.0); // top-right texel = 0
      expect(sample(-0.5, 0.5), 0.0);
      expect(sample(0.5, 0.5), 1.0);
    });

    test('bilinear blends between texels', () {
      // Tip center: equal blend of 255, 0, 0, 255 -> 0.5.
      expect(sample(0.0, 0.0), closeTo(0.5, 1e-9));
      // Halfway between the top texels: blend of 255 and 0 -> 0.5.
      expect(sample(0.0, -0.5), closeTo(0.5, 1e-9));
    });

    test('fades toward the mask border where neighbors read as zero', () {
      // Past the outermost texel centers the missing neighbor reads as
      // zero, so coverage ramps down toward the mask border.
      expect(sample(-0.9, -0.5), closeTo(0.6, 1e-9));
      expect(sample(-1.0, -0.5), closeTo(0.5, 1e-9));
    });
  });

  group('sampleBrushTipMaskTiledCoverage', () {
    final checker = BrushTipMask(
      id: 'checker',
      size: 2,
      alpha: Uint8List.fromList([255, 0, 0, 255]),
    );

    double sample(double dx, double dy) => sampleBrushTipMaskTiledCoverage(
      mask: checker,
      dx: dx,
      dy: dy,
      period: 4.0,
      offsetU: 0.0,
      offsetV: 0.0,
    );

    test('repeats with the tile period', () {
      for (final dx in [-8.0, -4.0, 0.0, 4.0, 8.0]) {
        expect(sample(dx + 0.5, 0.5), closeTo(sample(0.5, 0.5), 1e-12));
      }
    });

    test('uniform mask yields full coverage everywhere', () {
      final solid = BrushTipMask(
        id: 'solid',
        size: 2,
        alpha: Uint8List.fromList([200, 200, 200, 200]),
      );
      for (final dx in [0.0, 1.3, -2.7, 5.5]) {
        expect(
          sampleBrushTipMaskTiledCoverage(
            mask: solid,
            dx: dx,
            dy: dx * 0.5,
            period: 3.0,
            offsetU: 0.4,
            offsetV: 0.9,
          ),
          closeTo(200 / 255, 1e-9),
        );
      }
    });

    test('offset shifts the sampled phase', () {
      // A half-period shift of the checker samples the complementary
      // blend: the two values differ and sum to full coverage.
      final base = sample(0.5, 0.5);
      final shifted = sampleBrushTipMaskTiledCoverage(
        mask: checker,
        dx: 0.5,
        dy: 0.5,
        period: 4.0,
        offsetU: 0.5,
        offsetV: 0.0,
      );
      expect(base, isNot(closeTo(shifted, 1e-9)));
      expect(base + shifted, closeTo(1.0, 1e-9));
    });
  });

  group('built-in sampled tips', () {
    test('are deterministic, non-empty, and square', () {
      expect(chalkBrushTipMask.id, 'builtin-chalk');
      expect(splatterBrushTipMask.id, 'builtin-splatter');
      expect(grainBrushTipMask.id, 'builtin-grain');
      expect(bristleBrushTipMask.id, 'builtin-bristle');
      expect(spongeBrushTipMask.id, 'builtin-sponge');
      for (final mask in [
        chalkBrushTipMask,
        splatterBrushTipMask,
        grainBrushTipMask,
        bristleBrushTipMask,
        spongeBrushTipMask,
      ]) {
        expect(mask.size, 64);
        expect(mask.alpha.length, 64 * 64);
        expect(mask.alpha.any((value) => value > 0), isTrue);
        // A tip needs transparent padding: the sampler reads outside texels
        // as 0, so a mask that ran to the edge would clip square.
        expect(mask.alpha.any((value) => value == 0), isTrue);
      }
    });

    test('regenerate identically (fixed seed)', () {
      // Two reads of the lazily-initialized top-level values are identical
      // by construction; verify a stable fingerprint so a seed change or
      // algorithm drift is caught explicitly.
      int sumOf(BrushTipMask mask) {
        var total = 0;
        for (final value in mask.alpha) {
          total += value;
        }
        return total;
      }

      // Fingerprints locked at first generation; a change means every
      // existing stroke drawn with these tips would re-render differently.
      expect(sumOf(chalkBrushTipMask), 224521);
      expect(sumOf(splatterBrushTipMask), 115796);
      expect(sumOf(grainBrushTipMask), 251292);
      expect(sumOf(bristleBrushTipMask), 251426);
      expect(sumOf(spongeBrushTipMask), 73504);
    });

    test('every byte sits in its cell (FNV-1a over the alpha)', () {
      // A sum cannot see a byte moving between cells, and a generator
      // rewrite that keeps the sum but swaps two pixels would still re-render
      // every old stroke. The hash is order-sensitive; locked before the
      // generators were merged onto one disc stamp (2026-09-06).
      int fnv1aOf(BrushTipMask mask) {
        var hash = 0x811C9DC5;
        for (final value in mask.alpha) {
          hash = ((hash ^ value) * 0x01000193) & 0xFFFFFFFF;
        }
        return hash;
      }

      expect(fnv1aOf(chalkBrushTipMask), 869599432);
      expect(fnv1aOf(splatterBrushTipMask), 1378955091);
      expect(fnv1aOf(grainBrushTipMask), 942463523);
      expect(fnv1aOf(bristleBrushTipMask), 1122097547);
      expect(fnv1aOf(spongeBrushTipMask), 4276899769);
    });
  });

  group('built-in canvas textures', () {
    test('are square and hole-free', () {
      expect(paperGrainTextureMask.id, 'builtin-paper-grain');
      expect(canvasWeaveTextureMask.id, 'builtin-canvas-weave');
      for (final mask in [paperGrainTextureMask, canvasWeaveTextureMask]) {
        expect(mask.size, 64);
        expect(mask.alpha.length, 64 * 64);
        // A texture multiplies coverage rather than shaping a tip, so a zero
        // would punch a permanent hole in every stroke that crosses it.
        expect(mask.alpha.every((value) => value > 0), isTrue);
      }
    });

    test('regenerate identically (fixed seed)', () {
      int sumOf(BrushTipMask mask) {
        var total = 0;
        for (final value in mask.alpha) {
          total += value;
        }
        return total;
      }

      expect(sumOf(paperGrainTextureMask), 702170);
      expect(sumOf(canvasWeaveTextureMask), 692736);
    });

    test('tile without a seam', () {
      // Textures are sampled WRAPPED across the canvas, so the last column
      // sits next to the first. If that pair jumped more than the worst pair
      // inside the tile, the tiling would print a grid over the artwork.
      double meanColumnDiff(BrushTipMask mask, int a, int b) {
        var total = 0.0;
        for (var y = 0; y < mask.size; y += 1) {
          total +=
              (mask.alpha[y * mask.size + a] - mask.alpha[y * mask.size + b])
                  .abs();
        }
        return total / mask.size;
      }

      double meanRowDiff(BrushTipMask mask, int a, int b) {
        var total = 0.0;
        for (var x = 0; x < mask.size; x += 1) {
          total +=
              (mask.alpha[a * mask.size + x] - mask.alpha[b * mask.size + x])
                  .abs();
        }
        return total / mask.size;
      }

      for (final mask in [paperGrainTextureMask, canvasWeaveTextureMask]) {
        var worstColumn = 0.0;
        var worstRow = 0.0;
        for (var index = 0; index + 1 < mask.size; index += 1) {
          worstColumn = math.max(
            worstColumn,
            meanColumnDiff(mask, index, index + 1),
          );
          worstRow = math.max(worstRow, meanRowDiff(mask, index, index + 1));
        }
        expect(
          meanColumnDiff(mask, mask.size - 1, 0),
          lessThanOrEqualTo(worstColumn),
          reason: '${mask.id} has a vertical seam',
        );
        expect(
          meanRowDiff(mask, mask.size - 1, 0),
          lessThanOrEqualTo(worstRow),
          reason: '${mask.id} has a horizontal seam',
        );
      }
    });
  });

  // ↩️The axis lattices — the Dart dab loop's precomputes, held to the
  // scalar samplers byte for byte here — went with that loop on 2026-11-14
  // (board `the-off-engine-cpu-commit-lives-only-for-tests`).
}
