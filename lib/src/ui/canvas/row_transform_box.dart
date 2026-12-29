import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/widgets.dart';

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/transform_track.dart';
import '../../services/canvas_selection_shape.dart';
import '../shortcuts/tool_modifier.dart';
import '../shortcuts/tool_modifier_held.dart';
import '../../services/transform_box_law.dart';
import '../dashed_path.dart' show DashPattern;
import '../input/finger_mode_devices.dart';
import '../input/hit_gate.dart';
import '../repaint_props.dart';
import '../theme/app_theme.dart';
import '../timeline/memo_token.dart';
import '../widgets/axis_bar_gesture.dart';
import '../widgets/handle_mark.dart';
import 'box_chrome.dart';
import 'box_press.dart';
import 'canvas_touch_contacts.dart';
import 'canvas_viewport_offset.dart';

/// Where one grab of a row's box lands the value it drives: shown while the
/// hand moves, written once when it lets go (F-195 — the release keeps what
/// the drag showed because it is the drag's own value).
typedef RowBoxLanding<T> = ({
  ValueChanged<T> changed,
  ValueChanged<T> committed,
});

/// What a box's scale handles drive. A box offers the handles its value
/// can take (R5 #10): one scale has the corners, two have the middles of
/// the edges too.
///
/// 🗣️F-222-box-Q2 (유저 2026-10-01): 「모서리만 — 할 수 있는 것만 손잡이로」,
/// when a layer's scale was one number like the camera's.
/// 🗣️F-256-Q1 (유저 2026-10-06) then chose
/// 「가른다 — AE 처럼 Scale X · Y(마이너스 = 반전)」, the option whose terms
/// were 「캔버스의 트랜스폼 상자에도 변 중앙 손잡이가 생긴다. 카메라는 줌 하나
/// 그대로」. Both stand: what a layer's value can take grew, and what a
/// camera's can take did not.
///
/// ⛔Two kinds, and not one landing with a flag beside it: a camera's scale
/// is ONE number, and a box that could be handed two for it would have to
/// pick which to keep.
sealed class RowBoxScale {
  const RowBoxScale();
}

/// ONE scale along both axes — a camera's, how large its frame is. The
/// corners alone, each scaling the whole box alike.
final class RowBoxOneScale extends RowBoxScale {
  const RowBoxOneScale(this.landing);

  final RowBoxLanding<double> landing;
}

/// TWO scales, across and down — a layer's. A corner scales both by ONE
/// factor, so the box keeps the proportions it has (`TransformBoxLaw
/// .scaled`'s law for a corner); an edge's middle drives its one axis.
final class RowBoxTwoScales extends RowBoxScale {
  const RowBoxTwoScales(this.landing);

  final RowBoxLanding<CanvasPoint> landing;
}

/// The EDGES themselves, where they stand on the canvas — a canvas resized
/// on the canvas (I-79). A handle moves its own edges by the hand's travel
/// and the opposite ones stay where they are: I-79-Q2 (유저 2026-10-08)
/// 「따로 안 보인다 — 끄는 변의 반대쪽이 기준」. A corner moves its two,
/// an edge's middle its one; the edges keep to whole pixels and never come
/// closer than one.
///
/// ⛔Not a scale: there is no pivot. Pulling the right edge out leaves the
/// left where it was, which a scale about any centre would not.
final class RowBoxEdges extends RowBoxScale {
  const RowBoxEdges(this.landing);

  final RowBoxLanding<Rect> landing;
}

/// A path's handles at one of a row's keys, bent at hand (I-89 ④ · ②):
/// the key standing [at] on the canvas, the knob [ahead] of it and the
/// knob [behind] it — the hand takes either, where a segment leaves by
/// that side (`keyPathKnobs`).
typedef RowBoxTangent = ({
  CanvasPoint at,
  RowBoxKnob? ahead,
  RowBoxKnob? behind,
});

/// One end of a path's handle: standing [at] on the canvas, and where it
/// lands carried ([landing]).
typedef RowBoxKnob = ({CanvasPoint at, RowBoxLanding<CanvasPoint> landing});

/// A mark one of an effect's values is taken by on the canvas: standing
/// [at], drawn in [shape] that far [aside] on screen where another stands
/// there (`marksKeptApart`), a strip full as far as [share] and a colour to
/// take in [colour], and where it lands carried ([landing]).
typedef RowBoxMark = ({
  HandleMarkShape shape,
  CanvasPoint at,
  Offset aside,
  double share,
  Color? colour,
  RowBoxLanding<CanvasPoint> landing,
});

/// A line drawn under a box's marks for the hand to see what they are of,
/// point by point on the canvas.
typedef RowBoxGuide = ({
  List<CanvasPoint> line,
  bool closed,
  RowBoxGuideInk ink,
});

/// How a guide is drawn.
enum RowBoxGuideInk {
  whole(null),

  /// The edge of what fades out there.
  soft(DashPattern(on: 4, off: 3)),

  /// Back from a mark drawn aside to its own place.
  leader(DashPattern(on: 1.5, off: 2.5));

