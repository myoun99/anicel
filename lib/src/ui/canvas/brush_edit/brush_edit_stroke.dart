part of '../interactive_brush_edit_canvas_view.dart';

/// THE STROKE — beginning it under the press, advancing it to the next
/// point (through the guides that snap it), the spacing the active brush
/// wants, ending its input and committing it — as its own object.
///
/// 🚨A collaborator carved out of `_InteractiveBrushEditCanvasViewState`
/// (the audit's SRP cut, 2026-09-02). It reaches the State through
/// `_state` and rebuilds through `_rebuild`.
class _BrushEditStroke {
  _BrushEditStroke(this._state);

  final _InteractiveBrushEditCanvasViewState _state;

  /// The pen's line as Clip Studio curves it through its points (F-749):
  /// made at pointer-down where the settings say so
  /// ([AppInputSettings.curvesFastStrokes]), none otherwise, and fed AFTER
  /// the lock.
  StrokeCurve? _curve;

  /// A stroke begins under [event]: the pointer is ours, the settings are
  /// the tool's (or the eraser's on a mapped tail), the stabiliser, the
  /// snap session, the symmetry, the dynamics and the ground mixer are
  /// armed, the overlay opens, and the first dabs go out — from
  /// [_onTheShiftLine] of [pressed].
  void beginStroke(
    PointerDownEvent event,
    CanvasPoint pressed, {
    required bool mappedErase,
  }) {
    StrokeSteps.pressed();
    _state._activeDrawingPointer = event.pointer;
    // The press at the time the OS saw it ([PenPath]): every point of
    // the line is on the clock its moves are, and its first too.
    final press = PenPath.eventsOf(event).last;
    PenIntoTheLine.pressed(press.timeStamp);
    final canvasPosition = _onTheShiftLine(pressed);
    _beginUncommitted(event);
    final strokeSettings = _settingsOfAPress(mappedErase: mappedErase);
    _state._activeStrokeInputSettings = strokeSettings;
    StrokeTimes.pressed(
      by: event.kind.name,
      size: strokeSettings.size,
      at: press.timeStamp,
      byReport: PenPath.isByReport(press),
    );
    _state._opening.startContact(
      _state._pressure.noteSample(press, opening: true),
    );
    _arm(
      strokeSettings,
      at: canvasPosition,
      // ONE PRESS, ONE ROLL OF THE DICE: the stroke's spacing, scatter and
      // jitter come from its press, on every cel it runs on into
      // ([StrokeGoesOn]).
      dice: Object.hash(event.pointer, event.timeStamp),
    );
    // A press off the pasteboard lays nothing down; the stroke's first dab
    // comes where a move crosses in. The line starts steadying either way,
    // when the press is painted: with the readings it is painted with, the
    // first a held press waited for and not the stand-in it was taken with
    // — and the line the pen draws starts there with them.
    _state._opening.press(
      () {
        _startSteadying(
          strokeSettings,
          at: canvasPosition,
          startedAt: press.timeStamp,
        );
        _state._drawn = [(position: canvasPosition, readings: _readings)];
        _paintPress();
      },
      taken: (
        at: press.timeStamp,
        position: canvasPosition,
        seen: press.localPosition,
      ),
      lands: _BrushEditOpening.landsOf(event.kind),
    );
    StrokeSteps.armed();
  }

  /// PEN-12 #4: a TOUCH stroke starts UNCOMMITTED — until it crosses the
  /// touch slop a simultaneous second finger may still turn the pair
  /// into navigation (cancelling only an invisible dot); once committed
  /// the stroke owns the screen and extra fingers are ignored.
  void _beginUncommitted(PointerDownEvent event) {
    _state._touchStrokeDownPosition = event.kind == PointerDeviceKind.touch
        ? event.localPosition
        : null;
    _state._touchStrokeCommitted = false;
  }

  /// The stroke's settings snapshot — every downstream dab reads it, so
  /// the mapped-eraser substitution here flips the WHOLE stroke. The
  /// substitution forces the BLEND to erase too (R27 #4 in passing): the
  /// eraser tool locks its mode, but this path kept the brush's — a
  /// mapped-erase press with a separable brush blend would have taken
  /// the commit's blend branch and PAINTED instead of erasing.
  BrushEditCanvasInputSettings _settingsOfAPress({required bool mappedErase}) {
    final settings = _state.widget.inputSettings();
    return mappedErase
        ? settings.copyWith(erase: true, blendMode: BrushBlendMode.erase)
        : settings;
  }

