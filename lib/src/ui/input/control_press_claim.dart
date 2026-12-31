import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../debug/press_trace.dart';
import '../widgets/axis_bar_gesture.dart';
import 'value_control_pointers.dart';

/// 「Is [globalPosition] still inside the box [context] draws?」 — the ONE
/// predicate a click and a drag start both ask.
///
/// 🚨★★★**IT IS THE SAME SENTENCE, SO IT IS THE SAME FUNCTION.** A press
/// that comes up inside the box is a click ([PressClaim]); a press that
/// leaves it is a drag ([OwningDraggable.stillOnTheThing], F-138). One
/// question, two answers, no threshold —
/// which is what 유저 2026-08-30 asked for when they had every px
/// comparison taken out of this decision: 「**1px 이동했는지 같은 px 이동으로
/// 판단하는거** 설마 아직도 남아있나? … 싹 깔끔하게 걷어내」.
///
/// ⛔It was written twice first, and the clone ratchet said so
/// (`one_algorithm_one_place_test`, 90 → 91) while the doc comment on the
/// second copy was already claiming the two were the same question.
bool pointerIsStillOn(BuildContext context, Offset globalPosition) =>
    pointerIsStillOnBox(context.findRenderObject() as RenderBox?, globalPosition);

/// [pointerIsStillOn], asked of the box itself — for a claim that IS its
/// box ([PressClaim]) and has no context to find one by.
///
/// Its own box says where it is pressed ([PressClaim.holdsPress]): an icon
/// button on the circle one sees, and what is off that is off it.
bool pointerIsStillOnBox(RenderBox? box, Offset globalPosition) {
  if (box == null || !box.hasSize) {
    return false;
  }
  final position = box.globalToLocal(globalPosition);
  return box is PressClaim
      ? box.holdsPress(position)
      : box.size.contains(position);
}

/// When a claimed control acts. The buttons are two families, and 유저
/// stated the split in one line on 2026-08-30:
///
/// > 「**레이어 쪽 버튼은 탭다운, 헤더쪽은 손떼면**으로 충분할거같은데
/// > 맞지? 규칙 단순명쾌하게 정리했으면 하는데」
///
/// ★THE RULE, ONCE: **a button you can DRAG a column with acts on the press;
/// every other button acts when you let go inside it.**
///
/// That is not two preferences, it is one consequence. A drag down a rail
/// column paints every row it passes to match the one that was pressed — so
/// the pressed row has to be holding its new value already, or the sweep has
/// nothing to spread. Nothing else in the app has that requirement, headers
/// and toolbars included.
///
/// ⛔AND NEITHER OF THEM COMES FROM THE GESTURE ARENA. A press on a control
/// must never scroll, the only way to stop a scroller is to take the arena
/// first, and **whatever wins the arena also kills the button's own tap** —
/// so the action is fired from the raw pointer stream either way.
///
/// The third family is not a button: a sheet's CELL — the words and the
/// pictures a canvas-based sheet opens on a press ([upInsideOrPan]).
enum PressFire {
  /// 「레이어 쪽 버튼」 — the press IS the action.
  ///
  /// Nothing declares this per button: [PressFireScope] puts a rail row's
  /// controls here, which is the same predicate stated once.
  down,

  /// 「헤더쪽」 and everything else — pressed inside, released inside.
  ///
  /// A drag off the control does nothing at all: not the action, and not a
  /// scroll either.
  upInside,

  /// A sheet's cell — pressed inside, released inside, as [upInside]; and
  /// a press that goes further than the TOUCH SLOP from where it landed —
  /// or out of the cell — is a drag, the canvas's: it pans from there at
  /// once, and the cell does not act (유저 2026-09-30, H53: 「그냥
  /// 클릭한다=클릭, 드래그=바로스크롤 … 그런 일반적으로 쓰는 규칙」 — the
  /// common rule being the platform's: a tap is a press let go before the
  /// slop, and there is no time limit to it).
  ///
  /// A cell is the paper itself, where a drag moves the view (F-80); it is
  /// claimed only so a hand that wobbles while it clicks still clicks (H24).
  /// ↩️F-214 (09-28: 「해당 칸 내에서 펜업하면 창 열리게하고, 아니면 그냥
  /// 드래그 작동하도록」) let the pan start only once the press LEFT the
  /// cell, comparing no distance — and a big cell held the view still for
  /// the length of its picture.
  ///
  /// ⚠️The TOUCH slop whatever the pointer: a pen that reports as a mouse
  /// wobbles like a finger (유저 2026-08-30: 「펜마우스만 그자리에서 손떼야
  /// 작동함」), and a mouse's own pixel would turn its clicks into drags.
  /// ⛔A cell's alone — a BUTTON still compares no distance (above). The
  /// sheet's layers put their cells here through [PressFireScope].
  upInsideOrPan,
}

