import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart' show Offset;

import '../../models/app_input_settings.dart';
import '../shortcuts/sheet_arrow.dart';
import 'flip_hud_model.dart';

/// Which axis the flip locked to — or that it has taken none yet.
enum FlipHudAxis {
  /// Left/right — the frame axis of the row being stood on.
  frame,

  /// Up/down — the row stack.
  row,

  /// Either way: the finger rested until it was the flip's (F-769), and has
  /// not said where to.
  either,
}

/// The flip HUD's own state: whether it shows, on which axis, at which
/// anchor, and the snapshot it draws. Shell-owned (the
/// `CanvasSelectionCommands` idiom) rather than held in the gesture
/// layer's State — a live-drag verb parked in a host State is how a
/// release silently fails to land.
///
/// ★ THE contract: this controller never owns the cursor. It is told when
/// a gesture starts, when a step has LANDED, and when the gesture ends;
/// everything it shows comes from a snapshot the session hands over. Step
/// a slot index here and the HUD becomes a second movement rule that
/// drifts the day the navigation rules change.
class FlipHudController extends ChangeNotifier implements SheetArrowTurn {
  FlipHudController({
    VoidCallback? hapticTick,
    bool Function()? hapticsEnabled,
    DateTime Function()? clock,
  }) : _hapticTick = hapticTick ?? HapticFeedback.selectionClick,
       _hapticsEnabled =
           hapticsEnabled ?? (() => AppInput.settings.value.flipHaptics),
       // The coalesce window is wall-clock, not a timer — a sweep is fast
       // in real time whatever the frame rate is doing. Injectable so a
       // test can step it exactly instead of sleeping.
       _clock = clock ?? DateTime.now;

  /// The picture lingers this long after the fingers lift — long enough to
  /// read what you landed on without it feeling stuck.
  static const Duration holdAfterRelease = Duration(milliseconds: 350);

  /// Consecutive ticks closer than this are dropped rather than queued. A
  /// fast sweep crosses blocks faster than a motor can answer, and a
  /// backlog keeps buzzing after the hand has stopped.
  static const Duration hapticCoalesce = Duration(milliseconds: 50);

  /// The fade-out that follows the hold.
  static const Duration fadeOut = Duration(milliseconds: 180);

  final VoidCallback _hapticTick;
  final bool Function() _hapticsEnabled;
  final DateTime Function() _clock;

  FlipHudSnapshot Function(FlipHudAxis axis)? _snapshotOf;
  Object? _owner;

  bool _visible = false;
  FlipHudAxis? _axis;
  FlipHudAxis? _displayAxis;
  bool _fine = false;
  Offset? _anchor;
  FlipHudSnapshot _snapshot = FlipHudSnapshot.empty;

  String? _lastContentKey;
  DateTime? _lastTickAt;
  Timer? _hideTimer;
  Timer? _clearTimer;

  /// 🚨F-28 (유저 2026-08-24): 「타임라인패널 x시트일 경우, 플립 그냥
  /// 반전시키자. 세로가 프레임이동 가로가 레이어이동 되도록. 그게 직관적임」.
  ///
  /// WHICH SCREEN DIRECTION THE FRAME AXIS RUNS IN. The canvas flip locks to
  /// the axis the finger moved along and then has to say what that axis MEANS
  /// — and the answer is whatever the sheet the user is looking at says. On
  /// the X-sheet the frames run down the page, so a downward flip is a frame
  /// flip there and a sideways one walks the rows.
  ///
  /// ⚠️It lives HERE because the flip HUD is already the one object the canvas
  /// gesture and the shell both hold — threading a bool down four widget
  /// layers to reach the gesture would put the same fact in five places.
  bool framesRunVertically = false;

  /// Whether a step along [horizontal] walks FRAMES rather than the row
  /// stack, given which way this sheet runs.
  ///
  /// 🚨★★★ONE QUESTION, ASKED BY BOTH ENTRANCES. The frame axis is sideways
  /// on the timeline and downward on the X-sheet (F-28), and every input
  /// that walks the sheet has to agree about that — 유저 2026-08-27:
  /// 「플립이랑 화살표랑 **입구는 달라도 통하는건 하나**니까 둘 다
  /// 적용해야하는거지」.
  ///
  /// ⛔It lives here rather than being written once in the gesture layer and
  /// again in the keyboard handler. That is how the two came to disagree in
  /// the first place: #1216 taught the flip to read the sheet and the arrows
  /// were never told.
  bool framesRunAlong({required bool horizontal}) =>
      horizontal != framesRunVertically;

