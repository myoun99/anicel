part of '../brush_canvas_panel.dart';

/// A TAP ON THE CANVAS — the press that may become a tool tap or a stamp,
/// the slop that decides it, the pointers holding an aim, and the drag
/// that carries a stamp along ([_StampTrail]). The panel stays the
/// widget that mounts them.
///
/// 🚨A collaborator carved out of `_BrushCanvasPanelState` (the audit's SRP
/// cut, Round 6, 2026-09-03). Measured before cutting: four fields of its
/// own and eight methods that are their only readers. It reaches the
/// panel through `_state`.
class _CanvasPanelTap {
  _CanvasPanelTap(this._state);

  final _BrushCanvasPanelState _state;

  /// The stamp's press and the trail its drag lays ([_StampTrail]).
  late final _StampTrail _trail = _StampTrail(this);

  /// Pointers that are DOWN and could drive a tool — the census's own
  /// count of who is holding the aim up.
  ///
  /// A press is a SPAN, not a moment, and several can overlap. The aim
  /// belongs to the span, so it survives until the last holder lifts:
  /// without this a second finger's up blanked the ring the first was
  /// still drawing with, and it returned only on that finger's next move
  /// — one flicker per staggered lift-off.
  final Set<int> _pointersHoldingAim = <int>{};

  /// Whether ANY holder still has the aim — pressed or merely present.
  /// One test for both kinds, so a departure of either sort cannot decide
  /// on its own that nobody is left.
  bool get aimIsHeld =>
      _pointersHoldingAim.isNotEmpty || _state._hoverDevicesInside.isNotEmpty;

  void beginCanvasPointer(PointerDownEvent event) {
    if (!AppInput.toolAcceptsPointer(event.kind)) {
      return;
    }
    _pointersHoldingAim.add(event.pointer);
  }

  /// A pointer's contact ended. For a pointer that reports its own exit,
  /// that means nothing — a mouse is still on the glass after a click,
  /// and forgetting here would blank its cursor until it moved again.
  /// For every other kind the contact WAS the presence.
  void endCanvasPointer(PointerEvent event) {
    // ⛔A pointer that may not WRITE the census may not erase it either —
    // and MEMBERSHIP is how we know that, not a fresh look at the setting.
    //
    // [AppInput.toolAcceptsPointer] reads the LIVE one-finger slot, so
    // re-asking it here puts a question about the PAST to a value that
    // can have moved since. Change the slot while a finger is down and
    // its id never leaves this set, which makes the clear below
    // unreachable for the life of the panel — D34 back, and silently.
    // The mirror order is no better: a finger that was never admitted
    // becomes acceptable on the way out and deletes the ring a hovering
    // pen owns.
    //
    // The set was written at DOWN, when the question was actually being
    // asked, so a navigating finger is simply not in it and the
    // standdown holds by construction.
    if (!_pointersHoldingAim.remove(event.pointer)) {
      return;
    }
    if (AppInput.pointerReportsItsOwnExit(event.kind)) {
      return;
    }
    if (aimIsHeld) {
      return;
    }
    _state._forgetCanvasPointer();
  }

  /// 🚨WHOEVER HEARS THE PRESS IS THE ONLY ONE WHO CAN DRAW IT (I-10) — and
  /// this is the press no tool layer hears: the tool's entrance took it, and
  /// there is no editing stack under it, or a cel whose row takes no strokes.
  /// It asks for its cel ONCE, so the shell makes one or says at the cursor
  /// why not (R26 #35).
  ///
  /// Every other press is heard below: the view draws on an editable cel,
  /// and on an empty one stands down in place and asks itself (F-61:
  /// 「자동생성은 되는데 **선이 안그려지고있음**」 — a listener cannot draw
  /// the press it makes a cel for, because the rest of a gesture goes to the
  /// path captured at the DOWN) — as the selection and text layers do in its
  /// stead. ↩️F-171 (「그 가장 처음 상태만 선이 안그어짐 … 다른 규칙 두지말고
  /// 법 완벽통일」): a project with no editing stack yet made its block here
  /// and the stroke did not start. The stack is there as long as the canvas
  /// is now (`_MainCanvasBrushHostState._coordinator`), so this speaks only
  /// on a row that takes no strokes — and in a panel with no stack of its
  /// own.
  ///
  /// ⛔The TOOL question is not asked here: it lives inside
  /// [BrushCanvasPanel.onPressNeedsCel], so the view's press and this one get
  /// the same answer rather than two copies of one predicate drifting apart.
  ///
  /// ↩️It was a translucent `Listener` around the whole panel
  /// (`MainCanvasBrushHost`), which made it an ancestor of every control on
  /// the canvas: a drag of the camera's box was told the row takes no
  /// strokes (F-377). It stands at the tool's entrance now
  /// ([_PanelBuild._toolEntrance]), where a press a control took never
  /// arrives.
  void pressNoLayerHears(PointerDownEvent event) {
    final ask = _state.widget.onPressNeedsCel;
    if (ask == null || _aLayerHearsThePress) {
      return;
    }
    // R27 #15: only a press that would DRAW earns it — a finger whose slot is
    // flip/pan/none is navigating, and telling it 「no frame here」 was noise
    // on every page flip. 🗣️I-15 follow-up (유저 2026-09-11): 「스페이스바
    // 하고 클릭하면 이거는 드로잉로직이 아니라 프레임이 존재하지 않는다는 메시지
    // 안뜨도록」 — nor a press the pan takes or a mapped button claims. The
    // same question the view's press asks ([canvasPressDraws]), with the tail
    // it knows.
    if (!canvasPressDraws(event, penTailActive: _state._toolHolds.penTail)) {
      return;
    }
    // Make the cel if it can be made, and explain the silence if it cannot
    // — ONE call, because it is one question.
    ask();
  }

