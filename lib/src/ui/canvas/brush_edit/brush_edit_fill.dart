part of '../interactive_brush_edit_canvas_view.dart';

/// A range held for its gradient (I-160), the drag laying it once a press
/// is down — where it went down, and where the gradient runs to — and
/// what lands over it with it (I-190-Q6).
typedef _HeldForGradient = ({
  FillRange range,
  ({CanvasPoint from, CanvasPoint to})? drag,
  OverTheGradient? over,
});

/// The press that holds the fill: its pointer, where it came down — what
/// its mark's checker is pushed from (F-568) — and where it is now, the
/// range it covers where the press is now (I-160): null while the seed
/// reaches nothing —, and the floods asked for it that are still to be
/// told ([asked]; null where none is).
final class _FillPress {
  const _FillPress({
    required this.pointer,
    required this.from,
    required this.at,
    required this.range,
    this.asked,
  });

  final int pointer;
  final CanvasPoint from;
  final CanvasPoint at;
  final FillRange? range;
  final Future<void>? asked;

  /// How far the press has gone from where it came down.
  Offset get shift => Offset(at.x - from.x, at.y - from.y);

  /// This press, [at] where it is now with [asked] on their way.
  _FillPress movedTo(CanvasPoint at, Future<void>? asked) => _FillPress(
    pointer: pointer,
    from: from,
    at: at,
    range: range,
    asked: asked,
  );

  /// This press, holding [range].
  _FillPress holding(FillRange? range) => _FillPress(
    pointer: pointer,
    from: from,
    at: at,
    range: range,
    asked: asked,
  );
}

/// THE FILL — a press that holds its range, the dab that carries it, and
/// the pending commit that lands it — as its own object.
///
/// 🚨A collaborator carved out of `_InteractiveBrushEditCanvasViewState`
/// (the audit's SRP cut, 2026-09-02). It reaches the State through
/// `_state`.
class _BrushEditFill implements GradientRangeHold {
  _BrushEditFill(this._state);

  final _InteractiveBrushEditCanvasViewState _state;

  /// Whether [pointer] holds the fill.
  bool holds(int pointer) => _state._fillPress?.pointer == pointer;

  /// Whether one of [pointers] holds the fill.
  bool heldBy(Set<int> pointers) {
    final held = _state._fillPress;
    return held != null && pointers.contains(held.pointer);
  }

  /// [pointer] takes the fill at [at] (I-160-Q2 a): its range flooded and
  /// marked, laid at the lift ([lift]) — or, a range held for its gradient,
  /// the gradient dragged from here (I-160-Q5 「툭이던 뭐던 묻지않음 … 그냥
  /// 클릭시작하면 조작임」: whatever this press turns out to be).
  void press(int pointer, CanvasPoint at) {
    // 🚨The busy check lives HERE rather than at each caller. It used to sit
    // only in the pointer-down path, which was true while every fill ran
    // from there — a touch fill ran from the LIFT, so a pen fill and a
    // resting finger's lift could each pass a gate the other had already
    // walked through and land two commits for one intent.
    //
    // ⛔ONE PRESS HOLDS THE FILL, THE FIRST — a stroke's own law (a press
    // while `_activeDrawingPointer` is set draws nothing), now that a fill
    // is held as a stroke is: a later press retiring a held one would let
    // a palm landing on the glass take the pen's fill away. The one press
    // that retires another is a pen's or a mouse's over a finger's, and
    // the press reader does that before it gets here.
    if (_state._pendingFill != null || _state._fillPress != null) {
      return;
    }
    final held = _state._heldForGradient;
    if (held != null) {
      if (_gradientOn) {
        _state._fillPress = _FillPress(
          pointer: pointer,
          from: at,
          at: at,
          range: held.range,
        );
        _drag(held, from: at, to: at);
        return;
      }
      // The gradient was switched off since the range was picked: this
      // press picks anew — where the bucket is in hand to pick with.
      letGo();
    }
    if (_state.widget.fillRangeAt == null) {
      return;
    }
    _celMade = _state._celPress.runWithTheCelOf(pointer);
    _state._fillPress = _FillPress(
      pointer: pointer,
      from: at,
      at: at,
      range: null,
    );
    reach([at]);
  }

  /// The run begun by the press that picked the range in hand, where it
  /// made its cel — the landing joins it ([_asOneWithItsCel]).
  HistoryRun? _celMade;

