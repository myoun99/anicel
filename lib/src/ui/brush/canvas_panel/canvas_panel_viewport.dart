part of '../brush_canvas_panel.dart';

/// THE VIEWPORT THE PANEL LOOKS THROUGH — its own or the owner's, the
/// one it publishes, the last input it saw, and the editor viewport size
/// it remembers for fitting.
///
/// 🚨A collaborator carved out of `_BrushCanvasPanelState` (the audit's SRP
/// cut, Round 6, 2026-09-03). Measured before cutting: five fields of its
/// own and four methods that read them. It reaches the panel through
/// `_state`.
class _CanvasPanelViewport {
  _CanvasPanelViewport(this._state);

  final _BrushCanvasPanelState _state;

  /// The panel's OWN storage, used only when no owner supplied one.
  ///
  /// The view is a notifier rather than a plain field because the settings
  /// list is an overlay route built once when it opens, so nothing in
  /// there would ever see a rotation land or a flip toggle. A knob that
  /// does not show its own state is a knob nobody can read.
  /// ⚠️`late`, so [widget] is readable: [BrushCanvasPanel.viewport] is the
  /// SEED, taken once here. Null stays null and the getter below resolves
  /// it to the identity.
  late final ValueNotifier<CanvasViewport?> _ownViewport = ValueNotifier(
    _state.widget.viewport,
  );

  /// 🎯**Where the view actually lives — ONE object, not a copy.**
  ///
  /// The panel used to take the view as a VALUE and keep a copy, pushing
  /// changes back through a callback and re-applying the prop whenever it
  /// differed from the last value it had emitted. That is two sources of
  /// truth with a marker between them, and the marker meant two different
  /// things in the two places that wrote it — "what the owner gave me" in
  /// the re-apply and "what I gave the owner" in the publish. The moment
  /// an owner was a frame late, the panel read its own emission as a
  /// stale prop and reverted its own change. That is one measured defect
  /// (a document tab absorbing a UI-scale change) and one near miss (a
  /// zoom press discarding a ratio correction) from the same line.
  ///
  /// ⛔Every owner ALREADY held a `ValueNotifier` — the workspace's three
  /// document viewports and the media slot's — so this is not a new
  /// concept, it is the end of unwrapping one and re-wrapping it.
  ValueNotifier<CanvasViewport?> get viewportNotifier =>
      _state.widget.viewportController ?? _ownViewport;

  /// The view in LOGICAL units — what every painter, every hit test and
  /// every gesture in this panel works in.
  ///
  /// 🎯**The stored form is DEVICE units; this is the projection.** The
  /// panel is the only boundary the two units meet at: read here, write in
  /// the setter, and nothing in between has to know a ratio exists.
  ///
  /// 🚨What that buys is the whole of the exclusion, for free. A ratio
  /// change — a new UI scale, a window dragged to another monitor — moves
  /// the projection and not the stored value, so the artwork keeps every
  /// device pixel it had. There is no re-zoom to run, no anchor to pick,
  /// and, crucially, **nothing that has to be MOUNTED to happen**: a closed
  /// document tab comes back at the percentage it left at because its value
  /// never meant anything ratio-dependent in the first place.
  ///
  /// ⛔The three mechanisms this replaced are gone, not disabled: the
  /// re-zoom (`rescaledFrom`), the held value that carried it through the
  /// build it was noticed in, and the post-frame commit that got it out of
  /// that build. Each existed only because the stored number moved.
  ///
  /// ⚠️`null` is "nobody has framed this yet", and in device units that is
  /// exactly `CanvasViewport()` — one artwork pixel per device pixel. The
  /// bare constructor was the WRONG value in render units; it is the right
  /// one here, which is the clearest sign the unit belongs at the storage.
  ///
  /// 🎯**[BrushCanvasPanel.unframedFit] is the SECOND answer to that same
  /// `null`.** An owner that has a framing in mind for a view nobody has
  /// framed hands over the RECT, not a viewport, and the fit resolves HERE,
  /// at the read — so the very first build that sees it already paints
  /// fitted. Nothing is stored, so nothing has to wait for the frame to end
  /// to store it, and there is nothing to put back afterwards.
  /// [BrushCanvasPanel.opensOn] is answered by the same fit, till the canvas
  /// is pressed ([keepTheOpening]).
  ///
  /// 🎯**And it is HELD** to [BrushCanvasPanel.viewLimit] (F-201): what is
  /// read here is what the window shows, whatever wrote the store.
  CanvasViewport get _viewport => _held(_unheld);

