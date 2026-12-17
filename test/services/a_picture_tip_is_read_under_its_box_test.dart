// The first stroke compiles the executor and the stroke's kernels: 40 s on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/brush_dab_dirty_region.dart';
import 'package:anicel/src/services/brush_dab_tip_geometry.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';

/// 🚨THE BOX IS READ, NOT BAKED (board
/// a-stroke-end-stalls-half-a-second-on-ipad, 유저 2026-12-14 「근본/구조적으로
/// 해결」): a picture tip's step (H60) averages the picture over a box where
/// it is read — on the engine (dab.wgsl `dab_tip_boxed`) and on the CPU
/// (`sampleBrushTipMaskBoxed`) to one law. That a dab of any size reads
/// the one picture is pinned beside the law
/// (a_picture_tip_s_step_smooths_it_about_its_contour_test.dart).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 128, height: 128);

  /// A 32-texel tip with no two neighbours alike, clear about its edge.
  final grain = BrushTipMask(
    id: 'grain',
    size: 32,
    alpha: Uint8List.fromList([
      for (var y = 0; y < 32; y += 1)
        for (var x = 0; x < 32; x += 1)
          if (x < 3 || y < 3 || x > 28 || y > 28)
            0
          else
            switch ((x * 37 + y * 91 + x * y * 13) % 7) {
              0 => 0,
              1 => 255,
              final rest => (x * 29 + y * 53 + rest * 17) % 256,
            },
    ]),
  );

  BrushDab aDab({
    required double size,
    required BrushAntiAlias step,
    double roundness = 1,
    double angle = 0,
  }) => BrushDab(
    center: CanvasPoint(x: 60.3, y: 61.7),
    color: 0xFF000000,
    size: size,
    opacity: 1,
    flow: 1,
    hardness: 1,
    pressure: 1,
    sequence: 0,
    tipShape: BrushTipShape.round,
    tipMask: grain,
    roundness: roundness,
    angleDegrees: angle,
    antiAlias: step,
  );

  /// The alpha bytes [dab] lays on the engine, by (x, y).
  Map<(int, int), int> onTheEngine(BrushDab dab) {
    final rasterizer = BrushLiveStrokeRasterizer(
      pasteboard: canvas.pasteboardAt(PasteboardReach.whole),
      tileSize: 128,
    );
    addTearDown(rasterizer.clear);
    rasterizer.blendFrom([dab], from: 0);
    final bounds = rasterizer.strokeBounds!;
    final pixels = rasterizer.strokePixelsWithinBounds()!;
    final width = bounds.rightExclusive - bounds.left;
    return {
      for (var at = 3; at < pixels.length; at += 4)
        if (pixels[at] != 0)
          (bounds.left + at ~/ 4 % width, bounds.top + at ~/ 4 ~/ width):
              pixels[at],
    };
  }

  /// What [tip] covers at the centre of pixel ([x], [y]) of [dab], as a
  /// byte.
  int byteOf(BrushDabTipGeometry tip, BrushDab dab, int x, int y) =>
      (tipCoverageAt(tip, x + 0.5 - dab.center.x, y + 0.5 - dab.center.y) *
              255)
          .round();

  test('the engine lays a picture under its box as the CPU reads it', () {
    // Boxes of two texels or more one way and under two each way: dab.wgsl
    // reads the first from the summed table (dab_box_sum) and the second
    // from the picture beside it (dab_near_sum).
    final dabs = [
      aDab(size: 8, step: BrushAntiAlias.high),
      aDab(size: 21, step: BrushAntiAlias.medium),
      aDab(size: 40, step: BrushAntiAlias.high, roundness: 0.6, angle: 30),
      aDab(size: 96, step: BrushAntiAlias.low),
      aDab(size: 120, step: BrushAntiAlias.high, roundness: 0.8, angle: 50),
    ];
    final boxes = [
      for (final dab in dabs)
        (brushDabTipGeometry(dab).boxAcross, brushDabTipGeometry(dab).boxDown),
    ];
    bool near((double, double) box) => box.$1 < 2 && box.$2 < 2;
    expect(boxes.where(near), hasLength(3), reason: '$boxes');
    expect(boxes.where((box) => box.$1 < 1 && box.$2 < 1), hasLength(2));
    for (final dab in dabs) {
      final engine = onTheEngine(dab);
      // A picture takes its coverage as it is, at every step (H39), so
      // the CPU's read of it is what it covers.
      final tip = brushDabTipGeometry(dab);
      final box = dirtyRegionForBrushDab(dab)!;
      final cpu = {
        for (var y = box.top; y < box.bottomExclusive; y += 1)
          for (var x = box.left; x < box.rightExclusive; x += 1)
            if (byteOf(tip, dab, x, y) case final byte when byte != 0)
              (x, y): byte,
      };
      expect(engine.keys.length, greaterThan(20), reason: 'premise');
      var most = 0;
      for (final at in {...engine.keys, ...cpu.keys}) {
        final off = ((engine[at] ?? 0) - (cpu[at] ?? 0)).abs();
        most = off > most ? off : most;
      }
      expect(most, lessThanOrEqualTo(1), reason: 'size ${dab.size}');
    }
  });

}