  /// [pressed] on the line the hold kept, where the pen's press falls across
  /// it ([ShiftLine], I-121) — or as it is, with Shift let go or no line
  /// kept. Asked once the pen is the stroke's, so the finger drawing it is
  /// no Shift.
  CanvasPoint _onTheShiftLine(CanvasPoint pressed) {
    final line = _state.widget.shiftLine
      ?..heldNow(_state._press.constrainHeld);
    return line?.onTheLine(pressed, space: _state.widget.guideSpace) ??
        pressed;
  }

  /// The pointer a stroke the TOOL lays wears: none of a real pointer's
  /// numbers, which count up from zero.
  static const int _toolsOwnStroke = -1;

  /// A stroke the TOOL lays (I-69) OPENS: the brush's settings are taken,
  /// and the overlay opens in its blend. No pointer is under it and no pen:
  /// it is laid at the one pressure its start is given ([startToolStrokeAt]).
  ///
  /// 🚨Open is not IN FLIGHT. A shape the hand is still dragging is laid
  /// under its outline as this stroke ([_BrushEditShapeShow]) and is no
  /// stroke yet — the host hears nothing, and a save lands nothing of it,
  /// as it lands nothing of a dragged area — until it lands
  /// ([flyToolStroke]).
  void openToolStroke() {
    final strokeSettings = _state.widget.inputSettings();
    _state._activeStrokeInputSettings = strokeSettings;
    _state._onTheCel.open(strokeSettings);
  }

  /// The open stroke STARTS at [canvasPosition] — and starts again from
  /// nothing there for a dragged shape's newest path, while its last is
  /// still on screen (I-69-Q4ⓒ): what it stands on is made afresh
  /// ([_armItsOwn]) and what it laid goes — its dabs, those queued, its
  /// rasterized tiles. Nothing on screen does.
  ///
  /// Nothing is laid here. Its first dab is its first advance's, which
  /// finds no dab before it and lays the start of its segment, turned the
  /// way the segment runs ([advanceStrokeTo]). A pen's press lays a dab of
  /// its own because a pen that never moves has still pressed; a path
  /// always goes on.
  ///
  /// ⚠️Nothing steadies it and nothing snaps it, and not because anything
  /// here says so: its points go straight to [advanceStrokeTo], past the
  /// stabiliser and the perspective snap a pen's samples pass through
  /// ([takeSample], [advanceStrokeThroughGuides]). A stroke the tool lays
  /// goes where it was told.
  ///
  /// Every dab of it reads [pressure], as a pen held at it the whole way
  /// would: full for a shape, which no pen pressed, and the last stroke's
  /// for the line from it ([ShapeShow.landStroke]).
  ///
  /// Its path is the tool's before it is laid, and so is its [length]: it
  /// comes in and goes out as it goes ([BrushInAndOutAlong]) — where a
  /// pen's stroke goes out only when it is laid again at the lift
  /// ([layAgainAtLift]).
  void startToolStrokeAt(
    CanvasPoint canvasPosition, {
    required int dice,
    required double pressure,
    required double length,
  }) {
    _armItsOwn(
      _state._activeStrokeInputSettings!,
      at: canvasPosition,
      dice: dice,
      length: length,
    );
    _state._readings = _state._readings.withPressure(pressure);
    _state._overlay.letGoOfWhatWaits();
    _state._standOnTheCel();
  }

  /// The tool's stroke goes IN FLIGHT: [_toolsOwnStroke] stands in for the
  /// pointer and the host hears of it — for the length of the ONE call
  /// that lands it ([_BrushEditPress.landActiveStroke], which asks whether
  /// a stroke is in flight by asking for its pointer; no pointer event is
  /// heard in between).
  void flyToolStroke() {
    _state._activeDrawingPointer = _toolsOwnStroke;
    _state._touchStrokeDownPosition = null;
    _state._touchStrokeCommitted = false;
    _state.widget.onActiveStrokeChanged?.call(
      StrokeInFlight.of(_state._activeStrokeInputSettings!),
    );
  }

  /// THE PEN'S STROKE IS ARMED — everything it stands on before its first
  /// dab: the host hears that one is in flight, the snap, the symmetry, the
  /// dynamics and the ground mixer are made for it from [strokeSettings],
  /// and the overlay opens in its blend. The stabiliser starts on the press
  /// ([_startSteadying]).
  void _arm(
    BrushEditCanvasInputSettings strokeSettings, {
    required CanvasPoint at,
    required int dice,
  }) {
    _state.widget.onActiveStrokeChanged?.call(
      StrokeInFlight.of(strokeSettings),
    );
    _armAfresh(
      strokeSettings,
      at: at,
      dice: dice,
    );
  }

