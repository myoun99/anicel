import 'dart:ui' show Offset;

import '../../models/canvas_point.dart';
import '../../services/canvas_flood_fill.dart' show FillRange;
import 'shape_show.dart' show ShapeLaid;

/// What a fill lays of [range] on a cel, [at] being where a point of the
/// cel it was pressed on lies there: the colour in hand, or the gradient
/// between two points, and what goes over it — null where it lays none. A
/// null [range] is one that does not reach that cel: what goes over it may.
typedef FillLaid =
    ShapeLaid? Function(
      FillRange? range,
      CanvasPoint Function(CanvasPoint point) at,
    );

/// WHERE ELSE A FILL COMES OUT, past what its own cel shows — what
/// `StrokeGoesOn` is to a stroke ([InteractiveBrushEditCanvasView
/// .fillGoesOn]). Every range is in the pixels of the cel that was pressed.
///
/// 🗣️유저 2026-12-30 (card sheets-ink-takes-the-canvas-tools): on a sheet
/// a fill floods past the box it was pressed in, and each box keeps its own.
abstract interface class FillGoesOn {
  /// The press holds [range], its checker pushed [shift] — none, null.
  void marks(FillRange? range, {required Offset shift});

  /// [range] is shown as [laid] lays it.
  void shows(FillRange range, FillLaid laid);

  /// [range] lands as [laid] lays it, in one step with [onItsOwn], what the
  /// cel that was pressed takes.
  void lands(
    FillRange range,
    FillLaid laid, {
    required void Function() onItsOwn,
  });
}