  /// Whether a layer under the tool's entrance hears a press itself: the
  /// view on an editable cel, and the view — or the selection or text layer
  /// over it — on an empty one.
  bool get _aLayerHearsThePress {
    final panel = _state.widget;
    return panel.coordinator != null &&
        (!panel.celEditable || panel.rowAcceptsStrokes);
  }

  Positioned toolTapLayer() {
    return Positioned.fill(
      child: Listener(
        key: const ValueKey<String>('canvas-tool-tap-layer'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: _toolTapDown,
        // TS7 (유저: 클릭중이면
        // 색 바뀌도록 — 규칙
        // 간단하게): a MOVE is
        // the press verb
        // CONTINUING. The stamp
        // lays its next dab
        // where the spacing says;
        // the eyedropper samples
        // again, which is what
        // dragging a dropper
        // means everywhere else.
        //
        // The bucket cannot get
        // here — its tap handler
        // is null (R22-A sends
        // the dab through the
        // stroke pipeline), so
        // this layer is not even
        // _state.mounted for it and
        // "one fill per move
        // event" is structurally
        // impossible.
        onPointerMove: _toolTapMove,
        onPointerUp: _toolTapUp,
        onPointerCancel: _toolTapCancel,
      ),
    );
  }

  void _toolTapCancel(PointerCancelEvent event) {
    _tapLayerTouches.remove(event.pointer);
    _touchTap = null;
    if (event.pointer == _pressPointer) {
      _trail.drop();
    }
    _letGoOfPress(event.pointer);
  }

  void _toolTapUp(PointerUpEvent event) {
    // A tap that stayed
    // put resolves when
    // the finger leaves.
    if (_touchTap?.pointer == event.pointer) {
      _resolveTouchTap();
    }
    _tapLayerTouches.remove(event.pointer);
    _touchTap = null;
    if (event.pointer == _pressPointer) {
      _trail.end();
    }
    _letGoOfPress(event.pointer);
  }

  /// The pointer whose press this layer TOOK, for as long as it is down:
  /// the one a move continues the press verb for.
  ///
  /// ⛔A move alone never says whose it is. This layer hears every pointer
  /// that crosses it, so a press it had refused at its down — a mapped
  /// button's, the pan's — went on to sample colours all along its drag
  /// while the eyedropper was armed; and with the mapped buttons read by
  /// the panel ([_CanvasPanelMappedButtons]) a held pick would have picked
  /// twice a move, once there and once here.
  int? _pressPointer;

  void _letGoOfPress(int pointer) {
    if (pointer == _pressPointer) {
      _pressPointer = null;
    }
  }

  void _toolTapMove(PointerMoveEvent event) {
    if (event.pointer != _pressPointer) {
      return;
    }
    // The gesture
    // declares itself by
    // MOVING: crossing
    // the slop resolves
    // the waiting tap
    // where it was
    // pressed, and the
    // drag carries on
    // from there — the
    // stamp trails its
    // row, the dropper
    // keeps sampling.
    if (_touchTapPassedSlop(event)) {
      _resolveTouchTap();
    }
    if (_touchTap != null) {
      // Still undecided —
      // a sub-slop wobble
      // is not a drag.
      return;
    }
    _state._continuePressVerb(event);
  }

  void _toolTapDown(PointerDownEvent event) {
    // 🚨★★★**A PRESS THAT LANDED ON A CONTROL IS THAT CONTROL'S** — 유저
    // 2026-09-22: 「버튼에 오는 동작은 **무조건 버튼꺼야**」. The selection
    // layer above learned this the same day; this surface is the other
    // half of the canvas and answers it the same way, rather than waiting
    // for a control to float over IT and be reported separately.
    if (controlOwnsTap(event.pointer)) {
      return;
    }
    // PRIMARY contact only (R22-B):
    // the middle-button pan (the
    // ancestor gesture layer) used
    // to ALSO fire the tool here —
    // every pan click deposited a
    // stray fill, which is why one
    // fill sometimes took two undos.
    //
    // ↩️R28 #8 exempted the EYEDROPPER: under a mapped hold (pen barrel /
    // right-click) the held NON-primary button is what picks, and this
    // layer — mounted by the tool switch — was all that stood in such a
    // press's way, so the mapping switched the tool and then refused every
    // press (「제대로 작동하지도않고」). The panel reads mapped buttons itself
    // now, under this layer as under every other
    // ([_CanvasPanelMappedButtons]): a press with a mapped button down is
    // whatever that button is mapped to — the pick included — and never a
    // tool tap as well. Nor is a pen's TAIL, unless the pick it is mapped
    // to is this very tool ([canvasPressIsTheTools]).
    if (!canvasPressIsTheTools(
      event,
      tailsToolInHand: (tail) =>
          tail == CanvasPointerAction.eyedropper &&
          _state._brush.tool == CanvasTool.eyedropper,
    )) {
      return;
    }
    // TS9: and a finger
    // only drives a tool
    // while the one-finger
    // slot says draw. This
    // layer takes the pick
    // and the stamp, and
    // both were acting on
    // fingers in flip mode.
    if (!AppInput.toolAcceptsPointer(event.kind)) {
      return;
    }
    // 🚨A TOUCH WAITS —
    // see [_touchTap].
    // A SECOND finger
    // arriving while one
    // waits is the pinch
    // this exists for.
    if (event.kind == PointerDeviceKind.touch) {
      _tapLayerTouches.add(event.pointer);
      // A finger beside a pen's press is no press of its own — the pen's
      // Shift ([_stampShiftHeld]) or a palm — as beside a pen's stroke
      // (I-121-Q1). ↩️It took the press: the pen's drag stopped where it
      // landed, and its lift stamped a piece under it.
      if (_aPenPresses) {
        return;
      }
      if (_tapLayerTouches.length > 1) {
        // A tap still waiting was the first half of a pinch, and a pinch
        // continues no verb whichever of its fingers moves. A drag that
        // had already declared itself keeps its press: the newcomer is a
        // resting palm (PEN-12 #4, the stroke's law).
        if (_touchTap != null) {
          _touchTap = null;
          _pressPointer = null;
        }
        return;
      }
      _pressPointer = event.pointer;
      _touchTap = (
        pointer: event.pointer,
        canvas: _state._viewportState.canvasPointOf(event),
        local: event.localPosition,
      );
      return;
    }
    _pressPointer = event.pointer;
    toolTapHandler()!(_state._viewportState.canvasPointOf(event));
  }

  /// The tap action for the active NON-PAINTING tool; null while a
  /// painting tool is active, and while the content takes no tool input
  /// ([BrushCanvasPanel.toolInputEnabled]) — no tap layer mounts then.
  void Function(CanvasPoint point)? toolTapHandler() {
    if (!_state.widget.toolInputEnabled) {
      return null;
    }
    switch (_state._brush.tool) {
      case CanvasTool.brush:
      case CanvasTool.eraser:
      // The selection/move tools mount their own drag layer, not the tap
      // layer. The CUT variants ride that same layer (canvasToolSelects),
      // and the STAMP variant paints, so none of them want a tap handler
      // here either.
      case CanvasTool.select:
      case CanvasTool.move:
      case CanvasTool.cut:
      // The shape fill rides the same drag layer as select and cut — one
      // outline, three things to do with it.
      case CanvasTool.fillShape:
      // I-69: and a fourth — the shape tool draws what the drag traces.
      case CanvasTool.shape:
      // R9-rest: a press sets a text or takes hold of one, and a drag does
      // too — the text tool mounts a layer of its own for both.
      case CanvasTool.text:
        return null;
      case CanvasTool.cutWhole:
        // The whole cut runs from its settings (I-163): a press on the
        // canvas does nothing with it, and the layer this mounts takes the
        // press so that the drawing view under it starts no stroke.
        // ↩️It had no layer, and a drag under it painted the brush
        // (found 2026-11-17, I-110's eyedropper sweep).
        return (_) {};
      case CanvasTool.cutStamp:
        // Click = drop the held piece, centred here, committed at once.
        // Photoshop, Clip Studio and TVPaint agree on the immediate part:
        // none of them float a pasted or stamped piece behind a confirm
        // step. That is also what keeps this tool out of the confirm
        // button's state machine.
        final slot = _state.widget.cutPieceSlot;
        if (slot == null ||
            (_state.widget._editableCoordinator == null &&
                _state.widget.contentMarks == null)) {
          return null;
        }
        return (point) =>
            _trail.press(slot.piece, point, shift: _stampShiftHeld);
      case CanvasTool.eyedropper:
        return eyedropperPick(_pressPointer);
      case CanvasTool.fill:
        // R22-A: fill taps are handled by the interactive view's stroke
        // pipeline (fillRangeAt) — the result tiles on the tap frame, and the
        // same primary-button discipline as strokes. No tap layer.
        return null;
      case CanvasTool.guide:
        // The guide tool drags HANDLES, not points on the cel — it mounts
        // its own layer in the viewport overlay, like the selection tools.
        return null;
    }
  }

  /// THE EYEDROPPER'S PICK at a point on the canvas — the tool's own tap,
  /// every sample of its drag, and what a button held for it does all along
  /// its press (유저 확정, one law for every dropper: 「클릭중이면 색 바뀌도록
  /// … 같은법으로. 드래그중 계속샘플」). Null where this canvas has nothing
  /// to sample, or nowhere to send a colour.
  ///
  /// ⛔ONE SPACE FOR A PICK (I-36): the sampler reads the CANVAS, the space
  /// the tap and the hover swatch ask in. ↩️A held button's pick used to
  /// arrive from inside the draw-through wrap, in the posed layer's
  /// artwork, and was carried back out through the pose; read by the panel
  /// it is on the canvas to begin with.
  ///
  /// [pointer] is whose press picks: all of it from the picture its first
  /// pick was made on ([_BrushCanvasPanelState._holdReadingFor]).
  void Function(CanvasPoint point)? eyedropperPick(int? pointer) {
    final sample = _state._colourAt;
    final pick = _state.widget.onEyedropperPick;
    if (sample == null || pick == null) {
      return null;
    }
    return (point) {
      if (pointer != null) {
        _state._holdReadingFor(pointer);
      }
      final color = sample(point);
      _lateAsked = null;
      if (color != null) {
        pick(color);
      } else {
        _pickOnceHere(point, pick);
      }
    };
  }

  /// The pick waiting for its colours — the last one made.
  Object? _lateAsked;

  /// Picks at [point] once the colours on their way are here
  /// ([BrushCanvasPanel.coloursComing]), unless another pick was made
  /// meanwhile.
  void _pickOnceHere(CanvasPoint point, ValueChanged<int> pick) {
    final coming = _state.widget.coloursComing?.call();
    if (coming == null) {
      return;
    }
    final asked = _lateAsked = Object();
    unawaited(
      coming.then((_) {
        final color = _state.mounted && identical(_lateAsked, asked)
            ? _state._colourAt?.call(point)
            : null;
        if (color != null) {
          pick(color);
        }
      }),
    );
  }

  /// The held [piece] centred on [onCanvas] — a point on the CANVAS — as
  /// each row a press names takes it, on its own artwork where that row
  /// shows the point ([PieceStamp.onTheRow]): what a click there lands, and
  /// so what the ghost there shows
  /// ([_BrushCanvasPanelState._showStampGhost]).
  ///
  /// One dab per distinct centre: rows are mostly unplaced and a range is
  /// mostly one row, so a posed piece is resampled once and the door cuts
  /// it once.
  BrushDab? Function(LayerPlacement? placement) pieceCentredOn(
    CutPiece piece,
    CanvasPoint onCanvas, {
    required double opacity,
  }) {
    final atCentre = <CanvasPoint, BrushDab>{};
    return (placement) {
      final centre = _state._selectionSeat.pointOnARow(onCanvas, placement);
      return centre == null
          ? null
          : atCentre.putIfAbsent(
              centre,
              () => buildCutStampDab(
                piece: piece,
                center: centre,
                opacity: opacity,
              ),
            );
    };
  }

  /// 🚨★★★A TOUCH TAP RESOLVES ON THE LIFT OR ON THE SLOP, NEVER ON THE
  /// TOUCH — the fill's law (#1277), now the tap layer's too.
  ///
  /// 유저 2026-08-27: 「1핑거 드로잉모드일때 다른 툴도 비슷한 문제 있을거
  /// 같은데 … **손가락이 동시에 착지하는게 불가능하니까** … 그런 비슷한
  /// 방식으로 통일하는게 **근본통일**같은데」.
  ///
  /// Two fingers never land on the same millisecond, so a pinch begins as a
  /// lone contact. The app's answer to that has never been a timer — a
  /// gesture DECLARES ITSELF BY MOVING, and a touch stroke owns the screen
  /// only once it crosses [InteractiveBrushEditCanvasView
  /// .kTouchStrokeCommitSlop]. The stamp and the eyedropper fired on the
  /// press instead, so the first finger of every two-finger undo dropped a
  /// piece or repainted the colour.
  ///
  /// ⛔Not 「fire, then take it back when the second finger shows」 —
  /// [[no-optimistic-commit-then-revert]], 유저: 「한 프레임 보이는 건 무조건
  /// 걸린다」. Nothing happens until the gesture has said what it is.
  ///
  /// ★ONE RULE FOR BOTH TOOLS, which is the 근본통일 asked for: a tap that
  /// stays put resolves when the finger leaves, and one that moves resolves
  /// the moment it crosses the slop — so the eyedropper still samples all
  /// the way along a drag (TS7) and the stamp still trails a row of pieces.
  /// Pen and mouse never wait: they cannot be half of a pinch.
  ({int pointer, CanvasPoint canvas, Offset local})? _touchTap;

  /// The fingers this layer is holding right now.
  ///
  /// 🚨THE ONE ANSWER to 「is this still the user's own single gesture」, and
  /// it has to be a COUNT rather than 「is a tap already waiting」. Measured:
  /// with the waiting-tap flag as the only guard, the second finger cleared
  /// the pending tap and the THIRD armed a fresh one — a three-finger redo
  /// stamped a piece on its way past. The view's stroke path words it the
  /// same way: no new gesture starts until every finger lifts, so a quick
  /// pinch never leaves marks.
  ///
  /// ⛔This layer absorbs its pointers above the canvas, so the ink census
  /// ([CanvasTouchContacts]) never sees them — asking it here would be a
  /// second answer that reads zero through the very gesture it is meant to
  /// catch. Measured too: removing that check changed no behaviour at all.
  final Set<int> _tapLayerTouches = <int>{};

  /// Runs the waiting tap at the point it was pressed. Harmless when
  /// nothing is waiting — a tap that turned out to be a pinch was dropped
  /// when the second finger landed, so there is nothing left to refuse.
  void _resolveTouchTap() {
    final pending = _touchTap;
    if (pending == null) {
      return;
    }
    _touchTap = null;
    toolTapHandler()?.call(pending.canvas);
  }

  /// Whether [event] has carried the waiting tap far enough to have
  /// declared itself a drag rather than half of a pinch.
  bool _touchTapPassedSlop(PointerEvent event) {
    final pending = _touchTap;
    return pending != null &&
        pending.pointer == event.pointer &&
        (event.localPosition - pending.local).distance >=
            InteractiveBrushEditCanvasView.kTouchStrokeCommitSlop;
  }

  void dragStampTo(CanvasPoint point) {
    if (!canvasToolStamps(_state._brush.tool)) {
      return;
    }
    _trail.dragTo(point, shift: _stampShiftHeld);
  }

  /// Whether the press under way is a pen's — or a mouse's: anything but a
  /// finger's ([_tapLayerTouches]).
  bool get _aPenPresses =>
      _pressPointer != null && !_tapLayerTouches.contains(_pressPointer);

  /// Whether the stamp's constraint is held now: its key
  /// ([ToolModifier.constrain], F-714-Q4 a), or a finger resting beside a
  /// pen's press, behind the switch a stroke's finger has
  /// ([CanvasTouchContacts.aFingerHoldsAStrokesShift]).
  ///
  /// 🗣️I-121-Q1 (유저 2026-10-22): 「손가락도 — 세는 곳을 하나로 묶고
  /// 나서」 — the answer read 「펜으로 끄는 스탬프에 한해 … 손가락으로 끄는
  /// 스탬프는 지금처럼 두 번째 손가락 = 핀치」: a finger's press takes none.
  bool get _stampShiftHeld =>
      ToolModifier.constrain.isHeld ||
      (_aPenPresses &&
          CanvasTouchContacts.aFingerHoldsAStrokesShift(_pressPointer));
}

/// THE STAMP'S TRAIL — a press of the stamp lays the held piece, and the
/// drag it begins lays a row of them along the hand, each the stamp's
/// spacing on from the last ([BrushToolState.cutStampSpacing]) — and the
/// whole drag is ONE undo, as a stroke is.
///
/// 🗣️I-121 (유저 2026-10-21): 「잘라내기 도구의 스탬프도 쉬프트 누른동안 법
/// 통일해서 스냅. 떼면 스냅 끝남.」 — the stroke's lock ([StrokeLock]), as
/// the lasso took it (I-110: 「프리핸드로 하는 모든것들도 스냅되도록. 최대한
/// 법 통일」): Shift's eight ways and the line a hold kept while it is held,
/// the snapping perspectives' rays where it is not. On the CANVAS, where a
/// press is read; the row's own artwork is where the spacing is measured.
///
/// 🗣️a-stamp-drag-undoes-a-stamp-at-a-time-Q1 (유저 2026-11-19): 「한 끌기 =
/// 한 되돌리기(획처럼)」 — and recorded as a stroke is (관제 2026-11-19, the
/// brush's law: one landing per cel, every stamp of the drag in it). While
/// the hand moves, the cel you stand on shows what each move laid, written
/// raw and recorded nowhere ([_show]); the lift lands the whole trail
/// through the piece door as one step — that cel as it shows, its undo the
/// picture the press found there ([_StampDrag.pressed]), and the other cels
/// of a range taking the trail then.
///
/// ↩️Each stamp was a step of its own — twelve stamps, twelve undos — from
/// the trail's first cut (1900500eb) through the piece door (7bd94c5c1);
/// nobody had asked for it. ↩️Then each stamp still landed as a step, and
/// the lift folded them (`foldSince`, fd4191ec2 — gone since): measured
/// 2026-11-19 on the Surface over eight cels, a 5% spacing laid 480 stamps
/// in a 1.7 s drag that took 6 s, pushed all that came before it out of the
/// history's 200 steps and was left 480 undos; 1% froze for 22 s.
///
/// Carved out of [_CanvasPanelTap] (11-17) when the drag's one door to the
/// window ([CanvasDragInFlight]) took that class past six hundred lines.
class _StampTrail {
  _StampTrail(this._tap);

