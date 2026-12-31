import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show listEquals;

import '../../models/canvas_point.dart';
import '../../models/canvas_shape_kind.dart';
import '../../models/corner_roundness.dart';
import '../../models/drawing_guide.dart';
import '../../models/guide_transform.dart';
import '../../models/shape_tool_options.dart' show ShapeToolOptions;
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/guide_geometry.dart' show symmetryTransforms;
import '../../services/guide_stroke_input.dart';
import '../../services/shape_ratio_lock.dart';
import 'outline_in_hand.dart';

/// ONE in-flight selection drag, as its own object — begun by CONSTRUCTING
/// it, closed by exactly one of a commit or a cancel, then discarded.
///
/// The lifecycle is [EditorDragSession]'s, stated there for the timeline
/// families (`lib/src/ui/session/drags/editor_drag_session.dart`) and
/// signed up to here without implementing that interface: its update
/// surface is one scalar and a canvas drag's is a point, so pretending
/// otherwise would lie about the family — the same reason `RowOrderDrag`
/// gives.
///
/// ⛔ONE FIELD ANSWERS "IS A DRAG LIVE", and this type is it. The layer used
/// to hold three spellings of that one question — a `_DragMode` enum, an
/// `_activePointer`, and the mode's own mid-gesture fields, all cleared in
/// one place and settable from six. A sealed hierarchy makes the disagreement
/// unrepresentable: the mode IS the runtime type, the pointer rides on the
/// object, and dropping the object is the only way to end a drag
/// ([[make-the-invariant-unrepresentable]]).
///
/// ⚠️Mid-gesture state that outlives the gesture is the defect this shape
/// removes, so a subtype holds ONLY what dies with the drag. What survives a
/// release — the committed region, the lift session, the open transform box
/// — stays on the layer.
sealed class SelectionDrag {
  SelectionDrag({required this.pointer});

  /// The pointer this drag belongs to. A move or an up carrying any other
  /// pointer is not this drag's, and a second TOUCH is the navigate signal.
  final int pointer;
}

/// What a verb that DRAWS a traced shape strokes: its [points] in order,
/// and whether the stroke comes back to the first of them.
typedef DrawnShapePath = ({List<CanvasPoint> points, bool closed});

/// How the shape tool draws what is dragged at a move ([MarqueeDrag.update])
/// — its switches, turned over by what is held, asked at every move for
/// they come and go under the hand (H117): [keepsRatio] ends it where its
/// ratio is kept ([ratioKeptEnd]), a line's angle in steps of [lineStep];
/// [fromCenter] draws a box about the press (I-190-Q2); [roundness] rounds
/// a rectangle's corners and a regular polygon's (I-190-Q1 · Q3), whose
/// [corners] are its tile's — every verb's, where the rest are the shape
/// tool's alone (I-190-Q3 「선택 · 자르기 · 채우기 타일 줄에도」).
class ShapeDrawnAs {
  const ShapeDrawnAs({
    this.keepsRatio = false,
    this.lineStep = ShapeToolOptions.defaultSnapAngle,
    this.fromCenter = false,
    this.roundness = CornerRoundness.sharp,
    this.corners = RegularPolygonCorners.fresh,
  });

  /// As dragged: from the press to the hand.
  static const ShapeDrawnAs dragged = ShapeDrawnAs();

  final bool keepsRatio;
  final int lineStep;
  final bool fromCenter;
  final CornerRoundness roundness;
  final int corners;
}

/// The carries [guides]' symmetry makes its copies by, in order — the first
/// the identity; none without a symmetry.
List<GuideTransform> guideCarriesOf(CutGuides? guides) {
  final symmetry = guides?.actingSymmetry;
  return symmetry == null ? const [] : symmetryTransforms(symmetry);
}

/// [points] and every copy [carries] make of them, the original first and
/// itself — what a symmetry guide makes of a path drawn, and of a trace
/// still being dragged.
List<List<CanvasPoint>> guideCopiesOf(
  List<CanvasPoint> points,
  List<GuideTransform> carries,
) {
  if (carries.isEmpty) {
    return [points];
  }
  return [
    for (final copy in carries)
      if (copy.isIdentity)
        points
      else
        [for (final point in points) copy.apply(point)],
  ];
}

