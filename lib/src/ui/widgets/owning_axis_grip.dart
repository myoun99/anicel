import 'package:flutter/gestures.dart'
    show DragGestureRecognizer;
import 'package:flutter/rendering.dart' show BoxHitTestEntry;
import 'package:flutter/widgets.dart';

import '../input/control_press_claim.dart';
import '../input/recognizer_box.dart';
import '../input/value_control_pointers.dart'
    show forgetPointerDragStep, markPointerDragStepped;
import 'axis_bar_gesture.dart';

/// A GRIP that owns its press: the claim and the eager recogniser, together.
///
/// 🚨★★★**A GRIP SITS INSIDE A SCROLLER THAT RUNS THE OTHER WAY**, and both
/// halves of the law are needed to survive that:
///
///  * [DragVerbClaim], so a pan that ASKS declines a press that landed here
///    (the STRONG claim — the drag IS what a grip does);
///  * an `Owning*` recogniser, which accepts on the FIRST MOVEMENT, so the
///    scroller that asks nobody is beaten by being asked earlier.
///
/// ⛔Mounting only the first leaves the walkover: a grip pulled ACROSS its
/// own axis moves 0 along it, never reaches a threshold, and the ancestor
/// takes the gesture. 🗣️유저 2026-09-18 (F-163) on a block edge: 「프레임블록
/// 엣지 클릭한채로 세로이동하면 **세로스크롤 작동함** … 저번에 말한대로
/// 버튼은 절대 밖으로 제스쳐 새지않음. **해당 법 재사용/통일해서**」.
///
/// ⚠️ONE WIDGET for every drag verb that sits on a control: the dock
/// splitter (which wrote these four lines by hand first), the block edge's
/// comma grip, the cut end, and every scrollbar's lane (`AppScrollbar`,
/// F-202). The
/// dense rows' chrome routes its grips by rect instead of mounting widgets,
/// so it wears the recogniser half directly (`TimelineRowEditChromeLayer`).
/// ⛔It is deliberately NOT inside `AxisGestureDetector`: the rail's swipe
/// column answers the press question its own way (the strong claim over the
/// buttons' weak one), and claiming twice made it stand down for itself.
/// 🧪Measured 2026-09-23, two suites red.
///
/// ↩️(F-163 재발, 유저 2026-09-23: 「버튼은 무조건 강한클레임」.) The first
/// landing counted the SE lane with the swipe column as answering its own
/// way — it did not: its span mounted a plain one-axis drag, and a pull
/// across the lane scrolled the timeline, as the cut end's did. Both wear
/// this now, as the splitter does.
///
/// ↩️(2026-10-25, card frame-panels-build-in-one-frame) The bar, the
/// scrubbable number, the colour wheel and the pressure curve each wrote the
/// pair by hand — a [DragVerbClaim] over a `RawGestureDetector` of one
/// `Owning*` recogniser — and wear this now. It is ONE render object
/// ([RecognizerBox] with [HoldsDragVerb]), where the claim and the detector
/// were five elements.
class OwningAxisGrip extends RecognizerBox<DragGestureRecognizer> {
  const OwningAxisGrip({
    super.key,
    required this.axis,
    required void Function(DragGestureRecognizer recognizer)? configure,
    super.child,
    HitTestBehavior behavior = HitTestBehavior.opaque,
  }) : _verb = configure,
       _behavior = behavior;

  /// The axis the grip's VALUE follows. A cross-axis drag still holds the
  /// pointer and changes nothing, which is what 「you are operating this
  /// grip now」 means. Null for a HANDLE dragged both ways — a panel's
  /// corner (I-60), the pan twin ([OwningPanGestureRecognizer]).
  final Axis? axis;

  /// What the drag does — the caller's, exactly as `DragVerbClaim`'s note
  /// says: a splitter moves an edge, an exposure grip moves a comma. Null
  /// while the control is disabled: the press is still claimed — it landed
  /// on a control — and nothing is offered it.
  final void Function(DragGestureRecognizer recognizer)? _verb;

  /// Opaque by default: a grip is mostly empty space and still has to be
  /// claimable.
  final HitTestBehavior _behavior;

  @override
  HitTestBehavior get behavior => _behavior;

  @override
  bool get offers => _verb != null;

  /// The recogniser's type, as a [RawGestureDetector]'s factory was keyed:
  /// a grip whose axis changes is handed a new one.
  Type get _kind => switch (axis) {
    null => OwningPanGestureRecognizer,
    Axis.horizontal => OwningHorizontalDragGestureRecognizer,
    Axis.vertical => OwningVerticalDragGestureRecognizer,
  };

  @override
  DragGestureRecognizer makeRecognizer() => switch (axis) {
    null => OwningPanGestureRecognizer(debugOwner: this),
    Axis.horizontal => OwningHorizontalDragGestureRecognizer(debugOwner: this),
    Axis.vertical => OwningVerticalDragGestureRecognizer(debugOwner: this),
  };

  @override
  bool fits(DragGestureRecognizer recognizer) =>
      recognizer.runtimeType == _kind;

  @override
  void configure(DragGestureRecognizer recognizer) => _verb!(recognizer);

  @override
  RenderRecognizerBox<DragGestureRecognizer> createRenderObject(
    BuildContext context,
  ) => RenderOwningAxisGrip()..wear(this);
}

/// The grip's ONE box: the recogniser offered the down, then the claim
/// ([HoldsDragVerb]) — the order the claim and the detector under it kept.
///
/// Open to a grip that is more than its press — the value bar's says its
/// cursor, its wheel and its value too (`FieldSlider`) — so that one is
/// this box and not boxes around it.
class RenderOwningAxisGrip extends RenderRecognizerBox<DragGestureRecognizer>
    with HoldsDragVerb {
  /// A live grip's press is a drag from its first movement on: its
  /// recogniser takes that movement, and every one after it is the grip
  /// being worked — along its axis it moves the value, across it holds it
  /// ([OwningHorizontalDragGestureRecognizer]: 「you are operating the
  /// slider now」). Said where a press's long press hears it
  /// ([markPointerDragStepped]), so a tooltip over a bar drawn slowly does
  /// not open under the hand moving it (card
  /// a-control-that-takes-the-drag-cancels-its-tooltips-hold). A dead grip
  /// offers no drag, and its held press still says why.
  ///
  /// Forgotten as the press lifts, here, before any box around the grip
  /// hears it — so a tap around it reads what it always read.
  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    super.handleEvent(event, entry);
    switch (event) {
      case PointerMoveEvent() when recognizer != null:
        markPointerDragStepped(event.pointer, by: this);
      case PointerUpEvent() || PointerCancelEvent():
        forgetPointerDragStep(event.pointer, by: this);
    }
  }
}
