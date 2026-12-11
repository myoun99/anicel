/// THE FRAME SCRUB — a press or a drag on a frame-axis strip picking the
/// frame under it, the clamp, the auto-pan at the edge and the tracking that
/// ends with the scrub.
library;

import 'package:flutter/widgets.dart';

import '../canvas/canvas_press.dart' show canvasPressButtons, canvasPressPans;
import '../input/eager_pan_gesture_recognizer.dart';
import '../input/recognizer_box.dart';
import '../input/value_control_pointers.dart' show valueControlOwnsPointer;
import '../sliced_value_listenable_builder.dart' show SliceOfValueListenable;
import 'axis_turn.dart' show partAlong;
import 'held_hover.dart';
import 'timeline_edge_auto_pan.dart';
import 'timeline_frame_coordinate_policy.dart';
import 'timeline_frame_hover.dart' show TimelineFrameHover;

/// Where a scrub's frames go ([TimelineFrameScrub]): each move's to
/// [scrubbed] — the cursor alone — and the one commit to [ended] as the
/// pointer lets go; where a host has no [scrubbed], each move's to
/// [selected]. A grid hands its hooks' (`TimelineGridHooks.scrubSinks`), in
/// its cut's frames; the conte's ruler its panel's, in the track's.
///
/// [pressed] hears the press that starts a scrub, before its frame: every
/// host hands it the selections' one door (유저 2026-12-01, card
/// scrub-lets-the-frame-selection-go: 「tvp에서 확인하니 스크럽하면 풀리는
/// 동작인데, 우리도 그렇게 통일」 — at the press, playing or not).
typedef FrameScrubSinks = ({
  ValueChanged<int>? selected,
  ValueChanged<int>? scrubbed,
  VoidCallback? ended,
  VoidCallback? pressed,
});

/// Whether a press on a ruler strip is the strip's to scrub by — ONE answer
/// for the ruler across, the X-sheet's rail down and the conte panel's
/// ruler.
///
/// Not a press that pans (R26 #34: a press that pans is the pan's), and not
/// one a control standing on the strip has taken — a marker, which holds
/// the strong claim by the time the strip hears the press. 🗣️I-169-Q1 (유저
/// 2026-11-13): 「룰러 한 칸에서 위쪽절반은 마크위젯, 아래는 기존처럼
/// 룰러위젯으로 대응하도록」.
bool rulerPressScrubs(PointerDownEvent event) =>
    !canvasPressPans(canvasPressButtons(event)) &&
    !valueControlOwnsPointer(event.pointer);

/// The scrub on a strip whose frames run along [axis].
///
/// 🚨ONE object for both grids. The timeline's ruler runs the frame axis
/// ACROSS the top and the X-sheet's rail runs it DOWN the side, and each
/// carried its own copy of all six members — the same six sentences, once
/// with `.dx` and `viewport.size.width` and once with `.dy` and
/// `viewport.size.height` (the audit's clone scan, round 8). The axis is a
/// VALUE here, the way Flutter's own `Axis` serves Flex and ListView, so
/// there is one body and no side can lag the other.
///
/// 🚨AND FOR THE CONTE'S RULER, the third (board
/// the-conte-ruler-scrubs-through-the-one-area, 11-18): it called the same
/// policy functions and assembled the press, the drag and the release of
/// its own — and so it panned on a press near its edge, which the grids
/// stopped doing (R10 R6, [pressAt]), and counted its frames from an
/// offset other than the one its ruler is painted at.
///
/// Everything a scrub needs from its host arrives as a getter, because the
/// metrics, the sinks and the rendered extent all change under it between
/// gestures; the controller and the viewport key are fixed for the host's
/// life and arrive as themselves.
class TimelineFrameScrub {
  TimelineFrameScrub({
    required this.axis,
    required this.viewportKey,
    required this.controller,
    required this.sinks,
    required this.frameCellExtent,
    required this.renderedFrameCount,
    required this.scrolledFrameOffset,
    required this.runway,
    required Listenable hoverMoves,
  }) : frameHover = HeldHover<TimelineFrameHover>(moves: hoverMoves);

  /// The axis the FRAMES run along: horizontal on the timeline's ruler,
  /// vertical on the X-sheet's rail.
  final Axis axis;

  /// The strip's scroll VIEWPORT — the box a global position is read in.
  final GlobalKey viewportKey;

  /// The frame axis's scroll controller, the one an edge pan moves.
  final ScrollController controller;