  final _CanvasPanelTap _tap;

  _BrushCanvasPanelState get _state => _tap._state;

  /// The drag in flight ([_StampDrag]). Null between drags.
  _StampDrag? get _drag => _held;

  /// ⛔The one door [_drag] is written by: a stamp's drag in flight is
  /// waited out by the window's held keys and the mapped buttons
  /// ([CanvasDragInFlight]), and they hear of it here.
  set _drag(_StampDrag? drag) {
    _held = drag;
    CanvasDragInFlight.report(this, active: drag != null);
  }

  _StampDrag? _held;

  /// A press of the stamp at [point]: [piece] is laid there, and the drag
  /// it may begin is armed. Pressed under the hold that kept a line, it is
  /// laid on that line (I-121), as a stroke's press is — [shift] held now.
  void press(CutPiece? piece, CanvasPoint point, {required bool shift}) {
    final line = _state._shiftLine..heldNow(shift);
    final pressed = line.onTheLine(point);
    final ground = piece == null
        ? null
        : _state.widget.contentMarks == null
        ? _StampsOnTheCel.pressedAt(_tap, pressed)
        : _StampsOnTheContent.pressedAt(_state, pressed);
    if (piece == null || ground == null) {
      return;
    }
    // A press is also the start of a possible drag, and the drag
    // measures its spacing from the stamp the press lays.
    final drag = _StampDrag(
      lock: StrokeLock(
        guides: _state.widget.guides ?? CutGuides.empty,
        start: pressed,
        zoom: _state._viewportState._viewport.zoom,
        line: line,
      ),
      piece: piece,
      opacity: _state._brush.cutStampOpacity,
      ground: ground,
      lastCenter: ground.onTheRow(pressed)!,
    );
    _drag = drag;
    ground.lay(drag, [pressed]);
  }