/// Puts every claimed control below it on [fireOn].
///
/// ⛔ONE WAY TO SAY IT. [ControlPressClaim] takes no per-site flag, because a
/// flag is how the two families stop being two families — the rails would
/// grow buttons that disagree with the column they sit in. The scope is
/// mounted by the rails' rows for [PressFire.down] — the layer row, the
/// lane row and the storyboard's label shell, swipe columns and all — and
/// by the sheets' cell layers for [PressFire.upInsideOrPan], and nowhere
/// else but for the ONE button below; everything outside one is 「그 외
/// 버튼」 by default.
///
/// 🗣️ONE RAIL-ROW BUTTON WAITS FOR THE LIFT: the track matte's
/// (`LayerMatteButton`), [PressFire.upInside] inside its row's scope. 유저
/// 2026-12-19 (board `fx-masks-and-mattes-Q4`): 「ae는 버튼 드래그해서 다른
/// 행에 두는식으로 마스크 연결 가능하잖아. 그거도 두고싶음. 즉 드래그랑 일반
/// 클릭(버튼 안에서 손 떼면?) 이렇게 두가지로」. The two are told apart only
/// by where the hand goes next — out of the button, or up inside it — so a
/// list opened on the press would stand in the way of every drag. It is no
/// swipe column either: there is no value for a sweep to spread. ⛔A rail
/// button with ONE answer keeps the press.
class PressFireScope extends InheritedWidget {
  const PressFireScope({super.key, required this.fireOn, required super.child});

  final PressFire fireOn;

  static PressFire of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PressFireScope>()?.fireOn ??
      PressFire.upInside;

  @override
  bool updateShouldNotify(PressFireScope oldWidget) =>
      oldWidget.fireOn != fireOn;
}

/// Something ABOVE a set of controls that has to hear that one is about to
/// fire on the DOWN — before it fires.
///
/// The rail's column swipe folds what a press and the sweep after it write
/// into one undo (swipe-is-one-undo), so it needs the history as it stood
/// BEFORE the press. It cannot see that itself: a pointer-down reaches the
/// deepest handler first, and the pressed button has written its step by
/// the time any ancestor hears the down.
class PressFireWatch extends InheritedWidget {
  const PressFireWatch({
    super.key,
    required this.beforeFire,
    required super.child,
  });

  final VoidCallback beforeFire;

  /// Read when a press lands, not while building — so no dependency.
  static VoidCallback? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PressFireWatch>()?.beforeFire;

  @override
  bool updateShouldNotify(PressFireWatch oldWidget) => false;
}

/// What an inner button keeps so it still LOOKS like a button — silent to
/// the POINTER, and the press of everything else.
///
/// ⛔The ink, the hover and the disabled look all come from the widget having
/// a callback, and the disabled look comes from it being null — so the inner
/// widget keeps the shape of [real]. A pointer's press is its owner's to
/// fire — [ControlPressClaim]'s, or an `InstantTapRegion`'s — and a still
/// click reaches the inner button's own tap as well, in the same dispatch
/// as the lift the owner heard: that call is the same press again, and it
/// is dropped ([_anOwnedLiftIsBeingDispatched]).
///
/// 🚨★Everything else that calls it is not a pointer, and the claim never
/// hears it: Enter or Space on a focused button (`ActivateIntent`), a screen
/// reader's tap. Those fire [real]. ↩️It fired nothing at all (2026-08-30 to
/// 2026-10-23), and so no key pressed any claimed button — which nobody
/// decided: F-450 (유저 2026-10-23), on the close prompt's 「저장」:
/// 「엔터하면 엔터한것처럼 반응해서 버튼 흰색되지만 아무런 반응없었음」.
/// ★The icon buttons too, since 유저 2026-10-23 (board `F-450-Q1`: 「통일 —
/// 아이콘 버튼도 Enter · Space 로 눌린다」). ↩️They were kept deaf to keys
/// by 유저's own call of 2026-09-10 until then.
VoidCallback? silentPress(VoidCallback? real) => real == null
    ? null
    : () {
        if (!_anOwnedLiftIsBeingDispatched) {
          real();
        }
      };

