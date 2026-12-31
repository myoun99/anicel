part of '../interactive_brush_edit_canvas_view.dart';

/// THE STROKE OVERLAY — the dabs drawn above the canvas while a stroke
/// is live, queued and flushed in batches, and the pen tail that erases
/// — as its own object.
///
/// 🚨A collaborator carved out of `_InteractiveBrushEditCanvasViewState`
/// (the audit's SRP cut, 2026-09-02). It reaches the State through
/// `_state` and rebuilds through `_rebuild`.
class _BrushEditOverlay {
  _BrushEditOverlay(this._state);

  final _InteractiveBrushEditCanvasViewState _state;

  ActiveStrokeOverlayModel get _overlayModel =>
      _state.widget.overlayModel ?? _state._ownedOverlayModel;

  /// Shows [tiles] — a fill's or a shape's result, made by the commit's own
  /// function ([promoteFillDabs]) against [base] — as the overlay's
  /// pictures, in place of whatever it showed.
  ///
  /// The fill composites like anything else (유저 확정: 버킷에도 블렌드를
  /// 깐다) — 뒤에 그리기 puts colour UNDER the line art already on the cel,
  /// which is the whole reason to want it. So the overlay is configured
  /// exactly as a stroke's: the surface's grid, the blend, and the surface
  /// as the pre-blend base, and its tiles REPLACE their coordinates.
  void showResult({
    required BitmapSurface base,
    required BrushBlendMode blend,
    required List<PromotedStrokeTile> tiles,
  }) {
    final overlay = _overlayModel;
    resetOverlay();
    overlay.configureTileSize(base.tileSize);
    overlay.erase = blend == BrushBlendMode.erase;
    overlay.blendMode = blend;
    overlay.preBlendBase = base;
    overlay.showResultTiles(tiles);
  }

  void queueOverlayDabs(List<BrushDab> newDabs) {
    _state._pendingOverlayDabs.addAll(newDabs);
    _askWhereAnythingWaits();
  }

  /// The line is shown to [to] past the dabs queued, by the next step.
  ///
  /// 🚨WHAT IS LAID THERE IS WORKED OUT ONCE A STEP, NOT ONCE A POINT
  /// ([flushPendingOverlayDabs]): a pen tells several points to a step, and
  /// each but the last is taken back unseen.
  void looksAhead(PenPoint to) {
    _ahead = to;
    _aheadIsShown = false;
    _askWhereAnythingWaits();
  }

  /// Where the line is shown to, and whether the last step showed it.
  PenPoint? _ahead;
  bool _aheadIsShown = true;

  /// The stroke's dabs not laid go, and what it shows ahead.
  void letGoOfWhatWaits() {
    _state._pendingOverlayDabs.clear();
    _ahead = null;
    _aheadIsShown = true;
  }

  void _askWhereAnythingWaits() {
    if (_nothingWaits) {
      return;
    }
    StrokeSteps.queued();
    _askTheNextStep();
  }

  /// Whether no dab waits to be laid — on this cel, or on one the stroke runs
  /// on into.
  bool get _nothingWaits =>
      _state._pendingOverlayDabs.isEmpty &&
      _aheadIsShown &&
      !(_state.widget.goesOn?.waits ?? false);

  /// The stroke's next step asked for where it is seen soonest: at the next
  /// frame's start — or, where the canvas's picture is seen beneath the
  /// window ([PicturesUpTogether.seenBeneath]), at the end of this turn,
  /// with every sample it brought.
  ///
  /// 🗣️유저 2026-12-21 (card a-stroke-trails-three-times-tvpaints): 「일단
  /// 최우선항목은 선이 펜을 늦게 따라오는점이야」. One step at a time all the
  /// same: what comes while a frame is being drawn is the next one's
  /// ([_stepNow]).
  void _askTheNextStep() =>
      isSeenBeneath ? _stepAtTheTurnsEnd() : _stepAtTheNextFrame();

  /// Whether a step is seen beneath the window, in no frame of the app's
  /// ([PicturesUpTogether.seenBeneath]).
  bool get isSeenBeneath => _state._picturesUp?.seenBeneath ?? false;

  /// The stroke's next step asked for at the next frame's start
  /// ([stepPendingOverlayDabs]) — a frame drawn for the step it lays
  /// ([askOnlyToLook]), and not where the step is held or its dabs went
  /// with a steadied line's.
  void _stepAtTheNextFrame() {
    if (_state._overlayFlushScheduled) {
      return;
    }
    _state._overlayFlushScheduled = true;
    askOnlyToLook(
      () => SchedulerBinding.instance.scheduleFrameCallback((_) {
        _state._overlayFlushScheduled = false;
        if (_state.mounted) {
          stepPendingOverlayDabs();
        } else {
          letGoOfWhatWaits();
        }
      }),
    );
  }