  /// Runs [land], the fill's landing, as ONE step with the cel its press
  /// made: the cel was filed when the press came up, a step of its own
  /// (`AutoFrameForStroke.flushAutoFrameForStroke`), and the fill comes once
  /// the engine has told its range, so it cannot take the cel with it as a
  /// stroke does — the run takes that step for its own, as a text's does
  /// (`CelTextTool.beginRun`).
  ///
  /// ↩️They were two steps from the day a flood was no longer waited for
  /// ([reach]) till 2026-12-29.
  void _asOneWithItsCel(VoidCallback land) {
    final celMade = _celMade;
    _celMade = null;
    if (celMade == null) {
      land();
      return;
    }
    celMade
      ..adopt()
      ..write(land)
      ..end();
  }

  /// Whether the fill's gradient is on (`FloodFillOptions.gradient`).
  bool get _gradientOn =>
      _state.widget.fillGradient?.call().options.enabled ?? false;

  /// The held fill's press went [way] — every point the OS saw of a move,
  /// the newest last ([PenPath]): its range is the flood from where it is
  /// now — flooded again only past what the range reached, so a press
  /// resting in one region floods it once (TVPaint's 「이동할때마다 그게
  /// 바뀌고」). A continuous fill's range takes in the flood of every point
  /// of the way beside what it holds ([FillRange.joining]) instead. A press
  /// dragging a held range's gradient takes the gradient's end where the
  /// line from its start to the press runs to ([GradientLine.endOf]).
  ///
  /// 🗣️F-612 (유저 2026-11-18): 「연속으로 채울대상 고를때 렉걸리면 …
  /// 중간을 건너뛰어버리는 문제 … 일반 스트로크의 점이 ui 렉 상관없이 점
  /// 받는것처럼」 — a continuous fill took the newest point of a move alone,
  /// and the regions a press went through while the UI was busy were not
  /// its.
  ///
  /// The mark's checker goes with the press at every move, inside one
  /// region as across them ([FillRangeMark.shift]).
  ///
  /// 🚨ASKED, NOT WAITED FOR (card the-ui-isolate-still-waits-for-the-gpu-
  /// in-places W3, 공통 2026-11-25): a move's floods are asked behind the
  /// press's floods still to be told ([_flooded]), and the mark takes the
  /// range in the frame its last flood is told — none shown ahead of its
  /// answer and taken back (관제 11-25). ↩️Till 2026-11-25 every flood was
  /// waited for here, the UI standing for its rounds.
  void reach(List<CanvasPoint> way) {
    final held = _state._fillPress;
    if (held == null) {
      return;
    }
    final at = way.last;
    final gradient = _state._heldForGradient;
    final drag = gradient?.drag;
    if (gradient != null && drag != null) {
      // Runs where the shape tool's line from its start runs (F-641:
      // 「도형도구의 직선그리기같은것처럼. 사실상 같은규칙」).
      final to =
          _state.widget.gradientLine?.endOf(
            drag.from,
            at,
            pointer: held.pointer,
          ) ??
          at;
      _drag(gradient, from: drag.from, to: to);
      return;
    }
    final fillRangeAt = _state.widget.fillRangeAt;
    if (fillRangeAt == null) {
      _state._fillPress = held.movedTo(at, held.asked);
      _push(_state._fillPress!.shift);
      return;
    }
    final continuous = _state.widget.fillsContinuously?.call() ?? false;
    final points = continuous ? way : [at];
    late final Future<void> asked;
    asked = (held.asked ?? Future<void>.value()).then((_) async {
      await _flooded(held.pointer, points, continuous, fillRangeAt);
      final now = _state._fillPress;
      if (now != null && identical(now.asked, asked)) {
        _state._fillPress = now.movedTo(now.at, null);
      }
    });
    _state._fillPress = held.movedTo(at, asked);
    _push(_state._fillPress!.shift);
  }