  final FrameScrubSinks Function() sinks;
  final double Function() frameCellExtent;

  /// The BUILT extent the clamp answers against (UI-R12 #16).
  final int Function() renderedFrameCount;

  /// The effective frame-axis offset the last layout resolved.
  final double Function() scrolledFrameOffset;

  /// The axis's own runway — its [TimelineFrameAxisFollower.hold] and
  /// [TimelineFrameAxisFollower.letGo]: a drag holds the axis by this
  /// strip, and pushed past the end it grows a runway ahead; let go, it has
  /// carried the axis as far as it goes, and a runway it grew past the end
  /// shrinks as a settled scroll's does.
  ///
  /// None on a strip whose end does not grow — the export list's blocks
  /// (F-688): its edge pan holds to its extent ([edgeAutoPanWithin]), where
  /// an overshoot would only spring back.
  final ({VoidCallback hold, VoidCallback letGo})? runway;

  /// A scrub's per-gesture frame dedupe — see [FrameScrubDedupe] for why a
  /// scrub cannot report the same frame twice.
  final FrameScrubDedupe _scrubbedFrame = FrameScrubDedupe();

  /// WHERE ON THE FRAMES THE POINTER HOVERS — over this strip or over the
  /// frame area under it: the grid's one hover (I-211-Q1), written here and
  /// by the frame area's region (`HeldHoverRegion`), a press holding it
  /// where it stood (I-209, [HeldHover]). It hears the grid's moves itself
  /// — the scrolls and the zoom that move the frames under a still pointer
  /// — once for the strip and the area alike.
  final HeldHover<TimelineFrameHover> frameHover;

  /// The frame [frameHover] stands on — where the strip writes its second
  /// and number as it writes the playhead's
  /// (`TimelineRulerPlayheadWritingPainter.hover`); null with none there.
  /// Heard only as the frame changes: a row crossed in the same frame
  /// moves nothing of the strip.
  ///
  /// 🗣️I-209 (유저 2026-12-09): 「룰러에 호버하면 호버한곳 초/코마
  /// 보여주고싶음 … 그러고 룰러 클릭시작해서 드래그할때는 같이 안따라옴.
  /// 마지막 클릭했던 자리에 이 호버 텍스트표시가 남아있음. 이 카드는 클튜를
  /// 참고하고 생각한것임」 — a press holds it where it stood, the drag leaves
  /// it there, and the pointer let go moves it again from its next hover. A
  /// pointer that does not hover (a finger) never writes one: the press holds
  /// what was there, and there was nothing.
  late final SliceOfValueListenable<TimelineFrameHover?, int?> hover =
      SliceOfValueListenable(frameHover.at, (at) => at?.frame);

  /// A pointer hovering at [globalPosition], over the strip: a frame, on
  /// no row.
  void hoverAt(Offset globalPosition) =>
      frameHover.hoverAt(_standingAt, globalPosition);

  /// What stands under a pointer at [globalPosition] on the strip, asked
  /// when asked ([HoverStanding]) — so a drag begun on the frame area
  /// follows along the ruler too (F-701).
  TimelineFrameHover? Function() _standingAt(Offset globalPosition) => () {
    final viewport = _viewport();
    final frame = viewport == null ? null : _frameAt(viewport, globalPosition);
    return frame == null ? null : (frame: frame, row: null);
  };

  /// The hovering pointer left the strip.
  void hoverLeft() => frameHover.left();

  void dispose() {
    hover.dispose();
    frameHover.dispose();
  }

  /// The frame [alongLocal] stands on, clamped to the frames built.
  ///
  /// The endless runway IS the selectable tail now (UI-R10 #23 retired
  /// the fixed safety frames): clamp against the BUILT extent.
  /// ↩️Clamped a second time by a press, to the same count.
  int? _frameIndexAt(double alongLocal) => frameIndexFromLocalX(
    localX: alongLocal,
    horizontalScrollOffset: scrolledFrameOffset(),
    frameCellWidth: frameCellExtent(),
    visibleFrameCount: renderedFrameCount(),
  );

  /// The frame under [globalPosition] on the strip — what a press stands
  /// on and what a hover writes (I-209), one answer for both.
  int? _frameAt(RenderBox viewport, Offset globalPosition) =>
      _frameIndexAt(_alongLocal(viewport, globalPosition));