  const RowBoxGuideInk(this.dashes);

  final DashPattern? dashes;
}

/// Which presses a box takes ([RowTransformBox.presses]).
///
/// ⛔Three answers, and not a flag with a stage beside it: told apart by
/// whether a stage was handed in, the stage would answer two questions —
/// where the box turns, and which presses are its.
enum RowBoxPresses {
  /// Its cross, its handles — a shape's corners with them — and a path's
  /// tangents alone: what is adjusted on the canvas leaves the rest to the
  /// tool and the view (I-79, I-80).
  handles,

  /// Every press in the viewport: standing on the row, the box takes the
  /// canvas whatever tool is in hand, and a press it takes nothing by does
  /// nothing.
  ///
  /// 🗣️F-736 (유저 2026-12-20): 「선택도구 들고 해당 사각형 내 공간
  /// 클릭하면 선택도구 작동하는데 그게 아니라 브러시도구일때처럼 내부는 이동
  /// 밖은 회전 이런식으로 도구를 묻지않고 해당 동작이 우선으로 작동. 법 최대한
  /// 단순화」. ↩️F-222-box-Q4 (유저 10-01) left the select and the cut tool
  /// the empty canvas there — 「선택 · 잘라내기만 빼고 모든 도구」.
  viewport,

  /// The presses it takes something by — its cross, a handle, a tangent,
  /// the inside, the turn on its stage — and no other: what lies under it
  /// has the rest. A photo held on a sheet: a press past the cell it lies
  /// in is the tool's as ever (I-97-Q4).
  taken,
}

/// A ROW's transform box on the canvas — a layer's fx transform, the
/// camera's frame, an SE name tag — under the one law every box keeps
/// (F-222): a press takes the cross, a handle, a path's tangent, the
/// inside, or outside on stage the turn ([boxPressAt]), and the box wears
/// the transform tool's chrome in the accent ([paintBoxChrome],
/// F-222-box-Q5).
///
/// 🗣️유저 2026-10-01: 「기본적으로 ui는 각 대응하는것으로 변환,삭제 등」 —
/// each grab drives the ONE value it names: the inside the position, a
/// handle the scale, outside the rotation, the cross the anchor point (R5
/// #10, 「잡은 것만」). A box offers what its value can take: a grab with no
/// landing is not on it ([move], [scale], [turn], [crosses]).
///
/// The box turns and scales about [TransformPose.center] — where the pose
/// puts its anchor, by construction. What its handles are is its scale's
/// to say ([RowBoxScale]).
///
/// ⚠️[presses] says whose the empty canvas is ([RowBoxPresses]).
class RowTransformBox extends StatefulWidget {
  const RowTransformBox({
    super.key,
    required this.corners,
    required this.pose,
    required this.pasteboard,
    required this.viewport,
    required this.onCancelled,
    this.presses = RowBoxPresses.viewport,
    this.outlined = true,
    this.move,
    this.scale,
    this.turn,
    this.turnSpace,
    this.stage,
    this.crosses = const [],
    this.outline = const [],
    this.points = const [],
    this.marks = const [],
    this.guides = const [],
    this.tangents = const [],
    this.onPressedPast,
  });

  /// The box on the CANVAS, corner by corner (top-left, top-right,
  /// bottom-right, bottom-left): the outline it draws, the corners it scales
  /// by and the inside it moves by. Empty for a box that is only its cross.
  final List<CanvasPoint> corners;

  /// The value the box stands on, as the canvas shows it — mid-drag the
  /// dragged value, handed back by the host.
  final TransformPose pose;

  /// The wall a press outside the box must land inside to turn it (I-109).
  final PasteboardWall pasteboard;
  final CanvasViewport viewport;

  /// Which presses in the viewport are the box's: every one, but where a
  /// box is no row's stood on (F-736).
  final RowBoxPresses presses;

  /// A grab went away with nothing to keep — what it showed is dropped.
  final VoidCallback onCancelled;

  /// Whether the box draws its own outline — the camera's frame is drawn as
  /// the camera's, and the box wears its handles on it.
  final bool outlined;

  /// The inside: the position the box moves to, in whole pixels (09-22 ⑭).
  final RowBoxLanding<CanvasPoint>? move;

  /// The handles: the scale the box reaches — 1 being the size it is drawn
  /// at unscaled — one number or two ([RowBoxScale]).
  final RowBoxScale? scale;

  /// Outside, on stage: the rotation, in clockwise degrees.
  final RowBoxLanding<double>? turn;

  /// A canvas point in the space the row's ROTATION lives in — its
  /// parent's. Null for a box whose parent is the canvas itself.
  ///
  /// A row's rotation is its own, in the space the folders above it make.
  /// Under a folder that stretches or flips, the angle a hand makes about
  /// the pivot on the canvas is not the angle the row turns by: measured on
  /// the canvas, the picture ran ahead of the hand or behind it, and inside
  /// a flipped folder it turned against it.
  ///
  /// ↩️It was measured on the canvas, which is the row's own turn while the
  /// folders above could only move, turn and scale evenly — true until a
  /// folder's scale became two numbers (F-256-Q1).
  final CanvasPoint Function(CanvasPoint onCanvas)? turnSpace;