/// Whether the pointer event being dispatched right now is the lift of a
/// press an owner heard ([noteAnOwnedLift]).
///
/// Set by the owner's own pointer-up — which a `Listener` hears DURING the
/// dispatch, before the arena sweeps the pointer and a still click's tap
/// lands — and cleared once that dispatch is over: the next microtask runs
/// only after the whole synchronous pointer flush, and a key or a screen
/// reader always arrives in a later one.
bool _anOwnedLiftIsBeingDispatched = false;

/// Says that the pointer-up being dispatched is the lift of a press this
/// owner fires from the raw pointer, so a [silentPress] inside it stays
/// silent for it.
///
/// 🚨EVERY OWNER CALLS IT. F-450 ②'s first cut heard the claim's lift alone,
/// and a click on a brush preset or a brush tip — an `InstantTapRegion`'s
/// press, its inner button silent — applied it twice (master red,
/// `brush_preset_panel_test`, 2026-10-23).
void noteAnOwnedLift() {
  if (_anOwnedLiftIsBeingDispatched) {
    return;
  }
  _anOwnedLiftIsBeingDispatched = true;
  scheduleMicrotask(() => _anOwnedLiftIsBeingDispatched = false);
}

/// 🚨★★★A PRESS THAT LANDS ON A CONTROL BELONGS TO THAT CONTROL.
///
/// The law is in CLAUDE.md and 유저 has stated it four times — 2026-08-14
/// for sliders (「슬라이더위에서 조작하기 시작하면 슬라이더조작하는거고 **그
/// 외가 스크롤인거야**」), 08-28 for buttons, 08-29:
///
/// > 「**터치 좌표가 버튼인데 거기서 움직였다고 스크롤이 발생하는게 심각한
/// > 버그야**」
///
/// and 08-30, striking down the threshold this file used to reach for:
///
/// > 「왜 18px 이딴규칙 설정하려고하는거지? 그게아니라 **클릭이 버튼이면
/// > 스크롤 절대 발생안하게한다**고. 다음 클릭으로 빈공간을 제대로 클릭해야
/// > 스크롤 발생하는거라고」
///
/// ⛔IT DOES NOT LIVE IN THE TIMELINE. It used to, as `RailControlPointer`
/// in `layer_label_controls.dart`, and the name plus the address is why the
/// x-sheet's toggles, the top strip's blend lock and the toolbar's 1·2·3·4·N
/// were still bare on 2026-08-29: a surface that is not the rail does not go
/// looking in a rail file for a rule that turns out to be the whole app's.
/// One home, so a button anywhere can wear it.
///
/// ⚠️Nesting is safe and the rail relies on it: the claims are `Set`s, so a
/// second claim on the same pointer is a no-op and both wrappers release on
/// the same event ([RailSwipeColumnPointer] adds the strong claim over this
/// one).
///
/// 🚨★★★IT TAKES THE DRAG FROM THE FIRST PIXEL, and it fires the control
/// itself.
///
/// Those two are one decision. A `Scrollable`'s own drag recogniser asks
/// nobody, so the only way to stop it is to win the arena before it does —
/// and Flutter hardcodes a MOUSE to `kPrecisePointerHitSlop`, ONE pixel,
/// ignoring the gesture settings for that kind alone. Winning that early
/// means the inner widget's tap is rejected on every click that wobbles,
/// which is exactly what 유저 reported on 08-30 (「**펜마우스만 그자리에서
/// 손떼야 작동함**」) when the mouse was first let in.
///
/// ⛔A THRESHOLD CANNOT SEPARATE THEM. This file spent a round asking its
/// slop with `PointerDeviceKind.touch` so a mouse got 18px instead of 1 —
/// that fixed the pen and left the scroller winning the pixel first. The
/// question was never 「how far」; it is 「what was pressed」.
///
/// So the arena is taken on the FIRST MOVEMENT with no distance compared at
/// all (유저: 「1px 이동했는지 같은 px 이동으로 판단하는거 설마 아직도
/// 남아있나?」 · 「싹 깔끔하게 걷어내」), and [onPressed] is called from the
/// raw pointer stream on the moment [PressFire] names. Nothing here depends
/// on winning a tap.
///
/// ⚠️WHAT THIS COSTS, measured rather than guessed: whoever wins the arena
/// cancels the inner widget's tap recogniser, and Material's PRESSED LOOK
/// rides on that. 🧪`onHighlightChanged` reports `[true]` on the down and
/// `[true, false]` two pixels later — so a press that wobbles goes back to
/// looking unpressed while the finger is still down. The action still fires
/// on the release.
///
/// ⛔It is not new and it is not this file's doing: any rival winning does
/// it, pen and touch have done it past their own threshold all along, and
/// what changed is only that a MOUSE now has a rival at all.
///
/// 🚨★★★AND IT STAYS (유저 확정 2026-08-30, board `press-look-dies-on-a-wobble`,
/// 답 `leave-it`): **동작이 우선.** The button always acts correctly; only the
/// ink is skipped on a press that wobbles. ⛔The two ways out were both real
/// and both are now REFUSED, so nobody re-opens this in six months:
///
///  * driving the pressed look from here would mean threading a states
///    controller through ~88 call sites, and `IconButton`/`TextButton` take
///    it through their style while a bare `InkWell` paints its own ink —
///    two paths for one look;
///  * giving the mouse a drag-scroll this app owns would mean rebuilding
///    ballistics, overscroll and nested scrollers.
///
/// 🪶ONE BOX (frame-panels-build-in-one-frame, 2026-10-25): the claim is a
/// render object that holds the pair and hears the pointer itself. It was a
/// State, a `RawGestureDetector`, that detector's semantics and two
/// `Listener`s — five elements and three render objects for every control,
/// and a timeline tab mounts some 135 of them each time it opens. The
/// detector's semantics said nothing: it names only Flutter's own
/// recognisers, and the pair is not one of them.
class ControlPressClaim extends SingleChildRenderObjectWidget {
  const ControlPressClaim({
    super.key,
    required this.onPressed,
    required Widget super.child,
  });

