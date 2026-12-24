part of '../brush_canvas_panel.dart';

/// The SHELL BARS — the strip bars and the bottom bar around the canvas,
/// memoised so a viewport drag does not rebuild them, and the zoom and
/// rotate verbs their buttons call — as their own object.
///
/// 🚨A collaborator carved out of `_BrushCanvasPanelState` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: fourteen members of its
/// own. It reaches the State through `_state`.
class _CanvasPanelShellBars {
  _CanvasPanelShellBars(this._state);

  final _BrushCanvasPanelState _state;

  /// F-272's black: the whole stage of a [BrushCanvasPanel.canvasBase]
  /// panel.
  static const int _canvasBaseStageArgb = 0xFF000000;

  void readStageColors() {
    // A canvas-base panel takes nothing from the room — it lies on black and
    // has no pasteboard — so it does not listen to it either.
    if (_state.widget.canvasBase) {
      _state._stageBackdropArgb = _canvasBaseStageArgb;
      _state._stagePasteboardArgb = _canvasBaseStageArgb;
      _state._stageBackdropNone = false;
      _state._stagePasteboardNone = false;
      _state._stagePasteboardSize = PasteboardSize.three;
      _state._stagePasteboardInUse = true;
      return;
    }
    final scope = CanvasStageColors.maybeOf(_state.context);
    _state._stageBackdropArgb =
        _state.widget.backdropArgb ??
        scope?.backdropArgb ??
        defaultProjectBackdropArgb;
    _state._stagePasteboardArgb =
        _state.widget.pasteboardColor ??
        scope?.pasteboardArgb ??
        AppWorkspaceColors.defaultPasteboardArgb;
    _state._stageBackdropNone =
        _state.widget.backdropNone ?? scope?.backdropNone ?? false;
    _state._stagePasteboardNone =
        _state.widget.pasteboardNone ?? scope?.pasteboardNone ?? false;
    _state._stagePasteboardSize =
        scope?.pasteboardSize ?? PasteboardSize.three;
    _state._stagePasteboardInUse = scope?.pasteboardInUse ?? true;
  }

  /// R13-3 shell memo: the panbars/zoom-rotate bar are a Material button
  /// forest that used to reconstruct on EVERY panel rebuild (each committed
  /// seek, tool switch, drag-preview notify). Their inputs are only the
  /// viewport geometry — memo by token, reuse the identical instances so
  /// the element tree prunes the whole subtree.
  /// ★TWO tokens, not one (유저, R3 #14: 프로그램 창 자체를 크기 조절하면 뭔가
  /// 느린데). The panbars are geometry and DO depend on the viewport's size;
  /// the pill does not read it at all. Sharing one token meant every frame
  /// of a window resize rebuilt the pill — thirteen icon buttons with their
  /// tooltips, overlay portals and gesture detectors — for a number it
  /// ignores.
  ///
  /// Kept by THE keep ([keptWhileSame]), which compares the language too:
  /// ↩️these tokens were compared here by hand and carried none, so a
  /// sheet's bar went on in the language it was built in.
  final Map<Symbol, Kept<Object?>> _kept = {};

  late Widget _memoRightStripBar;

  late Widget _memoHorizontalStripBar;

  late Widget _memoBottomBar;