  /// The hand at [point], [shift] held now: what the lock lays from the
  /// last stamp on.
  void dragTo(CanvasPoint point, {required bool shift}) {
    final lock = _drag?.lock;
    if (lock != null) {
      _along(lock.follow(point, shift: shift));
    }
  }

  /// The hand has lifted: what the drag's lock still holds is laid
  /// ([StrokeLock.finish]), the trail lands as one step, and the drag is
  /// over.
  void end() {
    final drag = _drag;
    if (drag != null) {
      _along(drag.lock.finish());
    }
    _land(goingAway: false);
  }

  /// The drag is over with nothing more laid — a cancel. What it laid
  /// lands all the same, one step.
  void drop() => _land(goingAway: false);

  /// The canvas going away under a drag: what it laid lands, one step, at
  /// once — no window stands over a panel on its way out, and it is not
  /// rebuilt.
  void leave() => _land(goingAway: true);

  /// The trail, landed as ONE step ([_StampGround.land]) — and the drag
  /// over.
  void _land({required bool goingAway}) {
    final drag = _drag;
    _drag = null;
    drag?.ground.land(goingAway: goingAway);
  }

  /// The drag's stamps along [points], on the canvas, each the stamp's
  /// spacing on from the last.
  ///
  /// The remainder of the travel is deliberately NOT carried: the next
  /// move continues from the last stamp that was laid, so a slow drag and
  /// a fast one lay the same number of stamps over the same distance.
  void _along(List<CanvasPoint> points) {
    final drag = _drag;
    if (drag == null) {
      return;
    }
    final centres = <CanvasPoint>[];
    for (final point in points) {
      // The trail is laid on the row's own artwork, as the press was, so the
      // spacing is a share of the piece's own size in its own pixels.
      final to = drag.ground.onTheRow(point);
      if (to == null) {
        break;
      }
      final along = cutStampCentersAlong(
        piece: drag.piece,
        from: drag.lastCenter,
        to: to,
        spacing: _state._brush.cutStampSpacing,
      );
      for (final centre in along) {
        // Back on the canvas, where the other rows of a range read it from.
        centres.add(drag.ground.onTheCanvas(centre));
      }
      if (along.isNotEmpty) {
        drag.lastCenter = along.last;
      }
    }
    if (centres.isNotEmpty) {
      drag.ground.lay(drag, centres);
    }
  }
}

/// What a stamp's drag lands on, read at its press.
abstract interface class _StampGround {
  /// [point] of the canvas on the artwork the spacing is measured on — the
  /// row's, or the cel's under the press.
  CanvasPoint? onTheRow(CanvasPoint point);