  /// What this control does. Null means it is disabled, and then nothing
  /// fires — but the claim still stands, so a press on a dead button is
  /// still not a scroll.
  ///
  /// 🚨★REQUIRED, null included (F-120, 유저 2026-09-13: 「펜으로 … +버튼
  /// 옆의 생성할 레이어 여는 버튼같은게 작동안함」). It was optional, and a
  /// claim that was simply not told what to fire looked exactly like one
  /// that fires: the `＋` caret mounted this and opened its menu from the
  /// child's TAP instead — the tap this claim's own recognisers reject on
  /// the first movement, so it opened for a still mouse and never for a
  /// pen. Five more claims said nothing because a claim inside them
  /// already fired; they were deleted, not kept. ⇒ A claim now has to SAY
  /// what it fires, and `null` is a disabled control on purpose, never a
  /// forgotten argument.
  final VoidCallback? onPressed;

  @override
  RenderControlPressClaim createRenderObject(BuildContext context) =>
      RenderControlPressClaim().._wear(this, context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderControlPressClaim renderObject,
  ) => renderObject._wear(this, context);
}

/// [ControlPressClaim]'s box: the claim, around a control that is not a box
/// of its own.
class RenderControlPressClaim extends RenderProxyBoxWithHitTestBehavior
    with PressClaim {
  RenderControlPressClaim() : super(behavior: HitTestBehavior.deferToChild);

  VoidCallback? _onPressed;

  @override
  VoidCallback? get onPress => _onPressed;

  void _wear(ControlPressClaim claim, BuildContext context) {
    _onPressed = claim.onPressed;
    wearPlace(context);
  }
}