  /// Which way one step ACROSS the frame axis walks the row stack: +1 is
  /// the next row in the timeline's own display order.
  ///
  /// 🚨F-28 (유저 2026-08-31 실기: 「키보드는 위아래는 제대로 반전되있음.
  /// 다만 좌우가 방향이 반대임」): the timeline stacks the rows down the
  /// screen, and the X-sheet lays the same stack out as columns reading right
  /// to left (`adjacentDisplayedRow`), so → there is a step BACK through the
  /// stack. Asked here, beside the axis, for the reason [framesRunAlong] is.
  int rowStepAcross({required bool forward}) =>
      (forward ? 1 : -1) * (framesRunVertically ? -1 : 1);

  /// [pressed] as the timeline reads it (F-241, [SheetArrowTurn]) — built
  /// from the two answers above, so the turn cannot disagree with them:
  /// along the frames an arrow is back or on in time (← →), across them it
  /// is a step up or down the rows (↑ ↓).
  @override
  SheetArrow timelineArrowFor(SheetArrow pressed) {
    if (framesRunAlong(horizontal: pressed.horizontal)) {
      return pressed.forward ? SheetArrow.right : SheetArrow.left;
    }
    return rowStepAcross(forward: pressed.forward) > 0
        ? SheetArrow.down
        : SheetArrow.up;
  }

  @override
  SheetArrow sheetArrowFor(SheetArrow timeline) => SheetArrow.values
      .firstWhere((pressed) => timelineArrowFor(pressed) == timeline);

  (int, int, int?)? _lastPosition;
  static (int, int, int?) _positionOf(FlipHudSnapshot of) =>
      (of.frameIndex, of.rowIndex, of.inside?.rowIndex);

  DateTime? _lastLandedAt;
  Duration? _lastStepInterval;

  /// How long the last step took to arrive, measured landing to landing.
  ///
  /// The strip's slide reads this to size itself: an implicit animation
  /// RESTARTS at full duration whenever its target moves, so a sweep that
  /// steps faster than the slide lasts leaves the strip permanently
  /// behind the hand — and the selection rides the strip, so the picture
  /// visibly disagrees with the cell it says you are on. Sizing each leg
  /// to the interval that preceded it makes the strip arrive exactly as
  /// the next step lands. Null before the second landing of a gesture.
  Duration? get lastStepInterval => _lastStepInterval;

  /// Whether the HUD is at full opacity. It stays mounted through the
  /// fade that follows — [displayAxis] is what says "still on screen".
  bool get visible => _visible;

  /// The LIVE axis: null the moment the fingers lift.
  FlipHudAxis? get axis => _axis;

  /// The axis to DRAW, kept through the release hold so the outgoing
  /// frames do not snap to the other shape on their way out.
  FlipHudAxis? get displayAxis => _displayAxis;

  /// True while the +1-finger modifier is down: the frame axis walks single
  /// frames, and the row axis the layers of the cel stood on
  /// ([FlipHudSnapshot.stack], F-769) — the HUD's other mode, not a finer
  /// version of the same one.
  bool get fine => _fine;

  /// Where the axis locked, in the gesture layer's local coordinates. The
  /// HUD pins here for the whole gesture: the finger travels a long way
  /// along the drag axis, and a HUD that follows it cannot be read.
  Offset? get anchor => _anchor;

  FlipHudSnapshot get snapshot => _snapshot;

  /// The session supplies the rows. Unbound the HUD simply never shows —
  /// the CanvasSelectionCommands idiom.
  ///
  /// The axis is passed in because it decides how much has to be built: a
  /// frame-axis window draws ONE row's blocks, so materialising every
  /// other row's runs would be work nobody looks at.
  /// ⚠️Owner-scoped, and that is load-bearing rather than tidy — see
  /// [TimelineLayerNavCommands.bind]. An unconditional `unbind()` let a
  /// disposing workspace null the handler a freshly mounted one had just
  /// installed, and THIS channel dying alongside the layer nav is what
  /// identified the shape (유저 #13: 「화살표 위아래나 **플립 위아래**로」).
  void bind(
    Object owner,
    FlipHudSnapshot Function(FlipHudAxis axis) snapshotOf,
  ) {
    _owner = owner;
    _snapshotOf = snapshotOf;
  }

