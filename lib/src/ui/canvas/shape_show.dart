import 'dart:ui' show Rect, VoidCallback;

import 'package:flutter/gestures.dart' show PointerDownEvent;

import '../../models/brush_blend_mode.dart';
import '../../models/brush_dab.dart';
import '../../models/canvas_point.dart';
import '../../services/canvas_flood_fill.dart' show FillRange;
import '../../services/selection_clip.dart';

/// A shape the shape tool's drag hands this view to SHOW while it is
/// dragged and to LAND when it is let go (유저 답 I-69-Q4ⓒ): an area laid as
/// stamp pieces made one at a time — every call of [pieces] makes them
/// afresh — under [blend]. [shape] is what the pieces are OF, compared by
/// value: the same shape asked for again asks for nothing new.
///
/// 🚨A piece is cut ONCE, where it lands: [selection] is what the view lays
/// the pieces through, asked when it lays them — a held picture's ghost
/// answers with the selection the door reads for the cel on screen
/// (brush-fidelity-Q9: the ghost is what lands). ↩️The maker cut a shape's
/// too, so the dabs a shape landed with were cut ones: harmless at a hard
/// outline, but under a soft one the commit re-deriving them on a cel that
/// had moved, or 확정 laying them again, took the selection's ramp a second
/// time (brush-fidelity-Q11). ↩️Till 2026-11-14 the ghost's pieces came
/// through the door cut on the CPU, and laid through no selection.
///
/// 🚨[ready] says whether what the pieces read is at hand: a frame lays none
/// of them till it is, and asking it may be what asks for it (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places-Q4 = A — the area's
/// runs, told with no wait for the GPU here). The last whole shape stays up
/// meanwhile (I-69-Q4ⓒ: a LATE shape, never a half one); a landing lays
/// them all the same, waiting for what it reads.
typedef ShapeArea = ({
  Object shape,
  Iterable<BrushDab> Function() pieces,
  BrushBlendMode blend,
  SelectionClip? Function() selection,
  bool Function() ready,
});

/// What is laid on one cel as ONE MARK: an area, a stroke of the brush in
/// hand along a path — every dab of it at `pressure` —, or the stroke over
/// the area (🗣️I-190-Q4 「선 + 채움」). `bounds` is as far on the cel as any
/// of it can reach, null where that is as far as its area goes: what tells
/// another cel it comes nowhere near from one it marks.
typedef ShapeLaid = ({
  ShapeArea? area,
  ({List<CanvasPoint> path, double pressure})? stroke,
  Rect? bounds,
});

/// [area] and nothing else, as one mark.
ShapeLaid areaLaid(ShapeArea area) => (area: area, stroke: null, bounds: null);

/// What lands over a held range's gradient, in the same step as it — the
/// shape tool's line over the inside it drew (🗣️I-190-Q4 「선 + 채움」 · Q6):
/// `laid` over the gradient as it is dragged and as it lands, and over
/// none (null) while the range waits for its drag — on the cel the range is
/// held on, or on another it comes out on, `at` being where a point of the
/// first lies there. It and the gradient may land as two commits:
/// `asOneStep` files them as one.
typedef OverTheGradient = ({
  ShapeLaid Function(
    ShapeArea? gradient,
    CanvasPoint Function(CanvasPoint point) at,
  )
  laid,
  void Function(VoidCallback land) asOneStep,
});

/// This view's hand for a RANGE HELD FOR ITS GRADIENT (I-160: 「올가미같은것도
/// 올가미로 범위고르고 그 다음 드래그」) — the fill's own hold
/// ([_BrushEditFill]) handed out, published as [ShapeShow] is. An outline
/// the shape fill closed is held here as the bucket's lift holds its flood,
/// and the press after it lays the gradient through the bucket's own press:
/// one hold, one drag, whoever picked the range.
abstract interface class GradientRangeHold {
  /// Holds [range] for its gradient, marked as the bucket's held range is
  /// — with what lands [over] it, in the same step as the gradient, shown
  /// over none while the range waits as the drag that closed it showed it.
  void hold(FillRange range, {OverTheGradient? over});