  /// The floods at [points] of the press of [pointer], in turn, while it
  /// holds the fill: each point past what its range reaches flooded and
  /// told ([FillRangeAt]) — taken in beside the range where the fill is
  /// [continuous]; where not, in its place, and only where the press is
  /// now —, and the range marked where its region changed once the last is
  /// told.
  Future<void> _flooded(
    int pointer,
    List<CanvasPoint> points,
    bool continuous,
    FillRangeAt fillRangeAt,
  ) async {
    _FillPress? ours() {
      final held = _state._fillPress;
      return _state.mounted && held?.pointer == pointer ? held : null;
    }

    final kept = ours()?.range;
    for (final point in points) {
      final held = ours();
      if (held == null) {
        return;
      }
      final gone = !continuous && !identical(point, held.at);
      if (gone || (held.range?.covers(point) ?? false)) {
        continue;
      }
      // The seed and the axis come from the same pair the STROKE path
      // uses — this view's own position and its own guides. The seed is in
      // the space the pointer is in and the axis is the canvas's: the fill
      // reads one through the other ([fillRangeAt]'s `space`), as a
      // stroke's copies do.
      // ↩️The view's guides used to be carried into its own space, so both
      // were 「already in the space the pointer is in」.
      final found = _state._press.fillSpendsNothingAt(point)
          ? null
          : await _floodAt(fillRangeAt, point);
      final now = ours();
      if (now == null) {
        return;
      }
      final range = now.range;
      _state._fillPress = now.holding(
        !continuous || range == null
            ? found
            : found == null
            ? range
            : range.joining(found),
      );
    }
    // What the range lays is its region: one that did not change — none
    // found — leaves the mark's outline as it stands.
    final held = ours();
    if (held != null && !identical(held.range?.region, kept?.region)) {
      _mark(held.range, shift: held.shift);
    }
  }