  /// The view as stored — or as `null` resolves — before
  /// [BrushCanvasPanel.viewLimit] holds it.
  CanvasViewport get _unheld =>
      _state._zoomScale.fromDevice(viewportNotifier.value ?? _unframed);

  /// What this canvas fits while nobody has framed it — null where it
  /// stands at the identity then.
  Rect? get _unframedRect => _state.widget.unframedFit ?? _state.widget.opensOn;

  /// Whether the view is a fit nobody has framed yet: nothing is stored, and
  /// it follows the window.
  bool get _standsFitted =>
      viewportNotifier.value == null && _unframedRect != null;

  /// What `null` resolves to, as it would be stored — so the opening kept
  /// ([keepTheOpening]) is read back as the very view it was.
  ///
  /// 🗣️the-canvas-zoom-changes-by-itself-after-playback-on-android-Q1 (유저
  /// 2026-11-26, 「그대로」): into the window the panels leave, however
  /// small — 🔬a phone held sideways leaves 254 × 80 and plays the camera's
  /// frame at 7.77 %, a desktop at 30.83 %. ⛔Not without its 24 px
  /// margin, nor under the panels, nor left unfitted: the answer's
  /// others. A bigger picture is the camera view turned off.
  CanvasViewport get _unframed {
    final rect = _unframedRect;
    return rect == null
        ? CanvasViewport()
        : _state._zoomScale.toDevice(
            _state._fittedInto(_resolvedVisibleRect(), canvasRect: rect),
          );
  }

  /// The canvas is pressed: what it opened on ([BrushCanvasPanel.opensOn])
  /// is stored as it stands, as though Fit had been pressed — a panel opened
  /// after a stroke leaves the picture where it was drawn on.
  ///
  /// ⛔Not as the canvas is first laid out: a launch lays it out in the
  /// window's own size and maximizes it after that frame. ⛔Nor by a hand
  /// anywhere in the app: a phone opens with panels over nearly the whole
  /// canvas (🔬the paper 29 across, of 588), and putting them away is what
  /// brings the paper into view.
  void keepTheOpening() {
    if (_standsFitted && _state.widget.unframedFit == null) {
      viewportNotifier.value = _unframed;
    }
  }

  /// The zoom, in the device units it would be stored in, a view nobody has
  /// framed is fitted at now — null where the view is stored, and [moved]
  /// tells every change of it.
  double? get _fittedZoom => viewportNotifier.value == null
      ? _state._zoomScale.toDevice(_viewport).zoom
      : null;

  set _viewport(CanvasViewport value) {
    _publishingViewport = true;
    viewportNotifier.value = _state._zoomScale.toDevice(_held(value));
    _publishingViewport = false;
    // The page read follows the view it moved (F-201).
    _state._bookState.followView();
    moved.tell();
  }

  /// Told when the view is written. What is drawn through the view hears
  /// it, and builds again by itself.
  ///
  /// 🚨a-view-change-rebuilds-the-whole-canvas-panel (2026-11-20): every
  /// write rebuilt the whole panel — the shell, the pill, the deck's gates
  /// and the tool's entrance with what the view moved — a pan's step, a
  /// pinch's, a wheel's, an owner's write.
  ///
  /// ⚖️A window that changed is not told here: the panel builds again for
  /// it, as it did ([rememberEditorViewportSize], `_PanelBuild._viewport`).
  final Telling moved = Telling();

  void dispose() {
    moved.dispose();
  }