/// THE CLAIM, as the box a control is — [ControlPressClaim]'s whole job,
/// for a control that draws itself and so needs no box around it: the
/// light faces (`PressFace`) wear it, and a claim widget over one of them
/// would be a second element and a second render object saying nothing the
/// face could not (card frame-panels-build-in-one-frame, 2026-10-25).
///
/// ⛔ONE CODE. [RenderControlPressClaim] is this around a child; a face is
/// this as itself. What a press does, when it fires and what it holds is
/// written here once.
mixin PressClaim on RenderBox {
  /// What this control does — null is a dead control, and then nothing
  /// fires, but the claim still stands ([ControlPressClaim.onPressed]).
  VoidCallback? get onPress;

  /// Whether a press at [position] — in its own box — is on this control.
  bool holdsPress(Offset position) => size.contains(position);

  final _AbsorbingPair _pair = _AbsorbingPair(_VerbKnown.byTheFirstMove);
  PressFire _fireOn = PressFire.upInside;
  double _slop = kTouchSlop;
  VoidCallback? _beforeFire;

  /// Everything the press reads, as [context]'s place in the tree says it
  /// — called by the widget as it builds this box and as it rebuilds it.
  void wearPlace(BuildContext context) {
    _fireOn = PressFireScope.of(context);
    _slop = MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;
    // Read as the claim is built, not as a press lands: the watch is a
    // swipe column's own method, the same one for as long as this claim
    // sits under that column.
    _beforeFire = PressFireWatch.maybeOf(context);
  }

  /// Pointers this claim is the INNERMOST owner of.
  ///
  /// 🚨★★★THE DEEPEST CONTROL WINS, and that rule had to be brought back by
  /// hand. Flutter's arena gave it away for free — one winner per pointer —
  /// and firing from the raw pointer stream instead means EVERY claim on the
  /// path hears the same press. 🧪Measured: the import table's row and its
  /// cell are both claimed, so pressing a cell selected the row as well and
  /// the cell's own answer never landed
  /// (`import_dialog_test`: 「a cell speaks for the SELECTION when its row is
  /// in one」).
  ///
  /// ⛔The set is the shared one, not a second bookkeeping of the same fact
  /// ([[make-the-invariant-unrepresentable]]): pointer-down runs deepest
  /// first, so whoever finds [pressIsSpokenFor] still FALSE is the innermost,
  /// and everyone above it stands down for this press.
  ///
  /// Each is kept with where it came down: how far a cell's press has gone
  /// is what makes it a drag ([PressFire.upInsideOrPan]).
  final Map<int, Offset> _mine = <int, Offset>{};

  // A control that left the tree while it was held — a playback view that
  // ended under the finger — still hears the lift, because pointer-up goes
  // to the path the DOWN was hit-tested on. It has no box to be inside of.
  bool _releasedInside(Offset position) =>
      attached && pointerIsStillOnBox(this, position);

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    switch (event) {
      case PointerDownEvent():
        _down(event);
      case PointerMoveEvent() when _fireOn == PressFire.upInsideOrPan:
        _moved(event);
      case PointerUpEvent():
        _up(event);
      // ⛔Cancel too: a claim that outlives its gesture silently deafens
      // every later press handed the same pointer id. Nothing fires here —
      // a cancelled gesture is not a release.
      case PointerCancelEvent():
        releaseTapForControl(event.pointer);
        _mine.remove(event.pointer);
    }
    // The pair is offered the pointer AFTER the claim has spoken, as the
    // detector that held it sat outside the listener that spoke.
    _pair.offer(event);
    super.handleEvent(event, entry);
  }

  void _down(PointerDownEvent event) {
    final innermost = !pressIsSpokenFor(event.pointer);
    claimTapForControl(event.pointer);
    if (!innermost) {
      return;
    }
    _mine[event.pointer] = event.position;
    PressTrace.said(PressWord.took, event);
    if (_fireOn == PressFire.down) {
      _beforeFire?.call();
      _act(event);
    }
  }

  void _act(PointerEvent event) {
    if (onPress case final act?) {
      act();
      PressTrace.said(PressWord.acted, event);
    }
  }

  // A cell's press that turns into a drag is the canvas's from here: let go
  // of it — the canvas pans a primary press no control holds — and never
  // act on it. A drag is a press gone past the touch slop from where it
  // landed, or out of the cell ([PressFire.upInsideOrPan]).
  void _moved(PointerMoveEvent event) {
    final down = _mine[event.pointer];
    if (down != null &&
        ((event.position - down).distance > _slop ||
            !_releasedInside(event.position))) {
      _mine.remove(event.pointer);
      releaseTapForControl(event.pointer);
    }
  }

  void _up(PointerUpEvent event) {
    noteAnOwnedLift();
    releaseTapForControl(event.pointer);
    if (_mine.remove(event.pointer) == null) {
      return;
    }
    PressTrace.said(PressWord.lifted, event);
    // 🚨A PRESS SOMETHING TURNED INTO A DRAG VERB IS NOT A CLICK (H24,
    // 2026-09-15). The canvas takes the strong claim on the pointers it
    // makes into its own gestures — a pan, a pinch, a flip — and a claimed
    // control on that canvas (the playback view's stop, a conte cell, the
    // header editor's tap-away) must not fire when that gesture lifts
    // inside it. The playback view had already said so in as many words
    // (D13): 「a plain tap — a press that navigates nothing — still means
    // stop」. ⚠️Read BEFORE the canvas lets go: pointer-up runs deepest
    // first, so the claim is still standing. The swipe columns are
    // untouched — they fire on the DOWN.
    if (_fireOn != PressFire.down &&
        _releasedInside(event.position) &&
        !valueControlOwnsPointer(event.pointer)) {
      _act(event);
    }
  }

  @override
  void dispose() {
    _pair.dispose();
    super.dispose();
  }
}

