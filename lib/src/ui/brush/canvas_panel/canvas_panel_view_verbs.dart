part of '../brush_canvas_panel.dart';

/// WHAT A HAND PRESSES ON THE VIEW — the zoom steps, the fit, 1:1, the turns
/// and the flips — about the middle of what is seen, by the bar and the keys
/// alike. Where the view is kept, and what holds it, is
/// [_CanvasPanelViewport].
class _CanvasPanelViewVerbs {
  _CanvasPanelViewVerbs(this._state);

  final _BrushCanvasPanelState _state;

  _CanvasPanelViewport get _view => _state._viewportState;

  /// What this panel's bar offers of the view verbs, as the view keys press
  /// them ([CanvasViewCommands]) and the bar's buttons are made of
  /// (`_bottomBar`): the turns where this host turns the view at all
  /// ([BrushCanvasPanel.allowViewRotation] — a sheet and the viewer never
  /// do), the zoom verbs where there is a view to operate
  /// ([BrushCanvasPanel.hasContentToView], F-77). 🗣️F-623: the keys reach a
  /// sheet or the viewer laid on the floor, and press what its bar has.
  CanvasViewPresses viewPresses() {
    final view = _state.widget.hasContentToView;
    final turns = _state.widget.allowViewRotation;
    return (
      zoomStep: view ? _zoomStep : null,
      fit: view ? _fitToView : null,
      resetView: view ? _resetView : null,
      rotateStep: turns ? _rotateStep : null,
      resetRotation: turns ? _resetRotation : null,
      flipHorizontal: turns ? _toggleFlipHorizontal : null,
      flipVertical: turns ? _toggleFlipVertical : null,
    );
  }

  /// One press of the pill's − / +. Back with the buttons themselves
  /// (유저 확정 2026-08-13: 줌 버튼도 살림) — and Shift+, / Shift+. press
  /// the same step (I-19).
  ///
  /// 🗣️I-19 (유저 2026-09-13): 「배율은 설정에 줌 스냅 설정한대로」. A press
  /// used to multiply by 1.25 or 0.8; it walks to the next entry of the zoom
  /// snap list now, in the direction pressed, read in DISPLAY percent — the
  /// unit that list and the readout are both written in. Past the list's
  /// last entry there is no next step, so the view stays where it is.
  ///
  /// The list's unit and its grid are [CanvasZoomScale.steppedThroughStops]'
  /// to know, not this road's — the constrained pinch reads the same list
  /// the same way.
  void _zoomStep({required bool zoomIn}) {
    final next = _state._zoomScale.steppedThroughStops(
      _view._viewport.zoom,
      AppInput.settings.value.zoomSnapPercents,
      up: zoomIn,
    );
    if (next == null) {
      return;
    }
    _zoomToAroundCenter(next);
  }

  void _zoomToAroundCenter(double nextZoom) {
    final anchor = _viewportCenterAnchor;
    // ⛔The clamp is in DISPLAY units, and it is the same one for every
    // absolute zoom verb. The ± buttons used to stop at the model's
    // RENDER rail while the readout stopped at 10–1600%, so on a 2×
    // tablet the buttons reached 3200% and then a one-pixel nudge of the
    // readout halved the view in a single step.
    //
    // 🚨And since F-122 · I-27 (2026-09-17) it is not this road's own:
    // [CanvasZoomScale.zoomedTo] is where EVERY zoom verb lands — the
    // gesture layer's pinch, wheel and trackpad with these — in the range
    // and on the grid the pill writes.
    _view._viewport = _state._zoomScale.zoomedTo(
      _view._viewport,
      nextZoom: nextZoom,
      anchor: anchor,
    );
    // ⚠️Through the shared publisher, not `onViewportChanged` directly:
    // that left `_lastWidgetViewport` stale for one build, and the
    // controlled re-apply on the next build would then overwrite — and
    // discard a ratio hold that had just been set.
    _view._syncViewportParent();
  }