/// [path] and every copy [carries] make of it, the original first — or
/// null for no path (a drag too small to have meant a shape).
List<DrawnShapePath>? drawnCopiesOf(
  DrawnShapePath? path,
  List<GuideTransform> carries,
) => path == null
    ? null
    : [
        for (final points in guideCopiesOf(path.points, carries))
          (points: points, closed: path.closed),
      ];

/// A shape let go and not yet laid — 「확정 후 각도 조정」 (🗣️I-190-Q5, 유저
/// 2026-12-04: 「뗀 뒤 회전 한 번(클립 스튜디오식) — 스위치로 켬」): [drawn],
/// turned about the middle of its box by as much as the hand has gone
/// round that middle since it let go, and laid by the next press at the
/// angle it then stands at.
///
/// An OPEN TRACE, as a polygon being tapped out is: its outline stands
/// between gestures, so it lives on the selection channel
/// (`CanvasSelectionCommands.turningShape`) and 확정, Escape and undo end
/// it there.
///
/// The turn is told by the two ways from the middle — where the hand let
/// go and where it is — their dot and cross: no angle is worked out, so
/// nothing here asks the device's maths.
final class TurningShape {
  /// [drawn] as it was let go with the hand at [hand], [carries] the
  /// copies the guide made of it then.
  TurningShape(this.drawn, {required CanvasPoint hand, required this.carries})
    : middle = _middleOf(drawn.points),
      _letGo = hand,
      turn = (cos: 1, sin: 0);

  TurningShape._turned(
    this.drawn,
    this.carries,
    this.middle,
    this._letGo,
    this.turn,
  );

  /// The shape as the drag drew it.
  final DrawnShapePath drawn;

  /// The copies the guide made of the shape when it was let go.
  final List<GuideTransform> carries;

  /// The middle of [drawn]'s box — what it turns about.
  final CanvasPoint middle;

  /// Where the hand let go.
  final CanvasPoint _letGo;

  /// How far it is turned: the cosine and sine of the angle.
  final ({double cos, double sin}) turn;

  /// This shape turned by as much as the hand at [hand] has gone round
  /// [middle] since it let go — as it stands where [hand] is on [middle].
  TurningShape turnedTo(CanvasPoint hand) {
    // The middle has no way to the hand on it, nor to where it let go.
    if (middle == _letGo || middle == hand) {
      return this;
    }
    final from = middle.wayTo(_letGo);
    final to = middle.wayTo(hand);
    return TurningShape._turned(drawn, carries, middle, _letGo, (
      cos: from.x * to.x + from.y * to.y,
      sin: from.x * to.y - from.y * to.x,
    ));
  }

  /// [drawn], turned.
  DrawnShapePath path() => (
    points: [
      for (final point in drawn.points)
        CanvasPoint(
          x:
              middle.x +
              (point.x - middle.x) * turn.cos -
              (point.y - middle.y) * turn.sin,
          y:
              middle.y +
              (point.x - middle.x) * turn.sin +
              (point.y - middle.y) * turn.cos,
        ),
    ],
    closed: drawn.closed,
  );

  /// [path] and every copy [carries] make of it, the original first.
  List<DrawnShapePath> copies() => drawnCopiesOf(path(), carries)!;

  static CanvasPoint _middleOf(List<CanvasPoint> points) {
    var left = points.first.x;
    var right = left;
    var top = points.first.y;
    var bottom = top;
    for (final point in points) {
      left = point.x < left ? point.x : left;
      right = point.x > right ? point.x : right;
      top = point.y < top ? point.y : top;
      bottom = point.y > bottom ? point.y : bottom;
    }
    return CanvasPoint(x: (left + right) / 2, y: (top + bottom) / 2);
  }
}

