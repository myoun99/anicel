import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../core/once_a_microtask.dart';
import '../../core/one_way.dart';
import '../../core/wrap_degrees.dart';
import '../../models/canvas_viewport.dart';
import '../../models/app_input_settings.dart';
import '../input/control_press_claim.dart';
import '../input/value_control_pointers.dart';
import '../input/wheel_law.dart';
import '../../models/viewport_point.dart';
import 'canvas_press.dart';
import 'canvas_touch_contacts.dart';
import 'canvas_zoom_scale.dart';
import 'decided_gesture_mark.dart';
import '../shortcuts/editor_action_registry.dart' show sheetMoveActionId;
import '../shortcuts/sheet_arrow.dart';
import 'flip_hud_controller.dart';

/// Viewport pan/zoom input for the canvas panel, independent of what the
/// viewport currently shows (interactive canvas, blank paper, playback).
/// Living at the panel level is what keeps navigation working on timeline
/// positions without an editable frame.
///
/// - A press [canvasPressPans] calls a pan drags the view: the primary
///   button while the 「이동」 key is held (I-15 — Space by default), or a
///   button mapped to the pan (PEN-7a) — one pan, held from a key or a
///   button.
/// - Scroll wheel zooms around the cursor — no modifier key by design.
/// - Trackpad pinch/pan gestures zoom around the focal point and pan
///   (mouse-less desktops; the same events arrive from some touchpads).
/// - Two touch fingers pinch-zoom around the focal point and pan
///   (tablet/touch-screen navigation). One finger stays reserved for
///   drawing — the interactive canvas cancels its stroke when the second
///   finger lands, so a quick pinch never leaves marks.
///
/// While a brush stroke is in progress ([strokeActive]) new pans and wheel
/// zooms are ignored so a stray wheel tick cannot re-anchor the stroke
/// mid-draw. Beside a FINGER's stroke two-finger navigation deliberately
/// bypasses that gate: the second finger IS the cancel-and-navigate signal.
/// Beside a pen's or a mouse's it is no such signal — that stroke goes on —
/// so the glass waits for it as the wheel does
/// ([_CanvasViewportGestureLayerState._glassIsTheHands]).
class CanvasViewportGestureLayer extends StatefulWidget {
  /// One flip step per this many pixels along the locked axis — and, since
  /// H30, the distance a one-finger group must travel before it is DECIDED.
  ///
  /// Public because a test that drives a real flip has to reach it, and a
  /// literal in the test would go stale the moment this moves.
  static const double flipStepExtent = 48;

  const CanvasViewportGestureLayer({
    super.key,
    required this.viewport,
    required this.onViewportChanged,
    this.strokeActive = _never,
    this.touchLocked = _never,
    this.rotationEnabled = true,
    this.turnAnchor,
    this.hold,
    this.oneFingerAction,
    this.primaryPressPans = false,
    this.onInvokeAction,
    this.onBrushSizeDragStart,
    this.onBrushSizeDragUpdate,
    this.onBrushSizeDragEnd,
    this.flipHud,
    required this.child,
  });

  final CanvasViewport viewport;
  final ValueChanged<CanvasViewport> onViewportChanged;

  /// PEN-7b: the FLIP slot dispatches registry actions (drawing/frame
  /// steps, layer up/down) through the shell's one action funnel — the
  /// same ids the arrow keys fire.
  final void Function(String actionId)? onInvokeAction;

  /// PEN-7b: the BRUSH-SIZE slot (vertical drag; [snap] while the
  /// modifier finger is down). The host owns the actual size math — the
  /// layer only reports the cumulative upward delta.
  final VoidCallback? onBrushSizeDragStart;
  final void Function(double upwardDelta, {required bool snap})?
  onBrushSizeDragUpdate;
  final VoidCallback? onBrushSizeDragEnd;

  /// The flip HUD's state, if the host shows one. This layer only REPORTS
  /// to it — when the axis locked, that a step has landed, when the
  /// gesture ended. Where the step landed is the session's answer, which
  /// the HUD reads for itself; deciding it here would make the HUD a
  /// second movement rule.
  final FlipHudController? flipHud;

  /// Whether the user is drawing right now; blocks new viewport gestures.
  ///
  /// 🚨ASKED WHEN AN EVENT ARRIVES, not handed in at build (2026-09-26).
  /// Nothing this layer draws depends on it — only whether a wheel notch or
  /// a new pan is taken — yet as a `bool` it had to be rebuilt into place:
  /// the canvas panel rebuilt itself whole on every pen-down and pen-up
  /// just to pass it, the gesture layer and the artwork under it with it
  /// (debug census, FU cut 301: the panel shell, the floating controls,
  /// the stage and the HUD re-built and three layout builders laid out
  /// again, at the moment the stroke needs the thread most).
  final bool Function() strokeActive;

  /// Whether a transform handle is being dragged: touch is inert, so a
  /// palm landing mid-transform neither pans nor pinches. Asked when an
  /// event arrives, for [strokeActive]'s reason.
  ///
  /// Separate from [strokeActive] because touch deliberately bypasses that
  /// one beside a finger's stroke — the second finger IS its
  /// cancel-and-navigate signal. A finger's transform is the exception, and
  /// an exception needs its own name or the next reader will delete it as a
  /// duplicate.
  final bool Function() touchLocked;

  static bool _never() => false;

  /// False disables the two-finger/trackpad ROTATION gestures (P8) while
  /// pan/zoom keep working — for hosts whose content cannot rotate (the
  /// timesheet).
  final bool rotationEnabled;

  /// Where the view turns about under the 「회전」 key (I-88) — the panel's
  /// middle, the anchor its own turn buttons use — asked as a turn begins.
  /// Null turns about this layer's middle: a layer pumped on its own.
  final ViewportPoint Function()? turnAnchor;

  /// How the owner holds a view it is sent — at its paper's end (F-201),
  /// under its lock on zooming in (I-27) — so the view a gesture goes on
  /// from is the one on screen. Null holds none: a layer pumped on its own.
  ///
  /// 🚨Asked BEFORE a view is remembered (F-383, 2026-10-17). The layer
  /// remembered the view it SENT, and a view held still at the paper's end
  /// came back the same each time, so nothing told it the view had stopped:
  /// the next drag began from where the hand had gone, and a drag back
  /// walked all that way back before anything moved.
  final CanvasViewport Function(CanvasViewport view)? hold;