  /// The pen's stroke stands on nothing yet at [at]: what is its own is made
  /// afresh, the overlay opens on the cel as it stands, and the live tiles
  /// and the dabs queued for them go — at the press, and again for a line
  /// laid anew at the lift ([layAgainAtLift]), which the host still sees
  /// as the one stroke it heard of. A line laid anew is [length] long.
  void _armAfresh(
    BrushEditCanvasInputSettings strokeSettings, {
    required CanvasPoint at,
    required int dice,
    double? length,
  }) {
    _armItsOwn(
      strokeSettings,
      at: at,
      dice: dice,
      length: length,
    );
    _state._onTheCel.open(strokeSettings);
    _state._overlay.letGoOfWhatWaits();
    _state._standOnTheCel();
    _state.widget.goesOn?.begins(
      strokeSettings,
      (at: at, dice: dice, length: length),
    );
  }

  /// What a stroke stands on that is its OWN — the snap, the dice, and the
  /// dabs it lays ([BrushStrokeDabs]) — made afresh from [strokeSettings].
  /// The stabiliser is the pen's ([_startSteadying]). [length] is the whole
  /// line's, where it is known before it is laid.
  void _armItsOwn(
    BrushEditCanvasInputSettings strokeSettings, {
    required CanvasPoint at,
    required int dice,
    double? length,
  }) {
    final canvasPosition = at;
    _state._strokeDice = dice;
    // Guides are read ONCE per stroke. Both are frozen here rather than
    // consulted per sample so an edit landing mid-stroke cannot bend the
    // line that is already down.
    _state._strokeLock = StrokeLock(
      guides: _state.widget.guides,
      start: canvasPosition,
      zoom: _state.widget.viewport.zoom,
      space: _state.widget.guideSpace,
      line: _state.widget.shiftLine,
    );
    final symmetry = _state.widget.guides.actingSymmetry;
    _state._dabs = BrushStrokeDabs(
      strokeSettings,
      from: (at: canvasPosition, dice: dice, length: length),
      wall: _state.widget.celNow().pasteboard.region,
      copies: symmetry == null
          ? const []
          : symmetryCopiesIn(_state.widget.guideSpace, symmetry),
    );
  }

  /// One pen sample for the stroke: its dabs laid now, blended with the
  /// frame's ([_BrushEditOverlay.queueOverlayDabs]) — or, while the
  /// stroke waits for its first readings ([_BrushEditOpening.holds]),
  /// held with the others until they come. [read] is what
  /// [_BrushEditPressure.noteSample] answered for it.
  void takeSample(
    _Taken taken, {
    required ({bool pressure, bool speed}) read,
  }) {
    StrokeSteps.sampled();
    void paint() => paintSampleAt(taken.position, at: taken.at);
    if (_state._opening.holds(paint, taken: taken, read: read)) {
      return;
    }
    paint();
  }

  /// The pen at [penPosition], taken [at], into the line — a sample as it
  /// came, as it waited, or one of the points an iOS finger's landing is
  /// laid with ([_Landing]).
  ///
  /// The stabilizer smooths BEFORE clipping/interpolation, so every
  /// downstream consumer (overlay, commit, replay) sees one chain — the
  /// three-route parity holds by construction (P7). A held sample reaches
  /// it when it is painted, in the order it came, at the time it came,
  /// with the readings it is painted with.
  void paintSampleAt(CanvasPoint penPosition, {required Duration at}) {
    final stabilizer = _state._stabilizer;
    PenIntoTheLine.took(penPosition, at: at, lineAt: stabilizer?.brushAt);
    if (stabilizer == null) {
      advanceStrokeThroughGuides(penPosition);
    } else {
      _paintSteadied(stabilizer.follow(penPosition, _readings, at: at));
      _keepSteadying();
    }
  }

  /// The pen's line starts steadying at [at], on the press — or steadies
  /// nothing, for a brush that corrects nothing (F-418).
  void _startSteadying(
    BrushEditCanvasInputSettings strokeSettings, {
    required CanvasPoint at,
    required Duration startedAt,
  }) {
    _state._stabilizer = StrokeStabilizer.of(
      strokeSettings.shape.correction,
      start: (position: at, readings: _readings),
      at: startedAt,
    );
    _curve = AppInput.settings.value.curvesFastStrokes
        ? StrokeCurve(start: (position: at, readings: _readings))
        : null;
  }