  /// The scrub gesture's release (raw pointer up/cancel — fires for taps
  /// AND drags, wherever the pointer ends up). Tracking is NOT reset here
  /// so a strip's trailing onTap stays deduplicated.
  void endScrub() {
    frameHover.letGo();
    runway?.letGo();
    sinks().ended?.call();
  }

  void resetTracking() => _scrubbedFrame.reset();

  /// The press that starts a scrub: the host hears it ([FrameScrubSinks]
  /// `pressed`), and the frame under it is stood on ([pressAt]).
  void pressDown(Offset globalPosition) {
    frameHover.pressed();
    resetTracking();
    sinks().pressed?.call();
    pressAt(globalPosition);
  }

  /// A PRESS on the strip: the frame under the pointer, and nothing else.
  ///
  /// 🚨LANDING NEAR AN END OF THE STRIP IS NOT A PUSH TOWARD IT. R10 R6
  /// found this the expensive way — the rail runs this from `onPointerDown`
  /// as well as from drag updates, so a plain tap inside the edge band
  /// scrolled the sheet under the finger before the frame was even
  /// resolved. The band is a fraction of the viewport, so the shorter the
  /// rail the larger the share of it that was untappable.
  ///
  /// ⚠️The horizontal ruler used to pan on its press too, and only its
  /// width hid it: same code, same law, both strips (round 8's unification
  /// of the two scrubs).
  void pressAt(Offset globalPosition) {
    final viewport = _viewport();
    if (viewport == null) {
      return;
    }
    _selectFrameAt(viewport, globalPosition);
  }

  /// A DRAG across the strip: the frame under the pointer, and the edge pan
  /// that reaches for the frames past the viewport.
  void dragTo(DragUpdateDetails update) {
    final viewport = _viewport();
    if (viewport == null) {
      return;
    }
    _autoPanEdge(viewport, update);
    _selectFrameAt(viewport, update.globalPosition);
  }

  /// Whether a drag pressed at [down] and now at [now] (global positions)
  /// has taken its FIRST STEP: it stands over another frame than the one it
  /// pressed — when a scrub's playhead would move.
  bool steppedBetween(Offset down, Offset now) {
    final viewport = _viewport();
    if (viewport == null) {
      return false;
    }
    return _frameIndexAt(_alongLocal(viewport, down)) !=
        _frameIndexAt(_alongLocal(viewport, now));
  }

  RenderBox? _viewport() {
    final renderObject = viewportKey.currentContext?.findRenderObject();
    return renderObject is RenderBox ? renderObject : null;
  }

  /// The pointer's position ALONG the strip, in the viewport's own frame.
  double _alongLocal(RenderBox viewport, Offset globalPosition) {
    return partAlong(axis, viewport.globalToLocal(globalPosition));
  }

  void _selectFrameAt(RenderBox viewport, Offset globalPosition) {
    final frame = _scrubbedFrame.next(_frameAt(viewport, globalPosition));
    if (frame == null) {
      return;
    }
    final host = sinks();
    (host.scrubbed ?? host.selected)?.call(frame);
  }

  /// Edge auto-pan (UI-R10 #24, the pro-standard ruler drag): a scrub
  /// pointer past the viewport edge scrolls the frame axis under it. Toward
  /// the end it deliberately OVERSHOOTS the built extent (UI-R12 #16): the
  /// strip drag is THE way past the last built cell — the growth listener
  /// materializes the frames the overshot view needs, while the scrollbar
  /// and scroll physics stay clamped at the built cells. With the endless
  /// growth feeding cells ahead, the strip drag alone reaches ANY frame.
  ///
  /// A strip that grows none ([runway] null) pans within its extent: the
  /// drag holds the axis only where a runway is what the overshoot reaches.
  void _autoPanEdge(RenderBox viewport, DragUpdateDetails update) {
    final grows = runway;
    grows?.hold();
    if (!viewport.hasSize) {
      return;
    }
    final reach = edgeAutoPanReach(update, viewport, axis);
    if (grows == null) {
      edgeAutoPanWithin(controller, reach);
    } else {
      edgeAutoPanOvershoot(controller, reach);
    }
  }
}