  /// Lands [range] now, in the colour in hand, as the bucket's lift lands
  /// its flood — an outline closed with no gradient to wait for.
  void land(FillRange range);

  /// Whether a range is held for its gradient now — the next press is its
  /// gradient's, whichever tool's layer would have heard it.
  bool get holdsARange;

  /// Lets go of the range, laying nothing.
  void letGo();
}

/// This view's hand for a shape being dragged (I-69-Q4ⓒ) —
/// [_BrushEditShapeShow] handed out, published as [StrokeLander] is.
///
/// A shape is an AREA ([show], [land]) or a PATH drawn as ONE stroke of the
/// brush in hand ([showStroke], [landStroke]) — two or more points in the
/// view's own space, laid by the stroke's own code (I-69: 「브러시 상태를
/// 그대로 사용해서 도형그림」) — over an area where it has one (I-190-Q4).
abstract interface class ShapeShow {
  /// Lays [area] off screen and shows it when it is whole — the hand's
  /// newest shape once the one being laid is done.
  void show(ShapeArea area);

  /// Lands [area] as it is shown — or, when the hand moved on from it, as
  /// laid whole now — and answers whether anything landed.
  bool land(ShapeArea area);

  /// [show] for the stroke along [path], every dab of it at [pressure] —
  /// full where no pen pressed it, as a shape's is — laid over [under]
  /// where it is given: the area first, the stroke on it (🗣️I-190-Q4
  /// 「선 + 채움」).
  void showStroke(
    List<CanvasPoint> path, {
    double pressure = 1,
    ShapeArea? under,
  });

  /// [land] for the stroke along [path] at [pressure] over [under]
  /// ([showStroke]) — laid and landed in one go when nothing of it was laid
  /// ahead, asking for the cel where there is none and nothing is under it
  /// — and answers whether it is drawn, or will be once that cel is there.
  ///
  /// [under] and the stroke land as two commits, the area's first, with
  /// the stroke in flight across both
  /// ([InteractiveBrushEditCanvasView.onActiveStrokeChanged]): a host
  /// whose history takes what lands while a stroke is in flight as one
  /// step takes them as one (a sheet's), and any other groups them itself.
  bool landStroke(
    List<CanvasPoint> path, {
    double pressure = 1,
    ShapeArea? under,
  });

  /// Takes back whatever is shown or being laid: the drag ended without a
  /// shape.
  void drop();

  /// The pressure a stroke of this view reads off [press] — what the click
  /// that lands the line from the last stroke counts as pressed with
  /// (F-513).
  double pressureOf(PointerDownEvent press);
}

/// A mark laid through a view's hand, whatever it is made of ([ShapeLaid]).
extension ShapeShowsWhatIsLaid on ShapeShow {
  /// Shows [laid] as it will land — or, null, takes back what is shown.
  void showLaid(ShapeLaid? laid) =>
      _lay(laid, stroke: showStroke, area: show);

  /// Lands [laid] — or, null, takes back what is shown. The stroke and the
  /// area under it land as two commits ([ShapeShow.landStroke]).
  void landLaid(ShapeLaid? laid) => _lay(laid, stroke: landStroke, area: land);

  void _lay(
    ShapeLaid? laid, {
    required void Function(
      List<CanvasPoint> path, {
      double pressure,
      ShapeArea? under,
    })
    stroke,
    required void Function(ShapeArea area) area,
  }) => switch (laid) {
    (stroke: final line?, area: final under, bounds: _) => stroke(
      line.path,
      pressure: line.pressure,
      under: under,
    ),
    (stroke: null, area: final under?, bounds: _) => area(under),
    _ => drop(),
  };
}