  /// What the pen reads now.
  PenReadings get _readings => _state._readings;

  /// Runs [paint] with [readings] standing for the pen's, and puts the
  /// pen's own back after — THE way a stroke lays what was read elsewhere
  /// than where the pen is now: a sample that waited for its first readings
  /// ([_BrushEditOpening._paintWaiting]), the steadied line behind the pen
  /// ([_paintSteadied]), the line laid anew at the lift ([layAgainAtLift]).
  void paintReading(PenReadings readings, void Function() paint) {
    final pen = _state._readings;
    _state._readings = readings;
    paint();
    _state._readings = pen;
  }

  /// Lays the line the [way] it went, with what it reads along it: through
  /// every corner it keeps, and then to where it got to ([StrokeStabilizer]).
  void _paintSteadied(List<PenPoint> way) {
    for (final (index, point) in way.indexed) {
      paintReading(
        point.readings,
        () => advanceStrokeThroughGuides(point.position),
      );
      if (index < way.length - 1) {
        _goesThrough(_curve?.turns() ?? const []);
      }
    }
  }

  /// The app's next frame is asked for, to take the line on.
  bool _steadyingFrameAsked = false;

  /// The screen's beats that take the line on in the frames' place — null
  /// while none do.
  Timer? _steadyingBeats;

  /// While the line has not reached the pen, it is taken on — Clip Studio's
  /// line keeps going while the pen rests (F-418): by the app's frames, or —
  /// while the canvas's picture is seen beneath the window
  /// ([_BrushEditOverlay.isSeenBeneath]) — by a timer, a beat of the screen
  /// each, on from [at] of the frames' clock.
  ///
  /// 🚨★★★NO FRAME OF THE APP'S FOR A LINE SEEN IN NONE. 🗣️유저 2026-12-25
  /// (card the-line-stands-within-ten-ms-of-the-pen): 「그을때마다 모든행
  /// 준비하던거 안하게하는거처럼 그런 다방면으로 검사하면 …」. A line that is
  /// steadied stands behind a moving pen always, so every stroke asked for
  /// every frame, each only to find a sample had come since: 🔬133 a second
  /// at Clip Studio's 0 under the system's own cursor (2026-12-26, 144 Hz,
  /// a cut of 63 rows on a busy machine), and the line 2.0 ± 0.5 ms further
  /// behind the pen for the thread they took.
  ///
  /// 🚨★★NOR IS ONE DRAWN WHERE THE LINE STOOD ([askOnlyToLook]): what the
  /// look moves is drawn in its own frame. 🔬검증/서피스 2026-12-28, filmed
  /// (card a-pen-down-before-the-canvas-rests-waits-for-the-apps-frame): a
  /// pen down before its canvas lay beneath the window had a frame drawn at
  /// every beat till it did, nothing of it changed, and nine strokes of
  /// sixteen were seen 104-146 ms late, each held at the fourth frame in a
  /// row; none of 880 was held at a first, a second or a third.
  ///
  /// ⛔Nor while the opening holds samples ([_BrushEditOpening.holdsAny]): the
  /// line stands where the last painted one was taken, and the pen has gone
  /// on since — it closes on those as they are painted, by their own times.
  void _keepSteadying([Duration at = Duration.zero]) {
    if (_steadyingFrameAsked ||
        _state._opening.holdsAny ||
        _steadyingBeats != null ||
        (_state._stabilizer?.settled ?? true)) {
      return;
    }
    if (_state._overlay.isSeenBeneath) {
      final beat = _aBeatOfTheScreen;
      _steadyingBeats = Timer.periodic(
        beat,
        // By the beats gone, heard late or not.
        (beats) => _takeTheLineOn(at + beat * beats.tick),
      );
      return;
    }
    _steadyingFrameAsked = true;
    askOnlyToLook(
      () => SchedulerBinding.instance.scheduleFrameCallback((frameAt) {
        _steadyingFrameAsked = false;
        if (_takeTheLineOn(frameAt)) {
          // On screen THIS frame, in the one step the frame lays.
          _state._overlay.stepPendingOverlayDabs();
        }
        _keepSteadying(frameAt);
      }),
    );
  }

  /// How long the screen shows one picture, in the whole milliseconds a
  /// timer counts by — 60 a second at the slowest, as where the platform
  /// tells none.
  Duration get _aBeatOfTheScreen => Duration(
    milliseconds:
        (1000 / math.max(60, View.of(_state.context).display.refreshRate))
            .ceil(),
  );