/// Where a press on a frame strip scrubs [scrub] — the timeline's ruler
/// across and the X-sheet's rail down, ONE body turned by the scrub's axis.
///
/// The pointer layer scrubs on the press itself, so the playhead comes to
/// the finger at once, taps included, and ends the scrub on the raw up or
/// cancel wherever the pointer ends up; the drag along the strip only feeds
/// the moves. R26 #34: a press that pans is the pan's, not a scrub — and a
/// marker's is the marker's (I-169, [rulerPressScrubs]).
///
/// 🚨★THE DRAG BEGINS AT ITS FIRST STEP — the frame cells' law (F-238,
/// [EagerPanGestureRecognizer.firstStepAt]): the moment the pointer stands
/// over another frame than the one it pressed, whatever the device.
/// 🗣️a-ruler-scrub-waits-out-the-drag-slop (유저 2026-12-02): 「룰러
/// 스크럽할때, 첫 클릭후 일부px이동해야 스크럽 이동하도록 되있는거같은데 …
/// 스크럽은 바로 이동해야 의미있는건데. 작은줌에서 특히심해」 — ↩️a stock
/// one-axis drag held a pen and a finger for 18px, several frames at a
/// small zoom.
/// ⛔Not the owning grip's first MOVEMENT ([OwningAxisGrip]): the ruler's
/// double click rides the arena ([TimelineDoubleTapGate], the cells' one
/// gate), and a drag that takes the arena on a tremor inside the cell takes
/// the first click with it. 🧪Measured 2026-12-02: the owning grip closed
/// the first-move table and opened no marker window on a pen's double click
/// with a 0.5px tremor, nor on a mouse's.
///
/// ↩️Each grid carried this body of its own, once with horizontal drags and
/// once with vertical ones; the clone scan saw the pair when the ruler left
/// the grid's build (card an-eye-toggle-holds-the-ui-thread, 11-18).
class TimelineFrameScrubArea extends StatelessWidget {
  const TimelineFrameScrubArea({
    super.key,
    required this.scrub,
    required this.child,
  });

  final TimelineFrameScrub scrub;
  final Widget child;

  @override
  Widget build(BuildContext context) => _ScrubDrag(
    firstStepAt: (down, now) {
      final box = context.findRenderObject()! as RenderBox;
      return scrub.steppedBetween(
        box.localToGlobal(down),
        box.localToGlobal(now),
      );
    },
    onStart: (details) => scrub.pressAt(details.globalPosition),
    onUpdate: scrub.dragTo,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (!rulerPressScrubs(event)) {
          return;
        }
        scrub.pressDown(event.position);
      },
      onPointerUp: (_) => scrub.endScrub(),
      onPointerCancel: (_) => scrub.endScrub(),
      // I-209: the frame a hovering pointer stands on. ⛔Not opaque: a
      // marker's own hover text (I-169) is heard beside it.
      child: MouseRegion(
        opaque: false,
        hitTestBehavior: HitTestBehavior.translucent,
        onEnter: (event) => scrub.hoverAt(event.position),
        onHover: (event) => scrub.hoverAt(event.position),
        onExit: (_) => scrub.hoverLeft(),
        child: child,
      ),
    ),
  );
}

/// The scrub's drag: the frame cells' eager pan
/// ([EagerPanGestureRecognizer]), begun at its [firstStepAt] — whatever the
/// device, a finger as a pen.
///
/// Started where the drag was TAKEN (a pan's own [DragStartBehavior.start]):
/// the event that takes it stands the playhead there and pulls at no edge,
/// as a press does ([TimelineFrameScrub.pressAt]); the moves after it pull
/// ([TimelineFrameScrub.dragTo]). The raw up ends the scrub, wherever the
/// pointer ends up ([TimelineFrameScrub.endScrub]), so the drag's own end is
/// nothing's.
///
/// ⛔Not `TimelineEditPan`, the cells' box: that one starts where it was
/// PRESSED and asks the one-finger mode which devices edit, and the ruler is
/// no edit — what the scrub shares with the cells is the recogniser and the
/// first step.
class _ScrubDrag extends RecognizerBox<EagerPanGestureRecognizer> {
  const _ScrubDrag({
    required this.firstStepAt,
    required this.onStart,
    required this.onUpdate,
    super.child,
  });

  /// [EagerPanGestureRecognizer.firstStepAt].
  final bool Function(Offset down, Offset now) firstStepAt;
  final GestureDragStartCallback onStart;
  final GestureDragUpdateCallback onUpdate;

  @override
  HitTestBehavior get behavior => HitTestBehavior.translucent;

  @override
  EagerPanGestureRecognizer makeRecognizer() =>
      EagerPanGestureRecognizer(debugOwner: this);

  @override
  void configure(EagerPanGestureRecognizer recognizer) {
    recognizer
      ..firstStepAt = firstStepAt
      ..onStart = onStart
      ..onUpdate = onUpdate;
  }
}