  /// Where outside the box it turns, as points of the canvas — null for the
  /// canvas's own stage, [pasteboard].
  ///
  /// 🗣️I-97-Q4 (유저 2026-10-15): a photo held on a sheet turns outside its
  /// box within the cell it lies in — 「그 칸 안은 회전, 칸 밖은 해제」.
  final bool Function(CanvasPoint at)? stage;

  /// A press the box did not take went down — what lies under it has it.
  final ValueChanged<PointerDownEvent>? onPressedPast;

  /// The crosses, in the order they are drawn: where each stands on the
  /// canvas (`at`), the point a drag carries (`value`, moved by the drag's
  /// travel), and where that lands. A row's box wears its anchor's alone; an
  /// effect's, one for each of its points shown.
  ///
  /// Two points and not one: a layer's cross stands where its anchor LANDS
  /// — the centre the box turns about, After Effects' mark — while a drag
  /// carries the anchor's own VALUE, which keys alone and moves the picture
  /// (F-222-box-Q3).
  final List<
    ({CanvasPoint at, CanvasPoint value, RowBoxLanding<CanvasPoint> landing})
  >
  crosses;

  /// The line of the shape the box frames, corner by corner on the canvas
  /// and closed — a mask's. Empty for a box about a picture.
  final List<CanvasPoint> outline;

  /// The corners of that shape, each a square handle that carries it alone
  /// (fx-masks-and-mattes-Q4, 「변형 도구 퍼스 모서리와 같은 네모 손잡이」) —
  /// taken before the box's own where the two lie on one another, as the
  /// transform tool's points are.
  final List<RowBoxKnob> points;

  /// The marks an effect's values are taken by, each carried alone, and the
  /// lines under them.
  final List<RowBoxMark> marks;
  final List<RowBoxGuide> guides;

  /// The handles of the row's curved keys, where the canvas draws its path
  /// (I-89 ④): a press on either knob carries it.
  final List<RowBoxTangent> tangents;

  @override
  State<RowTransformBox> createState() => _RowTransformBoxState();
}

class _RowTransformBoxState extends State<RowTransformBox> {
  /// The grab in flight, and the pose, the cross and the knob it started
  /// from — captured once: [RowTransformBox.pose] is the grabbed value
  /// mid-drag, and measuring against it would count every move twice.
  BoxPress? _grab;
  TransformPose? _start;

  /// Which of [RowTransformBox.crosses] the grab took, and the value it
  /// stood at.
  ({int index, CanvasPoint value})? _crossStart;
  RowBoxKnob? _knobStart;
  Offset _press = Offset.zero;

  /// The scale handle a [BoxPress.handle] grab took ([_scaleHandles]'
  /// index; below 0 for one of the [RowTransformBox.points], which
  /// [_knobStart] is then), and the box's corners on the canvas as the press
  /// found them — an edge's travel is read against the box it was grabbed
  /// on.
  int _grabbedHandle = -1;
  List<CanvasPoint> _startCorners = const [];

  /// The press as the box answered it when the pointer went DOWN — what the
  /// drag that begins there takes. The box may be built anew in between: a
  /// photo taken by the press that drags it wears its handles by the time
  /// the drag begins, and on a small one the press would land on a handle.
  BoxPressHit? _downHit;

  /// The pointer's screen distance from the pivot at the press — a scale is
  /// the ratio of the distance now to it.
  double _pressReach = 1;

  /// The pointer's angle about the pivot at the last move, and the turn so
  /// far ([TransformBoxLaw.turn]).
  double _lastAngle = 0;
  double _turned = 0;

  /// What the last move showed, as the call that writes it — null while
  /// nothing has moved.
  VoidCallback? _commit;

  /// PEN-13: the TOUCH gate, the camera frame's rule and now every box's.
  /// A finger reaches the box only while the one-finger slot draws
  /// ([FingerModeDevices.tool]). The commitment rule mirrors the brush view
  /// (PEN-12 #4): a second finger landing while the touch drag is still
  /// SUB-SLOP converts the pair to a screen gesture (the value snaps back
  /// untouched); once committed, extra fingers are ignored and the drag
  /// lives.
  final Set<int> _touchContacts = <int>{};
  bool _touchDrag = false;
  double _touchTravel = 0;

  static const double _touchCommitSlop = 18;

  List<Offset> get _screenCorners => [
    for (final corner in widget.corners)
      widget.viewport.canvasToViewportOffset(corner),
  ];

  /// The square handles on screen, in the order a press takes them: the
  /// shape's corners, then the scale's.
  List<Offset> get _screenHandles => [
    for (final point in widget.points)
      widget.viewport.canvasToViewportOffset(point.at),
    ..._scaleHandles,
  ];