  /// Takes the steadied line on to [at], the pen resting since its latest
  /// sample; whether it moved.
  bool _takeTheLineOn(Duration at) {
    final stabilizer = _state._stabilizer;
    if (!_state.mounted || stabilizer == null) {
      return false;
    }
    final moved = stabilizer.lookAgain(at);
    _paintSteadied(moved);
    if (stabilizer.settled) {
      _stopTheBeats();
    }
    return moved.isNotEmpty;
  }

  /// No beat takes the line on any more: it stands where the pen is, or its
  /// stroke is over.
  void _stopTheBeats() {
    _steadyingBeats?.cancel();
    _steadyingBeats = null;
  }

  /// The pen lifted: the line goes straight to where it was (F-418-Q2).
  void finishSteadying() {
    _paintSteadied(_state._stabilizer?.finish() ?? const []);
  }

  /// The pen lifted, and the line goes no further than it is shown: what was
  /// shown of it ahead stays ([StrokeCurve.finish]).
  void finishTheCurve() {
    _state._overlay.looksAhead(null);
    _goesThrough(_curve?.finish() ?? const []);
  }

  /// The line the pen drew, laid again as this same stroke — from nothing,
  /// on its own dice, so its scatter and jitter roll as they did — before
  /// it lands: its wobble taken out by its 後補正, its end going out by its
  /// 抜き.
  ///
  /// 🗣️유저 2026-10-20 (F-418-Q7 「뗄 때 다듬은 선으로 바뀐다」): the line
  /// on screen while it is drawn is the steadied one, and the pen-up puts
  /// the smoothed one in its place. 🗣️유저 2026-11-01 (brush-in-and-out-Q2
  /// 「뗄 때 고쳐 깐다」): where the line ends is known only now, and it is
  /// drawn to its end at full until then. ⚠️The strokes that land other
  /// than they were shown, by those answers — and still in one turn: what
  /// is shown next is what landed.
  ///
  /// Nothing happens for a brush that does neither, nor for a stroke the
  /// tool lays — it draws no line of the pen's ([_state._drawn]), and knows
  /// its end before it is laid ([startToolStrokeAt]).
  void layAgainAtLift() {
    final drawn = _state._drawn;
    _state._drawn = null;
    final settings = _state._activeStrokeInputSettings;
    if (drawn == null || settings == null) {
      return;
    }
    // The wobble is the pen's: it is taken out of the line as it was before
    // it was curved, which rounds the corners the 後補正 may have to keep.
    final went = _curve?.points ?? drawn;
    final corrected = _postCorrected(went, settings.shape.correction);
    final line = identical(corrected, went) ? drawn : corrected;
    if (identical(line, drawn) && !settings.shape.inAndOut.goesOut) {
      return;
    }
    final start = line.first;
    _armAfresh(
      settings,
      at: start.position,
      dice: _state._strokeDice,
      length: lengthThrough([for (final point in line) point.position]),
    );
    paintReading(start.readings, _paintPress);
    for (final point in line.skip(1)) {
      paintReading(point.readings, () => advanceStrokeTo(point.position));
    }
  }

  /// [drawn] with its wobble taken out by [correction]'s 後補正 — [drawn]
  /// itself where it takes nothing out.
  List<PenPoint> _postCorrected(
    List<PenPoint> drawn,
    BrushCorrection correction,
  ) {
    final within = correction.postWithin(
      zoom: _state.widget.viewport.zoom,
      speed:
          drawn.fold(0.0, (sum, point) => sum + point.readings.speed) /
          drawn.length,
    );
    if (within == null) {
      return drawn;
    }
    return postCorrected(
      drawn,
      within: within,
      bezier: correction.postBezier,
      keepCorners: correction.sharpenCorners,
    );
  }

  /// The stroke's FIRST dab, under the press.
  void _paintPress() {
    // Which way the stroke set off, once a move has said so.
    final directionDegrees = _state._opening.pressDirection;
    _state.widget.goesOn?.presses(
      _readings,
      directionDegrees: directionDegrees,
    );
    _lay(
      _state._dabs?.press(_readings, directionDegrees: directionDegrees),
    );
  }

  /// Puts [emitted] on the overlay's queue — with what the cels the stroke
  /// runs on into were given ([StrokeGoesOn.waits]).
  void _lay(List<BrushDab>? emitted) {
    final dabs = emitted ?? const <BrushDab>[];
    debugStrokeDabsLaid?.addAll(dabs);
    _state._overlay.queueOverlayDabs(dabs);
  }