  void _ensureShellBars() {
    final viewportSize = _state._viewportState._resolvedEditorViewportSize();
    final panLimit = _state._viewportState._panLimit;
    // 🗣️H108 (유저 2026-11-30, 「알약만 움직였다 … 통일하는건 기본」): what the
    // bars show is the view the canvas's picture stands at, and what their
    // hand moves is the view as it is (`_CanvasViewportPanbar`).
    final shown = _state._viewShown;
    final panbarsToken = (
      viewport: shown,
      viewportSize: viewportSize,
      canvasSize: _state.widget.canvasSize,
      // F-77: the panbars capture whether there is a view to operate, so a
      // memo that did not carry it would outlive the answer.
      view: _state.widget.hasContentToView,
      // F-201: the span they cover — the limit, and the window it is held
      // in, which a floor cover moves without resizing the box.
      limit: panLimit,
    );
    final pillToken = (
      // ⛔NOT the whole viewport — and since 2026-08-13 not "everything the
      // pill shows" either, because most of what it showed now lives one
      // tap away in the settings list. The rule that replaced it is
      // narrower and holds in both places: THIS TOKEN CARRIES WHAT THE BAR
      // CAPTURES, AND NOTHING IT READS THROUGH A SIGNAL.
      //
      // Rotation and the two flips left with the controls that lit them.
      // Their row is a [PanelFlyoutRow] over `shownViewport`: it rebuilds on
      // that signal while the list is open, and reads `shownViewport.value`
      // when the list opens. A copy here would be a slower way of asking
      // the same object. (Measured: dragging the rotation readout inside
      // the open list moves the angle with this token untouched.)
      //
      // The three surface colours did NOT follow them out, and the
      // difference IS the rule. They arrive as widget fields, so the list's
      // entries close over whatever they were when the bar was last built.
      // Measured by mutation — drop `paper` from this token, change the
      // paper while the list is CLOSED, and it opens on yesterday's colour.
      // That is the same stale swatch, and the same picker seeded with the
      // stale value, that put them in this token to begin with.
      // ⚠️Neither does the token help while the list is OPEN: that is a
      // `showMenu` route holding entries it already built. Also measured.
      //
      // ⚠️A pan moves nothing that is left, which is the point: `_setViewport`
      // runs a panel `setState` per `PointerMove`, so carrying the whole
      // viewport threw the pill away on every frame of every pan and rebuilt
      // thirteen icon buttons with their tooltips, overlay portals, ink and
      // gesture detectors (유저, R4 후속).
      //
      // ★This is the SAME defect the note below already records about the
      // panel title, one field over: the cure had been applied to the field
      // that got caught rather than to the rule.
      //
      // ↩️The ZOOM followed the turn out (H108, 2026-11-30): the readout and
      // the 1:1 read it through `shownViewport` too, the view the canvas's
      // picture stands at. Carried here, it threw the pill away on every
      // frame of a zoom, and — as the view the picture stands at — on every
      // frame the picture caught one up, which no build of this panel tells.
      //
      // 🚨The signal IS captured: the readout hears the notifier the view
      // is kept in as the pill was built with it ([_ViewShown]), and a host
      // hands another in its place (`viewportController` — the main canvas,
      // at Play). Kept by this token without it, the pill heard the one it
      // was built with no more, and through a run the zoom keys moved the
      // view while the readout said the zoom before them (11-30,
      // keyboard_zoom_passes_playback_test).
      shownIn: _state._viewportState.viewportNotifier,
      // 🚨And the zoom a view nobody has framed is FITTED at, which no
      // signal tells: the fit is resolved at the read and never written
      // ([_CanvasPanelViewport._viewport]), so a room, a cover or a rect
      // that changes it writes nothing. ↩️Without it a picture grew under
      // the import window's divider and the readout said the zoom before
      // the drag (2026-12-24).
      fittedAt: _state._viewportState._fittedZoom,
      canvasSize: _state.widget.canvasSize,
      rotation: _state.widget.allowViewRotation,
      // F-77: the steps, the readout and the list's zoom items capture
      // whether there is a view to operate.
      view: _state.widget.hasContentToView,
      // WHICH BAR this is — flat on the floor, folded anywhere else. It
      // cannot change without this panel being rebuilt, but a memo that
      // did not carry it would be a memo that outlives the answer.
      floor: _state._onFloor,
      oneToOne: _state.widget.oneToOneOnPill,
      // Whether its view buttons name their keys ([drivenByViewKeys]).
      viewKeys: _state._viewCommands != null,
      // The swatches the SETTINGS LIST carries (they were in the pill until
      // 2026-08-13). They were missing from this token once, and the pill
      // went on painting yesterday's paper colour until an unrelated pan or
      // resize happened to invalidate the memo — and tapping the swatch
      // opened the picker seeded with the stale value. Moving them behind
      // the gear did not retire that lesson, it only moved where the stale
      // value would show up.
      paper: _state.widget.paperColor,
      pasteboard: _state._stagePasteboardArgb,
      backdrop: _state._stageBackdropArgb,
      // F-114: an absence is part of what the swatches capture — the same
      // stale-swatch lesson as the colours above.
      paperNone: _state.widget.paperNone,
      pasteboardNone: _state._stagePasteboardNone,
      pasteboardSize: _state._stagePasteboardSize,
      pasteboardInUse: _state._stagePasteboardInUse,
      backdropNone: _state._stageBackdropNone,
      host: _state.widget.bottomBarHostToken,
      // ⛔ The panel TITLE is deliberately absent — and now unreachable, so
      // it cannot come back by accident (R2 #12 took the readout off every
      // canvas panel). Keeping the history because the shape of the bug is
      // worth recognising elsewhere: none of these bars showed the title,
      // but it sat in this token and read
      // "Project: … · Cut: … · Layer: … · Frame: <label>", so every step
      // that changed the frame label threw the memo away and rebuilt the
      // whole bar — 13 icon buttons with their tooltips, overlay portals,
      // ink and gesture detectors. Measured at 391 widget rebuilds a step,
      // against 24 for the panel's own spine.
      //
      // ⚠️ The dev fixture UNDERSTATES it. Two unnamed cels share a frame
      // label, so it only bit when the playhead crossed "no cel ↔ cel";
      // in a real cut every cel is named, and the label — so the bar —
      // changed on EVERY flip step.
    );
    // A host contribution without a token can't be memoized (see
    // [bottomBarHostToken]) — rebuild rather than serve a stale bar.
    final memoizable =
        (_state.widget.bottomBarLeading.isEmpty &&
            _state.widget.bottomBarSettings.isEmpty) ||
        _state.widget.bottomBarHostToken != null;
    _memoRightStripBar = keptWhileSame(
      _kept,
      #rightStrip,
      panbarsToken,
      () => CanvasViewportVerticalScrollbar(
        viewport: shown,
        live: _live,
        editorViewportSize: viewportSize,
        canvasSize: _state.widget.canvasSize,
        limit: panLimit,
        onViewportChanged: _setViewportDuringPanbarDrag,
        onViewportChangeEnd: _state._viewportState._syncViewportParent,
        enabled: _state.widget.hasContentToView,
      ),
    );
    _memoHorizontalStripBar = keptWhileSame(
      _kept,
      #bottomStrip,
      panbarsToken,
      () => CanvasViewportHorizontalScrollbar(
        viewport: shown,
        live: _live,
        editorViewportSize: viewportSize,
        canvasSize: _state.widget.canvasSize,
        limit: panLimit,
        onViewportChanged: _setViewportDuringPanbarDrag,
        onViewportChangeEnd: _state._viewportState._syncViewportParent,
        enabled: _state.widget.hasContentToView,
      ),
    );
    // A fresh object is a fact no two builds share: never kept.
    _memoBottomBar = keptWhileSame(
      _kept,
      #bottomBar,
      memoizable ? pillToken : Object(),
      _bottomBar,
    );
  }