  /// The scale handles on screen: the corners, and for a value of two
  /// scales the middles of the edges after them — top, right, bottom, left,
  /// the transform tool's own order (`TransformHandle`).
  List<Offset> get _scaleHandles {
    final corners = _screenCorners;
    return switch (widget.scale) {
      null => const [],
      RowBoxOneScale() => corners,
      RowBoxTwoScales() || RowBoxEdges() => [
        ...corners,
        if (corners.length == _edgeCount)
          for (var edge = 0; edge < _edgeCount; edge += 1)
            (corners[edge] + corners[(edge + 1) % _edgeCount]) / 2,
      ],
    };
  }

  _LooseMark? _loose;

  List<Offset> get _crossesOnScreen => [
    for (final cross in widget.crosses)
      widget.viewport.canvasToViewportOffset(cross.at),
  ];

  List<BoxTangentChrome> get _screenTangents {
    final viewport = widget.viewport;
    Offset? onScreen(RowBoxKnob? knob) =>
        knob == null ? null : viewport.canvasToViewportOffset(knob.at);
    return [
      for (final (:at, :ahead, :behind) in widget.tangents)
        (
          at: viewport.canvasToViewportOffset(at),
          ahead: onScreen(ahead),
          behind: onScreen(behind),
        ),
    ];
  }

  /// Every tangent's knobs in the order they are painted — behind, then
  /// ahead over it ([paintBoxTangents]) — the order a press reads back to
  /// front.
  List<RowBoxKnob> get _knobs => [
    for (final (at: _, :ahead, :behind) in widget.tangents) ...[
      ?behind,
      ?ahead,
    ],
  ];

  BoxPressHit? _pressAt(Offset local) => boxPressAt(
    local,
    crosses: _crossesOnScreen,
    handles: _screenHandles,
    marks: [
      for (final mark in _marksOnScreen(widget, _loose))
        (shape: mark.shape, at: mark.at),
    ],
    tangents: [
      for (final knob in _knobs)
        widget.viewport.canvasToViewportOffset(knob.at),
    ],
    inside: (press) =>
        widget.move != null &&
        widget.corners.length >= 3 &&
        CanvasSelectionShape(
          widget.corners,
        ).containsPoint(widget.viewport.viewportOffsetToCanvas(press)),
    onStage: (press) {
      final at = widget.viewport.viewportOffsetToCanvas(press);
      return widget.stage?.call(at) ??
          widget.pasteboard.containsPoint(x: at.x, y: at.y);
    },
    turns: widget.turn != null,
  );

  /// Whether a press at [local] is the box's ([RowTransformBox.presses]).
  bool _claims(Offset local) => switch (widget.presses) {
    RowBoxPresses.viewport => true,
    RowBoxPresses.taken => _pressAt(local) != null,
    RowBoxPresses.handles => switch (_pressAt(local)?.press) {
      BoxPress.anchor ||
      BoxPress.mark ||
      BoxPress.handle ||
      BoxPress.tangent => true,
      _ => false,
    },
  };

  void _begin(DragStartDetails details) {
    final local = details.localPosition;
    final pose = widget.pose;
    _touchDrag = details.kind == PointerDeviceKind.touch;
    _touchTravel = 0;
    if (_touchDrag && _touchContacts.length > 1) {
      // Two fingers were down before the drag began: the pair is the
      // screen's, and the box takes nothing.
      _grab = null;
      return;
    }
    final hit = _downHit;
    _grab = hit?.press;
    _grabbedHandle = (hit?.handle ?? -1) - widget.points.length;
    _startCorners = widget.corners;
    _start = pose;
    _crossStart = switch (hit) {
      (press: BoxPress.anchor, :final handle) => (
        index: handle,
        value: widget.crosses[handle].value,
      ),
      _ => null,
    };
    _knobStart = switch (hit) {
      (press: BoxPress.tangent, :final handle) => _knobs[handle],
      (press: BoxPress.mark, :final handle) => (
        at: widget.marks[handle].at,
        landing: widget.marks[handle].landing,
      ),
      (press: BoxPress.handle, :final handle) when _grabbedHandle < 0 =>
        widget.points[handle],
      _ => null,
    };
    _loose = switch (hit) {
      (press: BoxPress.mark, :final handle)
          when widget.marks[handle].shape == HandleMarkShape.pick =>
        (index: handle, at: widget.marks[handle].at),
      _ => null,
    };
    _press = local;
    _commit = null;
    _turned = 0;
    final pivot = widget.viewport.canvasToViewportOffset(pose.center);
    // Never zero: a press exactly on the pivot would make every ratio
    // infinite, and the box would jump to nothing on the first move.
    _pressReach = math.max((local - pivot).distance, 0.001);
    _lastAngle = TransformBoxLaw.angleAbout(
      _whereItTurns(pose.center),
      _whereItTurns(widget.viewport.viewportOffsetToCanvas(local)),
    );
  }

  /// [onCanvas] where the row's rotation is measured
  /// ([RowTransformBox.turnSpace]).
  CanvasPoint _whereItTurns(CanvasPoint onCanvas) =>
      widget.turnSpace?.call(onCanvas) ?? onCanvas;