  /// The dabs queued since the stroke's last step, laid as its next — or,
  /// while a frame of the canvas's pictures is being drawn, held, and laid
  /// as one step once every such frame is up.
  ///
  /// 🚨★★★ONE STEP A FRAME SHOWN, NOT ONE A FRAME BUILT (card
  /// the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-11-23; 🗣️관제
  /// 23:13 「한 장 사이의 점을 걸음 하나로 · 모든 플랫폼 같은 코드」): a step —
  /// its pile, its tiles landed, its write into the picture shown — went to
  /// the engine at every frame the app built, whatever the GPU had done of
  /// the last, while the screen draws one frame at a time
  /// (`ScreenTexture.present`). Where a step cost the GPU more than a frame
  /// built, the steps piled up behind the frame being drawn without end:
  /// 🗣️유저 (build 1101, Galaxy Tab) 「그을수록 같은선안에서 점점 느려지고 …
  /// 선떼고 5초뒤에 그은게 한번에 나오는정도」. Held here, nothing of the
  /// step goes anywhere: the overlay is not moved, so no tile is landed or
  /// written. The dabs are the same, in the same order — only how many
  /// a step carries changes, as it always did with the frames' pace.
  ///
  /// 🚨★★★ONCE A FRAME, AFTER ALL OF ITS FIRST CALLBACKS — and a step held
  /// for a frame being drawn goes out at the frame after it is up, not as
  /// it goes up (🔬검증, build d19c66834 on the emulator, 2026-11-24 01:58:
  /// slow long strokes ran 59.0 steps/s to 54.1 screens/s, 45.2 to 38.4).
  /// ↩️Two ways put two steps in one frame shown: a step held was laid as
  /// the frame went up — outside any frame —, and the samples come before
  /// the next vsync found no frame being drawn and went as a second step;
  /// and where a resting pen's line was moved on by the frames
  /// ([_BrushEditStroke._takeTheLineOn]) while one was drawn, the frame
  /// after it went up laid what was held from the queue's callback — the
  /// one the line's own last move asked for —, and then the line's move
  /// in that frame as another, the paint that begins the frame still to
  /// come.
  /// Asked from a frame's first callbacks — the queue's, a steadied
  /// line's —, the step is laid once they are all through: in the frame's
  /// own microtasks, before its build and paint, with every dab they
  /// queued.
  void stepPendingOverlayDabs() {
    assert(
      SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.transientCallbacks,
      "a stroke's step is asked from a frame's first callbacks",
    );
    if (_nothingWaits) {
      return;
    }
    _stepAtTheTurnsEnd();
  }

  /// The next step laid once all that this turn queues is in. Asked again
  /// in the turn, the first told lays every dab queued, and the rest find
  /// none.
  void _stepAtTheTurnsEnd() => scheduleMicrotask(() {
    if (_state.mounted) {
      _stepNow();
    } else {
      letGoOfWhatWaits();
    }
  });

  /// The dabs queued laid as the stroke's next step — or held while a frame
  /// of the canvas's pictures is being drawn, for the frame after the last
  /// of them is up ([stepPendingOverlayDabs]).
  void _stepNow() {
    if (_nothingWaits) {
      return;
    }
    // Each frame built meanwhile asks again, of the same frames: the first
    // told asks for the next frame's step, and the rest find it asked.
    if (_state._heldForTheFramesDrawn(_askTheNextStep)) {
      StrokeSteps.held();
      return;
    }
    // Its dabs, its tiles and — seen beneath the window, drawn at the end of
    // this very turn (`_RenderFrameScreen._drawAgain`) — its picture go to
    // the GPU as one ([GpuEngine.inOneSubmit]).
    final engine = appGpuEngineOpen.value;
    engine == null
        ? flushPendingOverlayDabs()
        : engine.inOneSubmit(flushPendingOverlayDabs, tillTheTurnsEnd: true);
  }

  /// The dabs queued, laid now — a frame being drawn or not: what reads
  /// the stroke's tiles next needs every one ([stepPendingOverlayDabs]
  /// for the frames' own pace).
  void flushPendingOverlayDabs() {
    if (_nothingWaits) {
      return;
    }
    final batch = List<BrushDab>.of(_state._pendingOverlayDabs);
    _state._pendingOverlayDabs.clear();
    final to = _ahead;
    final ahead = to == null ? null : _state._dabs?.ahead(to);
    _aheadIsShown = true;
    StrokeSteps.stepped(
      batch.length + (ahead?.length ?? 0),
      together: _state._picturesUp,
    );
    _state._onTheCel.lay(batch, ahead: ahead ?? const []);
    _state.widget.goesOn
      ?..looksAhead(to)
      ..lays();
  }

  /// Engages or releases the tail mapping as this view's hover or contact
  /// finds the pen — the holds' one sync ([CanvasToolHolds.syncPenTail]),
  /// through this view's road to the shell.
  void syncPenTailMapping() => _state._toolHolds.syncPenTail(
    hold: _state.widget.onTemporaryToolHold,
    release: _state.widget.onTemporaryToolRelease,
  );

  /// Clears the visible overlay and its tile images.
  void resetOverlay() => _overlayModel.reset();
}