/// The marquee/lasso drag: the tools that TRACE a new outline.
///
/// Rect, ellipse and lasso are one drag with one geometry rule — the shape
/// kind picks which corner-or-path reading of the same two-point/one-path
/// state it is. The polygon is NOT here: it has no drag verb at all
/// ([VertexTapDrag]).
final class MarqueeDrag extends SelectionDrag {
  /// A drag pressed at [at]. A path traced under the hold that kept [line]
  /// starts on it and goes along it, as a stroke does (I-121) — unless the
  /// add held at the press ([addAtThePress]) is the fold's, whose hold
  /// keeps no line.
  factory MarqueeDrag({
    required int pointer,
    required CanvasShapeKind shapeKind,
    required CanvasSelectionRegion? before,
    required CanvasPoint at,
    required CutGuides guides,
    required double zoom,
    SelectionCombineMode? combine,
    bool addAtThePress = false,
    bool byTouch = false,
    ShiftLine? line,
  }) {
    final addIsTheFolds = combine != null && addAtThePress;
    final traceLine = addIsTheFolds ? null : line;
    final traces = tracesPointerPath(shapeKind);
    final pressed = traces ? traceLine?.onTheLine(at) ?? at : at;
    return MarqueeDrag._(
      pointer: pointer,
      shapeKind: shapeKind,
      before: before,
      start: pressed,
      lock: traces
          ? StrokeLock(
              guides: guides,
              start: pressed,
              zoom: zoom,
              line: traceLine,
            )
          : null,
      combine: combine,
      foldsWithAdd: addIsTheFolds,
      byTouch: byTouch,
    );
  }

  MarqueeDrag._({
    required super.pointer,
    required this.shapeKind,
    required this.before,
    required this.start,
    required StrokeLock? lock,
    required this.combine,
    required this.foldsWithAdd,
    required this.byTouch,
  }) : _current = start,
       _corner = start,
       _traced = [if (lock != null) start],
       _lock = lock,
       _constrainIsTheFolds = foldsWithAdd;

  /// Which outline this drag traces — fixed at the press, because the tool
  /// setting must not change what a gesture already started drawing.
  final CanvasShapeKind shapeKind;

  /// The committed region as it stood when this drag started — the undo
  /// record's BEFORE, and what a CANCELLED drag puts back.
  ///
  /// Null for the verbs that never touch the region (cut, shape fill): the
  /// drag leaves it alone, so a cancel has nothing to put back.
  final CanvasSelectionRegion? before;

  /// The mode the outline folds into the region under — read at the PRESS
  /// (🗣️I-110-Q1, 유저 2026-10-20: 「누른 시점으로 가른다」), so a Shift
  /// pressed while the drag runs is the trace's and not the fold's. Null
  /// for the verbs that fold nothing (cut, shape fill, the shape tool).
  final SelectionCombineMode? combine;

  /// Whether [combine] took the add held at the press — what the subtract
  /// held as the hand comes up folds with (`_foldedAtTheLift`).
  final bool foldsWithAdd;

  /// The traced path's lock — the stroke's own ([StrokeLock]): Shift's
  /// eight ways while it is held, the snapping perspectives' rays where it
  /// is not (🗣️I-110 「프리핸드로 하는 모든것들도 스냅되도록. 최대한 법
  /// 통일」 · I-110-Q2 「따른다」). Null for the shapes read from their
  /// corners, which have no path to lock.
  final StrokeLock? _lock;

  /// Whether the constraint held now is still the key the FOLD took at the
  /// press (I-110-Q1 — Photoshop's read: Shift held before the drag adds,
  /// and only a Shift pressed again during it locks the trace). ⚠️MY
  /// READING where the two rows hold different keys (F-714-Q4 a): an add
  /// held at the press keeps the constraint held with it from locking, as
  /// the one Shift did, till the constraint is let go.
  bool _constrainIsTheFolds;

  /// Where the drag went down, in canvas space.
  final CanvasPoint start;

  /// Whether a FINGER drags it, and how far the hand has gone across the
  /// screen — what a finger laid down beside it is read by.
  ///
  /// 🚨Fingers cannot land together (유저 2026-08-27: 「손가락이 동시에
  /// 착지하는게 불가능하니까」), so a finger's drag is not yet a gesture of
  /// its own when it starts: a second finger before it has gone the touch
  /// commit slop makes the pair a screen gesture, and only after that does
  /// it find a drag to be the modifier of. A pen's or a mouse's is its own
  /// from the press.
  final bool byTouch;
  double screenTravel = 0;

  CanvasPoint _current;

  /// The box's other corner: where the drag went down, or — drawn from the
  /// centre — the hand's mirror through it ([update]).
  CanvasPoint _corner;

  /// How the shape is drawn as of the last move ([update]) — what its
  /// outline is read by ([shape]).
  ShapeDrawnAs _drawnAs = ShapeDrawnAs.dragged;

