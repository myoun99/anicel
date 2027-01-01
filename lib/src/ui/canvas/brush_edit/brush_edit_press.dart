part of '../interactive_brush_edit_canvas_view.dart';

/// WHAT A POINTER MEANS HERE — the touch census that turns a second
/// finger into navigation, the mapped button this view stands down for or
/// erases with, the fill tap, and the press that is none of those and
/// therefore starts a stroke.
///
/// 🚨A collaborator carved out of `_InteractiveBrushEditCanvasViewState`
/// (the audit's SRP cut, Round 7, 2026-09-05). The four `Listener`
/// callbacks and the shared multi-touch listener are its entry points; it
/// reaches the view through `_state`.
///
/// ⚠️It owns the two fields NOTHING else read — the live touch contacts
/// and the navigation latch. The rest
/// (`_activeDrawingPointer`, the touch-stroke pair, the fill tap slot)
/// stay on the State because the stroke, overlay and fill collaborators
/// read them too.
class _BrushEditPress {
  _BrushEditPress(this._state);

  final _InteractiveBrushEditCanvasViewState _state;

  /// Live touch contacts. A second finger switches the interaction to
  /// viewport navigation (handled by the panel's gesture layer): the
  /// in-progress stroke is cancelled without committing, and no new stroke
  /// starts until every finger lifts — a quick pinch never leaves marks.
  final Set<int> _activeTouchPointers = <int>{};
  bool _multiTouchNavigation = false;

  /// Whether a finger holds the stroke's Shift now: one resting on the
  /// glass that is not the one drawing, for as long as it rests (I-61-Q3) —
  /// asked only while [AppInputSettings.strokeFingerModifier] is on, so that
  /// with it off nothing of this runs at all (유저: 「off하면 확실하게 제거」).
  bool get aFingerHoldsShift => CanvasTouchContacts.aFingerHoldsAStrokesShift(
    _state._activeDrawingPointer,
  );

  /// Whether the stroke's constraint is held now — its key
  /// ([ToolModifier.constrain], F-714-Q4 a), or a finger.
  bool get constrainHeld => ToolModifier.constrain.isHeld || aFingerHoldsShift;

  /// R26 #5: a second finger landed SOMEWHERE on the ink surfaces — maybe
  /// on a sibling view, whose pointer this view will never see. A live
  /// sub-slop touch stroke here is really the first half of a pinch, so
  /// it stands down exactly as it would for a local second contact.
  void handleSharedMultiTouch() {
    final drawingPointer = _state._activeDrawingPointer;
    if (drawingPointer == null ||
        !_activeTouchPointers.contains(drawingPointer)) {
      return; // No touch stroke here (a pen stroke keeps drawing).
    }
    if (_state._touchStrokeCommitted) {
      return; // A committed line survives extra fingers (PEN-12 #4).
    }
    _multiTouchNavigation = true;
    _state._stroke.endStrokeInput();
    _state._overlay.resetOverlay();
  }