  /// The pointer's travel since the press, on the canvas.
  CanvasPoint _travel(Offset local) => widget.viewport
      .viewportDeltaToCanvasDelta(dx: local.dx - _press.dx, dy: local.dy - _press.dy);

  /// [_travel] for a grab that MOVES something — the inside, the cross, a
  /// path's tangent: kept to one way on the canvas while the constraint is
  /// held (I-136, [TransformBoxLaw.oneWay]) — its key
  /// ([ToolModifier.constrain], F-714-Q4 a), or a finger beside a pen's or
  /// a mouse's drag ([CanvasTouchContacts.aFingerHoldsAMovesShift]).
  /// Asked at every move: held before the press and pressed during the
  /// drag are one question.
  CanvasPoint _movedTravel(Offset local) {
    final travel = _travel(local);
    final held =
        ToolModifier.constrain.isHeld ||
        CanvasTouchContacts.aFingerHoldsAMovesShift(byTouch: _touchDrag);
    return held ? TransformBoxLaw.oneWay(travel) : travel;
  }

  void _update(DragUpdateDetails details) {
    final start = _start;
    final grab = _grab;
    if (start == null || grab == null) {
      return;
    }
    if (_touchDrag) {
      _touchTravel += details.delta.distance;
    }
    final local = details.localPosition;
    switch (grab) {
      case BoxPress.inside:
        final travel = TransformBoxLaw.wholePixels(_movedTravel(local));
        _show(
          widget.move!,
          CanvasPoint(x: start.center.x + travel.x, y: start.center.y + travel.y),
          from: start.center,
        );
      case BoxPress.handle when _knobStart != null:
      case BoxPress.mark || BoxPress.tangent:
        final knob = _knobStart!;
        if (_loose case (:final index, at: _)?) {
          final by = _movedTravel(local);
          final at = CanvasPoint(x: knob.at.x + by.x, y: knob.at.y + by.y);
          setState(() => _loose = (index: index, at: at));
        }
        _carry(knob.landing, knob.at, local);
      case BoxPress.handle:
        switch (widget.scale!) {
          case RowBoxOneScale(:final landing):
            _show(
              landing,
              start.scaleX * _cornerFactor(local, start),
              from: start.scaleX,
            );
          case RowBoxTwoScales(:final landing):
            _show(landing, _twoScalesAt(local, start), from: start.scale);
          case RowBoxEdges(:final landing):
            _show(landing, _edgesAt(local), from: _startEdges);
        }
      case BoxPress.turn:
        final step = TransformBoxLaw.turn(
          centre: _whereItTurns(start.center),
          pointer: _whereItTurns(
            widget.viewport.viewportOffsetToCanvas(local),
          ),
          lastAngle: _lastAngle,
        );
        _lastAngle = step.angle;
        _turned += step.turned;
        _show(
          widget.turn!,
          start.rotationDegrees + _turned,
          from: start.rotationDegrees,
        );
      case BoxPress.anchor:
        final (:index, :value) = _crossStart!;
        _carry(widget.crosses[index].landing, value, local);
    }
  }

  /// [from] carried as far as the hand has travelled since the press, shown
  /// on [landing] — the cross, a corner of the shape, and a path's tangent.
  void _carry(
    RowBoxLanding<CanvasPoint> landing,
    CanvasPoint from,
    Offset local,
  ) {
    final travel = _movedTravel(local);
    _show(
      landing,
      CanvasPoint(x: from.x + travel.x, y: from.y + travel.y),
      from: from,
    );
  }

  /// A CORNER's factor: distance from the pivot scales linearly with the
  /// box, so the ratio of the hand's reach now to its reach at the press IS
  /// the scale change — no need to unproject the corner.
  ///
  /// ↩️The box wrote `max(zoom · ratio, 0.001)`: one number, held above
  /// zero because a scale had to be. A scale may be zero now
  /// (`TransformPose.scaleX`) and the ratio is never zero or infinite
  /// ([_pressReach]), so the floor went with its reason.
  double _cornerFactor(Offset local, TransformPose start) {
    final pivot = widget.viewport.canvasToViewportOffset(start.center);
    return math.max((local - pivot).distance, 0.001) / _pressReach;
  }

  /// The two scales the grabbed handle reaches.
  ///
  /// 🚨A CORNER IS ONE FACTOR FOR BOTH AXES, NOT ONE SCALE (`TransformBoxLaw
  /// .scaled`): it keeps the proportions the row has — a flip and a stretch
  /// its Scale lane or an edge made included (F-256-Q1). An EDGE's middle
  /// moves its one axis and leaves the other as it is, wherever the anchor
  /// stands.
  CanvasPoint _twoScalesAt(Offset local, TransformPose start) {
    final edge = _grabbedHandle - _edgeCount;
    if (edge < 0) {
      final factor = _cornerFactor(local, start);
      return CanvasPoint(x: start.scaleX * factor, y: start.scaleY * factor);
    }
    final factor = _edgeFactor(edge, local, start);
    return _edgeIsAcross(edge)
        ? CanvasPoint(x: start.scaleX * factor, y: start.scaleY)
        : CanvasPoint(x: start.scaleX, y: start.scaleY * factor);
  }