  /// [onTheRow]'s way back.
  CanvasPoint onTheCanvas(CanvasPoint point);

  /// [drag]'s piece laid at each of [centres], on the canvas — one at the
  /// least —, and shown.
  void lay(_StampDrag drag, List<CanvasPoint> centres);

  /// What was laid, landed as one step — at once, the panel [goingAway].
  void land({required bool goingAway});
}

/// THE CELS OF THE CUT YOU STAND ON under a stamp's drag: every cel the
/// ladder names takes the trail through the piece door.
final class _StampsOnTheCel implements _StampGround {
  _StampsOnTheCel._(
    this._tap, {
    required this.stamp,
    required this.ground,
    required this.standing,
    required this.pressed,
  });

  /// The ground under a press at [pressed], on the canvas — landed on the
  /// row's own artwork where the row shows the press
  /// (a-marquee-on-a-posed-row): the piece is the row's pure pixels, so it
  /// lands in the row's own coordinates. None where the row shows none of
  /// it, or no edit may begin.
  static _StampsOnTheCel? pressedAt(_CanvasPanelTap tap, CanvasPoint pressed) {
    final state = tap._state;
    final coordinator = state.widget.coordinator;
    // Laid on the cel as it stands — where its picture reads.
    if (coordinator == null ||
        state._selectionSeat.pointOnTheRow(pressed) == null ||
        !state._anEditMayBegin()) {
      return null;
    }
    final standing = coordinator.frameStore.canonicalKeyOf(
      coordinator.activeFrameKey,
    );
    return _StampsOnTheCel._(
      tap,
      stamp: state._stampLaying([]),
      ground: state._pieceGround(coordinator),
      standing: standing,
      pressed: coordinator.currentSurfaceOf(standing),
    );
  }

