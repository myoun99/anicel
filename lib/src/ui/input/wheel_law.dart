import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../services/input/modifier_keys.dart';
import '../canvas/canvas_touch_contacts.dart';

/// 🚨★★★ ONE NOTCH, ONE CONSUMER (H23, 유저 2026-08-23: 「휠 줌이 패널과 띠에서
/// 동시 발동」).
///
/// A `Listener`'s `onPointerSignal` does **not** consume the event. Flutter
/// offers a pointer signal to EVERY listener in the hit path — that is the
/// framework's design, not a bug in it — so two surfaces stacked over the same
/// pixel each acted on the same turn of the wheel: the control moved and the
/// view zoomed, from one notch.
///
/// [PointerSignalResolver] is the one mechanism that makes a signal exclusive,
/// and nothing in this app was using it. Whoever registers FIRST for an event
/// gets it, and dispatch runs deepest-first — so the surface under the pointer
/// wins, which is the surface the pointer is pointing at. Flutter's own
/// `Scrollable` registers too, so a scroll view and one of ours can no longer
/// both answer.
///
/// ⛔**Register, do not handle.** A handler that acts immediately has already
/// taken the notch by the time anything deeper is offered it — which is the
/// bug, spelled with the resolver present.
///
/// ⚠️Two surfaces deliberately stay OUT of this and must keep passing null-ish
/// observers instead of registering:
/// * the input inspector, which is a debug READOUT — a reader that competed
///   for the event would change what it is reading;
/// * [PlaybackActuationGate], whose whole law is that the first actuation of
///   any kind STOPS playback. It has to see every notch, including the ones a
///   deeper surface is about to win.
///
/// 🚨★★★**A WHEEL THAT A FINGER MADE IS NOBODY'S NOTCH** (유저 실기
/// 2026-09-17, 보조 손가락 핀치 줌 스냅: 「100다음 200인데 **110**에 간다거나.
/// 200다음 300인데 200에서 **220**에 가고 300간다거나. **1프레임정도 그렇게
/// 튀는 순간이있음**」).
///
/// 110 and 220 are the stop times 1.1 — one notch of the canvas's wheel
/// zoom. Windows promotes a touch PINCH to a legacy `mouse scroll` at the
/// centroid and Flutter delivers it (the user's capture in
/// [CanvasTouchContacts], 2026-08-23: 「mouse scroll #0 ← the pinch, promoted
/// to a WHEEL」). The touch engine was holding the view on a stop; the echo
/// zoomed the LIVE view a notch through a road that knows nothing of the
/// constraint, and the engine's next update put the stop back — one frame
/// of a zoom nobody asked for. A free pinch took the same blip (🧪150% →
/// 165% in the pin), and a bar under the parked cursor stepped.
///
/// So while a finger is on the glass — ANYWHERE in the app: Windows parks
/// the echo at the centroid, whichever panel that is over — the surface
/// under the pointer still TAKES the notch, and drops it. ⛔Taking it is
/// the point: a surface that stood aside would hand the echo to whatever
/// registers next.
///
/// ⛔ONLY WHILE A FINGER IS DOWN — no time window after the lift. It is the
/// rule the promoted mouse that may not aim a tool already keeps
/// (`promoted_touch_aim_policy.dart`), for its reason: the contacts being
/// DOWN is a fact, "recently" was a guess that swallowed real input.
void handleWheelExclusively(
  PointerSignalEvent event,
  void Function(PointerScrollEvent event) handle,
) {
  if (event is! PointerScrollEvent) {
    return;
  }
  final echoOfATouch = wheelIsATouchsEcho;
  GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
    if (resolved is PointerScrollEvent && !echoOfATouch) {
      handle(resolved);
    }
  });
}

/// Whether a wheel turning now is a finger's echo — a finger is down
/// anywhere in the app ([handleWheelExclusively] says why): the one
/// question every surface that takes a notch and drops it asks, a sheet's
/// scrollers too (`PenFriendlyScrollPosition`).
bool get wheelIsATouchsEcho => CanvasTouchContacts.appWideCount > 0;

