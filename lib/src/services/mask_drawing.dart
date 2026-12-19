import 'dart:math' as math;
import 'dart:ui' as ui;

import '../models/canvas_point.dart';
import '../models/mask_outline.dart';
import 'guide_geometry.dart' show GuideTransform;
import 'layer_pose_matrix.dart'
    show LayerPlacement, canvasToArtwork, placedCorners;
import 'line_left_standing.dart';
import 'mask_cut.dart'
    show MaskOutline, maskBoxPlacement, maskOutlineLaid, maskRing;

/// How far from the line a hand traced a mask's side may run, in canvas
/// pixels: a lasso keeps the corners that much leaves standing, few enough
/// to take hold of — and no part of its edge is out by a pixel.
const double _traceWithin = 0.5;

/// A mask of [shape] as a hand draws it on the canvas — its [outline]
/// there, in the box it was drawn in, [box] — in the space of the row it
/// cuts, which [shownBy] shows on the canvas (null for the canvas itself).
/// Null where it has no area, and on a row shown as nothing: no point of
/// the canvas is a point of it.
///
/// The box stands in the row as it stood on the canvas: under a row turned
/// a quarter, one turned a quarter back. Its corners are read in that box's
/// measure, through its own placement, so each lies where the hand put it
/// whatever the folders above the row do to it.
MaskOutline? maskDrawnOnCanvas({
  required MaskShape shape,
  required List<CanvasPoint> outline,
  required ui.Rect box,
  required LayerPlacement? shownBy,
}) {
  final row = shownBy == null
      ? const GuideTransform.identity()
      : canvasToArtwork(shownBy);
  if (row == null) {
    return null;
  }
  CanvasPoint at(double x, double y) => row.apply(CanvasPoint(x: x, y: y));
  final corner = at(box.left, box.top);
  final across = at(box.right, box.top);
  final down = at(box.left, box.bottom);
  final drawn = (
    drawn: (shape: shape, path: MaskPath.none, laid: null),
    center: at(box.center.dx, box.center.dy),
    width: corner.distanceTo(across),
    height: corner.distanceTo(down),
    rotation:
        math.atan2(across.y - corner.y, across.x - corner.x) * 180 / math.pi,
  );
  final back = canvasToArtwork(maskBoxPlacement(drawn));
  if (back == null) {
    return null;
  }
  return shape.isItsBox
      ? drawn
      : (
          drawn: (
            shape: shape,
            path: MaskPath([
              for (final i in _cornersOf(shape, outline))
                back.apply(row.apply(outline[i])),
            ]),
            laid: null,
          ),
          center: drawn.center,
          width: drawn.width,
          height: drawn.height,
          rotation: drawn.rotation,
        );
}

/// Which points of [outline] are the mask's corners: every one a shape was
/// set out by — and of the hand's own line, those that say it
/// ([_traceWithin]).
Iterable<int> _cornersOf(MaskShape shape, List<CanvasPoint> outline) =>
    shape == MaskShape.lasso
    ? pointsLeftStanding(outline, within: _traceWithin)
    : Iterable.generate(outline.length);

/// What of a mask the canvas shows to take hold of, where it shows it.
typedef MaskOnCanvas = ({
  /// The box about its shape, corner by corner as every box wears them.
  List<CanvasPoint> box,

  /// Its outline, the last corner joined to the first — none for a
  /// rectangle, whose box is it.
  List<CanvasPoint> outline,

  /// Its corners, each taken on its own — none for a shape its box says
  /// all of.
  List<CanvasPoint> corners,

  /// Where in its box's measure ([MaskPath]) a point of the canvas lies —
  /// null where the mask is shown as nothing.
  CanvasPoint Function(CanvasPoint onCanvas)? pathPointAt,
});

/// [outline] where the canvas shows it, the row it cuts shown by [shownBy].
///
/// A shape of corners is framed by the box about THEM — which the box its
/// lanes say is when it is drawn, and is not once a corner is dragged out
/// of it. What a handle of it scales is still the mask's width and height,
/// by how much farther from its centre the edge stands.
MaskOnCanvas maskOnCanvas(
  MaskOutline outline, {
  required LayerPlacement? shownBy,
}) {
  final shown = maskOutlineLaid(outline, shownBy);
  final placement = maskBoxPlacement(shown);
  final (:shape, :path, laid: _) = outline.drawn;
  return (
    box: placedCorners(
      placement,
      shape.isItsBox || path.points.isEmpty
          ? const ui.Rect.fromLTRB(-0.5, -0.5, 0.5, 0.5)
          : _about(path.points),
    ),
    outline: shape == MaskShape.rect ? const [] : maskRing(shown),
    corners: [
      if (!shape.isItsBox)
        for (final point in path.points) placement.apply(point),
    ],
    pathPointAt: canvasToArtwork(placement)?.apply,
  );
}

ui.Rect _about(List<CanvasPoint> points) {
  var (left, top) = (points.first.x, points.first.y);
  var (right, bottom) = (left, top);
  for (final point in points) {
    left = math.min(left, point.x);
    right = math.max(right, point.x);
    top = math.min(top, point.y);
    bottom = math.max(bottom, point.y);
  }
  return ui.Rect.fromLTRB(left, top, right, bottom);
}