  /// What ONE finger does here when this host answers the slot itself —
  /// null follows the user's slot ([AppInput.touchDragActionFor]). Two and
  /// three fingers keep the user's slots.
  ///
  /// 🗣️I-14 (유저 2026-09-11): 「뷰어패널은 기본적으로 드로잉모드
  /// 존재안하니 한손가락 핑거시 팬」 — the media viewer passes navigate.
  final CanvasTouchDragAction? oneFingerAction;

  /// Whether a plain PRIMARY press pans here, as the 「이동」 key's press
  /// does — for a canvas whose content takes no strokes. A press that a
  /// control under the pointer has already taken stays that control's (the
  /// press law, [controlOwnsTap]). False leaves the primary to the tools.
  ///
  /// 🗣️F-80 ① (09-15): a sheet with drawing off is a canvas panel with no
  /// drawing mode, and the viewer's answer for that is already law (I-14,
  /// the one-finger pan above) — so a sheet with drawing off pans on a click
  /// as well as on one finger.
  final bool primaryPressPans;

  final Widget child;

  @override
  State<CanvasViewportGestureLayer> createState() =>
      _CanvasViewportGestureLayerState();
}

class _CanvasViewportGestureLayerState
    extends State<CanvasViewportGestureLayer> {
  /// Two-finger/trackpad rotation engages only past this angle (P8): a
  /// plain pinch-zoom must not wobble the canvas.
  static const double rotationDeadzoneDegrees = 5;

  /// A resulting view angle inside this window snaps back to 0° — easy
  /// return to straight.
  static const double rotationZeroSnapDegrees = 5;

  int? _panPointer;
  Offset? _panStartLocalPosition;
  CanvasViewport? _panStartViewport;

  /// The press turning the view under the 「회전」 key (I-88): its pointer,
  /// the anchor it turns about, its angle about that anchor when it went
  /// down, and the view it turns from.
  int? _turnPointer;
  ViewportPoint? _turnAnchor;
  double? _turnStartAngle;
  CanvasViewport? _turnStartViewport;
  CanvasViewport? _panZoomStartViewport;

  /// Non-null once the trackpad rotation crossed the deadzone: the fixed
  /// compensation (±deadzone, the crossing side) subtracted from the raw
  /// delta so the engagement is seamless AND stays continuous when the
  /// gesture later swings back through zero.
  double? _panZoomRotationCompensation;

  /// Live touch contacts (pointer id → local position). The first two form
  /// the two-finger navigation gesture.
  final Map<int, Offset> _touchPositions = <int, Offset>{};

  /// The pens and mice down on this canvas.
  final Set<int> _handsDown = <int>{};

  /// Whether what the hand holds has the glass: fingers on it neither move
  /// the view nor flip a frame. A drag that says so itself
  /// ([CanvasViewportGestureLayer.touchLocked]), or the stroke of a pen or a
  /// mouse — which a finger beside it does not take back (`brush_edit_press`:
  /// 「a pen stroke keeps drawing」), so the view would slide out from under
  /// it (I-114 ④: a stroke under way holds the view, from the wheel and from
  /// a pinch alike).
  bool get _glassIsTheHands =>
      widget.touchLocked() ||
      (_handsDown.isNotEmpty && widget.strokeActive());

  /// Snaps a candidate view angle to 0° when it lands near straight.
  static double _snappedRotation(double degrees) {
    final normalized = wrapDegrees(degrees);
    if (normalized.abs() <= rotationZeroSnapDegrees) {
      return degrees - normalized;
    }
    return degrees;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      key: const ValueKey<String>('canvas-viewport-gesture-layer'),
      // Translucent: receive events over the whole viewport (the blank
      // canvas paints without hit-testable render objects) while the
      // interactive canvas below keeps receiving its drawing input.
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerLift,
      onPointerCancel: _handlePointerLift,
      onPointerSignal: _handlePointerSignal,
      onPointerPanZoomStart: _handlePanZoomStart,
      onPointerPanZoomUpdate: _handlePanZoomUpdate,
      onPointerPanZoomEnd: _handlePanZoomEnd,
      // 🚨★★★H24 — A DRAG THAT STARTS HERE IS THIS CANVAS'S, and no scroller
      // around the panel moves with it (유저 2026-09-15: 「스페이스바+클릭이나
      // 터치조작이나 뷰어패널 내부에 대한 조작이 다중패널의 스크롤바가
      // 활성되있을때 … 동시적용되버리니까 스크롤바 절대 적용안되게
      // 강한클레임으로 잡아줘. 캔버스 베이스패널은 전부 다 똑같이」). This
      // layer reads raw pointers and never enters the arena, so an ancestor
      // `Scrollable` won every drag that began on the canvas and scrolled
      // under it. 🧪Measured with the dock's kind of scroller around a sheet
      // panel: every device's drag scrolled it 144px, and two fingers did not
      // even reach the pinch (12 viewports without the scroller, 0 with it).
      //
      // The claim sits INSIDE this Listener, and that is load-bearing: it is
      // offered each down before this layer is, so it can tell a deeper
      // widget's own drag verb from the pointers this layer is about to make
      // into its gestures ([SurfaceDragClaim]).
      child: SurfaceDragClaim(
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(child: DecidedGestureMark(decided: _told)),
          ],
        ),
      ),
    );
  }

  /// Pointers this layer has made into ITS gestures, held under the strong
  /// claim until each one lifts.
  ///
  /// What the claim is for is the press BELOW: a claimed control on the
  /// canvas — the playback view's stop, a conte cell — does not fire when a
  /// pan or a pinch that ran across it lifts inside it
  /// ([ControlPressClaim]). Released per pointer on its OWN lift, never all
  /// at once: the finger still down after its partner lifts is still part
  /// of a gesture, not the start of a tap.
  final Set<int> _gesturePointers = <int>{};

  void _holdForTheGesture(int pointer) {
    if (_gesturePointers.add(pointer)) {
      claimPointerForValueControl(pointer);
    }
  }

  void _releaseFromTheGesture(int pointer) {
    if (_gesturePointers.remove(pointer)) {
      releasePointerForValueControl(pointer);
    }
  }

  /// [CanvasViewportGestureLayer.primaryPressPans]: a primary press that no
  /// control under the pointer has taken.
  bool _primaryPressPans(PointerDownEvent event) =>
      widget.primaryPressPans &&
      canvasPrimaryDown(event.buttons) &&
      !controlOwnsTap(event.pointer);

  void _handlePointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.touch) {
      // Where touch does NOT get to override a busy canvas. Two fingers
      // cancel a finger's stroke because a stroke can be redrawn; they may
      // not cancel a transform or a pen's stroke, so the finger has to stop
      // short of navigating too — otherwise the box would sit still while
      // the view slid out from under it.
      if (_glassIsTheHands) {
        return;
      }
      // A finger on a control whose drag is its own — a handle, a bar, a
      // field — works that control and never the view, as a pen's or a
      // mouse's press does ([_primaryPressPans]): the paper slid along under
      // a handle a finger dragged.
      if (valueControlOwnsPointer(event.pointer)) {
        return;
      }
      _touchPositions[event.pointer] = event.localPosition;
      // PEN-12 #4: ONE touch engine — the old draw MODE's legacy pinch
      // path retired; a draw-assigned one-finger slot simply makes the
      // engine stand down for that group (the brush view draws).
      _controlTouchDown(event);
      return;
    }

    _handsDown.add(event.pointer);
    // A palm that rested while the pen was in the air is the hand's from the
    // pen's down: what its rest decided ends here, and it decides no more.
    _resting?.cancel();
    if (_groupDecided && !_groupBegun) {
      _endGroup();
    }
    if (_panPointer != null || _turnPointer != null || widget.strokeActive()) {
      return;
    }
    if (canvasPressTurns(event.buttons)) {
      // The 「회전」 key's press is the view's from its down — and on a host
      // whose content does not turn, nobody's: the tools stood down for it.
      if (widget.rotationEnabled) {
        _beginTurn(event.pointer, event.localPosition);
      }
    } else if (canvasPressPans(event.buttons) || _primaryPressPans(event)) {
      // A pan press is this canvas's gesture from its down: the held key or
      // the mapped button said so before anything moved.
      _beginPan(event.pointer, event.localPosition);
    } else if (widget.primaryPressPans && canvasPrimaryDown(event.buttons)) {
      _heldByAControl = event.pointer;
    }
  }

  /// A primary press this canvas would have panned but a control took at
  /// its down — a cell's, until the press turns into a drag
  /// ([PressFire.upInsideOrPan]).
  int? _heldByAControl;

  void _beginPan(int pointer, Offset at) {
    _panPointer = pointer;
    _panStartLocalPosition = at;
    _panStartViewport = _liveViewport;
    _holdForTheGesture(pointer);
  }

  void _beginTurn(int pointer, Offset at) {
    final anchor = widget.turnAnchor?.call() ?? _middle;
    _turnPointer = pointer;
    _turnAnchor = anchor;
    _turnStartAngle = _angleAbout(anchor, at);
    _turnStartViewport = _liveViewport;
    _holdForTheGesture(pointer);
  }

  ViewportPoint get _middle {
    final size = (context.findRenderObject()! as RenderBox).size;
    return ViewportPoint(x: size.width / 2, y: size.height / 2);
  }

  static double _angleAbout(ViewportPoint anchor, Offset at) =>
      math.atan2(at.dy - anchor.y, at.dx - anchor.x) * 180 / math.pi;

  /// The view turned by the angle the press has swept about the anchor
  /// since it went down, landing as the twist's does ([_snappedRotation]).
  void _turnTo(Offset at) {
    final anchor = _turnAnchor;
    final startAngle = _turnStartAngle;
    final start = _turnStartViewport;
    if (anchor == null || startAngle == null || start == null) {
      return;
    }
    final swept = wrapDegrees(_angleAbout(anchor, at) - startAngle);
    _emit(
      start.rotatedAround(
        nextRotationDegrees: _snappedRotation(start.rotationDegrees + swept),
        anchor: anchor,
      ),
    );
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_touchPositions.containsKey(event.pointer)) {
      _touchPositions[event.pointer] = event.localPosition;
      _controlTouchMove(event);
      return;
    }

    // The cell let go of the press as it turned into a drag: it is this
    // canvas's pan from here — the view does not jump for the way it came
    // before, as a scroller's drag starts where it was taken. A move
    // reaches the control below before this layer, so the claim is already
    // gone on the move that made it a drag.
    if (event.pointer == _heldByAControl &&
        !controlOwnsTap(event.pointer)) {
      _heldByAControl = null;
      if (_panPointer == null && !widget.strokeActive()) {
        _beginPan(event.pointer, event.localPosition);
      }
    }
    if (event.pointer == _turnPointer) {
      _turnTo(event.localPosition);
      return;
    }
    if (event.pointer != _panPointer) {
      return;
    }
    final startPosition = _panStartLocalPosition;
    final startViewport = _panStartViewport;
    if (startPosition == null || startViewport == null) {
      return;
    }
    final delta = event.localPosition - startPosition;
    _emit(startViewport.translated(dx: delta.dx, dy: delta.dy));
  }

  /// UP and CANCEL say the same thing to this layer — **this pointer left**
  /// — so one handler answers both. Only [PointerEvent.pointer] is read.
  void _handlePointerLift(PointerEvent event) {
    // ⚠️Released here and not earlier: pointer-up reaches a claimed control
    // on the canvas BEFORE this ancestor, so the control has already seen
    // that this press was a gesture by the time the claim is let go.
    _releaseFromTheGesture(event.pointer);
    if (_touchPositions.remove(event.pointer) != null) {
      _controlTouchLift(event.pointer);
      return;
    }
    _handsDown.remove(event.pointer);
    if (event.pointer == _heldByAControl) {
      _heldByAControl = null;
    }
    if (event.pointer == _panPointer) {
      _clearPan();
    }
    if (event.pointer == _turnPointer) {
      _clearTurn();
    }
  }

  // --- PEN-7b: the CONTROL-mode touch engine ------------------------------
  //
  // Slot model: fingers landing BEFORE the lock form the BASE group;
  // its size picks the user-assigned drag action (flip/navigate/
  // brush size). Once the group is DECIDED (any finger crosses the slop, or
  // all have rested the time of the settings) later fingers become the +1
  // MODIFIER (never a re-classification — the Callipeg-confusion fix); the
  // modifier constrains the action (snap/lock/fine-step). Any BASE finger lifting ends the gesture; a modifier
  // lifting just releases the constraint. Speed never decides anything.
  // A decided group BEGINS with its move past the slop, rested or not.

  static const double _touchSlop = 18;

  /// One flip step per this many pixels along the locked axis.
  ///
  /// ⚠️Reads the WIDGET's constant rather than holding its own: a flip's
  /// step distance is also its LOCK distance (H30), and a test that has to
  /// reach that point needs to name the same number. Two spellings would
  /// let a moved lock slip past a test that still walked the old distance —
  /// 🧪which is exactly what happened when the lock moved and four HUD
  /// tests stopped reaching it.
  static const double flipStepExtent =
      CanvasViewportGestureLayer.flipStepExtent;

  final List<int> _groupPointers = <int>[];
  final Map<int, Offset> _groupDownPositions = <int, Offset>{};

  /// Whose gesture it is is settled: a finger landing now is its modifier.
  bool _groupDecided = false;

  /// The gesture does something: one of its fingers has gone as far as its
  /// action's first effect ([_lockDistanceFor]).
  bool _groupBegun = false;

  /// Runs out once the group's fingers have rested
  /// [AppInputSettings.fingersDecideAfter] with none laid beside them.
  Timer? _resting;

  /// What the fingers rested into and have not begun, as it is shown.
  final _told = ValueNotifier<DecidedGesture?>(null);

  CanvasTouchDragAction _groupAction = CanvasTouchDragAction.none;
  final Set<int> _modifierPointers = <int>{};

  // Flip state: axis locks to the dominant direction at group lock.
  bool? _flipAxisHorizontal;
  int _flipEmittedSteps = 0;

  // Navigate state (group-form anchors — reset when the modifier
  // engages/releases so constraints never jump the view).
  Offset? _navStartFocal;
  double? _navStartDistance;
  double? _navStartAngle;
  double? _navRotationCompensation;
  CanvasViewport? _navStartViewport;
  bool _navModifierActive = false;
  double? _navModifierLockRotation;

  // Brush-size state: where the drag measures from, taken where it was
  // recognised (`_updateBrushSize`). Until then the drag has not started.
  Offset? _brushSizeOrigin;

  /// PEN-14: the viewport as the engine last EMITTED it. Mid-gesture,
  /// `widget.viewport` lags the emissions by however long the parent
  /// takes to rebuild — re-anchoring off the stale prop (the modifier
  /// engage/release path) snapped the zoom back to the GESTURE-START
  /// scale ("추가 핑거를 올리면 줌이 50%로 초기화"). Cleared whenever the
  /// parent catches up or an external change lands (didUpdateWidget).
  CanvasViewport? _lastEmittedViewport;

  CanvasViewport get _liveViewport => _lastEmittedViewport ?? widget.viewport;

  @override
  void dispose() {
    // A panel torn down mid-flip must not leave the window on screen.
    if (_groupAction == CanvasTouchDragAction.flip) {
      widget.flipHud?.end();
    }
    _resting?.cancel();
    CanvasTouchContacts.noteEnded(this);
    // Nor its claims: a claim that outlives its gesture deafens whichever
    // later press is handed the same pointer id.
    for (final pointer in _gesturePointers) {
      releasePointerForValueControl(pointer);
    }
    _gesturePointers.clear();
    _told.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CanvasViewportGestureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // An exact catch-up (prop == our latest emission) keeps the cache; any
    // OTHER prop change is external and wins.
    if (widget.viewport != oldWidget.viewport &&
        widget.viewport != _lastEmittedViewport) {
      _lastEmittedViewport = null;
    }
  }

  void _controlTouchDown(PointerDownEvent event) {
    // PEN-8 #3: before the LOCK, every new finger JOINS the group — a
    // slightly staggered pinch (fingers landing 100–300ms apart, or
    // close together) must still become the two-finger gesture. The
    // fixed simultaneity window silently dropped the late finger, which
    // read as "two-finger gestures randomly don't take". Only once the
    // group is decided does a late finger become the MODIFIER (the
    // lock-then-modify rule — still never a re-classification).
    if (!_groupDecided && _groupPointers.length < 3) {
      _groupPointers.add(event.pointer);
      _groupDownPositions[event.pointer] = event.localPosition;
      _waitForRest();
      return;
    }
    if (_groupDecided &&
        // PEN-12 #4: a locked DRAW group takes no modifier at all — the
        // stroke is the brush view's; a late finger (palm, habit) must
        // change nothing.
        _groupAction != CanvasTouchDragAction.draw &&
        AppInput.settings.value.extraFingerModifier) {
      _modifierPointers.add(event.pointer);
      _holdForTheGesture(event.pointer);
      _engageModifier();
    }
  }

  void _controlTouchMove(PointerMoveEvent event) {
    if (!_groupPointers.contains(event.pointer)) {
      return;
    }
    // A palm that lay there first is the hand's too, from the stroke on:
    // its group ends here, and begins again only with a finger laid anew.
    if (_glassIsTheHands) {
      _endGroup();
      return;
    }
    if (!_groupBegun) {
      final down = _groupDownPositions[event.pointer];
      if (down == null) {
        return;
      }
      final moved = event.localPosition - down;
      // Past the slop the press is a GESTURE, whichever action the group
      // turns out to be — so a claimed control under it will not take its
      // lift as a tap. The flip still classifies at its own distance (H30);
      // this decides only that it is no longer a tap, with the slop every
      // other group already locks at, not a number of its own.
      if (moved.distance >= _touchSlop) {
        _holdForTheGesture(event.pointer);
      }
      if (moved.distance < _lockDistanceFor(_groupPointers.length)) {
        return;
      }
      if (!_groupDecided) {
        _decideGroup(_actionHere());
      }
      _beginGroup(firstMovedDelta: moved);
    }
    _scheduleGroupUpdate();
  }

  /// 🚨★★★F-11 (유저): 「터치 확대축소 **떨림** … 확대율이 튀어 **1프레임
  /// 확대됐다 돌아오는** 현상」.
  ///
  /// 🧪Measured, not guessed. A pinch's two fingers move in the SAME frame
  /// but arrive as SEPARATE events, and the update ran on each one — so
  /// between finger A's event and finger B's, the distance was computed
  /// from A's new position and B's OLD one. On a pure pan (distance
  /// constant) the emitted zoom read `1.05 → 1.00 → 1.05` inside one
  /// batch: a full step out and back, every frame, which is the shimmer.
  ///
  /// ⇒ One update per BATCH, off the freshest position of every finger.
  /// A microtask rather than a frame callback, because 「**반응성 최우선 —
  /// 느려지면 안 된다**」: the pointer queue drains synchronously, so this
  /// runs the instant the batch ends and still inside the same frame. A
  /// `scheduleFrameCallback` would have cost a frame of latency to fix a
  /// one-frame wobble.
  ///
  /// ⚠️It changes WHEN the update runs, never what it computes — the
  /// arithmetic below is untouched, and a batch carrying one finger's
  /// event behaves exactly as before.
  late final _groupUpdate = OnceAMicrotask(() {
    if (!mounted || !_groupBegun) {
      return;
    }
    _dispatchGroupUpdate();
  });

  void _scheduleGroupUpdate() => _groupUpdate.ask();

  /// How far a finger must travel before a group of [fingers] is DECIDED.
  ///
  /// 🚨★★★H30 (유저): 「지인이 아이패드로 작업중인데, 두손핑거로 캔버스
  /// 컨트롤하려다 **레이어이동, 즉 1핑거로 인식하는경우**가 종종 있는거같아.
  /// 아마 두손가락을 **동시에 착지안하고 따로따로 착지**하는게 버릇인거같은데」.
  ///
  /// ⛔A staggered LAND was already fine — PEN-8 #3 removed the simultaneity
  /// window, so a finger arriving 400ms later still joins. What was not fine
  /// is a finger arriving after the first one MOVED: the group locked the
  /// instant anything crossed the slop, and from then on late fingers could
  /// only be modifiers. A twitch of 20px had decided the gesture.
  ///
  /// ★THE LAW IS ONE SENTENCE AND EACH ACTION ANSWERS IT: lock when this
  /// gesture would first DO something. ⛔Not 「flip is special」 — flip is
  /// simply the only action whose first effect is not its first pixel. A
  /// navigate pans by that pixel, a brush-size drag resizes by it, and a
  /// draw inks it; for those the slop already IS the first effect, so they
  /// are unchanged.
  ///
  /// ⚠️Until the lock the group is 「분류 전」, not misclassified — a late
  /// finger JOINS (the `_controlTouchDown` branch above already allows it
  /// while unlocked). The lock-then-modify rule itself is untouched.
  double _lockDistanceFor(int fingers) {
    return _actionFor(fingers) == CanvasTouchDragAction.flip
        ? flipStepExtent
        : _touchSlop;
  }

  /// The slot a group of [fingers] answers to HERE — the user's, or this
  /// host's own for one finger ([CanvasViewportGestureLayer.oneFingerAction]).
  CanvasTouchDragAction _actionFor(int fingers) =>
      AppInput.touchDragActionFor(fingers, oneFinger: widget.oneFingerAction);

  void _waitForRest() {
    _resting?.cancel();
    final seconds = AppInput.settings.value.fingersDecideAfter;
    if (seconds <= 0) {
      return;
    }
    _resting = Timer(
      Duration(milliseconds: (seconds * 1000).round()),
      _decideAtRest,
    );
  }

  /// F-769: the fingers have rested, and are this gesture's from here.
  ///
  /// ⛔Nothing is decided where there is nothing to decide FOR: fingers that
  /// draw are the brush view's, and no stroke waits on a time; fingers the
  /// settings give no action would only shut the next one out.
  void _decideAtRest() {
    if (_handsDown.isNotEmpty || widget.touchLocked()) {
      return;
    }
    final action = _actionHere();
    switch (action) {
      case CanvasTouchDragAction.draw:
      case CanvasTouchDragAction.none:
        return;
      case CanvasTouchDragAction.flip:
        _decideGroup(action);
        _showFlip(FlipHudAxis.either);
      case CanvasTouchDragAction.navigate:
      case CanvasTouchDragAction.brushSize:
        _decideGroup(action);
        _told.value = (
          action: action,
          over: Offset(
            _groupCentroid(_groupDownPositions).dx,
            _groupDownPositions.values
                .map((down) => down.dy)
                .reduce(math.min),
          ),
        );
    }
  }

  void _decideGroup(CanvasTouchDragAction action) {
    _resting?.cancel();
    _groupDecided = true;
    _groupAction = action;
    CanvasTouchContacts.noteDecided(this);
  }

  /// What the fingers down here are the gesture of.
  CanvasTouchDragAction _actionHere() {
    // 🚨★★★H24 (유저 2026-08-25): 「터치 제스처가 패널을 통과」 — two fingers
    // on the glass, one of them over the timeline, and the canvas ran a
    // ONE-finger gesture: the timeline flipped frames while the user was
    // trying to pinch.
    //
    // ★THE LAW: a gesture you do not hold ALL of is not your gesture.
    // This layer counts the fingers IT received. When the app is holding
    // more than that, the rest are somewhere else — and what is happening
    // is not the N-finger gesture this count names. Standing down is the
    // only honest answer: reclassifying would be a guess about a finger
    // this layer cannot see.
    //
    // ⚠️It reads the APP-WIDE census, never [CanvasTouchContacts.count] —
    // that one counts fingers on INK and has its own job (a second finger
    // stands a running stroke down). Two questions, two counters, and the
    // note on `appWideCount` says why widening either is wrong.
    //
    // 🧪The card asked for the census to be MEASURED before trusting it,
    // because an over-count would kill canvas gestures outright. It cannot
    // over-count from the promoted-mouse path this file already documents:
    // `noteAppWide` filters to `PointerDeviceKind.touch`, and Windows
    // promotes a pinch to MOUSE hover/scroll. `panel_touch_is_whole_test`
    // drives that case and the leak paths (cancel, a panel disposed
    // mid-touch) through the real observer.
    return CanvasTouchContacts.appWideCount > _groupPointers.length
        ? CanvasTouchDragAction.none
        : _actionFor(_groupPointers.length);
  }

  void _showFlip(FlipHudAxis axis) => widget.flipHud?.begin(
    axis: axis,
    anchor: _groupCentroid(_groupDownPositions),
    frameStep: _flipFrameStep,
  );

  void _beginGroup({required Offset firstMovedDelta}) {
    _groupBegun = true;
    _told.value = null;
    // Every finger of a gesture that began is the gesture's — the one that
    // stood still through a pinch included — so none of them lifts as a tap.
    // ⛔Not from the deciding: a press held long on a cell is a press still.
    for (final pointer in _groupPointers) {
      _holdForTheGesture(pointer);
    }
    switch (_groupAction) {
      case CanvasTouchDragAction.flip:
        final horizontal = wentFurtherAlongFirst(
          firstMovedDelta.dx,
          firstMovedDelta.dy,
        );
        _flipAxisHorizontal = horizontal;
        _flipEmittedSteps = 0;
        // The HUD appears once the flip is DECIDED — here, or at the rest
        // before ([_decideAtRest]) — and not on touchdown: a tap or a plain
        // pan must never flash it.
        _showFlip(
          _flipsFrames(horizontal) ? FlipHudAxis.frame : FlipHudAxis.row,
        );
      // 🗣️F-260 (유저 10-02): 「시작되면 그때까지 입력된 이동 값이 한번에
      // 입력되서 화면이 갑자기 순간적으로 크게이동되는데 … 시작되기로 인식한
      // 순간 … 을 기점으로 시작하게하면 부드럽게 이동시작할거같은데」.
      // ↩️The view anchored at the DOWN positions, so the slop this lock had
      // waited out landed in one frame — the merged engine kept the old
      // draw-mode pinch's whole-travel reading (PEN-12b), nobody's ask.
      // ★A continuous action starts where it was RECOGNISED, as the twist
      // already did past its dead zone and as a scroller's drag does. Its
      // origin is taken at the end of THIS batch (`_updateNavigate`,
      // `_updateBrushSize`), off every finger's freshest position: read
      // here, a pinch's other finger is still a frame behind, and the zoom
      // measured against it would stay wrong for the whole gesture (F-11).
      // ⛔Not the flip: its lock IS its first step (H30), so it already
      // starts there.
      //
      // A modifier laid while the fingers rested took an origin where they
      // lay ([_engageModifier]); it is taken anew.
      case CanvasTouchDragAction.navigate:
        _navStartFocal = null;
      case CanvasTouchDragAction.brushSize:
      // The brush view owns a DRAW group's stroke; the engine stands by.
      case CanvasTouchDragAction.draw:
      case CanvasTouchDragAction.none:
        break;
    }
  }

  void _dispatchGroupUpdate() {
    switch (_groupAction) {
      case CanvasTouchDragAction.flip:
        _updateFlip();
      case CanvasTouchDragAction.navigate:
        _updateNavigate();
      case CanvasTouchDragAction.brushSize:
        _updateBrushSize();
      case CanvasTouchDragAction.draw:
      case CanvasTouchDragAction.none:
        break;
    }
  }

  Offset _groupCentroid(Map<int, Offset> positions) {
    var sum = Offset.zero;
    for (final pointer in _groupPointers) {
      sum += positions[pointer] ?? Offset.zero;
    }
    return sum / _groupPointers.length.toDouble();
  }

  /// Whether a gesture locked to this screen direction walks FRAMES — what
  /// the HUD draws.
  ///
  /// F-28: the frame axis is sideways on the timeline and downward on the
  /// X-sheet, and the flip follows the sheet the user is reading — 「타임라인
  /// 패널 x시트일 경우 … 세로가 프레임이동 가로가 레이어이동 되도록. 그게
  /// 직관적임」. The move a step makes is read through the sheet's turn
  /// (`_updateFlip`, F-241) — the same one a pressed arrow key is read
  /// through — and this answers only what the HUD draws.
  bool _flipsFrames(bool horizontal) =>
      widget.flipHud?.framesRunAlong(horizontal: horizontal) ?? horizontal;

  void _updateFlip() {
    final horizontal = _flipAxisHorizontal;
    if (horizontal == null) {
      return;
    }
    final downCentroid = _groupCentroid(_groupDownPositions);
    final nowCentroid = _groupCentroid(_touchPositions);
    final along = horizontal
        ? nowCentroid.dx - downCentroid.dx
        : nowCentroid.dy - downCentroid.dy;
    final steps = (along / flipStepExtent).truncate();
    if (_flipEmittedSteps == steps) {
      return;
    }
    while (_flipEmittedSteps != steps) {
      final forward = steps > _flipEmittedSteps;
      _flipEmittedSteps += forward ? 1 : -1;
      final fine = _flipModifierActive;
      // 🚨F-28 (유저 2026-08-31 실기: 「터치는 위아래 터치 조작이 여전히
      // 레이어이동, 심각한건 플립ui는 프레임이동의 ui 보여주고있음」): a
      // flip is an ARROW on the sheet, read the way a pressed arrow key is —
      // turned to the timeline's reading by the one turn (F-241,
      // `FlipHudController.timelineArrowFor`), then the same move a key
      // makes. ↩️It sent the arrow keys' direction ids and the shell turned
      // them; the keys are meanings now, and one turn answers both
      // entrances. The +1-finger modifier is the one-frame step along the
      // frames, as Shift is on the keys.
      final pressed = SheetArrow.along(
        horizontal: horizontal,
        forward: forward,
      );
      final read = widget.flipHud?.timelineArrowFor(pressed) ?? pressed;
      // F-261: which move walks that way is the registry's one answer
      // (`sheetMove`) — the keys read it too.
      widget.onInvokeAction?.call(sheetMoveActionId(read, fine: fine));
    }
    // The action has LANDED by now (the funnel is synchronous), so the
    // HUD reads where the session actually went rather than guessing.
    widget.flipHud?.refresh(frameStep: _flipFrameStep);
  }

  void _anchorNavigate() {
    final positions = {
      for (final pointer in _groupPointers)
        pointer: _touchPositions[pointer] ?? Offset.zero,
    };
    _navStartFocal = _groupCentroid(positions);
    if (_groupPointers.length >= 2) {
      final first = positions[_groupPointers[0]]!;
      final second = positions[_groupPointers[1]]!;
      _navStartDistance = (second - first).distance;
      _navStartAngle = _touchAngleDegrees(first, second);
    } else {
      _navStartDistance = null;
      _navStartAngle = null;
    }
    _navRotationCompensation = null;
    _navStartViewport = _liveViewport;
  }

  /// Whether the +1-finger modifier is engaged at all.
  bool get _flipModifierActive =>
      _modifierPointers.isNotEmpty &&
      AppInput.settings.value.extraFingerModifier;

  /// Whether the flip is stepping single FRAMES. Only the frame axis has a
  /// finer unit to drop to — the row walk is rows either way, so reporting
  /// the modifier there would make the HUD claim a mode change that did not
  /// happen.
  bool get _flipFrameStep {
    final horizontal = _flipAxisHorizontal;
    // F-28: "the frame mode" is a fact about the LOCKED AXIS meaning frames,
    // not about the finger having gone sideways. A flip that has taken no
    // way yet shows what it would step by along the frames.
    return _flipModifierActive &&
        (horizontal == null || _flipsFrames(horizontal));
  }

  void _engageModifier() {
    if (_groupAction == CanvasTouchDragAction.flip) {
      // Frame steps are the OTHER mode, not a finer version of this one —
      // the HUD re-rules itself so the eye sees the change first.
      widget.flipHud?.refresh(frameStep: _flipFrameStep);
    }
    if (_groupAction == CanvasTouchDragAction.navigate) {
      // Re-anchor so the constraint takes over from HERE, not from the
      // gesture start — the view never jumps when the finger lands.
      _navModifierActive = true;
      _navModifierLockRotation = _liveViewport.rotationDegrees;
      _anchorNavigate();
    }
  }

  void _releaseModifier() {
    if (_groupAction == CanvasTouchDragAction.flip) {
      widget.flipHud?.refresh(frameStep: _flipFrameStep);
    }
    if (_groupAction == CanvasTouchDragAction.navigate) {
      _navModifierActive = false;
      _navModifierLockRotation = null;
      _anchorNavigate();
    }
  }

  void _updateNavigate() {
    final startFocal = _navStartFocal;
    final startViewport = _navStartViewport;
    if (startFocal == null || startViewport == null) {
      // The batch that locked the group: the gesture starts here (F-260,
      // `_beginGroup`), and nothing has moved since.
      _anchorNavigate();
      return;
    }
    final settings = AppInput.settings.value;
    final modifier = _navModifierActive && settings.extraFingerModifier;
    final focal = _groupCentroid(_touchPositions);
    final focalAnchor = ViewportPoint(x: startFocal.dx, y: startFocal.dy);
    var next = startViewport;

    final startDistance = _navStartDistance;
    if (_groupPointers.length >= 2 && startDistance != null) {
      final first = _touchPositions[_groupPointers[0]];
      final second = _touchPositions[_groupPointers[1]];
      if (first != null && second != null) {
        final distance = (second - first).distance;
        if (startDistance > 0 && distance > 0) {
          next = _pinchZoomed(startViewport, distance, startDistance, modifier, settings, next, focalAnchor);
        }
        next = _twistRotated(settings, first, second, startViewport, modifier, next, focalAnchor);
      }
    }
    _emit(
      next.translated(
        dx: focal.dx - startFocal.dx,
        dy: focal.dy - startFocal.dy,
      ),
    );
  }

  CanvasViewport _twistRotated(AppInputSettings settings, Offset first, Offset second, CanvasViewport startViewport, bool modifier, CanvasViewport next, ViewportPoint focalAnchor) {
    final rotationOn =
        widget.rotationEnabled && settings.navigationRotationEnabled;
    final startAngle = rotationOn ? _navStartAngle : null;
    if (startAngle != null) {
      final rawDelta = wrapDegrees(
        _touchAngleDegrees(first, second) - startAngle,
      );
      if (_navRotationCompensation == null &&
          rawDelta.abs() >= rotationDeadzoneDegrees) {
        _navRotationCompensation = rawDelta.sign * rotationDeadzoneDegrees;
      }
      final compensation = _navRotationCompensation;
      if (compensation != null) {
        var nextRotation =
            startViewport.rotationDegrees + rawDelta - compensation;
        if (modifier) {
          final lockAngle = _navModifierLockRotation;
          if (settings.navigationModifierRotationLock &&
              lockAngle != null) {
            // Constrain: rotation LOCKED at the modifier-engage angle
            // (pure pan + snapped zoom).
            nextRotation = lockAngle;
          } else {
            // Constrain: rotation snaps to the degree grid.
            final snap = settings.rotationSnapDegrees;
            if (snap > 0) {
              nextRotation = (nextRotation / snap).round() * snap;
            }
          }
        } else {
          nextRotation = _snappedRotation(nextRotation);
        }
        next = next.rotatedAround(
          nextRotationDegrees: nextRotation,
          anchor: focalAnchor,
        );
      }
    }
    return next;
  }

  CanvasViewport _pinchZoomed(CanvasViewport startViewport, double distance, double startDistance, bool modifier, AppInputSettings settings, CanvasViewport next, ViewportPoint focalAnchor) {
    final scale = CanvasZoomScale.of(context);
    var nextZoom = startViewport.zoom * (distance / startDistance);
    if (modifier) {
      // Constrain: zoom snaps to the user's percent list — read in DISPLAY
      // percent, the unit the list is written in and the one the ± buttons
      // step through (`_zoomStep`). Snapped as the RENDER zoom it is here,
      // a constrained pinch landed on list × effective ratio: a 150% stop
      // read 225% on a 150% monitor (audit 2026-09-15). 🪦The conversion
      // stood here, typed out a second time beside `_zoomStep`'s; the list's
      // unit is [CanvasZoomScale.snappedToStops]' to know now.
      nextZoom = scale.snappedToStops(nextZoom, settings.zoomSnapPercents);
    }
    // Free or constrained, it LANDS — [CanvasZoomScale.zoomedTo] is the one
    // road a zoom verb takes (F-122 · I-27).
    return scale.zoomedTo(next, nextZoom: nextZoom, anchor: focalAnchor);
  }

  void _updateBrushSize() {
    final nowCentroid = _groupCentroid(_touchPositions);
    final origin = _brushSizeOrigin;
    if (origin == null) {
      // The batch that locked the group: the drag starts here (F-260,
      // `_beginGroup`).
      _brushSizeOrigin = nowCentroid;
      widget.onBrushSizeDragStart?.call();
      return;
    }
    // Vertical only (가로축은 의도적으로 비움): up = bigger.
    widget.onBrushSizeDragUpdate?.call(
      origin.dy - nowCentroid.dy,
      snap:
          _modifierPointers.isNotEmpty &&
          AppInput.settings.value.extraFingerModifier,
    );
  }

  void _controlTouchLift(int pointer) {
    if (_modifierPointers.remove(pointer)) {
      _releaseModifier();
      return;
    }
    if (!_groupPointers.contains(pointer)) {
      return;
    }
    // Any BASE finger lifting ends the gesture whole.
    _endGroup();
  }

  void _endGroup() {
    if (_brushSizeOrigin != null) {
      widget.onBrushSizeDragEnd?.call();
    }
    _resetControlEngine();
  }

  void _resetControlEngine() {
    if (_groupAction == CanvasTouchDragAction.flip) {
      widget.flipHud?.end();
    }
    _groupPointers.clear();
    _groupDownPositions.clear();
    _resting?.cancel();
    CanvasTouchContacts.noteEnded(this);
    _groupDecided = false;
    _groupBegun = false;
    _told.value = null;
    _groupAction = CanvasTouchDragAction.none;
    _modifierPointers.clear();
    _flipAxisHorizontal = null;
    _flipEmittedSteps = 0;
    _navStartFocal = null;
    _navStartDistance = null;
    _navStartAngle = null;
    _navRotationCompensation = null;
    _navStartViewport = null;
    _navModifierActive = false;
    _navModifierLockRotation = null;
    _brushSizeOrigin = null;
  }

  static double _touchAngleDegrees(Offset first, Offset second) {
    final vector = second - first;
    return math.atan2(vector.dy, vector.dx) * 180 / math.pi;
  }

  /// H23: REGISTERED, not handled — see [handleWheelExclusively]. A notch
  /// over a control that sits inside this layer used to move the control AND
  /// zoom the view, because a `Listener` does not consume a pointer signal.
  void _handlePointerSignal(PointerSignalEvent event) =>
      handleWheelExclusively(event, _zoomByWheel);

  void _zoomByWheel(PointerScrollEvent event) {
    if (event.scrollDelta.dy == 0 || widget.strokeActive()) {
      return;
    }
    final factor = event.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1;
    _emit(
      CanvasZoomScale.of(context).zoomedTo(
        _liveViewport,
        nextZoom: _liveViewport.zoom * factor,
        anchor: ViewportPoint(
          x: event.localPosition.dx,
          y: event.localPosition.dy,
        ),
      ),
    );
  }

  void _handlePanZoomStart(PointerPanZoomStartEvent event) {
    if (widget.strokeActive()) {
      return;
    }
    _panZoomStartViewport = _liveViewport;
    _panZoomRotationCompensation = null;
  }

  void _handlePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    final base = _panZoomStartViewport;
    if (base == null) {
      return;
    }
    final anchor = ViewportPoint(
      x: event.localPosition.dx,
      y: event.localPosition.dy,
    );
    // Pan, scale and rotation are all cumulative since the gesture start,
    // so each update recomputes from the start viewport instead of
    // accumulating.
    var next = base;
    if (event.scale != 1.0) {
      next = CanvasZoomScale.of(context).zoomedTo(
        base,
        nextZoom: base.zoom * event.scale,
        anchor: anchor,
      );
    }
    // Trackpad rotation gesture (P8) — same deadzone/snap as two fingers.
    final rawDelta = widget.rotationEnabled
        ? event.rotation * 180 / math.pi
        : 0.0;
    if (_panZoomRotationCompensation == null &&
        rawDelta.abs() >= rotationDeadzoneDegrees) {
      _panZoomRotationCompensation = rawDelta.sign * rotationDeadzoneDegrees;
    }
    final compensation = _panZoomRotationCompensation;
    if (compensation != null) {
      next = next.rotatedAround(
        nextRotationDegrees: _snappedRotation(
          base.rotationDegrees + rawDelta - compensation,
        ),
        anchor: anchor,
      );
    }
    _emit(next.translated(dx: event.pan.dx, dy: event.pan.dy));
  }

  void _handlePanZoomEnd(PointerPanZoomEndEvent event) {
    _panZoomStartViewport = null;
    _panZoomRotationCompensation = null;
  }

  void _clearPan() {
    _panPointer = null;
    _panStartLocalPosition = null;
    _panStartViewport = null;
  }

  void _clearTurn() {
    _turnPointer = null;
    _turnAnchor = null;
    _turnStartAngle = null;
    _turnStartViewport = null;
  }

  void _emit(CanvasViewport viewport) {
    final clamped = viewport.clamped();
    final shown = widget.hold?.call(clamped) ?? clamped;
    _lastEmittedViewport = shown;
    widget.onViewportChanged(shown);
  }
}