/// Whether a notch turned now zooms the frames of the sheet under it rather
/// than scrolling it (I-155): Alt held — After Effects' and Premiere Pro's
/// zoom of time. What a sheet's zoom asks before it takes a notch, and its
/// scrollers and its layer area's window before they do (`TwoAxisDrag`,
/// `PanSlideRegion`) — so it zooms wherever on the sheet it is turned.
bool get wheelZoomsASheet => ModifierKeys.isAltPressed;

/// How far [event]'s notch pushes along [axis] — the part a scroll view
/// along it would take: a mouse wheel turned with one of [flipKeys] held
/// (a [ScrollBehavior]'s `pointerAxisModifiers`, Shift) pushes the other
/// way, as [Scrollable] reads it. Zero where the notch pushes the other
/// way alone.
///
/// ⛔Read as a scroll view reads it, keys and all, and never more loosely:
/// beside the sheet's own scrollers, a slide that read a notch they would
/// not take would answer a Shift notch the frames answer too.
double wheelDeltaAlong(
  Axis axis,
  PointerScrollEvent event, {
  required Set<LogicalKeyboardKey> flipKeys,
}) {
  final flips =
      event.kind == PointerDeviceKind.mouse &&
      HardwareKeyboard.instance.logicalKeysPressed.any(flipKeys.contains);
  return switch (flips ? flipAxis(axis) : axis) {
    Axis.horizontal => event.scrollDelta.dx,
    Axis.vertical => event.scrollDelta.dy,
  };
}

/// [handleWheelExclusively] for a CONTROL that may find itself inside a list.
///
/// 🚨A wheel over a bar inside a scroll view scrolls the LIST, everywhere —
/// that is the desktop convention and it is what this app already assumed (the
/// timeline's own window test wheels over the grid and expects the rows to
/// move). A bar that took the notch there would make the rail unscrollable
/// wherever a slider sits under the pointer, which is most of it.
///
/// So the bar competes only where nothing is going to scroll: panel chrome —
/// the canvas's zoom bar and panbars, which is exactly the pair the report
/// named (「휠 줌이 패널과 띠에서 동시 발동」).
///
/// A list keeps its notches however short it is: a layer's opacity that
/// answered the wheel while the layers fit, and not once there was one more,
/// would be a value changed by a hand that meant to scroll. What stands over
/// a whole surface for the room too small to hold it is no list, and has the
/// notch only while it scrolls ([ShortRoomScrollPhysics]).
///
/// ⚠️[axis] is the direction the NOTCH pushes, not the bar's own direction: a
/// horizontal bar in a vertical list still has to let the list scroll.
void handleWheelUnlessScrolling(
  PointerSignalEvent event,
  BuildContext context,
  void Function(PointerScrollEvent event) handle, {
  Axis axis = Axis.vertical,
}) {
  if (_aScrollerTakesIt(context, axis)) {
    return;
  }
  handleWheelExclusively(event, handle);
}

bool _aScrollerTakesIt(BuildContext context, Axis axis) {
  var over = Scrollable.maybeOf(context, axis: axis);
  while (over != null) {
    final position = over.position;
    if (over.widget.physics is! ShortRoomScrollPhysics ||
        position.physics.shouldAcceptUserOffset(position)) {
      return true;
    }
    over = Scrollable.maybeOf(over.context, axis: axis);
  }
  return false;
}

/// The physics of a scroller that stands over a whole surface for the room
/// too small to hold it — a panel's floor (`OverflowScrollers`), a rail's
/// column (`WorkspaceRail`). It is mounted always, for one tree shape, and
/// scrolls only where the room falls short; a control in it yields the wheel
/// to it only then ([handleWheelUnlessScrolling]).
///
/// 🚨Card the-timeline-zoom-readout-ignores-the-wheel (검증/서피스
/// 2026-12-19): the timeline's and the storyboard's zoom readout never heard
/// the wheel, the canvas's own did — a dock's panel stands in such a scroller
/// that had nothing to scroll, and the readout took it for a list.
class ShortRoomScrollPhysics extends ScrollPhysics {
  const ShortRoomScrollPhysics({super.parent});

  @override
  ShortRoomScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      ShortRoomScrollPhysics(parent: buildParent(ancestor));
}