  /// The path traced so far, grown in place. ⛔Never handed out: the ants
  /// tell a trail that grew by its identity ([openTrail]).
  ///
  /// ↩️It was a fresh list per point (`[..._traced, ...]`) — and the trail
  /// takes every point the OS saw, so the points a stall merged into one
  /// message cost their count times the trail's length, just when the UI
  /// had none to spare (card every-path-takes-every-point-the-os-saw ⓐ⑧:
  /// 20000 points took 4.3 s, 2000 took 13 ms).
  final List<CanvasPoint> _traced;

  /// The copy of [_traced] last handed out — dropped as the trail grows.
  List<CanvasPoint>? _tracedShown;

  void _trace(Iterable<CanvasPoint> points) {
    final before = _traced.length;
    _traced.addAll(points);
    if (_traced.length != before) {
      _tracedShown = null;
    }
  }

  /// Whether the active shape IS the pointer's path (points accumulate as
  /// the drag runs) rather than being derived from its two corners.
  ///
  /// Exhaustive on purpose: a new [CanvasShapeKind] fails to compile here
  /// until it has said which kind of drag it is.
  static bool tracesPointerPath(CanvasShapeKind kind) => switch (kind) {
    CanvasShapeKind.rect => false,
    CanvasShapeKind.ellipse => false,
    CanvasShapeKind.regularPolygon => false,
    CanvasShapeKind.lasso => true,
    CanvasShapeKind.polygon => false,
    CanvasShapeKind.line => false,
  };

  /// The hand has moved to [at], the shape drawn as [drawnAs] says: where
  /// it keeps its ratio, it ends where the ratio is kept instead
  /// ([ratioKeptEnd]); from its centre, a box is drawn about where the drag
  /// went down, the hand at one corner and its mirror at the other
  /// (`ShapeToolOptions.fromCenter`, I-190-Q2) — a kept ratio kept about it
  /// too. A shape that is the hand's own path has neither, and goes where
  /// its lock takes it, [shift] being whether the constraint is held now
  /// (Shift unless rebound — [StrokeLock.follow]).
  void update(
    CanvasPoint at, {
    ShapeDrawnAs drawnAs = ShapeDrawnAs.dragged,
    bool shift = false,
  }) {
    _drawnAs = drawnAs;
    _current = drawnAs.keepsRatio
        ? ratioKeptEnd(
            from: start,
            to: at,
            shape: shapeKind,
            lineStep: drawnAs.lineStep,
          )
        : at;
    _corner = drawnAs.fromCenter && canvasShapeSpansABox(shapeKind)
        ? CanvasPoint(
            x: 2 * start.x - _current.x,
            y: 2 * start.y - _current.y,
          )
        : start;
    final lock = _lock;
    if (lock != null) {
      if (!shift) {
        _constrainIsTheFolds = false;
      }
      _trace(lock.follow(at, shift: shift && !_constrainIsTheFolds));
    } else if (shapeKind == CanvasShapeKind.line) {
      // The line has no outline for the ants to walk; what they draw while
      // it is dragged is the line itself, end to end.
      _traced.clear();
      _trace([start, _current]);
    }
  }

  /// The hand has lifted: what the lock still holds lands on the path
  /// ([StrokeLock.finish]) — before the release reads the shape, as a
  /// stroke's lands before its commit.
  void lift() {
    _trace(_lock?.finish() ?? const []);
  }

  /// Whether the two corners are too close to have meant a shape — a
  /// click, or a drag that never left it.
  bool get _degenerate =>
      (_current.x - _corner.x).abs() < 2 &&
      (_current.y - _corner.y).abs() < 2;

  /// What a verb that DRAWS this shape strokes: the outline, closed — or
  /// the line's two ends. Null while there is nothing to draw.
  DrawnShapePath? path() {
    if (shapeKind == CanvasShapeKind.line) {
      return _degenerate ? null : (points: [start, _current], closed: false);
    }
    final outline = shape();
    return outline == null ? null : (points: outline.points, closed: true);
  }

  /// The box the shape is drawn in — between the two corners, whose whole
  /// it says ([canvasShapeSpansABox]): a regular polygon stands in one its
  /// own bounds fall short of. Null for a shape that spans none, and while
  /// there is nothing to draw.
  Rect? get box => !canvasShapeSpansABox(shapeKind) || _degenerate
      ? null
      : _spanned;