  /// An EDGE's factor for the one axis it drives: how far from the pivot it
  /// stands along that axis once the hand has carried it, over how far it
  /// stood at the press.
  ///
  /// Both are read in the box's OWN two sides as the canvas shows them
  /// ([_startCorners]) — so it is the row's own scale that changes, exactly,
  /// however the folders above it turn, stretch or flip the picture. Carried
  /// past the pivot the factor is a minus, which is the flip it should be
  /// (the transform tool's edges mirror the same way), and on the pivot it
  /// is zero: the row shown as nothing.
  ///
  /// The edge moves by the hand's TRAVEL, not onto the hand (F-127: a pen
  /// always moves, so a handle put under the pointer jumped on the first
  /// move).
  ///
  /// 1 — nothing to change — for an edge that stands ON the pivot's line
  /// (it has no distance to take a ratio of) and for a box shown as
  /// nothing, whose sides span no plane.
  double _edgeFactor(int edge, Offset local, TransformPose start) {
    final corners = _startCorners;
    final across = _from(corners[0], corners[1]);
    final down = _from(corners[0], corners[3]);
    final handle = CanvasPoint.lerp(
      corners[edge],
      corners[(edge + 1) % _edgeCount],
      0.5,
    );
    final stood = _alongSides(_from(start.center, handle), across, down);
    final carried = _alongSides(_travel(local), across, down);
    if (stood == null || carried == null) {
      return 1;
    }
    final (from, by) = _edgeIsAcross(edge)
        ? (stood.across, carried.across)
        : (stood.down, carried.down);
    return from == 0 ? 1 : (from + by) / from;
  }

  /// The box's edges as the press found them: its corners' bounds on the
  /// canvas.
  Rect get _startEdges => Rect.fromLTRB(
    _startCorners[0].x,
    _startCorners[0].y,
    _startCorners[2].x,
    _startCorners[2].y,
  );

  /// The edges the grabbed handle has carried ([RowBoxEdges]): its own by
  /// the hand's travel in whole pixels (F-127: by the travel, not onto the
  /// hand), the others where they were.
  Rect _edgesAt(Offset local) {
    final travel = TransformBoxLaw.wholePixels(_travel(local));
    final start = _startEdges;
    final handle = _grabbedHandle;
    // Corners first (top-left, top-right, bottom-right, bottom-left), then
    // the middles of the edges (top, right, bottom, left).
    final left = handle == 0 || handle == 3 || handle == 7;
    final right = handle == 1 || handle == 2 || handle == 5;
    final top = handle == 0 || handle == 1 || handle == 4;
    final bottom = handle == 2 || handle == 3 || handle == 6;
    return Rect.fromLTRB(
      left ? math.min(start.left + travel.x, start.right - 1) : start.left,
      top ? math.min(start.top + travel.y, start.bottom - 1) : start.top,
      right ? math.max(start.right + travel.x, start.left + 1) : start.right,
      bottom ? math.max(start.bottom + travel.y, start.top + 1) : start.bottom,
    );
  }

  /// Shows [value] on [landing] — and keeps the call that writes it, unless
  /// the hand is back where it started.
  void _show<T>(RowBoxLanding<T> landing, T value, {required T from}) {
    landing.changed(value);
    _commit = value == from ? null : () => landing.committed(value);
  }

  void _end() {
    final grabbed = _grab != null;
    final commit = _commit;
    _putBack();
    _grab = null;
    _start = null;
    _commit = null;
    if (commit != null) {
      commit();
    } else if (grabbed) {
      widget.onCancelled();
    }
  }

  /// A mark the hand carried off ([_loose]), back where it stands.
  void _putBack() {
    if (_loose != null) {
      setState(() => _loose = null);
    }
  }

  void _cancel() {
    final grabbed = _grab != null;
    _putBack();
    _grab = null;
    _start = null;
    _commit = null;
    if (grabbed) {
      widget.onCancelled();
    }
  }