  void unbind(Object owner) {
    if (!identical(_owner, owner)) {
      return;
    }
    _owner = null;
    _snapshotOf = null;
  }

  /// The snapshot the HUD would show right now; null when nothing is bound.
  @visibleForTesting
  FlipHudSnapshot? debugSnapshotFor(FlipHudAxis axis) => _snapshotOf?.call(axis);

  /// The axis has locked: show, and remember what we are standing on so
  /// the first real step can tell whether the picture changed. No tick —
  /// nothing has moved yet.
  void begin({
    required FlipHudAxis axis,
    required Offset anchor,
    required bool fine,
  }) {
    _hideTimer?.cancel();
    _hideTimer = null;
    _clearTimer?.cancel();
    _clearTimer = null;
    _axis = axis;
    _displayAxis = axis;
    _anchor = anchor;
    _fine = fine;
    _snapshot = _snapshotOf?.call(axis) ?? FlipHudSnapshot.empty;
    _lastContentKey = _snapshot.contentKey;
    _lastPosition = _positionOf(_snapshot);
    _lastLandedAt = null;
    _lastStepInterval = null;
    _visible = !_snapshot.isEmpty;
    if (!_visible) {
      _displayAxis = null;
    }
    notifyListeners();
  }

  /// A step has LANDED (or the modifier changed). Re-reads the session and
  /// ticks if the picture under the cursor is a different one.
  ///
  /// 🚨TOLD WHEN THE STEP LANDS, NOT WHEN IT IS ASKED: a canvas goes to a
  /// frame with its picture, so a step may land frames after the hand asked
  /// — the fingers lifted by then, and the window held up to read what they
  /// landed on ([holdAfterRelease]). ↩️Read as it was asked, the window stood
  /// on the frame before till the next step (card
  /// the-flip-hud-shows-one-step-before, 2027-01-02).
  void refresh({bool? fine}) {
    final live = _axis ?? (_visible ? _displayAxis : null);
    if (live == null) {
      return;
    }
    if (fine != null) {
      _fine = fine;
    }
    _snapshot = _snapshotOf?.call(live) ?? FlipHudSnapshot.empty;
    _visible = !_snapshot.isEmpty;
    if (_visible) {
      _displayAxis = live;
    }
    // Only a LANDING re-times the slide. A modifier change re-renders
    // without moving the cursor, and letting that reset the interval
    // would size the next leg off a non-event.
    final position = _positionOf(_snapshot);
    if (position != _lastPosition) {
      final now = _clock();
      final previous = _lastLandedAt;
      _lastStepInterval = previous == null ? null : now.difference(previous);
      _lastLandedAt = now;
      _lastPosition = position;
    }
    final key = _snapshot.contentKey;
    if (key != null && key != _lastContentKey) {
      _tick();
    }
    _lastContentKey = key;
    notifyListeners();
  }

  /// The gesture is over: hold the picture briefly, then fade out — or, where
  /// it went no way, be gone: nothing was landed on to read, and what ended
  /// it may be the pen the hand put down (F-769).
  void end() {
    if (_axis == null && _displayAxis == null) {
      return;
    }
    final wentNoWay = _axis == FlipHudAxis.either;
    _axis = null;
    if (!_visible || wentNoWay) {
      _visible = false;
      _displayAxis = null;
      _anchor = null;
      notifyListeners();
      return;
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(holdAfterRelease, () {
      _hideTimer = null;
      _visible = false;
      notifyListeners();
      // Stay mounted for the fade, then let go of the anchor.
      _clearTimer?.cancel();
      _clearTimer = Timer(fadeOut, () {
        _clearTimer = null;
        _displayAxis = null;
        _anchor = null;
        notifyListeners();
      });
    });
    notifyListeners();
  }

  void _tick() {
    if (!_hapticsEnabled()) {
      return;
    }
    final now = _clock();
    final last = _lastTickAt;
    if (last != null && now.difference(last) < hapticCoalesce) {
      return;
    }
    _lastTickAt = now;
    // No platform branch on purpose: HapticFeedback rides
    // SystemChannels.platform, an OptionalMethodChannel, and the desktop
    // embedders answer NotImplemented — the call is a silent no-op there
    // rather than an error to guard against.
    _hapticTick();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hideTimer = null;
    _clearTimer?.cancel();
    _clearTimer = null;
    super.dispose();
  }
}