  void _fitToView() {
    final canvasSize = _state.widget.canvasSize;
    final target =
        _state.widget.fitFocusRect ??
        _state._bookState.fitRect ??
        canvasSize.canvasRect;
    _view._viewport = _state._fittedInto(
      _view._resolvedVisibleRect(),
      canvasRect: target,
    );
    _view._syncViewportParent();
  }

  /// The 1:1 button. ⛔NOT a zoom of 1.0: that is one artwork pixel per
  /// LOGICAL pixel, which on a 1.5 display drew the artwork at 150% while
  /// the readout said 100%. The button's own glyph says "1:1" and now it
  /// means it — one artwork pixel, one device pixel, whatever the monitor
  /// and the UI scale are.
  ///
  /// 🗣️F-381 (유저 2026-10-17): 「1:1버튼누르면 페이지가 초기화되서 98페이지에서
  /// 1페이지로 초기화됨. 같은 페이지,상태에서 바껴야하는건데」 — so it changes the
  /// zoom ALONE, about the middle of what you see, as a zoom step does: the
  /// page, the place, the turn and the flips stay. ↩️It put the whole view
  /// back to the identity — the artwork's corner, unturned.
  void _resetView() {
    _zoomToAroundCenter(_state._zoomScale.render(1));
  }

  /// The point every view verb holds still: the centre of what you can SEE,
  /// not of the box — anchoring on the box walks the picture toward a
  /// covered edge one press at a time.
  ViewportPoint get _viewportCenterAnchor {
    final center = _view._resolvedVisibleRect().center;
    return ViewportPoint(x: center.dx, y: center.dy);
  }

  /// Rotates the VIEW by [degrees] around the viewport center (P8).
  ///
  /// 🪦A snap to 0° within ±0.01° stood here (「float dust from gesture
  /// accumulations must not leave the AABB slow path armed forever」). The
  /// angle lands on the readout grid inside [CanvasViewport.rotatedAround]
  /// now (F-122, 2026-09-17), so dust cannot outlive a verb on ANY road, not
  /// only this one — and a second rule for 「is this angle zero」 would have
  /// said 0° where the pill's grid says 0.01°.
  void _rotateAroundCenter(double degrees) => _rotateToAroundCenter(
    _view._viewport.rotationDegrees + degrees,
  );

  void _rotateToAroundCenter(double degrees) {
    _view.setViewport(
      _view._viewport.rotatedAround(
        nextRotationDegrees: degrees,
        anchor: _viewportCenterAnchor,
      ),
    );
  }

  /// One press of the pill's ⟲ / ⟳ — and of the rotate keys, which press
  /// the same step ([CanvasViewCommands.rotateStep]).
  ///
  /// 🗣️F-391 (유저 2026-10-17): 「회전 스냅은 하나만 존재가능할거같은데
  /// 그런부분도 하나만 존재하도록」 — the step is the rotation snap, and it
  /// lands on its grid as the zoom buttons land on the zoom snaps (I-19):
  /// from 7° with a 15° snap, clockwise goes to 15°. ↩️The buttons and the
  /// keys each turned a 15° of their own, whatever the setting said.
  void _rotateStep({required bool clockwise}) => _rotateToAroundCenter(
    AppInput.stepOnTheGrid(
      _view._viewport.rotationDegrees,
      AppInput.settings.value.rotationSnapDegrees,
      up: clockwise,
    ),
  );

  void _toggleFlipHorizontal() {
    _view.setViewport(
      _view._viewport.flippedAround(anchor: _viewportCenterAnchor),
    );
  }

  void _toggleFlipVertical() {
    _view.setViewport(
      _view._viewport.flippedVerticalAround(anchor: _viewportCenterAnchor),
    );
  }

  /// Straightens the rotation to 0° around the viewport center, keeping
  /// zoom/pan/flips (UI-R18 #20).
  void _resetRotation() => _rotateToAroundCenter(0);

  /// The angle-label drag (UI-R18 #21): one degree per pixel, anchored to
  /// the viewport center.
  void _rotateByDrag(double deltaDegrees) {
    _rotateAroundCenter(deltaDegrees);
  }
}