  Rect get _spanned => Rect.fromPoints(
    Offset(_corner.x, _corner.y),
    Offset(_current.x, _current.y),
  );

  /// The path traced so far, for the ants to draw while the drag runs.
  /// Empty for the shapes that are read from their corners instead — but
  /// for the line, whose two ends are all there is to draw.
  /// A trail that grew is a new list, one that did not the same — what the
  /// ants tell a change by. A lasso's is drawn till it has something to
  /// close ([outlines]).
  List<CanvasPoint> get openTrail =>
      _tracedShown ??= List.unmodifiable(_traced);

  /// The outlines this drag shows while it runs — its own and every copy
  /// [carries] make of it, the original first, each cut at [wall] as the
  /// release cuts it. Empty while there is nothing to close ([openTrail]).
  List<OutlineInHand> outlines({
    required Rect wall,
    required List<GuideTransform> carries,
  }) {
    final copies = carries.isEmpty
        ? const [GuideTransform.identity()]
        : carries;
    if (shapeKind != CanvasShapeKind.lasso) {
      final drawn = shape();
      return [
        if (drawn != null)
          for (final points in guideCopiesOf(drawn.points, copies))
            ?OutlineInHand.of(CanvasSelectionShape(points), wall),
      ];
    }
    if (_traced.length < 3) {
      return const [];
    }
    if (_growing.any((outline) => outline.wall != wall) ||
        !listEquals([for (final outline in _growing) outline.carry], copies)) {
      _growing = [
        for (final carry in copies) OutlineGrowing(carry: carry, wall: wall),
      ];
    }
    return [for (final outline in _growing) ?outline.grownTo(_traced)];
  }

  /// The lasso's outline and its copies, as far as they have grown.
  List<OutlineGrowing> _growing = const [];

  /// The in-progress or final marquee polygon; null while degenerate.
  ///
  /// This is the one place a shape kind turns into geometry — every other
  /// site asks a predicate rather than branching on the kind itself.
  CanvasSelectionShape? shape() {
    switch (shapeKind) {
      case CanvasShapeKind.lasso:
        if (_traced.length < 3) {
          return null;
        }
        return CanvasSelectionShape(_traced);
      case CanvasShapeKind.polygon:
        // Tapped out, not dragged: its outline is the channel's open trace
        // and it is built when the trace CLOSES, not while a drag runs.
        return null;
      case CanvasShapeKind.line:
        // Two ends and no inside: there is no outline ([path] has it).
        return null;
      case CanvasShapeKind.rect:
      case CanvasShapeKind.ellipse:
      case CanvasShapeKind.regularPolygon:
        // A click (or a drag too small to have meant one) is degenerate for
        // every box shape — an ellipse in a 1px box is not a thinner
        // ellipse, it is nothing.
        if (_degenerate) {
          return null;
        }
        return _inTheBox();
    }
  }

  /// The box shape drawn between the two corners: the box itself, the
  /// ellipse inscribed in it, or the regular polygon of
  /// [ShapeDrawnAs.corners] inscribed in that ellipse — the box and the
  /// polygon rounded as the shape is drawn ([ShapeDrawnAs.roundness]).
  CanvasSelectionShape _inTheBox() {
    final box = _spanned;
    return switch (shapeKind) {
      CanvasShapeKind.rect => CanvasSelectionShape.roundedRect(
        box,
        roundness: _drawnAs.roundness,
      ),
      CanvasShapeKind.ellipse => CanvasSelectionShape.ellipse(
        left: _corner.x,
        top: _corner.y,
        right: _current.x,
        bottom: _current.y,
      ),
      CanvasShapeKind.regularPolygon => CanvasSelectionShape.regularPolygon(
        box,
        corners: _drawnAs.corners,
        roundness: _drawnAs.roundness,
      ),
      CanvasShapeKind.lasso ||
      CanvasShapeKind.polygon ||
      CanvasShapeKind.line => throw StateError('$shapeKind spans no box'),
    };
  }
}

/// The MOVE tool's drag: the selected pixels follow the hand.
///
/// Its whole mid-gesture state is the screen-space delta and where the
/// affine's translation stood when the hand went down. What is being
/// carried — the lift token, the floating stamp — belongs to the move
/// SESSION, which outlives every drag in it until the confirm (R16-①), and
/// so stays on the layer.
final class MoveDrag extends SelectionDrag {
  MoveDrag({
    required super.pointer,
    required this.txAtStart,
    required this.tyAtStart,
    required this.byTouch,
  });