/// The absorbing pair, held. They report nothing and change nothing —
/// HOLDING the pointer IS the whole job, and it is what stops an ancestor
/// scroller from starting on a control.
///
/// 🚨★★★NO DISTANCE IS COMPARED. 유저 2026-08-30, on finding the device's own
/// slop still being consulted here:
///
/// > 「**1px 이동했는지 같은 px 이동으로 판단하는거** 설마 아직도 남아있나?
/// > 내가 다른방법 제안하지 않았어?」 · 「싹 깔끔하게 걷어내」
///
/// They had proposed the other method already. A threshold is only ever asked
/// because something needs to know 「is this a click or a drag」 — and once
/// the click is decided by WHERE THE FINGER CAME UP instead, there is nothing
/// left for a distance to answer.
///
/// ⛔Every threshold this file carried is retired by that, and none may come
/// back: 18px asked with `PointerDeviceKind.touch` (which fixed the pen and
/// left the scroller winning the pixel first), and the device's own slop
/// (which only won on a tie-break against a rival using the same constant).
/// 「클릭이 버튼이면 스크롤 절대 발생안하게한다」 is not a threshold.
///
/// ★So they are [OwningHorizontalDragGestureRecognizer] and its twin — the
/// app's existing 「accept on the first movement」 family, which the sliders and
/// the swipe columns already ride. ⛔They are NOT re-implemented here: this
/// file spent a round with two hand-written copies, one per axis, and the day
/// one of them was wrong the other was too ([[no-copy-to-share]]).
///
/// ⚠️THE FIRST MOVE, not the down. Pointer-down dispatch runs deepest-first,
/// so a rail button's own claim is offered the pointer BEFORE the swipe
/// column's strong claim above it exists — accepting there killed every
/// swipe column (measured). By the first move every down handler on the path
/// has run, which is the earliest moment the answer is complete. Nothing can
/// scroll in between: a scroller needs a move too, and this one is deeper, so
/// it is offered the same event first.
///
/// A trackpad's two-finger pan is offered to them too, as a gesture
/// detector offers it to the recognisers it holds.
class _AbsorbingPair {
  _AbsorbingPair(_VerbKnown known)
    : _horizontal = _AbsorbsHorizontalDrag(known)..onStart = _holdOnly,
      _vertical = _AbsorbsVerticalDrag(known)..onStart = _holdOnly;

  final _AbsorbsHorizontalDrag _horizontal;
  final _AbsorbsVerticalDrag _vertical;

  // ⛔A no-op handler is REQUIRED, not decoration:
  // `DragGestureRecognizer.isPointerAllowed` returns FALSE when every
  // callback is null, so a recogniser with nothing to report is never even
  // offered the pointer. 🧪Measured: with `(r) {}` the absorb silently did
  // nothing and the list scrolled from a button exactly as before.
  static void _holdOnly(DragStartDetails details) {}

  void offer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _horizontal.addPointer(event);
      _vertical.addPointer(event);
    } else if (event is PointerPanZoomStartEvent) {
      _horizontal.addPointerPanZoom(event);
      _vertical.addPointerPanZoom(event);
    }
  }

  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
  }
}

/// When a pointer's drag VERB is known well enough to make way for it.
///
/// ⛔A drag from here is somebody's VERB (a swipe column, a slider): the
/// absorbing pair stands down so the thing that owns it can run. What
/// differs between the two claims that mount the pair is only WHEN that is
/// known — one question, answered at the moment each of them can answer it.
enum _VerbKnown {
  /// By the FIRST MOVE — a button's claim ([ControlPressClaim]). The note on
  /// the pair above says why: a swipe column's strong claim sits ABOVE the
  /// button and is taken after the button is offered the pointer.
  byTheFirstMove,

  /// At the DOWN — a surface's claim ([SurfaceDragClaim]). The canvas above
  /// the surface takes the strong claim on the pointers it makes into its
  /// own gestures, and those are exactly the drags the surface is there to
  /// hold. Only a claim taken BELOW it — offered the down first — is a verb
  /// to make way for.
  atTheDown,

