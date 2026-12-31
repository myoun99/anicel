import 'dart:async';
import 'dart:ui' as ui;

import '../../models/bitmap_surface.dart';
import '../../models/canvas_size.dart';
import '../../models/dirty_region.dart';
import '../../models/guide_transform.dart';
import '../../services/import/cel_picture.dart' show EnginePicture;
import '../../services/import/raster_cel_import.dart' show layCelPicture;
import '../../services/layer_pose_matrix.dart' show placedRectBounds;
import '../export/offscreen_raster.dart' show rasterizeOffscreen;
import 'sheet_reads.dart';
import 'sheet_stroke_across.dart';
import 'sheet_windows.dart';

/// The space a tool reads a sheet in: a paper whole, on the pixel grid of
/// the cel it was pressed on, so that cel's own ink is read as it is.
final class SheetGround {
  SheetGround._(this.from, this.paper, this.paperOnTheCel, this.onTheCel);

  factory SheetGround.of(SheetWindow from, ui.Rect paper) {
    final way = paperOntoTheCelOf(from);
    return SheetGround._(
      from,
      paper,
      way,
      DirtyRegion.wholePixelsOf(placedRectBounds(way, paper)),
    );
  }

  /// The window whose cel it was pressed on.
  final SheetWindow from;

  /// The paper, in its own units.
  final ui.Rect paper;

  /// The paper's units onto the cel.
  final GuideTransform paperOnTheCel;

  /// The paper on the cel, which begins somewhere in it.
  final DirtyRegion onTheCel;

  CanvasSize get size =>
      CanvasSize(width: onTheCel.width, height: onTheCel.height);

  GuideTransform get fromCel => GuideTransform(
    1,
    0,
    0,
    1,
    -onTheCel.left.toDouble(),
    -onTheCel.top.toDouble(),
  );

  GuideTransform get toCel => GuideTransform(
    1,
    0,
    0,
    1,
    onTheCel.left.toDouble(),
    onTheCel.top.toDouble(),
  );

  /// The paper's units onto it.
  GuideTransform get fromPaper => fromCel.compose(paperOnTheCel);
}

/// All that shows of [paper] under its ink — what it prints and the photos
/// of [cels] laid on it — as a cel of [ground].
Future<BitmapSurface> sheetUnderItsInk(
  SheetPaperShown paper, {
  required SheetGround ground,
  required SheetCels cels,
}) => drawnAsACel(
  ground.size,
  (canvas) => paintSheetUnderItsInk(
    canvas,
    paper,
    onto: ground.fromPaper,
    photos: sheetPhotosOn(paper.paper, cels),
  ),
);

/// What [draws] draws, as a cel of [size].
Future<BitmapSurface> drawnAsACel(
  CanvasSize size,
  FutureOr<void> Function(ui.Canvas canvas) draws,
) async {
  final picture = EnginePicture(
    await rasterizeOffscreen(
      width: size.width,
      height: size.height,
      paint: draws,
    ),
  );
  try {
    return await layCelPicture(
      picture: picture,
      canvas: size,
      placement: const GuideTransform.identity(),
    );
  } finally {
    picture.dispose();
  }
}