  /// Whether a finger drives the drag — a finger laid beside it is then not
  /// its Shift (`CanvasTouchContacts.aMoveTakesAModifierFinger`).
  final bool byTouch;

  /// The drag so far, in screen pixels. The layer rounds it into whole
  /// canvas pixels before anything is shown or landed (TP5).
  Offset screenDelta = Offset.zero;

  /// The affine's translation when this drag began.
  ///
  /// 🚨★★★**A MOVE IS THE AFFINE'S tx/ty AND NOTHING ELSE** — 유저
  /// 2026-09-22: 「변형에서 위치 이동하면 **X,Y 전혀 기록안되는거** … 구조적
  /// 으로 X,Y가 그 뜻이 아닌거같은데 … **이동값이 X,Y잖아. tvp도 그렇고**」.
  /// ↩️The drag used to move the lifted STAMP and the region instead, so
  /// the panel's X/Y — which reads the affine — sat at zero however far the
  /// picture travelled, and a confirm over a frame range could only carry a
  /// displacement because that was the only place the move existed.
  ///
  /// ⛔The drag ADDS to what was already there. Replacing it would make a
  /// second drag snap back to the origin, and would throw away a
  /// translation typed into the panel.
  final double txAtStart;
  final double tyAtStart;
}

/// Which part of the Ctrl+T box a drag grabbed.
enum TransformHandle {
  topLeft,
  topRight,
  bottomRight,
  bottomLeft,
  topEdge,
  rightEdge,
  bottomEdge,
  leftEdge,
  rotate,

  /// The rotation's centre — the cross the user can drag.
  ///
  /// 🗣️유저 2026-09-20: 「tvp도 클튜도 **앵커포인트 별도로 둘수있어. 기본값은
  /// 중심**인데, 그걸 **유저가 드래그해서 움직이는 방식**」.
  ///
  /// ⚠️It is a HANDLE and not a mode: it grabs, drags and releases exactly
  /// as the eight scale handles do, and for the same reason — the press
  /// law is one law ([[control-press-claim]]).
  anchor,
  inside,
}

/// The grabbed handle's BASE-LOCAL coordinates (relative to the base box
/// center = the affine pivot); null for rotate/inside.
CanvasPoint? handleLocal(TransformHandle handle, double w, double h) {
  switch (handle) {
    case TransformHandle.topLeft:
      return CanvasPoint(x: -w / 2, y: -h / 2);
    case TransformHandle.topRight:
      return CanvasPoint(x: w / 2, y: -h / 2);
    case TransformHandle.bottomRight:
      return CanvasPoint(x: w / 2, y: h / 2);
    case TransformHandle.bottomLeft:
      return CanvasPoint(x: -w / 2, y: h / 2);
    case TransformHandle.topEdge:
      return CanvasPoint(x: 0, y: -h / 2);
    case TransformHandle.rightEdge:
      return CanvasPoint(x: w / 2, y: 0);
    case TransformHandle.bottomEdge:
      return CanvasPoint(x: 0, y: h / 2);
    case TransformHandle.leftEdge:
      return CanvasPoint(x: -w / 2, y: 0);
    case TransformHandle.rotate:
    // ⛔The anchor has no BASE-LOCAL place: it is not a corner of the box,
    // it is wherever the user put it. `SelectionAffine.anchorX/anchorY`
    // hold that, in absolute canvas units, and nothing here may guess it
    // from the box's size.
    case TransformHandle.anchor:
    case TransformHandle.inside:
      return null;
  }
}

/// A drag on the Ctrl+T box — a scale/rotate handle, a 퍼스 corner, a 메쉬
/// control point, or the inside.
///
/// The box itself is NOT here: it survives the release (Enter/Escape close
/// it), so the affine, the base box and the warp offsets stay on the layer.
///
/// ⛔WHAT THE PRESS GRABBED IS ONE OF EXACTLY TWO THINGS, so it is two
/// subtypes and not five nullable fields the press had to set in an
/// agreeing pattern. Every begin site set the pointer plus EITHER the warp
/// points and their start offsets OR the handle and its start affine, and
/// nothing but the shape of that code said the two never mix.
sealed class TransformDrag extends SelectionDrag {
  TransformDrag({required super.pointer, required this.startPointer})
    : lastPointer = startPointer;