  Widget _bottomBar() => _CanvasViewportBottomBar(
    onFloor: _state._onFloor,
    oneToOneOnPill: _state.widget.oneToOneOnPill,
    drivenByViewKeys: _state._viewCommands != null,
    leading: _state.widget.bottomBarLeading,
    hostSettings: _state.widget.bottomBarSettings,
    shownViewport: _ViewShown(
      _state._viewportState.viewportNotifier,
      _state._pictureUp,
      () => _state._zoomScale.toDevice(_state._viewShown),
    ),
    live: _live,
    canvasSize: _state.widget.canvasSize,
    paperColor: _state.widget.paperColor,
    paperNone: _state.widget.paperNone,
    onPaperColorChanged: _state.widget.onPaperColorChanged,
    onPaperNone: _state.widget.onPaperNone,
    pasteboardColor: _state._stagePasteboardArgb,
    pasteboardNone: _state._stagePasteboardNone,
    pasteboardSize: _state._stagePasteboardSize,
    pasteboardInUse: _state._stagePasteboardInUse,
    onPasteboardColorChanged: _state.widget.onPasteboardColorChanged,
    onPasteboardNone: _state.widget.onPasteboardNone,
    onPasteboardSizeChanged: _state.widget.onPasteboardSizeChanged,
    onPasteboardInUseChanged: _state.widget.onPasteboardInUseChanged,
    backdropColor: _state._stageBackdropArgb,
    backdropNone: _state._stageBackdropNone,
    onBackdropColorChanged: _state.widget.onBackdropColorChanged,
    onBackdropNone: _state.widget.onBackdropNone,
    onStagePlanesSettled: _state.widget.onStagePlanesSettled,
    // Read when a picker opens, so the memoized bar does not have to be
    // rebuilt every time the brush colour moves.
    currentColorOf: () => _state._brush.color,
    onViewportChanged: _setViewportDuringPanbarDrag,
    onViewportChangeEnd: _state._viewportState._syncViewportParent,
    onZoomSet: _setZoomFromLabel,
    onZoomIn: _zoomInFromBar,
    onZoomOut: _zoomOutFromBar,
    onFit: _state._viewportState._fitToView,
    onReset: _state._viewportState._resetView,
    viewEnabled: _state.widget.hasContentToView,
    // The turns the keys press are these buttons (F-623 — `viewPresses`).
    onRotateCcw: _presses.rotateStep == null ? null : _rotateCcwFromBar,
    onRotateCw: _presses.rotateStep == null ? null : _rotateCwFromBar,
    onRotateReset: _presses.resetRotation,
    onRotateByDrag: _state.widget.allowViewRotation
        ? _state._viewportState._rotateByDrag
        : null,
    onFlipHorizontal: _presses.flipHorizontal,
    onFlipVertical: _presses.flipVertical,
  );