  /// The range the fill's flood at [point] makes, once it is told — none
  /// where it was refused, the refusal reported as a press's throw is
  /// ([FlutterError.reportError]): the press goes on holding the fill.
  Future<FillRange?> _floodAt(
    FillRangeAt fillRangeAt,
    CanvasPoint point,
  ) async {
    try {
      return await fillRangeAt(point, _state.widget.guides.actingSymmetry);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'the fill',
          context: ErrorDescription('while a press of the bucket flooded'),
        ),
      );
      return null;
    }
  }

  /// The mark as it stands, its checker pushed [shift] — its outline not
  /// walked again ([FillRangeMark.shifted]).
  void _push(Offset shift) {
    final overlay = _state._overlay._overlayModel;
    final mark = overlay.fillRange;
    if (mark != null) {
      overlay.showFillRange(mark.shifted(shift));
    }
    _state.widget.fillGoesOn?.marks(_state._fillPress?.range, shift: shift);
  }

  /// The held fill lands what its range showed — the flood the press made,
  /// in the colour in hand, through the stroke a fill is ([_handleFillDabs]),
  /// whose result takes the mark's place in one notification.
  ///
  /// With the gradient on, the range is not laid but held, marked, for the
  /// press that lays its gradient; and that press's lift lands the
  /// gradient as it shows — the road a dragged shape lands by
  /// ([ShapeShow.land]).
  ///
  /// ⚠️A press whose floods are still to be told lands once they are, in
  /// the frame the last is ([reach]) — and holds the fill till then: a
  /// press meanwhile takes none ([press]).
  void lift() {
    final held = _state._fillPress;
    final asked = held?.asked;
    if (held == null || asked == null) {
      _lifted();
      return;
    }
    final letGo = _letGo = asked.then((_) {
      if (_state.mounted && _state._fillPress?.pointer == held.pointer) {
        _lifted();
      }
    });
    unawaited(
      letGo.whenComplete(() {
        if (identical(_letGo, letGo)) {
          _letGo = null;
        }
      }),
    );
  }

  /// The press let go of whose floods are still to be told ([lift]).
  Future<void>? _letGo;

  /// Lands the fill the hand let go of without its frame — for a save a
  /// person asks for and a close, which take what the hand has done
  /// (`LiveStrokeLanding`): now where its range is known, and as soon as it
  /// is where the engine still works it out.
  ///
  /// ↩️Till 2026-12-29 neither knew of it: the file was written without the
  /// fill, and a project with nothing else to lose closed on it unasked.
  LandedNow landLetGo() => (
    landed: _runPendingFillCommit(),
    coming: _letGo?.then((_) {
      _runPendingFillCommit();
    }),
  );

  /// [lift], every flood of the press told.
  void _lifted() {
    final held = _state._fillPress;
    _state._fillPress = null;
    final gradient = _state._heldForGradient;
    final drag = gradient?.drag;
    if (gradient != null && drag != null) {
      _state._heldForGradient = null;
      if (_state.widget.fillGradient?.call() == null) {
        _state._shapeShow.drop();
        _mark(null);
        return;
      }
      final laid = _laidOf(gradient);
      final onItsOwn = laid(gradient.range, _here);
      _landGoingOn(
        gradient.range,
        laid,
        () => _asOneWithItsCel(() => _state._shapeShow.landLaid(onItsOwn)),
        asOneStep: gradient.over?.asOneStep,
      );
      return;
    }
    final range = held?.range;
    if (range != null && _gradientOn) {
      _state._heldForGradient = (range: range, drag: null, over: null);
      return;
    }
    final dabs =
        range?.dabsIn(_state.widget.inputSettings().color) ??
        const <BrushDab>[];
    // A range that lays nothing covers no pixel, so it never marked one:
    // nothing is left to take away.
    if (range != null && dabs.isNotEmpty) {
      _handleFillDabs(range, dabs);
    }
  }

  /// Lands [onItsOwn], what this view's cel takes of [range], and what
  /// every other cel it comes out on does ([FillGoesOn]) — one step:
  /// [asOneStep]'s, where what lands on this one alone is two commits.
  void _landGoingOn(
    FillRange range,
    FillLaid laid,
    VoidCallback onItsOwn, {
    void Function(VoidCallback land)? asOneStep,
  }) {
    final goesOn = _state.widget.fillGoesOn;
    if (goesOn != null) {
      goesOn.lands(range, laid, onItsOwn: onItsOwn);
    } else if (asOneStep != null) {
      asOneStep(onItsOwn);
    } else {
      onItsOwn();
    }
  }

  /// A point of this view's own cel, on it.
  static CanvasPoint _here(CanvasPoint point) => point;

  /// How [held] is laid as it stands — its gradient where its drag has it,
  /// none before the drag — with what goes over it.
  FillLaid _laidOf(_HeldForGradient held) {
    final (range: _, :drag, :over) = held;
    return (range, at) {
      final gradient = range == null || drag == null
          ? null
          : _gradientArea(range, at(drag.from), at(drag.to));
      return over?.laid(gradient, at) ??
          (gradient == null ? null : areaLaid(gradient));
    };
  }

  /// A range laid in the colour in hand.
  ShapeLaid? _inTheColourInHand(
    FillRange? range,
    CanvasPoint Function(CanvasPoint point) _,
  ) {
    if (range == null) {
      return null;
    }
    final BrushEditCanvasInputSettings(:color, :blendMode) =
        _state.widget.inputSettings();
    return areaLaid((
      shape: (range, color),
      pieces: () => range.dabsIn(color),
      blend: blendMode,
      selection: () => _state.widget.selectionNow?.call(),
      ready: () => true,
    ));
  }

  /// The press is not this fill's any more — a second finger joined, or the
  /// gesture was cancelled. ⛔Nothing to undo, because nothing was drawn.
  ///
  /// A gradient's drag given up gives up the drag, not the range: a pinch
  /// between picking a range and laying its gradient is the canvas moved
  /// to lay it, and the range waits for the next press, marked again.
  void forgetPress() {
    _state._fillPress = null;
    final held = _state._heldForGradient;
    if (held != null && held.drag != null) {
      _wait((range: held.range, drag: null, over: held.over));
      return;
    }
    _mark(null);
  }

  /// [range] — an outline the shape fill or the shape tool closed — held
  /// for its gradient as the bucket's lift holds its flood ([lift]):
  /// marked, for the press that lays its gradient. What lands [over] it
  /// stays shown as the drag that closed the range showed it, over none.
  @override
  void hold(FillRange range, {OverTheGradient? over}) {
    _celMade = null;
    _wait((range: range, drag: null, over: over));
  }

  /// [held] waits for its gradient's drag: marked, with what goes over it
  /// shown over none — here, and on every other cel it comes out on.
  void _wait(_HeldForGradient held) {
    _state._heldForGradient = held;
    final laid = _laidOf(held);
    _state._shapeShow.showLaid(laid(held.range, _here));
    _mark(held.range);
    if (held.over != null) {
      _state.widget.fillGoesOn?.shows(held.range, laid);
    }
  }

  @override
  void land(FillRange range) {
    _celMade = null;
    final dabs = range.dabsIn(_state.widget.inputSettings().color);
    if (_state._pendingFill == null && dabs.isNotEmpty) {
      _handleFillDabs(range, dabs);
    }
  }

  @override
  bool get holdsARange => _state._heldForGradient != null;

  /// The fill lets go of all it holds — its press, and a range held for
  /// its gradient — laying nothing: the tool was put down, or the cel it
  /// held them on went, as a stroke in flight is let go then
  /// ([_InteractiveBrushEditCanvasViewState._endStrokeAfterTheFrame]).
  @override
  void letGo() {
    final holding =
        _state._fillPress != null || _state._heldForGradient != null;
    _state._fillPress = null;
    _state._heldForGradient = null;
    if (holding) {
      _state._shapeShow.drop();
      _mark(null);
    }
  }

  /// [held]'s gradient dragged [from] [to]: held so, and shown as it will
  /// land, with what lands over it — laid a share of each frame by the
  /// dragged shape's own show, put up when it is whole ([ShapeShow.show]).
  void _drag(
    _HeldForGradient held, {
    required CanvasPoint from,
    required CanvasPoint to,
  }) {
    final dragged = (
      range: held.range,
      drag: (from: from, to: to),
      over: held.over,
    );
    _state._heldForGradient = dragged;
    if (_state.widget.fillGradient?.call() == null) {
      return;
    }
    final laid = _laidOf(dragged);
    _state._shapeShow.showLaid(laid(held.range, _here));
    _state.widget.fillGoesOn?.shows(held.range, laid);
  }

  /// [range] under the gradient from [from] to [to] in the colours in hand
  /// — as an area a dragged shape is ([ShapeArea]): the same range under
  /// the same gradient is the same shape, asked for again for nothing.
  ShapeArea? _gradientArea(FillRange range, CanvasPoint from, CanvasPoint to) {
    final inHand = _state.widget.fillGradient?.call();
    if (inHand == null) {
      return null;
    }
    final input = _state.widget.inputSettings();
    final gradient = inHand.options.between(
      from,
      to,
      main: input.color,
      sub: inHand.sub,
    );
    return (
      shape: (range, gradient),
      pieces: () => range.piecesUnder(gradient),
      blend: input.blendMode,
      selection: () => _state.widget.selectionNow?.call(),
      // A held range is read whole as it is held.
      ready: () => true,
    );
  }

  /// [range] marked over the row it lands on ([FillRangeMark]) — cut by the
  /// selection as the fill will be ([promoteFillDabs]'s `selection`), its
  /// checker pushed [shift] ([FillRangeMark.shift]).
  void _mark(FillRange? range, {Offset shift = Offset.zero}) {
    final covered = range?.coveredWithin(_state.widget.selectionNow?.call());
    final mark = covered == null
        ? null
        : FillRangeMark(covered).shifted(shift);
    _state._overlay._overlayModel.showFillRange(
      mark == null || mark.isEmpty ? null : mark,
    );
    _state.widget.fillGoesOn?.marks(range, shift: shift);
  }

  /// 🚨★★★A FILL IS A STROKE OF ITS STAMP PIECES (유저 절대규칙 2026-09-17:
  /// 「보이는 중이랑 결과랑 절대로 다르면 안 되」). The tap makes the result
  /// tiles the commit will land (`promoteFillDabs`: the commit's own
  /// function, run now), shows them as the overlay's pre-blended tiles — a
  /// coordinate's picture, exact at every level — and commits them after
  /// the tap frame through the same landing a stroke takes at pen-up
  /// ([StrokeOnACel.landPromoted]): the pictures hand over, nothing
  /// is decoded twice, nothing settles.
  void _handleFillDabs(FillRange range, List<BrushDab> rawDabs) {
    final blend = _state.widget.inputSettings().blendMode;
    final dabs = [for (final dab in rawDabs) dab.underBlend(blend)];
    final surface = _state.widget.celNow();
    final promoted = promoteFillDabs(
      surface: surface,
      dabs: dabs,
      blendMode: blend,
      selection: _state.widget.selectionNow?.call(),
      layerId: _state.widget.layerId,
      pictureId: _state.widget.pictureId,
    );
    if (promoted.isEmpty) {
      // Nothing to land: outside the selection, or a no-op on these
      // pixels.
      _state._overlay.resetOverlay();
      _landGoingOn(range, _inTheColourInHand, () {});
      return;
    }
    _state._pendingFill = (
      range: range,
      dabs: dabs,
      base: surface,
      tiles: promoted,
    );
    _state._overlay.showResult(
      base: surface,
      blend: blend,
      tiles: promoted,
    );
    // Commit AFTER the tap frame renders, so the reveal and the commit's
    // frame overlap instead of stacking; the commit is a tile PUT of the
    // objects made above.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runPendingFillCommit();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Whether there was one to commit.
  bool _runPendingFillCommit() {
    final pending = _state._pendingFill;
    _state._pendingFill = null;
    if (pending == null || !_state.mounted) {
      return false;
    }
    _landGoingOn(
      pending.range,
      _inTheColourInHand,
      () => _asOneWithItsCel(
        () => _state._onTheCel.landResult(
          tiles: pending.tiles,
          dabs: pending.dabs,
          blend: _state.widget.inputSettings().blendMode,
          base: pending.base,
        ),
      ),
    );
    return true;
  }
}