  /// Where the drag went down, in canvas space — every branch measures its
  /// displacement from here.
  ///
  /// ⚠️It can be RE-BASED mid-gesture, and only for one reason: the scale
  /// modifier changed under the hand. 유저 2026-09-22: 「확대/축소 중 수정자
  /// 들어오면 **위치값이나 확대축소 이런거 초기화같은거 하지말고** 해당
  /// 상황에서 수정자 적용해서 **다음부터 적용**되도록」. The solve runs from
  /// here every move, so leaving it alone would re-solve the whole drag
  /// under the new anchor and jump the picture; moving it to where the
  /// hand WAS ([lastPointer]) keeps every number and changes only what
  /// happens next.
  CanvasPoint startPointer;

  /// Where the hand was at the PREVIOUS solve.
  ///
  /// ⚠️It exists for the re-base above and is what makes 「다음 움직임부터」
  /// exact: re-basing onto the current pointer instead would swallow the
  /// movement that carried the news, so the box would sit still for one
  /// event and the hand would be a pixel ahead of the picture for the rest
  /// of the drag.
  CanvasPoint lastPointer;
}

/// A control-point drag — one corner in 퍼스, one grid point in 메쉬, or the
/// two corners 퍼스's edge handle carries together (F-42, 유저 2026-08-29).
final class WarpPointDrag extends TransformDrag {
  WarpPointDrag({
    required super.pointer,
    required super.startPointer,
    required this.points,
    required this.startOffsets,
  });

  /// WHICH control points this drag carries — one index for a corner or a
  /// mesh point, TWO for 퍼스's edge handle, which moves the edge's pair
  /// together (F-42, 유저 2026-08-29).
  ///
  /// ⛔A LIST RATHER THAN A SECOND FIELD. An `int? warpDragCorner` beside
  /// a `warpDragEdge` would be two fields answering one question — "what
  /// moves?" — and the day they disagreed the drag would move a corner AND
  /// an edge ([[make-the-invariant-unrepresentable]]).
  ///
  /// ↩️It could be null — a 메쉬 press inside the grid but on no point,
  /// which then moved nothing. Inside is the move in every mode now
  /// (`BoxOnScreen.grabAt`, F-412), so a warp drag always carries a point.
  final List<int> points;

  /// The offsets as the press found them — the drag adds ONE displacement
  /// to these rather than accumulating frame by frame.
  final List<CanvasPoint> startOffsets;
}

/// A scale, rotate or inside drag on the affine box.
final class BoxHandleDrag extends TransformDrag {
  BoxHandleDrag({
    required super.pointer,
    required super.startPointer,
    required this.handle,
    required this.start,
    required this.lastAngle,
    required this.modifierHeld,
  });

  final TransformHandle handle;

  /// The affine as the press found it. The scale solver works from this,
  /// so a drag is one solve from the start rather than a chain of deltas.
  ///
  /// ⚠️Re-based with [startPointer] when the scale modifier changes — see
  /// the note there.
  SelectionAffine start;

  /// Whether the scale modifier was held at the last solve.
  ///
  /// 🚨★★★**ONE ENTRANCE, TWO MOMENTS** — 유저 2026-09-22: 「최대한 **입구
  /// 하나로 하되 두개의 동작을 지원**한다는거임. **편집중의 수정자 사용이랑
  /// 편집전**」. Holding it before the press and pressing it during the drag
  /// are the same condition read at every move; this remembers the last
  /// answer only so the change can be NOTICED, which is what the re-base
  /// hangs on. ⛔It is not a second mode.
  bool modifierHeld;

  /// The rotate knob's wrapped-delta accumulator (the camera lever rule):
  /// continuous across the ±180° seam. Meaningless for the other handles,
  /// which never read it.
  double lastAngle;
}

/// The polygon's press: it has no drag verb at all — the aim is taken where
/// the stylus landed and nothing is placed until the hand comes off (유저
/// 법: 선택은 탭 = 손 떼야). Taking the release position instead would slide
/// the vertex out from under a finger that rolled.
final class VertexTapDrag extends SelectionDrag {
  VertexTapDrag({required super.pointer, required this.tapStart});

  /// Where the tap went DOWN, in this layer's own coordinates — the point
  /// it will place.
  final Offset tapStart;
}
