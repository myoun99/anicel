import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_fill_on_the_engine.dart';
import '../helpers/fill_pieces.dart';

/// 🚨ONE FINISH, TWO DOORS (board
/// `an-areas-finish-is-a-second-spelling-of-the-floods`). The bucket's
/// flood and an area — the fill tool's shape fill, the shape tool's fill
/// and plain line — are finished by the engine's one mask kernel
/// (`MaskPasses::fill`): the flood over its whole box (`Flood::finish`), an
/// area over the tiles it reaches (`gpu_engine_area_masks_new`).
///
/// Each is asked through its own door, of the SAME pixels: a shape drawn in
/// one colour on clear ground and bucket-filled at tolerance 0 and no
/// expand floods exactly the shape, and the same shape is laid as an area.
/// What the two lay is the same bytes, pixel for pixel. ⚠️Only with no
/// expand: an area is never grown (`EngineSelectionMasks.area`, I-190-Q6) —
/// the expand closes the hairline between a flood and the ink it stopped
/// at, and an area never reads the ink.
///
/// ↩️From 2026-11-12 till 2026-11-15 these were two SPELLINGS — the
/// kernel's (WGSL) for the bucket, `dilateMask4` · `softenMaskBoundary`
/// (Dart) for an area — and this file was what held them shut. ↩️Before
/// that the two were Dart's and the C kernel's (`qa_fill_finish_mask`),
/// held mask for mask by `fill_gap_close_test`, which skipped without a
/// built DLL. This one cannot skip: a file that cannot open the engine
/// fails.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 64, height: 48);
  const color = 0xFF3366CC;

  /// Five rects (left, top, right and bottom exclusive), each holding a
  /// pixel of the one before — one 4-connected shape, corners and notches
  /// and all — kept far enough inside the canvas that no finish meets its
  /// edge.
  List<(int, int, int, int)> shapeOf(Random random) {
    final rects = <(int, int, int, int)>[];
    var (x, y) = (16 + random.nextInt(32), 16 + random.nextInt(16));
    for (var i = 0; i < 5; i += 1) {
      final left = max(10, x - random.nextInt(8));
      final top = max(10, y - random.nextInt(6));
      final right = min(54, x + 1 + random.nextInt(8));
      final bottom = min(38, y + 1 + random.nextInt(6));
      rects.add((left, top, right, bottom));
      x = left + random.nextInt(right - left);
      y = top + random.nextInt(bottom - top);
    }
    return rects;
  }

  /// [shape] drawn in one colour and bucket-filled from inside it.
  Future<List<BrushDab>> bucketOf(
    List<(int, int, int, int)> shape,
    FloodFillOptions options,
  ) async {
    final (left, top, _, _) = shape.first;
    return (await fillRangeAt(
      canvasSize: canvasSize,
      pictureOver: fillPictureOfRows([
        fillRow(
          celOfPixels(canvasSize, {
            for (final (left, top, right, bottom) in shape)
              for (var y = top; y < bottom; y += 1)
                for (var x = left; x < right; x += 1)
                  (x, y): const [200, 30, 30, 255],
          }),
        ),
      ], canvasSize: canvasSize),
      point: CanvasPoint(x: left + 0.5, y: top + 0.5),
      options: options,
    ))!.dabsIn(color);
  }

  /// [shape] laid as an area.
  List<BrushDab> areaOf(
    List<(int, int, int, int)> shape, {
    required bool antiAlias,
  }) => buildRegionFillDabs(
    region: CanvasSelectionRegion([
      for (final (at, (left, top, right, bottom)) in shape.indexed)
        CanvasSelectionStep(
          CanvasSelectionShape.rect(
            left: left.toDouble(),
            top: top.toDouble(),
            right: right.toDouble(),
            bottom: bottom.toDouble(),
          ),
          at == 0 ? SelectionCombineMode.replace : SelectionCombineMode.add,
        ),
    ]),
    color: color,
    antiAlias: antiAlias,
  );

  for (final antiAlias in [false, true]) {
    test('anti-alias $antiAlias: an area lays the bytes the bucket lays of '
        'the same shape with no expand', () async {
      final options = FloodFillOptions(
        tolerance: 0,
        expandPx: 0,
        antiAlias: antiAlias,
      );
      final random = Random(antiAlias ? 1 : 0);
      var ramped = false;
      for (var shapeAt = 0; shapeAt < 6; shapeAt += 1) {
        final shape = shapeOf(random);
        final bucket = await bucketOf(shape, options);
        final area = areaOf(shape, antiAlias: antiAlias);
        for (var y = 0; y < canvasSize.height; y += 1) {
          for (var x = 0; x < canvasSize.width; x += 1) {
            final laid = piecesRgbaAt(area, x, y);
            expect(
              piecesRgbaAt(bucket, x, y),
              laid,
              reason: 'at ($x, $y) of shape $shapeAt, $shape',
            );
            ramped |= laid[3] > 0 && laid[3] < 255;
          }
        }
      }
      expect(
        ramped,
        antiAlias,
        reason: 'fixture: a ramp is what the anti-alias lays, and only it',
      );
    });
  }
}