  /// Never — a button's on a canvas ([DragHeldClaim]): it is the claim, and
  /// there is no verb under it to make way for.
  never,
}

/// The pair's one question: hold this drag, or make way for a verb?
///
/// ⚠️A helper each recogniser HOLDS, not a mixin: `DragGestureRecognizer` is
/// sealed outside its own library, so nothing can be mixed in on it.
class _MakeWay {
  _MakeWay(this._known);

  final _VerbKnown _known;
  int? _pointer;
  bool _verbAtTheDown = false;

  void noteDown(PointerDownEvent event) {
    _pointer = event.pointer;
    _verbAtTheDown = valueControlOwnsPointer(event.pointer);
  }

  bool get forAVerb {
    final pointer = _pointer;
    return switch (_known) {
      _VerbKnown.byTheFirstMove =>
        pointer != null && valueControlOwnsPointer(pointer),
      _VerbKnown.atTheDown => _verbAtTheDown,
      _VerbKnown.never => false,
    };
  }
}

class _AbsorbsHorizontalDrag extends OwningHorizontalDragGestureRecognizer {
  _AbsorbsHorizontalDrag(_VerbKnown known) : _makeWay = _MakeWay(known);

  final _MakeWay _makeWay;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _makeWay.noteDown(event);
    super.addAllowedPointer(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => !_makeWay.forAVerb;
}

class _AbsorbsVerticalDrag extends OwningVerticalDragGestureRecognizer {
  _AbsorbsVerticalDrag(_VerbKnown known) : _makeWay = _MakeWay(known);

  final _MakeWay _makeWay;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _makeWay.noteDown(event);
    super.addAllowedPointer(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => !_makeWay.forAVerb;
}

/// 🚨★★★A DRAG FROM HERE IS THIS THING'S VERB — the STRONG claim, in one
/// place.
///
/// [ControlPressClaim] says 「the TAP is mine」 and absorbs the drag, which
/// is right for a button: a drag from a button is nobody's verb, so nothing
/// should happen. A slider, a splitter and a swipe column are the other
/// case — the drag IS the thing they do — and they say so with this.
///
/// What it buys, in one sentence each:
/// * [EagerPanGestureRecognizer] declines the pointer at `addPointer`, so
///   no edit pan above starts from a press that landed here;
/// * [ControlPressClaim]'s absorbing recognisers stand down at accept time,
///   so the drag reaches whatever mounted this.
///
/// ⛔It was written THREE times before this — `field_slider`,
/// `dock_edge_splitter` and the rail's swipe column each carried the same
/// four lines. Three copies of one law is how the day comes that one of
/// them learns something the others do not ([[no-copy-to-share]]).
///
/// ⚠️It does NOT mount the drag recogniser. What the drag DOES is the
/// caller's — a slider moves a value, a splitter moves an edge, a swipe
/// column paints its rows — and the recognisers for that live in
/// [axis_bar_gesture.dart], where accepting on the first movement is the
/// half that beats an ancestor scroller.
class DragVerbClaim extends SingleChildRenderObjectWidget {
  const DragVerbClaim({
    super.key,
    required Widget super.child,
    this.behavior = HitTestBehavior.deferToChild,
  });

  /// Opaque where the claim must cover its own padding — a splitter grip is
  /// mostly empty space and still has to be claimable.
  final HitTestBehavior behavior;

  @override
  RenderDragVerbClaim createRenderObject(BuildContext context) =>
      RenderDragVerbClaim(behavior: behavior);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDragVerbClaim renderObject,
  ) => renderObject.behavior = behavior;
}

/// [DragVerbClaim]'s box — one, where a widget and its `Listener` were two
/// ([ControlPressClaim]'s 「ONE BOX」).
class RenderDragVerbClaim extends RenderProxyBoxWithHitTestBehavior
    with HoldsDragVerb {
  RenderDragVerbClaim({required super.behavior});
}

/// [DragVerbClaim]'s claim, for a box that is the claim and its drag's
/// holder at once (`OwningAxisGrip`) — one spelling of when the claim
/// stands and when it falls.
///
/// It runs after whatever the box itself does with the event: a recogniser
/// offered the down in the same box is offered it first, as one a level
/// deeper was.
mixin HoldsDragVerb on RenderBox {
  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    super.handleEvent(event, entry);
    switch (event) {
      // Claimed HERE because hit-test dispatch runs deepest-first, so the
      // claim is already standing by the time anything above is offered the
      // same event and asks.
      case PointerDownEvent():
        claimPointerForValueControl(event.pointer);
      case PointerUpEvent():
        releasePointerForValueControl(event.pointer);
      // ⛔Cancel too: a claim that outlives its gesture would silently
      // deafen whichever later pan is handed the same id.
      case PointerCancelEvent():
        releasePointerForValueControl(event.pointer);
    }
  }
}