  /// The APP-WIDE touch census's verdict on this press: true when it takes
  /// the press and nothing further down happens.
  bool _touchCensusTakesThePress(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) {
      return false;
    }
    // PEN-12 #4: a finger draws exactly when the ONE-FINGER touch slot
    // says draw (the old control/draw mode collapsed into the slot);
    // otherwise the panel's gesture layer owns every touch.
    if (!AppInput.touchDraws) {
      return true;
    }
    _activeTouchPointers.add(event.pointer);
    CanvasTouchContacts.add(event.pointer);
    // R26 #5: the census is APP-WIDE — the timesheet mounts one ink
    // view per sheet window, so the second finger often lands on a
    // SIBLING view. Counting locally let both of them draw.
    if (CanvasTouchContacts.count < 2) {
      return false;
    }
    final drawingPointer = _state._activeDrawingPointer;
    final touchStroke =
        drawingPointer != null && _activeTouchPointers.contains(drawingPointer);
    // PEN-12 #4: a COMMITTED stroke survives extra fingers — palm
    // rests and habitual pinches must never vanish a live line. The
    // newcomer is simply ignored (no navigation, no modifier).
    if (touchStroke && _state._touchStrokeCommitted) {
      return true;
    }
    _multiTouchNavigation = true;
    // A waiting FILL tap goes with them, and for the same reason: the
    // first finger turned out to be the start of a pinch. Nothing was
    // drawn and nothing entered history, so this is a forget rather
    // than an undo — which is the whole point of making the fill wait.
    // A pen's or a mouse's held fill stays, as their stroke does below.
    if (_state._fill.heldBy(_activeTouchPointers)) {
      _state._fill.forgetPress();
    }
    // Discard only a SUB-SLOP touch stroke — the first finger turned
    // out to be the start of a pinch, not a stroke (both fingers
    // landed together). A stylus/mouse stroke keeps drawing: extra
    // touch contacts alongside it are palm rests.
    if (touchStroke) {
      _state._stroke.endStrokeInput();
      _state._overlay.resetOverlay();
    }
    return true;
  }

  /// A pointer event of a press this view could not hear, as the panel's
  /// listener heard it ([CanvasToolHolds.handOver]): one that erases, and
  /// landed on the layer another tool lays over this view. It comes in
  /// through the handler its own kind comes in through, placed in this
  /// view's box, so the stroke it makes is the stroke a heard press makes.
  void handedOver(PointerEvent event) {
    final box = _state.context.findRenderObject();
    if (box is! RenderBox || !box.attached) {
      return;
    }
    final toHere = Matrix4.tryInvert(box.getTransformTo(null));
    if (toHere == null) {
      return;
    }
    final here = event.transformed(toHere);
    switch (here) {
      case PointerDownEvent():
        pointerDown(here);
      case PointerMoveEvent():
        pointerMove(here);
      case PointerUpEvent():
        pointerUp(here);
      case PointerCancelEvent():
        pointerCancel(here);
    }
  }

  void pointerDown(PointerDownEvent event) {
    _state._toolHolds.heardByTheView.add(event.pointer);
    // (No deferred stroke commit to land first: pen-up commits inside its
    // own event now — R25-④'s one-frame deferral existed to hide a
    // synchronous re-materialize that the promotion round deleted.)
    if (_touchCensusTakesThePress(event)) {
      return;
    }

    // A press parked for the cel it made goes on when that cel is here; one
    // that made none goes on now where a cel stands (a press the pan takes,
    // a tool that marks nothing), and nowhere where none does.
    if (_state.widget.marksMakeTheirCel &&
        (_state._celPress.pressAsksForACel(event) ||
            !_state.widget.editable)) {
      return;
    }

    // PEN-7a: the CANVAS mapping for standard secondary inputs. Pen
    // side/barrel buttons, the S-Pen button and the mouse right button
    // all arrive as the RIGHT-CLICK bit; the pen upper button and the
    // wheel click as the MIDDLE bit. On canvas the user assigns what
    // they do (Input Settings ▸ Canvas); everywhere else the OS meaning
    // of the input rules untouched. The hold temporarily switches the
    // TOOL (the shared tool-switch path — cursor/panels follow free);
    // release springs back or keeps it per the mapping.
    // The pen TAIL settles first: it is a state rather than a press, and
    // a live tail hold suppresses the button rows below. Its erase has to
    // reach this stroke's settings snapshot directly — the tool switch it
    // requests is asynchronous, and the stroke starts now.
    _state._overlay.syncPenTailMapping();
    var mappedErase = _state._toolHolds.penTailErases;
    // 🚨A PRESS THE PAN TAKES IS NOT THIS VIEW'S — the first reading of
    // [canvasPressDraws], which the empty cel's press already made
    // ([_BrushEditCelPress.pressAsksForACel]) and this one did not: one
    // algorithm written twice, and the copies had parted.
    // The 「이동」 key (I-15) stands this view down through `ViewHoldGate`,
    // and a gate takes effect a REBUILD after the key. A press in the same
    // frame as the key still arrives here; it asked about mapped buttons
    // and the primary contact and nothing about the key, so over a cel a
    // stroke began — and the gesture layer above, seeing a stroke, did not
    // pan (the-pan-key-then-an-instant-press-draws, 2026-10-08: found by
    // the 타임라인/콘티 session when the app came to open ON a cel).
    // ↩️I-88: and the 「회전」 key's press, for the same reason.
    if (canvasPressMovesTheView(canvasPressButtons(event))) {
      return;
    }
    final mapping = canvasMappingFor(
      event,
      penTailActive: _state._toolHolds.penTail,
    );
    if (mapping != null) {
      // 🚨A mapped press that does not DRAW is not this view's. The pan is
      // the panel's viewport gesture layer's, and the pick, the history
      // verbs and 「none」 are its mapped buttons' — read where every press
      // on the canvas passes, so they answer under every tool and with no
      // cel (F-299). This view only stands down, so no stroke competes.
      //
      // ↩️It acted on all of them here, on its way down, and so they
      // answered only where this view hears a press.
      if (!canvasMappedActionDraws(mapping.action) ||
          _multiTouchNavigation ||
          _state._activeDrawingPointer != null ||
          _state._hold.buttonHoldsTheTool) {
        return;
      }
      // The eraser hold takes the tool, and the stroke that starts with
      // this same press erases through its own settings.
      _state._hold.holdEraser(event.pointer, mapping.release);
      mappedErase = true;
    }

    if (!mappedErase &&
        (_multiTouchNavigation ||
            _state._activeDrawingPointer != null ||
            !canvasPrimaryDown(canvasPressButtons(event)))) {
      return;
    }

    // 🚨F-196: a press that would DRAW asks the row first, so a row that
    // takes no strokes shows no line at all — the fill and the stroke
    // below are both drawing. The mapped verbs that are not drawing — an
    // undo, an eyedropper hold — never came this far (the panel's). The
    // host explains the refusal (`MainCanvasBrushHost`'s listener speaks
    // for 「a row that takes no strokes」), so nothing is said twice.
    if (!_state.widget.rowAcceptsStrokes) {
      return;
    }

    // The pasteboard is EVERY tool's input boundary (user feedback +
    // Flash parity): strokes, the eyedropper and fill taps all work on
    // off-canvas artwork; only the pasteboard wall stops them.
    final canvasPosition = _state._canvasPositionFromLocal(event.localPosition);

    // Then the CEL: drawn on as it stands, where its picture reads — the
    // shell's window up over it where it would not
    // ([InteractiveBrushEditCanvasView.anEditMayBegin]). A fill beyond the
    // wall spends nothing, so it asks nothing.
    if (!fillSpendsNothingAt(canvasPosition) &&
        !(_state.widget.anEditMayBegin?.call() ?? true)) {
      return;
    }

    // FILL tap (R22-A / R23, a stroke of one dab since 2026-09-17): the
    // flood's result tiles become the overlay's pictures on the tap frame,
    // and the commit itself DEFERS past it — the finished fill shows while
    // the commit's tile put runs behind a complete picture, and lands the
    // same tile objects with their pictures already made. (The R22-A
    // live-raster blend re-snapshotted and re-decoded thousands of 128px
    // overlay tiles — the 8K settle-frame stall.)
    if (_pressAsFillTap(event, canvasPosition)) {
      return;
    }

    _state._stroke.beginStroke(
      event,
      canvasPosition,
      mappedErase: mappedErase,
    );
  }

  /// A press the armed FILL spends on nothing: it lands beyond the
  /// pasteboard wall, where no fill reaches.
  ///
  /// ONE answer for both of the fill's readers — the press that fills, and
  /// the press on an empty cell that would first make the cel to fill into
  /// (fill-beyond-wall-notice, 2026-09-29: that one asked for a cel without
  /// looking where it landed, so a press that did nothing still made a
  /// block, or said 「프레임이 존재하지 않습니다」). ⛔The fill's alone: a
  /// stroke that starts beyond the wall can still come inside it. ⛔Nor a
  /// press on a range held for its gradient: it drags the gradient, which
  /// starts wherever it starts (I-160-Q5 「그냥 클릭시작하면 조작임」).
  bool fillSpendsNothingAt(CanvasPoint canvasPosition) =>
      _state.widget.fillRangeAt != null &&
      !_state._fill.holdsARange &&
      !_state._isInsidePasteboard(canvasPosition);

  /// With the fill tool armed the press IS the fill: off the pasteboard
  /// it does nothing, else it HOLDS the fill — its range marked where the
  /// press is, laid at the lift ([_BrushEditFill.press]). And with a range
  /// held for its gradient — the bucket's, or an outline the shape fill
  /// closed ([GradientRangeHold]) — the press drags its gradient. True
  /// when consumed.
  bool _pressAsFillTap(PointerDownEvent event, CanvasPoint canvasPosition) {
    if (_state.widget.fillRangeAt != null || _state._fill.holdsARange) {
      // Off-canvas fill taps flow through: the default (stage-bounded)
      // raster answers null for them, the extended raster fills — the
      // fill's own boundary options decide, not the pointer.
      // The busy half of this used to be here too; it now lives in
      // [_BrushEditFill.press], which is the only place that can be sure.
      if (fillSpendsNothingAt(canvasPosition)) {
        return true;
      }
      // 🚨★★★A FILL RESOLVES ON THE LIFT, NOT ON THE TOUCH.
      //
      // 유저 2026-08-27, iPhone: 「필 툴인 채로 … undo가 작동안함. 브러시툴
      // 에서는 잘 작동함. 1핑거 플립모드로 전환하면 또 잘 작동함」 — a
      // two-finger undo tap put its FIRST finger down, the fill committed a
      // history entry nobody asked for, and the undo that followed spent
      // itself on that instead of on the user's work.
      //
      // ★The law is already here, thirty lines up: when a second finger
      // arrives, a touch stroke that has not passed slop is DISCARDED —
      // "the first finger turned out to be the start of a pinch, not a
      // stroke". That branch is exactly why the brush tool works and this
      // one did not: a zero-length stroke has nothing to commit, while the
      // fill had already flooded, revealed and queued its commit.
      //
      // ⛔The fix cannot be 「commit, then undo it when the second finger
      // shows」 — [[no-optimistic-commit-then-revert]], 유저: 「한 프레임
      // 보이는 건 무조건 걸린다」. So the REVEAL waits with the commit; a
      // tap that turns out to be a pinch never draws anything at all.
      //
      // ↩️Pen and mouse filled at once on the press — 「they cannot be half
      // of a pinch, and the instant reveal is the whole point of R22-A」 —
      // until I-160-Q2 a (유저 2026-11-04 「바꾼다 — 누르는 동안 미리보기,
      // 떼면 채움」): every pointer holds the fill now, its range marked
      // while it is down, so one press is one law whatever presses.
      //
      // 🚨A PEN OR A MOUSE RETIRES A FINGER'S HELD FILL — a finger resting
      // on the glass took the fill on its touchdown, and the pen is the
      // intent: one intent, one fill. ↩️「A fill going out RETIRES any armed
      // tap, whoever armed it」 while only a finger's tap waited. ⛔Not the
      // other way: a palm landing while the pen holds the fill takes
      // nothing ([_BrushEditFill.press] — the first press holds it).
      if (event.kind != PointerDeviceKind.touch &&
          _state._fill.heldBy(_activeTouchPointers)) {
        _state._fill.forgetPress();
      }
      _state._fill.press(event.pointer, canvasPosition);
      return true;
    }
    return false;
  }

  void pointerMove(PointerMoveEvent event) {
    _state._celPress.resumePressThatMadeTheCel(event);
    if (!_state.widget.editable) {
      return; // Standing down: inert, exactly as when nothing was built.
    }
    // A held fill's range follows the press (I-160 — TVPaint's 「이동할때마다
    // 그게 바뀌고」). ⛔Before the drawing-pointer gate: a fill press never
    // becomes the drawing pointer.
    if (_state._fill.holds(event.pointer)) {
      _state._fill.reach([
        for (final point in PenPath.eventsOf(event))
          _state._canvasPositionFromLocal(point.localPosition),
      ]);
      return;
    }
    if (event.pointer != _state._activeDrawingPointer) {
      return;
    }
    final touchStrokeDown = _state._touchStrokeDownPosition;
    if (!_state._touchStrokeCommitted &&
        touchStrokeDown != null &&
        (event.localPosition - touchStrokeDown).distance >=
            InteractiveBrushEditCanvasView.kTouchStrokeCommitSlop) {
      _state._touchStrokeCommitted = true;
    }

    _takeSamples(PenPath.eventsOf(event));
  }

  /// Each point the OS saw, at its own time, into the line ([PenPath]):
  /// what it reads, then where it is.
  void _takeSamples(Iterable<PointerEvent> points) {
    for (final point in points) {
      final read = _state._pressure.noteSample(
        point,
        opening: _state._opening.pressureUnread,
      );
      StrokeTimes.sampled(
        point.timeStamp,
        byReport: PenPath.isByReport(point),
      );
      _state._stroke.takeSample(
        (
          at: point.timeStamp,
          position: _state._canvasPositionFromLocal(point.localPosition),
          seen: point.localPosition,
        ),
        read: read,
      );
    }
  }

  void pointerUp(PointerUpEvent event) {
    _state._toolHolds.heardByTheView.remove(event.pointer);
    // A TAP on an empty cel is a dot, so the press still begins here — and
    // then this same event ends it: one dab, one undo entry.
    _state._celPress.resumePressThatMadeTheCel(event);
    if (_state._celPress.liftedBeforeItsCel(event)) {
      return;
    }
    if (!_state.widget.editable) {
      _discardPress(event.pointer);
      return;
    }
    _releasePointer(event.pointer);
    // The press that held the fill lifted with nobody having joined it:
    // the fill lands where it showed. ⛔BEFORE the drawing-pointer gate
    // below — a fill press never becomes the drawing pointer, so that gate
    // would drop it.
    if (_state._fill.holds(event.pointer)) {
      _state._fill.lift();
      return;
    }
    if (event.pointer != _state._activeDrawingPointer) {
      return;
    }
    // The points the OS merged into the lift are the line's last
    // stretch; the lift's own point is where the pen left, as it was.
    final lift = PenPath.eventsOf(event);
    _takeSamples(lift.take(lift.length - 1));

    landActiveStroke();
  }

  /// Ends whatever the pen is in the middle of and puts it on the cel —
  /// the landing a pen-up performs. Answers whether anything landed.
  /// Published as a [StrokeLander] while the view is mounted.
  ///
  /// 🚨★★★**THE ORDER IS THE WHOLE THING, WHICH IS WHY IT HAS A NAME.**
  /// Steps that each depend on the one before, and every one of them was a
  /// bug once: the samples still waiting for the contact's first readings
  /// land first, so everything after sees the whole stroke; the snap
  /// settles on that travel; the commit reads the rasterizer's tiles so
  /// dabs still waiting on the per-frame flush must be blended first; and
  /// the input teardown comes last because the steps above read the state
  /// it clears.
  ///
  /// ⛔**So a second caller must not re-write these steps — it calls THIS.**
  /// A save that landed the stroke its own way would be the same algorithm
  /// implemented twice, and the copy would drift on the first of those
  /// steps that anybody improved. That is not hypothetical here: this
  /// sequence already carries separate fixes in its ordering.
  ///
  /// ⚠️Safe to call with no stroke in flight — it answers false and
  /// touches nothing, so a caller never has to ask first (and cannot ask
  /// wrongly).
  ///
  /// 🗣️**A STABILISED LINE ENDS WHERE THE PEN LIFTED** (유저 2026-10-20,
  /// F-418-Q2 「과거 결정 무시해도됨. 클튜는 100으로 하면 선을 떼면 바로 뗀
  /// 자리까지 선이 감」): the line still behind the pen goes straight to it.
  /// ↩️H45 (2026-09-28) had it end where the brush was — H45-Q1 「따라잡지
  /// 않는다 — 선은 붓이 있던 자리에서 끝난다」, against 「펜업시 마지막
  /// 진행방향에 선이 하나 생겨. 정밀하게 멈추고 뗀건데도」 — while the brush
  /// hung a rope behind a pen held still. The line that replaced the rope
  /// keeps closing on a resting pen, so a pen stopped precisely has been
  /// reached before it lifts.
  ///
  /// ⛔Nor while one is landing already: what the stroke lands is an edit
  /// where its own step makes the block it is on, and an edit lands the
  /// stroke first (`HistoryManager.onBeforeAnEdit`).
  bool landActiveStroke() {
    if (_state._activeDrawingPointer == null || _landing) {
      return false;
    }
    _landing = true;
    try {
      return _landIt();
    } finally {
      _landing = false;
    }
  }

  bool _landing = false;

  bool _landIt() {
    StrokeSteps.lifted();
    // Whatever still waits for the contact's first readings lands first
    // (H43), and the line then goes to where the pen lifted — both before
    // the lock settles, which sees the whole travel.
    _state._opening.stopWaiting();
    _state._stroke.finishSteadying();
    // A stroke can lift before it travelled far enough to name a ray; the
    // lock settles on the best guess it has rather than swallowing a short
    // flick.
    final lock = _state._strokeLock;
    if (lock != null) {
      for (final locked in lock.finish()) {
        _state._stroke.drawTo(locked);
      }
    }
    _state._stroke.finishTheCurve();
    // The whole line is down now, and it is laid again where its 後補正
    // smooths it (F-418-Q7) or its 抜き takes its end out
    // (brush-in-and-out-Q2) — before the commit reads the tiles.
    _state._stroke.layAgainAtLift();

    final hadDabs = _state._dabs?.laid.isNotEmpty ?? false;
    var landed = false;
    try {
      if (hadDabs) {
        // The commit reads the rasterizer's tiles — blend any dabs still
        // waiting on the per-frame flush first.
        _state._overlay.flushPendingOverlayDabs();
        _state._stroke.commitStroke();
        landed = true;
        StrokeSteps.landed(together: _state._picturesUp);
      }
    } finally {
      // 🚨F-196: the stroke ENDS whether or not its commit landed. A commit
      // that threw skipped this, and the live stroke never let go — the
      // session refused every seek while it thought the pen was down
      // (유저: 「타임라인이 잠금상태? 룰러쪽 드래그 안먹는데」), and this view
      // refused every new press while it held the drawing pointer.
      _state._stroke.endStrokeInput();
      // A commit that landed dropped the overlay with it; one that did not
      // drops it here, since nothing it shows was kept.
      if (!landed) {
        _state._overlay.resetOverlay();
      }
    }
    return hadDabs;
  }

  void pointerCancel(PointerCancelEvent event) {
    _state._toolHolds.heardByTheView.remove(event.pointer);
    if (_state._celPress._pendingCelPress?.down.pointer == event.pointer) {
      _state._celPress._pendingCelPress = null;
    }
    if (_aCancelLandsItsStroke(event.pointer)) {
      // The cancel's own point is no reading of the pen's: the line ends at
      // the last one the OS gave.
      _releasePointer(event.pointer);
      landActiveStroke();
      return;
    }
    _discardPress(event.pointer);
  }

  /// 🗣️A LINE THE OS TAKES BACK LANDS WHERE IT GOT TO (유저 2026-12-12, the-
  /// first-touch-strokes-after-turning-on-touch-drawing-vanish-midway-on-
  /// the-ipad-Q1: 「남긴다 — 거둬 간 자리까지 그린 획을 그대로 착지」): iPadOS
  /// and Android take a touch back as a palm, under a pen come near, or
  /// into a system gesture, and the line drawn so far went with it. It is
  /// PEN-12b's law by another door — a committed stroke never vanishes for
  /// a palm — so a touch stroke still inside its commit slop, a dot that
  /// may be the first half of a pinch, goes as it would for a second
  /// finger. A pen's and a mouse's line lands the same.
  ///
  /// ↩️A cancel discarded every stroke from the first input code
  /// (c03a8533f, 2026-06-26) — Flutter's habit, nobody's decision.
  bool _aCancelLandsItsStroke(int pointer) =>
      _state.widget.editable &&
      pointer == _state._activeDrawingPointer &&
      (!_activeTouchPointers.contains(pointer) ||
          _state._touchStrokeCommitted);

  /// The ending a press gets when nothing it did may land — a cancel of a
  /// press that drew nothing to keep ([_aCancelLandsItsStroke]), or a lift
  /// over a cel that went away under the pen: a waiting fill tap is
  /// forgotten, the pointer's bookkeeping goes, and a stroke in flight ENDS
  /// without landing.
  ///
  /// 🚨F-232 (유저 2026-09-29: 「어느 순간 언두가 안먹히는상황이있음」): both
  /// endings stood behind [InteractiveBrushEditCanvasView.editable], so a
  /// stroke whose cel went away before the pen lifted never ended. The host
  /// went on believing the pen was down and refused every seek — and an
  /// undo whose edit lay on another frame walks there first (I-41), so each
  /// press walked nowhere and took nothing back: F-196's 「locked timeline」
  /// by another door. The pointer's own bookkeeping stayed behind the same
  /// gate, holding a touch in the app-wide census and a mapped tool hold.
  void _discardPress(int pointer) {
    // A cancelled fill press is a fill that never lands — the lift's branch
    // lands it instead. Ordering against the release below is free: this
    // writes only the fill's press, which none of the release steps read.
    if (_state._fill.holds(pointer)) {
      _state._fill.forgetPress();
    }
    _releasePointer(pointer);
    if (pointer != _state._activeDrawingPointer) {
      return;
    }

    _state._stroke.endStrokeInput();
    _state._overlay.resetOverlay();
  }

  /// THIS POINTER IS GONE — the bookkeeping both endings of a press owe,
  /// whether the pointer lifted or was cancelled: its place in the touch
  /// census, and the tool mapping it was holding. What each ending does
  /// BESIDES this (a lift runs the fill tap and commits the dabs; a cancel
  /// forgets the tap and discards) is the two laws, and they stay at the
  /// callers.
  void _releasePointer(int pointer) {
    _forgetTouchPointer(pointer);
    _state._hold.releaseMappedHold(pointer);
  }

  void _forgetTouchPointer(int pointer) {
    _activeTouchPointers.remove(pointer);
    CanvasTouchContacts.remove(pointer);
    if (_activeTouchPointers.isEmpty) {
      _multiTouchNavigation = false;
    }
  }

  /// R26 #5: a view disposed mid-touch never sees its pointer-up — its
  /// contacts must leave the app-wide census or ink stays blocked.
  void releaseTouchContacts() {
    CanvasTouchContacts.removeAll(_activeTouchPointers);
  }
}
