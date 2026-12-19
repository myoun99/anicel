// THE EDGE SETTING REACHES THE PIXELS, AND IT LANDS BEFORE THE TEXTURES.
//
// The law's own arithmetic is pinned in `brush_edge_law_test.dart` and the
// round tip's geometry in `the_analytic_tip_is_one_law_test.dart`. What is
// pinned HERE is that a dab carrying the step actually rasterizes
// differently — a setting that only travels through the model is a setting
// that does nothing.
//
// These read what the engine lays (`aDabLaidAlone`). ↩️They read a CPU
// walk of the same cascade till 2026-12-17, which the engine's kernel was
// held to — a copy of its formula the law keeps no more (rust
// `kernels/mod.rs`).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_point.dart';

import '../helpers/a_dab_laid_alone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BrushDab dab({
    required BrushAntiAlias antiAlias,
    double hardness = 0.0,
    BrushTipMask? textureMask,
    double textureDensity = 1.0,
  }) => BrushDab(
    center: CanvasPoint(x: 10, y: 10),
    color: 0xFF000000,
    size: 9,
    opacity: 1,
    flow: 1,
    hardness: hardness,
    pressure: 1,
    sequence: 0,
    tipShape: BrushTipShape.round,
    antiAlias: antiAlias,
    textureMask: textureMask,
    textureDensity: textureDensity,
  );

  /// The coverages strictly between 0 and 1 — the soft edge itself.
  Iterable<double> softPixels(BrushAntiAlias step, {double hardness = 0.0}) =>
      aDabLaidAlone(
        dab(antiAlias: step, hardness: hardness),
      ).values.where((c) => c > 0.0 && c < 1.0);

  // ⛔THE BRUSH -> DAB HOP USED TO BE PINNED HERE, on
  // `BrushDab.fromInputSample` — and that factory turned out to be the one
  // producer NOTHING in the app called, so the pin was green while the
  // canvas dropped the setting entirely. The hop is pinned at the LIVE
  // doors now: `every_brush_setting_reaches_the_dab_test`.
  //
  // ⚠️Every case below builds its dab by hand, which is why none of them
  // could ever catch it (measured 2026-09-08 by deleting `antiAlias:` and
  // watching this file stay green).

  test('없음 leaves NO partly-covered pixel — that is what hard means', () {
    expect(softPixels(BrushAntiAlias.none), isEmpty);
  });

  test('🚨a HARD nib gets a soft ring, and each step up widens it', () {
    // I-50 (「aa 값이 3인데도 너무 약함」): a hardness-100% nib has no ramp of
    // its own, so a ladder on its ramp drew the same staircase at every
    // step. The step now gives it the edge.
    expect(softPixels(BrushAntiAlias.none, hardness: 1), isEmpty);
    // The rim holds (below), so the ring widens INWARD: each step takes
    // more of the hard nib's ink. 🔬2026-12-17 on the engine: 60, 49.8,
    // 46.2, 43.7. ↩️Counted by the pixels between 0 and 1 while a CPU
    // walk laid them (52 and 60 at 2단계 and 3단계); a byte's rounding
    // takes the slivers under half of one, and the engine lays 52 at both.
    double ink(BrushAntiAlias step) => aDabLaidAlone(
      dab(antiAlias: step, hardness: 1),
    ).values.fold(0.0, (sum, c) => sum + c);
    final inks = [for (final step in BrushAntiAlias.values) ink(step)];
    for (var i = 1; i < inks.length; i += 1) {
      expect(
        inks[i],
        lessThan(inks[i - 1] - 1),
        reason: '${BrushAntiAlias.values[i]} must be softer than the step '
            'before it',
      );
    }
  });

  test('🚨the rim holds — no step lays half a pixel the hard nib does not',
      () {
    // ↩️「굵기 안바꾸고」 was pinned here as the half-coverage footprint. Clip
    // Studio's own lines said the rim is what holds (board I-50): the ramp
    // grows inward. ↩️It was every pixel the step touched until the tip was
    // read under a pixel's square (Q4, 2026-10-25): the square of a pixel
    // past the rim takes its sliver of the nib, under half.
    Map<(int, int), double> laid(BrushAntiAlias step) =>
        aDabLaidAlone(dab(antiAlias: step, hardness: 1));
    final hard = laid(BrushAntiAlias.none).keys.toSet();
    expect(hard, isNotEmpty, reason: 'premise');
    for (final step in BrushAntiAlias.values) {
      for (final MapEntry(key: pixel, value: coverage) in laid(step).entries) {
        if (!hard.contains(pixel)) {
          expect(coverage, lessThan(0.5), reason: '$step at $pixel');
        }
      }
    }
  });

  test('a soft tip\'s own ramp is wider than any step, and stands at every '
      'step but 없음 — the step touches only its tail', () {
    Map<(int, int), double> laid(BrushAntiAlias step) =>
        aDabLaidAlone(dab(antiAlias: step));
    final high = laid(BrushAntiAlias.high);
    expect(high.values.where((c) => c > 0.0 && c < 1.0), isNotEmpty);
    for (final step in [BrushAntiAlias.low, BrushAntiAlias.medium]) {
      final stepped = laid(step);
      for (final MapEntry(key: pixel, value: coverage) in high.entries) {
        // The steps' rims lie a little inside (`BrushAntiAlias.edge`), so the
        // ramp's last sliver differs and nothing else.
        expect(
          stepped[pixel] ?? 0.0,
          closeTo(coverage, 0.05),
          reason: '$step at $pixel',
        );
      }
    }
  });

  test('⛔the edge is cut BEFORE the paper texture, so the texture inside '
      'stays soft', () {
    // A texture that darkens every pixel to half. With the cut ahead of it,
    // the interior comes out textured (0 < c < 1) even at 없음 — the
    // SILHOUETTE hardened, not the brush. Behind it, every pixel would be
    // 0 or 1 and a textured brush would binarize whole.
    final texture = BrushTipMask(
      id: 'flat-half',
      size: 2,
      alpha: Uint8List.fromList(const [128, 128, 128, 128]),
    );
    final textured = aDabLaidAlone(
      dab(antiAlias: BrushAntiAlias.none, textureMask: texture),
    ).values.toList();

    expect(textured, isNotEmpty);
    expect(
      textured.where((c) => c > 0.0 && c < 1.0),
      isNotEmpty,
      reason: 'the texture survived the hard edge',
    );
  });
}