  final _CanvasPanelTap _tap;

  _BrushCanvasPanelState get _state => _tap._state;

  /// Every stamp laid so far, press first ([PieceStamp.laid]).
  final PieceStamp stamp;

  final PieceGround ground;

  /// The cel you stand on, as the door keys it.
  final BrushFrameKey standing;

  /// The picture [standing] held at the press — what an undo of the trail
  /// puts back there ([land]).
  final BitmapSurface pressed;

  @override
  CanvasPoint? onTheRow(CanvasPoint point) =>
      _state._selectionSeat.pointOnTheRow(point);

  @override
  CanvasPoint onTheCanvas(CanvasPoint point) =>
      _state._selectionSeat.pointOnTheCanvas(point);

  /// Through the piece door ([_BrushCanvasPanelState._landStamp]) on the
  /// ground its press read — one landing per cel, every stamp in it.
  ///
  /// 🚨ON MORE THAN ONE CEL, BEHIND THE APP'S WAIT WINDOW (F-551 · F-566 ·
  /// F-615 — [takeBehindTheWaitWindow]): the other cels of a range take the
  /// whole trail here, a cel at a time, the window's percent theirs. 🔬Taken
  /// at once, the lift held the UI for 16.6 s at a 1% spacing over eight
  /// cels of S5_BA, 3.4 s at 5% (Surface, 2026-11-19).
  @override
  void land({required bool goingAway}) {
    if (_state.widget.coordinator == null || stamp.laid.isEmpty) {
      return;
    }
    // The cel you stand on lands as it shows, its undo the picture the
    // press found there; the others take every stamp now. ⚠️Anything else
    // written on that cel since the press undoes with the trail — a key
    // held down in a drag is the drag's ([CanvasDragInFlight]).
    final landing = _state._landStamp(
      stamp,
      ground: ground,
      shown: (cel: standing, before: pressed),
      rebuild: !goingAway,
    );
    if (goingAway) {
      landing.step();
      return;
    }
    unawaited(
      takeBehindTheWaitWindow(
        _state.context,
        landing,
        window: AppWaitWindow.working(
          editorActionLabel(EditorActionIds.toolCutStamp),
        ),
        blocks: ground.cels,
      ),
    );
  }