  /// A second finger landing during a SUB-SLOP touch drag: the pair is a
  /// screen gesture — the value snaps back untouched.
  void _fingerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) {
      return;
    }
    _touchContacts.add(event.pointer);
    if (_touchContacts.length >= 2 &&
        _touchDrag &&
        _grab != null &&
        _touchTravel < _touchCommitSlop) {
      _cancel();
    }
  }

  void _fingerGone(int pointer) => _touchContacts.remove(pointer);

  @override
  void dispose() {
    // A box taken away mid-grab never sees its release: what it was showing
    // is dropped once the tree settles — a notifier fired while the tree is
    // being torn down would be too soon.
    if (_grab != null) {
      final cancel = widget.onCancelled;
      WidgetsBinding.instance.addPostFrameCallback((_) => cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A press the box does not claim falls to the tool beneath — and is
    // told of ([RowTransformBox.onPressedPast]): see-through, this hears it
    // and stops nothing. ⛔In the tree whatever is told: a box that begins
    // to tell mid-press (a photo taken by the press that drags it) would
    // otherwise build the tree under it anew, and lose the grab it is in.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (widget.onPressedPast case final told?
            when !_claims(event.localPosition)) {
          told(event);
        }
      },
      // H79: the handle or the knob the hand is on is drawn as big as it
      // is taken.
      child: MarkUnderHand<BoxPressHit>(
        takes: _markAt,
        builder: (context, underHand) =>
            _claimed(_screenCorners, underHand),
      ),
    );
  }

  /// The mark, the handle or the knob a press at [local] takes — null for
  /// any other press.
  BoxPressHit? _markAt(Offset local) => switch (_pressAt(local)) {
    final hit? when hit.press == BoxPress.mark => hit,
    final hit? when hit.press == BoxPress.handle => hit,
    final hit? when hit.press == BoxPress.tangent => hit,
    _ => null,
  };

  /// The box over the presses it claims ([_claims]).
  Widget _claimed(
    List<Offset> corners,
    ValueListenable<BoxPressHit?> underHand,
  ) {
    return HitGate(
      admits: _claims,
      // PEN-13: raw contact tracking for the touch gate — the pan callbacks
      // alone cannot see the finger count.
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _fingerDown,
        onPointerUp: (event) => _fingerGone(event.pointer),
        onPointerCancel: (event) => _fingerGone(event.pointer),
        // TS9: a finger drives the box only while the one-finger slot draws
        // — stated as devices, so the recognizer stays out of the arena and
        // the screen gestures take the touch ([AppInput.toolPointerDevices]).
        child: FingerModeDevices.tool(
          builder: (context, devices) => RawGestureDetector(
            key: const ValueKey<String>('row-transform-box'),
            behavior: HitTestBehavior.opaque,
            gestures: <Type, GestureRecognizerFactory>{
              _BoxPanGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    _BoxPanGestureRecognizer
                  >(() => _BoxPanGestureRecognizer(debugOwner: this), (
                    recognizer,
                  ) {
                    recognizer.supportedDevices = devices;
                    // A LATE touch never joins the pan (the default
                    // latest-pointer strategy would hand the drag to the
                    // idle newcomer, freezing the box mid-drag) — the
                    // finger that started the drag keeps driving it.
                    recognizer.extraTouchRejected = (event) =>
                        event.kind == PointerDeviceKind.touch &&
                        _touchContacts.isNotEmpty;
                    recognizer.gestureSettings =
                        MediaQuery.maybeGestureSettingsOf(context);
                    // The handles are small: the press is decided where the
                    // pointer went DOWN, and as the box stood then
                    // ([_downHit]) — not where or when the drag was
                    // accepted.
                    recognizer.dragStartBehavior = DragStartBehavior.down;
                    // The turn counts its windings ([TransformBoxLaw.turn]).
                    recognizer.takesEveryPoint = true;
                    recognizer.onDown = (details) =>
                        _downHit = _pressAt(details.localPosition);
                    recognizer.onStart = _begin;
                    recognizer.onUpdate = _update;
                    recognizer.onEnd = (_) => _end();
                    recognizer.onCancel = _cancel;
                  }),
            },
            child: CustomPaint(
              painter: _RowBoxPainter(
                chrome: (
                  box: widget.outlined ? corners : const [],
                  handles: _screenHandles,
                  anchor: null,
                ),
                crosses: _crossesOnScreen,
                outline: [
                  for (final at in widget.outline)
                    widget.viewport.canvasToViewportOffset(at),
                ],
                tangents: _screenTangents,
                guides: _guidesOnScreen(widget),
                marks: _marksOnScreen(widget, _loose),
                color: AppColors.accent,
                underHand: underHand,
              ),
              // A bare CustomPaint sizes to zero under loose constraints;
              // the box must cover (and hit-test across) the whole viewport.
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the hand has carried a mark that goes with it and keeps no place
/// of its own there — a colour to take ([HandleMarkShape.pick]), back at
/// its place once let go.
typedef _LooseMark = ({int index, CanvasPoint at});

/// A mark where it is drawn, and what it shows ([RowBoxMark]).
typedef _ScreenMark = ({
  HandleMarkShape shape,
  Offset at,
  double share,
  Color? colour,
});

/// The marks of [box] where they are drawn, the [loose] one in the hand.
List<_ScreenMark> _marksOnScreen(RowTransformBox box, _LooseMark? loose) => [
  for (final (index, mark) in box.marks.indexed)
    (
      shape: mark.shape,
      at:
          box.viewport.canvasToViewportOffset(
            loose?.index == index ? loose!.at : mark.at,
          ) +
          mark.aside,
      share: mark.share,
      colour: mark.colour,
    ),
];

/// The lines under the marks of [box] — and from one drawn
/// [RowBoxMark.aside] back to its own place.
List<BoxGuideChrome> _guidesOnScreen(RowTransformBox box) {
  final onScreen = box.viewport.canvasToViewportOffset;
  return [
    for (final (:line, :closed, :ink) in box.guides)
      (
        line: [for (final at in line) onScreen(at)],
        closed: closed,
        dashes: ink.dashes,
      ),
    for (final mark in box.marks)
      if (mark.aside != Offset.zero)
        (
          line: [onScreen(mark.at), onScreen(mark.at) + mark.aside],
          closed: false,
          dashes: RowBoxGuideInk.leader.dashes,
        ),
  ];
}

/// A box has four edges, and their middles are listed after its four
/// corners: top, right, bottom, left.
const int _edgeCount = 4;

/// Whether [edge] — top, right, bottom, left — drives the scale ACROSS: the
/// right and the left do, the top and the bottom drive the scale down.
bool _edgeIsAcross(int edge) => edge.isOdd;

CanvasPoint _from(CanvasPoint a, CanvasPoint b) =>
    CanvasPoint(x: b.x - a.x, y: b.y - a.y);

/// [vector] as so much of [across] and so much of [down] — null when the
/// two sides span no plane.
({double across, double down})? _alongSides(
  CanvasPoint vector,
  CanvasPoint across,
  CanvasPoint down,
) {
  final area = across.x * down.y - across.y * down.x;
  if (area == 0) {
    return null;
  }
  return (
    across: (vector.x * down.y - vector.y * down.x) / area,
    down: (across.x * vector.y - across.y * vector.x) / area,
  );
}

/// PEN-13: the box's pan never hands its drag to a late finger —
/// [extraTouchRejected] filters newcomers at the arena door, so the finger
/// that started the drag keeps driving it (committed drags survive palm
/// rests; the box's Listener handles the sub-slop abort separately).
///
/// 🗣️F-194 (유저 2026-09-27, Android): 「카메라 레이어 조작하려고 스타일러스
/// 펜으로 캔버스에서 실루엣 꼭짓점같은거 이동하려니 조작안됨」. H24: the
/// canvas under this takes the arena on the FIRST movement, and a stock pan
/// waits for its slop — 2px for a mouse, so the mouse won, and 36px for a
/// pen or a finger, so they never did. It takes the arena on the first
/// movement too, deeper, so it is asked first ([OwningPanGestureRecognizer]).
///
/// ⚠️Nothing is lost by the win: the canvas's flip and pan read raw
/// pointers, which no arena takes away.
class _BoxPanGestureRecognizer extends OwningPanGestureRecognizer {
  _BoxPanGestureRecognizer({super.debugOwner});

  bool Function(PointerDownEvent event)? extraTouchRejected;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (event is PointerDownEvent &&
        (extraTouchRejected?.call(event) ?? false)) {
      return false;
    }
    return super.isPointerAllowed(event);
  }
}

class _RowBoxPainter extends CustomPainter with RepaintOnProps {
  _RowBoxPainter({
    required this.chrome,
    required this.crosses,
    required this.outline,
    required this.tangents,
    required this.guides,
    required this.marks,
    required this.color,
    required this.underHand,
  }) : super(repaint: underHand);

  final SelectionTransformChrome chrome;
  final List<Offset> crosses;
  final List<Offset> outline;
  final List<BoxTangentChrome> tangents;
  final List<BoxGuideChrome> guides;
  final List<_ScreenMark> marks;
  final Color color;

  /// The handle or the knob the hand is on ([MarkUnderHand]).
  final ValueListenable<BoxPressHit?> underHand;

  /// The shape's line, then the paths' tangents, under the box's own chrome,
  /// the marks over it and the crosses over all — a press takes them the
  /// other way round ([boxPressAt]).
  @override
  void paint(Canvas canvas, Size size) {
    final hand = underHand.value;
    paintBoxChrome(
      canvas,
      (box: outline, handles: const [], anchor: null),
      color: color,
    );
    paintBoxTangents(
      canvas,
      tangents,
      color: color,
      underHand: hand?.press == BoxPress.tangent ? hand!.handle : null,
    );
    paintBoxChrome(
      canvas,
      chrome,
      color: color,
      underHand: hand?.press == BoxPress.handle ? hand!.handle : null,
    );
    paintBoxGuides(canvas, guides, color: color);
    for (final (index, mark) in marks.indexed.toList().reversed) {
      paintHandleMark(
        canvas,
        mark.at,
        shape: mark.shape,
        underHand: hand?.press == BoxPress.mark && hand!.handle == index,
        fill: mark.colour ?? Colors.white,
        ink: color,
        share: mark.share,
      );
    }
    for (final cross in crosses) {
      paintBoxChrome(
        canvas,
        (box: const [], handles: const [], anchor: cross),
        color: color,
      );
    }
  }

  @override
  Object get props => (
    color,
    ByList(crosses),
    ByList(chrome.box),
    ByList(chrome.handles),
    ByList(outline),
    ByList(tangents),
    ByList([
      for (final (:line, :closed, :dashes) in guides)
        (ByList(line), closed, dashes),
    ]),
    ByList(marks),
    ByIdentity(underHand),
  );
}