  /// [view] held to [BrushCanvasPanel.viewLimit] in the window you look
  /// through — [view] itself on a canvas that has none.
  ///
  /// 🆕And under the lock on zooming in, where this view has one (I-27 —
  /// the drawing canvas, [CanvasZoomCeiling]): a view stored past it, by an
  /// owner or from before the lock was set, is shown AT it. 유저 on what a
  /// lock is (I-27-Q2, of a Fit that would pass it): the lock holds without
  /// exception — so it is held at the read, like the limit, and not only on
  /// the roads that zoom.
  CanvasViewport _held(CanvasViewport view) {
    final limit = _state.widget.viewLimit;
    final scale = _state._zoomScale;
    if (limit == null && scale.ceilingPercent == null) {
      return view;
    }
    final window = _resolvedVisibleRect();
    final under = scale.heldUnderCeiling(
      view,
      anchor: ViewportPoint(x: window.center.dx, y: window.center.dy),
    );
    return limit == null
        ? under
        : viewHeldTo(under, limit: limit, window: window);
  }

  /// The limit and the window it is held in, for the pan bars — null on a
  /// canvas that pans freely.
  ({Rect rect, Rect window})? get _panLimit {
    final limit = _state.widget.viewLimit;
    return limit == null ? null : (rect: limit, window: _resolvedVisibleRect());
  }

  /// Puts a STORED view back inside [BrushCanvasPanel.viewLimit] when it
  /// got outside without passing the setter — an owner wrote it, or the
  /// window or the limit changed under it.
  ///
  /// The read already shows it held; this makes the store — the value the
  /// owner reads (a page turner counts its pages from it) — say the same.
  /// A view nobody has framed stays unframed: there is nothing stored.
  ///
  /// ⛔Not before the panel has been laid out once. Until then the window
  /// is a stand-in (the canvas's own size), and a view an owner restored
  /// into the store before the first frame would be held — and stored —
  /// against a window that does not exist.
  void _holdTheStoredView() {
    final nothingHolds =
        _state.widget.viewLimit == null &&
        _state._zoomScale.ceilingPercent == null;
    if (nothingHolds ||
        viewportNotifier.value == null ||
        _editorViewportSize == null) {
      return;
    }
    final unheld = _unheld;
    final held = _held(unheld);
    if (identical(held, unheld)) {
      return;
    }
    _viewport = held;
    _syncViewportParent();
  }

  /// The notifier this panel is currently subscribed to — [viewportNotifier]
  /// is a getter whose identity changes with the prop, so the object to
  /// UNSUBSCRIBE from has to be remembered rather than recomputed.
  ValueNotifier<CanvasViewport?>? _listenedViewport;

  /// True while the panel is writing the view itself.
  ///
  /// Its own writes tell [moved] already, so hearing them back would only
  /// tell it twice for the same change.
  bool _publishingViewport = false;

  /// Repaints when the OWNER moves the view.
  ///
  /// 🚨The hole this closes is the price of sharing the object. The view
  /// used to arrive as a PROP, so an owner that re-framed it rebuilt this
  /// panel by definition; now it writes into a notifier the panel merely
  /// reads, and nothing schedules a frame. Measured on the playback stop
  /// restore (`editor_canvas_area.dart` writes the pre-play view straight
  /// into the notifier): the value was right and the canvas kept painting
  /// the playback framing.
  ///
  void handleViewportMovedByOwner() {
    if (_publishingViewport || !_state.mounted) {
      return;
    }
    // An owner's write is held like the panel's own (F-201) — at once, so
    // the owner's other listeners already read the held value.
    _holdTheStoredView();
    _state._bookState.followView();
    // The value already lives in the notifier — this call IS the repaint.
    moved.tell();
  }

  /// The last value the CALLER handed us through [BrushCanvasPanel.viewport].
  ///
  /// ⛔An INPUT marker, written in `build` and nowhere else. Writing it
  /// from the publish path is what made the panel revert itself.
  CanvasViewport? _lastSeenViewportInput;

  Size? _editorViewportSize;

  /// The middle of the box the strips left of it as it was remembered.
  Offset _boxCentre = Offset.zero;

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

  void _autoFrame(CanvasAutoFrameRequest request) {
    if (request.view case final kept?) {
      _standAt(kept);
      return;
    }
    final next = _state._fittedInto(
      _resolvedVisibleRect(),
      canvasRect: request.rect,
    );
    if (next == _viewport) {
      return;
    }
    setViewport(next);
  }