  /// The held piece laid at each of [centres] — points on the CANVAS, which
  /// every row the trail lands on takes on its own artwork, where that row
  /// shows it ([_CanvasPanelTap.pieceCentredOn]): kept for the lift, and
  /// shown on the cel you stand on now.
  @override
  void lay(_StampDrag drag, List<CanvasPoint> centres) {
    final laid = [
      for (final centre in centres)
        _tap.pieceCentredOn(drag.piece, centre, opacity: drag.opacity),
    ];
    stamp.laid.addAll(laid);
    _show(laid);
  }

  /// What one move [laid], written on the cel you stand on as the lift will
  /// land it there — the same door, asked for that cel alone
  /// ([pieceLandings]) — and raw: the lift's step is what records it.
  void _show(List<PieceOnTheRow> laid) {
    final coordinator = _state.widget.coordinator;
    if (coordinator == null) {
      return;
    }
    final shown = pieceLandings(
      coordinator: coordinator,
      ground: ground.on(
        standing,
        coordinator.frameStore.canonicalKeyOf,
      ),
      stamp: PieceStamp.along(
        laid: laid,
        blend: stamp.blend,
        description: stamp.description,
      ),
      cacheInvalidationSink: _state.widget.cacheInvalidationSink,
    )[standing];
    if (shown != null) {
      _state._rebuild(shown.landing.execute);
    }
  }
}

/// CONTENT THAT IS NOT ONE CEL under a stamp's drag — a sheet: each view the
/// piece comes to takes its own part, as a shape's drag has it
/// ([ContentMarks.targetsAt]). A move's stamps land as they are laid, in the
/// one step the drag has open.
final class _StampsOnTheContent implements _StampGround {
  _StampsOnTheContent._(
    this._state,
    this._seats,
    this._onTheRow,
    this._onTheCanvas,
  ) : _refuse = _state._refusalsUnder(_state._onTheScreen),
      _step = _state.widget.historyManager?.gestures.open('Stamp');