  /// Stabilized point → the stroke's lock → the stroke.
  ///
  /// Smoothing runs first because smoothing a snapped line would bend the
  /// straightness back out of it. The lock can return NOTHING while it is
  /// still deciding which ray this stroke belongs to; those points are held
  /// inside it and arrive together the moment it locks.
  ///
  /// 🗣️I-61: Shift held is the stroke's 45° lock (I-61-Q1 · Q2) — asked
  /// HERE as the stroke goes, and at its press only for the line a hold
  /// kept ([beginStroke], I-121): of the keyboard, and of a finger resting
  /// on the glass where the switch says so (I-61-Q3,
  /// [_BrushEditPress.constrainHeld]).
  ///
  /// 🚨The keyboard through [ModifierKeys], whatever draws: a pen's stroke
  /// on Windows never locked while the engine's own record said Shift was
  /// let go at its first move (유저 2026-10-16: 「마우스로는 작동하는거
  /// 확인했는데 왜 펜으로는 작동안하는지?」).
  void advanceStrokeThroughGuides(CanvasPoint canvasPosition) {
    final lock = _state._strokeLock;
    if (lock == null) {
      drawTo(canvasPosition);
      return;
    }
    for (final locked in lock.follow(
      canvasPosition,
      shift: _state._press.constrainHeld,
    )) {
      drawTo(locked);
    }
  }

  /// The pen's line goes on to [canvasPosition], where it is steadied and
  /// locked already: straight — or curved through the points as it is asked
  /// for ([StrokeCurve]), its last half shown and not laid yet. All of it is
  /// seen now, either way: the line ends where the pen is.
  void drawTo(CanvasPoint canvasPosition) {
    final curve = _curve;
    if (curve == null) {
      advanceStrokeTo(canvasPosition);
      return;
    }
    final (:stays, :ahead) = curve.to(
      (position: canvasPosition, readings: _readings),
    );
    _goesThrough(stays);
    _state._overlay.looksAhead(ahead);
  }

  /// The line goes on through [way], as it was worked out.
  void _goesThrough(List<PenPoint> way) {
    for (final point in way) {
      paintReading(point.readings, () => advanceStrokeTo(point.position));
    }
  }

  void advanceStrokeTo(CanvasPoint canvasPosition) {
    final point = (position: canvasPosition, readings: _readings);
    _state._drawn?.add(point);
    _state.widget.goesOn?.goesTo(point);
    // No setState: pointer moves only QUEUE the new dabs (this runs at
    // pointer-sample frequency); the per-frame flush rasterizes the batch
    // and repaints the overlay layer directly, skipping widget rebuilds.
    _lay(_state._dabs?.goTo(point));
  }

  /// The pen-up's landing of the stroke on its cel ([StrokeOnACel.land]),
  /// and on every other it ran on into.
  void commitStroke() {
    _state._onTheCel.land(
      _state._dabs?.laid ?? const [],
      blendMode:
          (_state._activeStrokeInputSettings ?? _state.widget.inputSettings())
              .blendMode,
      // Where the line went last — through the lock, the stabiliser's
      // catch-up and the tool's waypoints alike — and so where the next line
      // from the last stroke starts (I-119).
      end: _state._dabs?.at,
    );
    _state.widget.goesOn?.lands();
  }

  void endStrokeInput() {
    _state.widget.onActiveStrokeChanged?.call(StrokeInFlight.none);
    _state._pressure.reportReadings();
    clearStrokeInputState();
  }

  /// State-only stroke teardown — safe inside the build phase (no
  /// callbacks). [endStrokeInput] is the pointer-event variant that also
  /// notifies synchronously.
  void clearStrokeInputState() {
    _state._activeDrawingPointer = null;
    _state._touchStrokeDownPosition = null;
    _state._touchStrokeCommitted = false;
    _state._activeStrokeInputSettings = null;
    _state._opening.clear();
    _state._pressure.restInput();
    _state._dabs = null;
    // Guides are re-read at the next pointer-down, so an axis moved between
    // strokes takes effect on the next one and never on this one.
    _state._strokeLock = null;
    _state._stabilizer = null;
    _stopTheBeats();
    _curve = null;
    _state._drawn = null;
    _state._overlay.letGoOfWhatWaits();
    _state.widget.goesOn?.ends();
  }
}