  /// Stands at [kept] ([CanvasAutoFrameRequest.view]) at the page the
  /// reader is on. The view reads its own page back as it lands (F-201), so
  /// a page turned since the view was kept — in the other viewer, say
  /// (F-382) — is turned to again: at the kept zoom, as every turn is.
  void _standAt(CanvasViewport kept) {
    final book = _state.widget.book;
    final reading = book?.page;
    setViewport(_state._zoomScale.fromDevice(kept));
    if (book != null && reading != null && book.page != reading) {
      book.turnTo(reading);
    }
  }

  void rememberEditorViewportSize(Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }
    if (_editorViewportSize == size) {
      return;
    }
    final previous = _editorViewportSize == null ? null : _boxCentre;
    _editorViewportSize = size;
    final groundGone = _state._floor?.groundGone ?? EdgeInsets.zero;
    final centre = _boxCentre = groundGone
        .deflateRect(Offset.zero & size)
        .center;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_state.mounted) {
        return;
      }
      if (previous != null) {
        _reanchorAfterBoxChange(previous, centre);
      }
      // Another window holds the view elsewhere (F-201).
      _holdTheStoredView();
      _state._rebuild(() {});
    });
  }

  /// Keeps what you are looking at where you are looking when the BOX
  /// changes size.
  ///
  /// Pan is a pure screen-space translation applied after zoom, rotation and
  /// flip, so a window whose centre moved by a delta is answered by moving
  /// pan by exactly that delta — nothing has to be unprojected.
  ///
  /// Only the FLOOR does this, and only for the box. Two deliberate limits:
  ///
  ///  * A docked panel has always let the artwork sit still against its
  ///    top-left corner, and nothing is asking it to change. The floor is the
  ///    one surface that grows by hundreds of pixels the moment a dock opens
  ///    or the window resizes, which is where "the drawing walked into the
  ///    corner" comes from.
  ///  * A COVER change is left alone on purpose. When a panel opens over the
  ///    canvas the artwork does not move on screen — only the window onto it
  ///    shrinks — and sliding the picture out from under a panel the user
  ///    just opened, or shifting it on every frame of a splitter drag, is a
  ///    motion nobody asked for.
  ///
  /// 🗣️유저 2026-11-20 (card
  /// a-canvas-panel-rebuilds-its-chrome-on-every-height-change, Q1): 「08-06
  /// 대로 — 메인 캔버스(바닥)만 가운데를 따라가고, 붙은 패널은 그림이 왼쪽
  /// 위에 가만히 있다」. ↩️The floor was told apart by `floorCover == null`
  /// until 3ce44558f (08-07) made the cover a plain inset; every panel then
  /// followed the centre, with no word of why, and a docked panel paid a pan
  /// on every frame its height changed — a rail scrolled over it, a
  /// splitter dragged.
  ///
  /// The delta is the BOX's doing and nothing else: half of what its size
  /// changed by, which is what the centre of the window you look through
  /// moves by too while the cover fits in the box — the cover is on both
  /// sides of the subtraction and falls out. ↩️It was taken from the two
  /// windows, both laid with the cover of the moment (08-06 – 11-22) — the
  /// NEW size's, as the box is laid: where that cover is wider than the
  /// size left behind, [canvasVisibleRect] keeps a pixel of its window at
  /// the leading edge, and that centre moved by what the cover did as well.
  /// 🔬A phone's floor turned and back, 1080×2424 at 2.625
  /// (the-view-stays-moved-after-the-screen-turns-and-back, 2026-11-22):
  /// turned, the left cover (369.5) is wider than the upright box (315.4);
  /// upright, the top and bottom ones (482.7) are taller than the turned
  /// box (363.4) — so the two turns did not cancel and the view came back
  /// 279 device pixels left and 158 up.
  ///
  /// Centre to centre of the box a ground of the strips' own leaves
  /// ([CanvasFloorInsets.groundGone]): where that goes from under them, or
  /// comes back, the floor grows at its top and not at its foot, and the
  /// picture stands where it stood on the screen. ↩️Of the box the strips
  /// leave: the pills stand 4 further in with no ground, on the top edge and
  /// on no foot, and the picture went down by the half of it (보드/인프라
  /// 12-26).
  ///
  /// A view that stands fitted has nothing to hold: it is the fit into the
  /// box as it is now. ↩️The first box that changed under one stored it —
  /// moved by the middle, at the zoom of the box before.
  void _reanchorAfterBoxChange(Offset before, Offset after) {
    if (!_state._onFloor || before == after || _standsFitted) {
      return;
    }
    final moved = after - before;
    setViewport(_viewport.translated(dx: moved.dx, dy: moved.dy));
  }

  void setViewport(CanvasViewport viewport) {
    _viewport = viewport.clamped();
    _syncViewportParent();
  }

  /// Tells the owner the view moved, in DEVICE pixels.
  ///
  /// ⚠️Notification ONLY. The value is already in the owner's notifier by
  /// the time this runs — writing a "last published" marker here is what
  /// used to make the panel revert itself.
  ///
  /// ⛔The STORED value, not `toDevice(_viewport)`: the two agree to within
  /// a float ulp, and handing out the one that is already in the notifier
  /// means a caller that echoes it straight back is a no-op rather than a
  /// change. It also keeps the rule with no exceptions — every viewport
  /// that crosses this panel's boundary, in either direction and through
  /// any of the three channels, is in device pixels.
  void _syncViewportParent() {
    final onChanged = _state.widget.onViewportChanged;
    if (onChanged == null) {
      return;
    }
    onChanged(viewportNotifier.value ?? CanvasViewport());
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
      _viewport.zoom,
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
    _viewport = _state._zoomScale.zoomedTo(
      _viewport,
      nextZoom: nextZoom,
      anchor: anchor,
    );
    // ⚠️Through the shared publisher, not `onViewportChanged` directly:
    // that left `_lastWidgetViewport` stale for one build, and the
    // controlled re-apply on the next build would then overwrite — and
    // discard a ratio hold that had just been set.
    _syncViewportParent();
  }

  void _fitToView() {
    final canvasSize = _state.widget.canvasSize;
    final target =
        _state.widget.fitFocusRect ??
        _state._bookState.fitRect ??
        canvasSize.canvasRect;
    _viewport = _state._fittedInto(
      _resolvedVisibleRect(),
      canvasRect: target,
    );
    _syncViewportParent();
  }

  /// The panel's LAYOUT box — the surface you touch. Pan bars, the gesture
  /// layer and the shell memo want this one.
  Size _resolvedEditorViewportSize() {
    return _editorViewportSize ??
        Size(
          _state.widget.canvasSize.width.toDouble(),
          _state.widget.canvasSize.height.toDouble(),
        );
  }

  /// The window you LOOK THROUGH, in layout coordinates. Every verb that
  /// frames the artwork wants this one — see [canvasVisibleRect].
  Rect _resolvedVisibleRect() =>
      canvasVisibleRect(_resolvedEditorViewportSize(), _state._framingInsets);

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
    final center = _resolvedVisibleRect().center;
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
    _viewport.rotationDegrees + degrees,
  );

  void _rotateToAroundCenter(double degrees) {
    setViewport(
      _viewport.rotatedAround(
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
      _viewport.rotationDegrees,
      AppInput.settings.value.rotationSnapDegrees,
      up: clockwise,
    ),
  );

  void _toggleFlipHorizontal() {
    setViewport(_viewport.flippedAround(anchor: _viewportCenterAnchor));
  }

  void _toggleFlipVertical() {
    setViewport(_viewport.flippedVerticalAround(anchor: _viewportCenterAnchor));
  }

  /// Straightens the rotation to 0° around the viewport center, keeping
  /// zoom/pan/flips (UI-R18 #20).
  void _resetRotation() => _rotateToAroundCenter(0);

  /// The angle-label drag (UI-R18 #21): one degree per pixel, anchored to
  /// the viewport center.
  void _rotateByDrag(double deltaDegrees) {
    _rotateAroundCenter(deltaDegrees);
  }

  /// The point on the canvas under [event].
  CanvasPoint canvasPointOf(PointerEvent event) =>
      _viewport.viewportOffsetToCanvas(event.localPosition);
}