  /// The ground under a press at [pressed], on the panel's canvas — none
  /// where nothing there takes a mark.
  static _StampsOnTheContent? pressedAt(
    _BrushCanvasPanelState state,
    CanvasPoint pressed,
  ) {
    final seats = state._seatsAt(
      pressed,
      pressed: true,
      onTheScreen: state._onTheScreen,
    );
    if (seats.isEmpty || seats.first.onTheCel(pressed) == null) {
      return null;
    }
    final onTheRow = GuideTransform.of(
      (point) => seats.first.onTheCel(point) ?? point,
    );
    final back = onTheRow.back;
    return back == null
        ? null
        : _StampsOnTheContent._(state, seats, onTheRow, back);
  }

  final _BrushCanvasPanelState _state;
  final List<_ShapeSeat> _seats;
  final GuideTransform _onTheRow;
  final GuideTransform _onTheCanvas;
  final _Refusals? _refuse;
  final HistoryLine? _step;

  @override
  CanvasPoint? onTheRow(CanvasPoint point) => _onTheRow.apply(point);

  @override
  CanvasPoint onTheCanvas(CanvasPoint point) => _onTheCanvas.apply(point);

  @override
  void lay(_StampDrag drag, List<CanvasPoint> centres) {
    for (final seat in _seats) {
      final area = _state._stampsIn(seat, centres, (
        piece: drag.piece,
        opacity: drag.opacity,
        blend: _state._brush.cutStampBlendMode,
      ));
      if (area != null) {
        seat.show.land(area);
      }
    }
    for (final centre in centres) {
      _refuse?.call(_outlineAt(centre, drag.piece), inside: true);
    }
  }

  /// [piece]'s box centred on [centre], on the panel's canvas.
  List<CanvasPoint> _outlineAt(CanvasPoint centre, CutPiece piece) {
    final at = _onTheRow.apply(centre);
    final across = piece.stampWidth / 2;
    final down = piece.stampHeight / 2;
    return [
      for (final (x, y) in [
        (-across, -down),
        (across, -down),
        (across, down),
        (-across, down),
        (-across, -down),
      ])
        _onTheCanvas.apply(CanvasPoint(x: at.x + x, y: at.y + y)),
    ];
  }

  @override
  void land({required bool goingAway}) => _step?.close();
}

/// A stamp's drag in flight ([_StampTrail._drag]): all of it read at the
/// press — the piece, its opacity, and what it lands on — so that what the
/// lift lands is what the hand was shown.
class _StampDrag {
  _StampDrag({
    required this.lock,
    required this.piece,
    required this.opacity,
    required this.ground,
    required this.lastCenter,
  });

  /// The path's lock (I-121).
  final StrokeLock lock;

  final CutPiece piece;

  final double opacity;

  final _StampGround ground;

  /// Where the last stamp was laid, on the artwork the ground measures on.
  CanvasPoint lastCenter;
}