/// 🚨A DRAG FROM A BUTTON THAT STANDS ON A CANVAS IS NOBODY'S: the canvas
/// does not pan by it, and no scroller around the canvas moves.
///
/// Inside the button's [ControlPressClaim], whose hold is not enough there: a
/// finger pans a canvas from over a claimed tap, for what is claimed on one is
/// as often the paper itself — a sheet's cells, the playback view. So a button
/// says that the drag is its own, as a bar does ([HoldsDragVerb]) — and both
/// pairs that would have held it against a scroller, the button's claim's and
/// the canvas's ([SurfaceDragClaim]), make way for a verb. This holds it.
///
/// ↩️The conte paper's numbers wore [DragVerbClaim], which mounts nothing that
/// takes the drag: the dock scrolled by it (검증/서피스 2026-12-31, F-756).
class DragHeldClaim extends SingleChildRenderObjectWidget {
  const DragHeldClaim({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDragHeldClaim();
}

class _RenderDragHeldClaim extends RenderProxyBoxWithHitTestBehavior
    with HoldsDragVerb {
  _RenderDragHeldClaim() : super(behavior: HitTestBehavior.opaque);

  final _AbsorbingPair _pair = _AbsorbingPair(_VerbKnown.never);

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    super.handleEvent(event, entry);
    _pair.offer(event);
  }

  @override
  void dispose() {
    _pair.dispose();
    super.dispose();
  }
}

/// 🚨★★★A DRAG THAT STARTS ON A CANVAS SURFACE IS THAT SURFACE'S — the
/// claim a whole surface wears, where [ControlPressClaim] is a button's and
/// [DragVerbClaim] a bar's.
///
/// H24, reported three times: 08-26 「패널이 여러 개 열려 레일이 생기면 터치
/// 시 스크롤 발생」, 09-01 「내부 터치는 강한 클레임으로 애초에 다른 곳에서
/// 조작이 발생 안 하게」, 09-15 「스페이스바+클릭이나 터치조작이나 뷰어패널
/// 내부에 대한 조작이 … 스크롤바랑 동시적용 … 스크롤바 절대 적용안되게
/// 강한클레임으로 잡아줘. 캔버스 베이스패널은 전부 다 똑같이」.
///
/// It is the same absorbing pair a button wears, and it differs in one
/// thing, for one reason: it makes way only for a verb claimed BELOW it
/// ([_VerbKnown.atTheDown]). The canvas it is mounted inside claims the
/// pointers it turns into its own pans and pinches, and those are the very
/// drags this has to hold against an ancestor scroller — so a claim taken
/// ABOVE it cannot be a reason to let go.
///
/// ⚠️It holds; it does not act. Everything the canvas does reads raw
/// pointers, which no arena can take away, so nothing on the canvas loses
/// its gesture to this. What does lose is an ARENA member beneath it that
/// asks later: a handle that waited for a slop (it now accepts on the first
/// movement — [OwningPanGestureRecognizer]), a tap recogniser (the playback
/// view, the conte cells and the header editor's tap-away fire from
/// [ControlPressClaim] now), and a text field (it takes [DragVerbClaim], and
/// this makes way).
class SurfaceDragClaim extends SingleChildRenderObjectWidget {
  const SurfaceDragClaim({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSurfaceDragClaim();
}

class _RenderSurfaceDragClaim extends RenderProxyBoxWithHitTestBehavior {
  // Translucent, as the canvas layer around it is: a blank canvas paints
  // nothing hit-testable, and a drag that starts there is still the
  // canvas's.
  _RenderSurfaceDragClaim() : super(behavior: HitTestBehavior.translucent);

  final _AbsorbingPair _pair = _AbsorbingPair(_VerbKnown.atTheDown);

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) =>
      _pair.offer(event);

  @override
  void dispose() {
    _pair.dispose();
    super.dispose();
  }
}