  CanvasViewPresses get _presses => _state._viewportState.viewPresses();

  Widget memoizedRightStripBar() {
    _ensureShellBars();
    return _memoRightStripBar;
  }

  Widget memoizedHorizontalStripBar() {
    _ensureShellBars();
    return _memoHorizontalStripBar;
  }

  /// The three bars as kept now — what the shell's furniture is laid from
  /// (`_PanelBuild._furniture`).
  ({Widget right, Widget horizontal, Widget bottom}) memoizedBars() {
    _ensureShellBars();
    return (
      right: _memoRightStripBar,
      horizontal: _memoHorizontalStripBar,
      bottom: _memoBottomBar,
    );
  }

  void _rotateCcwFromBar() =>
      _state._viewportState._rotateStep(clockwise: false);

  void _rotateCwFromBar() => _state._viewportState._rotateStep(clockwise: true);

  /// The view as it is, asked as a bar's hand moves it — every bar's
  /// (`_CanvasViewportPanbar.live`, [_CanvasViewportBottomBar.live]): not a
  /// value its memo would keep.
  CanvasViewport _live() => _state._viewportState._viewport;

  void _setViewportDuringPanbarDrag(CanvasViewport viewport) {
    _state._viewportState._viewport = viewport.clamped();
  }

  void _zoomInFromBar() => _state._viewportState._zoomStep(zoomIn: true);

  void _zoomOutFromBar() => _state._viewportState._zoomStep(zoomIn: false);

  /// Absolute-zoom twin of [_state._viewportState._zoomStep] — the readout's drag is
  /// 1%/px and its double-tap types a percent, and both of those are
  /// absolute.
  void _setZoomFromLabel(double zoom) {
    _state._viewportState._zoomToAroundCenter(zoom);
  }
}

/// The view the canvas's picture stands at, in the device units the view
/// is kept in ([_CanvasViewportBottomBar.shownViewport]) — told as the view
/// moves, by the notifier it is kept in ([_view]), and as the picture
/// stands at another ([PictureUpView]): a frame up drawn through another.
///
/// Of the notifier the bar was built with, as the bar's signal was: one
/// listener is taken off the notifier it was put on.
final class _ViewShown implements ValueListenable<CanvasViewport?> {
  _ViewShown(this._view, this._picture, this._shown);

  final Listenable _view;
  final Listenable _picture;
  final CanvasViewport Function() _shown;

  @override
  CanvasViewport? get value => _shown();

  @override
  void addListener(VoidCallback listener) {
    _view.addListener(listener);
    _picture.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _view.removeListener(listener);
    _picture.removeListener(listener);
  }
}
