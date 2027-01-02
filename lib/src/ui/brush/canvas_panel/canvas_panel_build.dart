part of '../brush_canvas_panel.dart';

/// ONE BUILD OF THE BRUSH CANVAS PANEL — the shell around the viewport,
/// the viewport's size, and the gesture layer that owns every pointer on
/// the canvas (strokes, the selection, the manipulators, pan and zoom).
///
/// 🚨A collaborator carved out of `_BrushCanvasPanelState` (the audit's
/// cognitive cut, Round 6, 2026-09-03): `build` was 415 lines with a
/// 315-line gesture-layer closure nested two builders deep, scoring 75 on
/// the meter. Constructed PER BUILD; it reaches the state through
/// `_state`.
class _PanelBuild {
  _PanelBuild(this._state);

  final _BrushCanvasPanelState _state;

  /// The bars this build lays: asked for once, a host's own being made anew
  /// at every asking ([_CanvasPanelShellBars.memoizedBars]).
  late final _bars = _state._shellBars.memoizedBars();

  Widget build(BuildContext context) {
    // 🚨The marker is an INPUT marker, and that is the whole fix.
    //
    // It used to be written from two places with two different meanings —
    // "what the caller gave me" here, and "what I gave the caller" in the
    // publish path. So the moment the panel moved the view, the marker
    // became the panel's own emission, the caller's prop (still a frame
    // behind) compared as DIFFERENT, and the panel reverted its own
    // change. That is one measured defect and one near miss from a single
    // line. Written only here, it means what the condition needs: take the
    // prop when the CALLER changed it, and never when the panel did.
    if (_state.widget.viewport != null &&
        _state.widget.viewport !=
            _state._viewportState._lastSeenViewportInput) {
      _state._viewportState._lastSeenViewportInput = _state.widget.viewport;
      // ⛔Straight into the notifier, NOT through `_viewport` — the prop is
      // already in DEVICE units, and the setter's job is to convert INTO
      // them. Going through it would multiply by the ratio a second time.
      _state._viewportState._publishingViewport = true;
      _state._viewportState.viewportNotifier.value = _state.widget.viewport;
      _state._viewportState._publishingViewport = false;
    }
    return Padding(
      key: const ValueKey<String>('brush-canvas-panel'),
      // Zero: panels sit flush against the dock and the timeline (the
      // shell draws its own chrome).
      padding: EdgeInsets.zero,
      // 🚨Its own SEMANTICS boundary, like every dock region (2026-09-26):
      // the panel lays itself out again at every pen-up, and each layout
      // re-walked the ROOT's share of the semantics tree for it.
      child: Semantics(container: true, child: _panelBox(context)),
    );
  }

  // The deck's state: assigned whenever the deck is built ([_deckIn]) — at
  // every layout of the viewport, which may lay out more than once per build
  // — and read by the gesture layer built in the same call: so `late`, not
  // `late final`. The nullable ones are copied into locals where a null
  // check must promote.
  late Widget _canvasView;
  late Widget Function(BuildContext context, CanvasViewport viewport)?
  _overlayBuilder;
  late Widget Function(BuildContext context, CanvasViewport viewport)?
  _controlsBuilder;
  late CanvasUnderlayBuilder? _underlayBuilder;
  late ValueListenable<bool>? _contentStrokeActive;
  late bool _selectionLayerActive;
  late CanvasSelectionRegion? _idleSelection;

  /// The viewport for the room the shell gives it — remembered as the box is
  /// laid out ([_PanelBoxLayout]): the deck ([_deckIn]), built again at every
  /// layout.
  ///
  /// ⚖️a-view-change-rebuilds-the-whole-canvas-panel (관제 12-05, the
  /// card's law for reopening it: the rail's height measured on the Surface
  /// before it lands): ONE deck per build — the room told in the layout to
  /// what is drawn through the view, the bars after the frame — read heavier
  /// there while a docked panel's height was dragged, RASTER p95 5.0 → 9.0
  /// ms at the median of six pairs in turns (12-05 07:15; 11-20 the same
  /// way), and this road 10.8 → 5.0 the hour after (07:57). That p95 falls
  /// in two bands, ~4.5 and ~9–14 ms, whose shares move with the hour for
  /// one build, so neither may be the code's; nothing a test VM or the main
  /// PC sees tells them apart, and the Surface builds the panel in 1–3 ms
  /// either way. So the room keeps the road measured harmless: only a write
  /// of the view builds no panel ([_CanvasPanelViewport.moved]).
  Widget _viewport(BuildContext context, BoxConstraints _) => _deckIn(context);

  /// The canvas view, the gesture layer that owns every pointer on it, and
  /// the ants of an idle selection while a painting tool is armed.
  Widget _deckIn(BuildContext context) {
    _canvasView = _throughTheView(_state._buildViewportContent);
    _overlayBuilder = _state.widget.viewportOverlayBuilder;
    _controlsBuilder = _state.widget.viewportControlsBuilder;
    _underlayBuilder = _state.widget.viewportUnderlayBuilder;
    _contentStrokeActive = _state.widget.contentStrokeActive;

    // R26 #15: selection works with NO frame under the
    // playhead too — the region is view state, and every
    // pixel op (lift/fill/draw-inside) already guards the
    // missing coordinator itself.
    _selectionLayerActive = _state._selectionSeat.selectionLayerMounted;
    // R28-S: with a painting tool armed the panel paints the
    // committed region's ants itself (the interaction layer
    // is not mounted, but the selection still exists).
    _idleSelection = _state._selectionSeat.idleSelectionRegion;

    return SizedBox.expand(
      key: const ValueKey<String>('brush-canvas-editor-viewport'),
      // Pan/zoom input lives on the panel — not the interactive
      // canvas — so navigation keeps working when the viewport
      // shows the blank paper or playback instead of a frame.
      child: PictureUpViewScope(
        view: _state._pictureUp,
        together: _state._picturesUp,
        picturesLeftUp: _state._picturesLeftUp,
        child: _gestureLayer(context),
      ),
    );
  }

  /// The panel's box for the space it was given: the shell around the
  /// viewport, filling the constraints — the canvas size, and the bar's
  /// height under it, on an axis left unbounded.
  ///
  /// 🚨I-57 (10-13): a LIMIT, not a LayoutBuilder. The builder measured the
  /// constraints to pick between the two, and a builder runs again whenever
  /// the panel is built: its layout repainted the shell — the pill, its
  /// swatches and readouts, the panbars — on every notify and every cut
  /// crossed.
  Widget _panelBox(BuildContext context) => LimitedBox(
    maxWidth: _state.widget.canvasSize.width.toDouble(),
    maxHeight:
        _state.widget.canvasSize.height.toDouble() +
        _CanvasViewportBottomBar.heightIn(context),
    child: SizedBox.expand(
      // Every bar in the panel — its panbars, and any it holds — stands in
      // the panel's lane ([_BrushCanvasPanelState._lane], F-440).
      child: AppScrollbarLaneScope(
        lane: _state._lane,
        child: CustomMultiChildLayout(
          key: const ValueKey<String>('canvas-editor-panel-shell'),
          delegate: _PanelBoxLayout(
            pillSeat: _pillSeat(context),
            roomIs: _state._viewportState.rememberEditorViewportSize,
            pillStandsBelow: _state._rememberViewPillBelow,
          ),
          children: [
            // Nothing shows through — the canvas lays its backdrop over the
            // whole box as the screen shows it, over THIS ground
            // ([backdropOnScreen], F-114) — but the floor is the one surface
            // with no panel behind it, so it states its own floor colour
            // rather than borrowing whatever the route happens to be sitting
            // on. One answer for it ([stageGround]): the film and the fade's
            // wash lay the backdrop over the same ground.
            LayoutId(
              id: _PanelPart.ground,
              child: const ColoredBox(color: stageGround),
            ),
            LayoutId(id: _PanelPart.canvas, child: _canvasLayer()),
            LayoutId(
              id: _PanelPart.furniture,
              child: Padding(
                padding: _state._floorStrips,
                child: _shell(),
              ),
            ),
            if (_state.widget.pill)
              // In a layer of its own size, as a docked panel's strips are
              // ([_CanvasEditorPanelShell._dockedStrip]).
              LayoutId(
                id: _PanelPart.pill,
                child: RepaintBoundary(child: _pill(context)),
              ),
          ],
        ),
      ),
    ),
  );

  /// ★THE CANVAS IS ITS OWN LAYER, and the shell's furniture is another.
  /// This is where a cursor move's repaint stops.
  ///
  /// The deck round put the artwork behind a boundary so the cursor could
  /// not re-record IT, and that held — but paint still climbed out of the
  /// viewport once per move and re-recorded the floor, the two panbar
  /// capsules and the pill. A boundary INSIDE the viewport (between the
  /// ClipRect and the deck) was tried first and appeared to do nothing, so it
  /// was removed and the remainder written off as unexplained.
  ///
  /// 🚨It appeared to do nothing because the metric saturates: a counting
  /// painter rises at most once per frame no matter how many descendants
  /// dirtied, so with two sources above it, muting one changes nothing that
  /// can be seen. Bisecting with a second boundary OUTSIDE the panel located
  /// the real stopping point — here, one level above everything the viewport
  /// owns. With this, the inner one is genuinely redundant and stays gone.
  ///
  /// What it costs: the canvas composites into its own layer. That is what it
  /// is FOR — the shell above and the artwork below now change independently,
  /// which is the honest description of their relationship.
  Widget _canvasLayer() => RepaintBoundary(
    child: KeyedSubtree(
      key: const ValueKey<String>('canvas-editor-panel-content'),
      child: Listener(
        onPointerDown: (_) => _state._viewportState.keepTheOpening(),
        child: LayoutBuilder(builder: _viewport),
      ),
    ),
  );

  /// The view pill in its capsule, laid on the drawing — handed back while
  /// it is the same, as the furniture is ([_shell]).
  ///
  /// ⛔THE STROKE FADE IS GONE (H3, 유저 2026-08-21: 「스트로크중에 캔버스
  /// 패널의 알약 살짝 안보이게하는 기능 있는데, **삭제.** 다른 알약에도
  /// 이런거있으면 삭제 … 진짜 그냥 **알약 불투명도 낮추는거만 심플하게
  /// 삭제**」).
  ///
  /// It dropped to 0.16 for the duration of a stroke, argued for as "the
  /// controls are in the way exactly then". They are not: the artwork keeps
  /// every pixel the controls do not cover, and chrome that half-vanishes
  /// while the hand works reads as the app flickering rather than as room
  /// being made.
  ///
  /// ⚠️What is NOT removed, in the user's own breath: 「스트로크중 알약 위치로
  /// 이동했다고 스트로크 끊는다거나 그런건 그대로 둠」. Whether reaching the
  /// pill interrupts a stroke is a POINTER question and is untouched here.
  Widget _pill(BuildContext context) {
    final pill = _bars.bottom;
    final height = _CanvasViewportBottomBar.heightIn(context);
    return keptWhileSame(
      _state._shellBars._kept,
      #viewPill,
      (ByIdentity(pill), height),
      () => CanvasCapsule(
        keyValue: 'canvas-view-pill',
        height: height,
        child: pill,
      ),
    );
  }

  /// What the pill is seated by.
  _ViewPillSeat _pillSeat(BuildContext context) {
    final state = _state;
    final floor = state._floor;
    final overlay = floor?.overlay ?? EdgeInsets.zero;
    return _ViewPillSeat(
      room:
          state._floorStrips +
          EdgeInsets.only(right: state._onFloor ? 0 : state._panbarLane),
      coverTop: state._floorCover.top + overlay.top,
      height: _CanvasViewportBottomBar.heightIn(context),
      edgePills: floor?.edgePills ?? CanvasEdgePills.none,
      rails: floor?.rails ?? CanvasSideRails.none,
    );
  }

  /// The shell's furniture over the canvas — the panbars, the left edge
  /// ([_CanvasEditorPanelShell]) — handed back while what it is laid from is
  /// the same ([keptWhileSame]).
  ///
  /// 🔬F-657 (12-11, a census of twenty steps inside a cut): a step built
  /// the panel again for the picture it shows, and the furniture with it —
  /// its seats, the three capsules and the sheets they stand on, 32 of the
  /// 117 widgets a step built — for bars that had not moved. Only the deck
  /// under the view hears the panel built again ([_viewport]).
  ///
  /// Laid from its FACTS and nothing else, so nothing it shows can be left
  /// out of them: the bars as their own keep hands them back
  /// ([_CanvasPanelShellBars] — what makes a bar again makes this again),
  /// what the floor says, what the panel is told. The view the picture
  /// stands at builds the panbars again by itself (H108); the pill hears it
  /// by its own signal.
  Widget _shell() {
    final state = _state;
    final bars = state._shellBars;
    final floor = state._floor;
    final facts = (
      bars: (
        ByIdentity(_bars.right),
        ByIdentity(_bars.horizontal),
      ),
      transport: state.widget.transport,
      edgePills: floor?.edgePills ?? CanvasEdgePills.none,
      viewPillBelow: state._viewPillBelow.value,
      documentName: state.widget.documentName,
      documentAbsent: state.widget.documentAbsent,
      warning: ByIdentity(state.widget.warning),
      // The capsules float INSIDE what the panels left over.
      cover: state._floorCover,
      onFloor: state._onFloor,
      lane: state._panbarLane,
      panbars: state.widget.panbars,
      rails: floor?.rails ?? CanvasSideRails.none,
      overlay: floor?.overlay ?? EdgeInsets.zero,
    );
    return keptWhileSame(
      bars._kept,
      #furniture,
      facts,
      () => _CanvasEditorPanelShell(
        rightStripBar: state._onThePicture(
          (_, _) => bars.memoizedRightStripBar(),
        ),
        horizontalStripBar: state._onThePicture(
          (_, _) => bars.memoizedHorizontalStripBar(),
        ),
        transport: facts.transport,
        edgePills: facts.edgePills,
        viewPillBelow: facts.viewPillBelow,
        documentName: facts.documentName,
        documentAbsent: facts.documentAbsent,
        warning: state.widget.warning,
        cover: facts.cover,
        onFloor: facts.onFloor,
        lane: facts.lane,
        panbars: facts.panbars,
        rails: facts.rails,
        overlay: facts.overlay,
      ),
    );
  }


  /// What [build] gives for the view as it is, built again as it moves
  /// ([_CanvasPanelViewport.moved]).
  Widget _throughTheView(Widget Function(BuildContext context) build) =>
      ListenableBuilder(
        listenable: _state._viewportState.moved,
        builder: (context, _) => build(context),
      );

  /// What sits on the artwork — [_toolDeck], behind the view hold's gate
  /// (I-15 · I-88): while the 「이동」 or the
  /// 「회전」 key is held the deck takes no pointer at all, so every tool
  /// stands down for the view at once, and the hand says what a press will
  /// do.
  ///
  /// The mapped buttons are read INSIDE the gate, with the tools: what one
  /// holds is a tool, and it stands down for the view with the rest
  /// ([_toolsHeard]).
  Widget _cursorDeck(BuildContext context) =>
      ViewHoldGate(child: _toolDeck(context));

  /// What the line from the last stroke stands down while it is in force
  /// (I-119) — the drawing view would draw: the tools and what the
  /// buttons are mapped to under the census, and the controls over them.
  /// The census hears its press ([_CanvasPanelLine]).
  ///
  /// ↩️It stood the whole deck down, the census with it once the census
  /// went into the tool's entrance (F-377): the line no longer heard the
  /// hand it runs to, nor the click that lands it.
  Widget _standsDownForTheLine(Widget child) => ValueListenableBuilder<bool>(
    valueListenable: _state._line.inForce,
    builder: (context, inForce, child) =>
        IgnorePointer(ignoring: inForce, child: child),
    child: child,
  );

  /// The tool's layers, heard by the mapped buttons — so they hear a press
  /// whichever tool's layer took it. ↩️They were an ancestor of the whole
  /// deck, and heard a control's press after it had claimed its own
  /// (pointer-down is dispatched deepest-first); under the tool's entrance
  /// a control's press never reaches them (F-377).
  ///
  /// While a held eyedropper waits for the hand the tool's layers take no
  /// pointer: a press that comes onto the canvas then is the eyedropper's
  /// pick, which the buttons read ([_CanvasPanelMappedButtons.down]) — the
  /// layers stand for the tool still in hand, and would draw with it.
  /// ⚠️Asked AT THE HIT TEST, as the controls' gate is ([_toolDeck]): the
  /// eyedropper's own layers come a frame after the press takes it.
  Widget _toolsHeard(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerHover: _state._mappedButtons.hover,
    onPointerDown: _state._mappedButtons.down,
    onPointerMove: _state._mappedButtons.move,
    onPointerUp: _state._mappedButtons.up,
    onPointerCancel: _state._mappedButtons.up,
    child: MetaData(
      metaData: _state.widget.onEyedropperPick == null
          ? null
          : LentEyedropper.ground,
      behavior: HitTestBehavior.translucent,
      child: HitGate(
        admits: (_) => !CanvasUnderTheHand.awaitsTheHand(),
        child: _toolLayers(context),
      ),
    ),
  );

  /// The deck: two ENTRANCES, one over the other — the CONTROLS on top
  /// ([BrushCanvasPanel.viewportControlsBuilder]: the standing row's box,
  /// what is adjusted on the canvas, a run's layer; and the selection's pill)
  /// and the TOOL's under them ([_toolEntrance]).
  ///
  /// 🗣️F-377 (유저 2026-10-17): 「그런 누름 관련, 입구 확실하게 나눠서
  /// 근본/구조적으로 해결해줬으면」. A Stack hands a pointer to the first child
  /// that takes it, so a press or a hover a control takes never reaches the
  /// tool's entrance and nothing of the tool's answers it: not its aim, not
  /// its cursor (F-285, 유저 10-17: 「도구가 연관이 없는 곳에선 기본커서.
  /// 트랜스폼fx든 뭐 그런거 전부」), not the notice a press with no cel under
  /// it earns. And from a control's press to its lift the tool's entrance
  /// takes no pointer at all ([_ControlHolds]): a drag that outruns its
  /// handle meets no tool on the way.
  ///
  /// ↩️Those three were ANCESTORS of the whole deck — the census and the
  /// cursor's region here, the notice around the panel on
  /// `MainCanvasBrushHost` — and so heard every press the camera's box took:
  /// 「카메라 옮길때도 브러시 커서 뜬다거나 드로잉 허용안된 레이어라고 뜨는데 …
  /// 카메라 사이즈를 프로젝트 설정에서 캔버스에서 조정버튼통해 바꿀때도 뜸」.
  ///
  /// ⛔Always a deck. The bare canvas stood alone while no cursor visual was
  /// armed, and that switch cost twice: a predicate missing from its list
  /// dropped a cursor outright (the fill bucket was dead on the three
  /// sheets, which pass no underlay or overlay), and crossing it re-created
  /// the whole content — a sheet's every stratum re-recorded when its brush
  /// switch was touched.
  Widget _toolDeck(BuildContext context) {
    final controlsBuilder = _controlsBuilder;
    return Stack(
      children: [
        Positioned.fill(
          // Closed while a control holds a pointer: a gesture that began on
          // one is that control's to its lift ([_ControlHolds]). ⚠️Asked AT
          // THE HIT TEST, not through a rebuild as the view hold's gate is
          // (`ViewHoldGate`): a press that follows a lift must find the
          // tools open, and a rebuild comes a frame later. A key opens that
          // gate; a lift opens this one.
          child: HitGate(
            admits: (_) => !_state._controlHolds.held,
            child: _toolEntrance(_standsDownForTheLine(_toolsHeard(context))),
          ),
        ),
        // The selection's pill, under every tool whose layer does not lay
        // it (유저 2026-12-25, the-selections-pill-stays-with-any-tool).
        // Not while the canvas takes no tool: the Select tool's goes then
        // too, with its layer.
        if (_idleSelection case final selection?
            when _state.widget.toolInputEnabled)
          _controlOver(
            const ValueKey<String>('canvas-selection-pill-place'),
            (_, viewport) => _state._selectionPill(selection, viewport),
          ),
        // F-222: the standing row's box sits over every tool, and claims the
        // presses that are its own. Keyed: a grab in flight must not lose
        // its State as the pill under it comes and goes.
        if (controlsBuilder != null)
          _controlOver(
            const ValueKey<String>('canvas-controls-place'),
            controlsBuilder,
          ),
      ],
    );
  }

  /// A control over the tools ([_toolDeck]), laid on the picture as it is
  /// shown.
  Widget _controlOver(
    Key key,
    Widget Function(BuildContext context, CanvasViewport viewport) control,
  ) => Positioned.fill(
    key: key,
    // Hit only where a control is, so what it records are the presses the
    // controls took.
    child: _standsDownForTheLine(
      Listener(
        behavior: HitTestBehavior.deferToChild,
        onPointerDown: _state._controlHolds.hold,
        child: _state._onThePicture(control),
      ),
    ),
  );

  /// The TOOL's entrance ([_toolDeck]) — what hears a pointer only where no
  /// control over the tools took it:
  ///
  ///  * the census of where the pointer is (R27 #17), the aim every tool
  ///    cursor reads ([_BrushCanvasPanelState._noteCanvasPointer]);
  ///  * the system cursor the tool asks for ([_CanvasPanelToolCursor.region]);
  ///  * the line from the last stroke's press and lift (I-119);
  ///  * a press no tool layer hears, asking for its cel once
  ///    ([_CanvasPanelTap.pressNoLayerHears]), and a press's end settling a
  ///    block no stroke claimed ([BrushCanvasPanel.onAutoFrameSettled]).
  Widget _toolEntrance(Widget tools) => MouseRegion(
    // The census's other half: WHEN THE POINTER LEAVES — the canvas, or for a
    // control over it. Everything below only ever learns where the pointer
    // is; without an exit the last position stayed authoritative for ever,
    // and a tool cursor armed afterwards would draw itself where the hand
    // used to be.
    opaque: false,
    hitTestBehavior: HitTestBehavior.translucent,
    // Entering is being there. A pointer can arrive WITHOUT moving — a
    // control's lift or a view hold's opens this entrance under a resting
    // hand — and its aim must not wait for the next move, or the outline's
    // hidden system cursor shows nothing until then.
    onEnter: (event) {
      _state._hoverDevicesInside.add(event.device);
      _state._noteCanvasPointer(event);
    },
    onExit: (event) {
      // A departing device releases its OWN hold only. It may not decide
      // the aim is nobody's while a second hoverer or a pressed pointer
      // still has it.
      if (!_state._hoverDevicesInside.remove(event.device)) {
        return;
      }
      if (_state._tap.aimIsHeld) {
        return;
      }
      _state._forgetCanvasPointer();
    },
    // R27 #17: a passive census of where the pointer is — button-held moves
    // included — so a cursor that arms mid-gesture knows where to appear.
    // Translucent and handler-only: it consumes nothing.
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: _state._noteCanvasPointer,
      onPointerDown: (event) {
        _state._tap.beginCanvasPointer(event);
        _state._noteCanvasPointer(event);
        _state._line.press(event);
        _state._tap.pressNoLayerHears(event);
      },
      onPointerMove: _state._noteCanvasPointer,
      // …and the exit above is the whole story ONLY for pointers Flutter
      // reports an exit for. A finger, a pen TAIL or an `unknown` device
      // writes through this same census and then leaves without a word, so
      // the ring stayed where the hand had been — for ever. For those, the
      // contact ending IS the exit.
      onPointerUp: _endToolPress,
      onPointerCancel: _endToolPress,
      child: _state._toolCursor.region(tools),
    ),
  );

  // The line from the last stroke lands where its press lets go (I-119),
  // before the aim is let go.
  void _endToolPress(PointerEvent event) {
    _state._line.letGo(event);
    _state._tap.endCanvasPointer(event);
    if (!_state._aLineAwaitsItsCel) {
      _state.widget.onAutoFrameSettled?.call();
    }
  }

  /// The tool's layers — underlay, canvas, overlay, the tap layer, the
  /// selection and text layers and the idle ants.
  Widget _toolLayers(BuildContext context) {
    final overlayBuilder = _overlayBuilder;
    final underlayBuilder = _underlayBuilder;
    final idleSelection = _idleSelection;
    return Stack(
      children: [
        if (underlayBuilder != null)
          Positioned.fill(
            child: _throughTheView(
              (context) => underlayBuilder(
                context,
                _state._viewportState._viewport,
                // ★ONE PLACE DECIDES WHETHER THERE IS A PAINTER, and
                // it is the builder. This call site used to ask the VERB
                // coordinator first — a second copy of the same decision,
                // with the ROW question mixed in — so standing on a
                // property lane never even asked, and the live row sat in
                // the composite tree with nobody to paint it. 🗣️유저
                // 2026-09-12: 「레이어에 서있을땐 그림 제대로 보이는데
                // 트랜스폼에 서면 그림이 사라져」. The builder answers null
                // by itself when there is nothing to paint.
                _state._activeSurfacePainter(),
                (
                  liveRow: _state._selectionFloat,
                  liftedRows: _state._rowsHeldBeside(),
                ),
              ),
            ),
          ),
        Positioned.fill(child: _canvasView),
        if (overlayBuilder != null)
          Positioned.fill(child: _state._onThePicture(overlayBuilder)),
        // Non-painting tools (P5 eyedropper / P6
        // fill): one tap layer ABOVE the canvas
        // absorbs the pointer so no stroke starts.
        if (_state._tap.toolTapHandler() != null)
          _state._tap.toolTapLayer(),
        // The P9 selection tools own the pointer
        // while active (marquee/lasso/move) —
        // strokes cannot start below the layer.
        if (_selectionLayerActive)
          _state._selectionLayer(),
        // R9-rest: the text tool owns the pointer while it is in hand — a
        // press sets a text or takes hold of one, and no stroke starts
        // below.
        if (_state._text.layerMounted) _state._text.layer(),
        // R28-S: the selection is a DOCUMENT
        // fact, so its ants stay on screen under
        // every other tool too — that is what
        // makes "선택하고 다른 툴" legible (R26
        // #18). Purely decorative: the layer
        // above owns all interaction.
        //
        // In the deck while no selection layer is, drawing nothing while
        // nothing is selected: the ants up are told the selection is gone
        // as they are told it came ([AntsOnceTold]).
        if (!_selectionLayerActive) _state._idleSelectionAnts(idleSelection),
        // The line from another start's ants — the last stroke's (I-119), a
        // gradient's press (F-641). Always in the deck —
        // they draw nothing while there is no line — and keyed, so the
        // tool layers above coming and going never make them anew.
        Positioned.fill(
          key: const ValueKey<String>('line-from-another-start-ants'),
          child: _state._line.ants(),
        ),
      ],
    );
  }

  Widget _gestureLayer(BuildContext context) {
    final hud = _state.widget.flipHud;
    final layer = ListenableBuilder(
      // The view the layer works through moves under it; what it holds does
      // not build for that ([_CanvasPanelViewport.moved]).
      listenable: _state._viewportState.moved,
      builder: (context, deck) => _gesturesOver(deck!),
      // Nothing drawn in the viewport (canvas, playback
      // frames, camera overlay) may paint outside the panel.
      child: ClipRect(
        // ★★THE CURSOR DECK (유저, R4 #3: 커서가 살짝 늦게
        // 따라오는 게 아니라 진짜 렉이 있다, 60fps여야 하는데
        // 20fps로 보이는 느낌).
        //
        // The tool cursor used to be a `Positioned` SIBLING
        // of the artwork inside one Stack. Moving it marked
        // that Stack for layout, layout marks for paint, and
        // `PaintingContext.paintChild` branches on
        // `child.isRepaintBoundary` AND NOTHING ELSE — a
        // painter's `shouldRepaint` is consulted only when
        // its instance is swapped, never on the walk. So
        // every unboundaried sibling re-ran its painter on
        // every pointer event: `CanvasLayerStackView`
        // (paper + every layer below + onion ghosts, with a
        // `saveLayer` per group buffer), `_StagePlanes`, the
        // selection layer. That is the ~20fps.
        //
        // Two widgets:
        //
        //  (B) puts the moving `Positioned`s in a Stack of
        //      their own, so the cursor's layout dirt never
        //      reaches the Stack the artwork is in;
        //  (C) gives the artwork a cached LAYER, which is
        //      the actual fix — measured at 8 canvas
        //      re-records over 8 moves without it and 0
        //      with it.
        //
        // ⛔A third boundary, wrapping this whole thing to
        // stop paint escalating past the `ClipRect`, was
        // designed and then REMOVED: it changed no
        // measurement. Paint above the viewport still climbs
        // once per move (the shell floor and the capsules
        // re-record; the artwork does not), and that
        // boundary did not stop it — with or without it the
        // count was identical. Shipping it would have been a
        // claim the numbers do not support. The remaining
        // escalation is unexplained and cheap; it is written
        // down rather than papered over.
        //
        // ⚠️The rule for (B)'s children is: every one either
        // paints nothing or carries its own boundary. The
        // `SizedBox.shrink()` a cursor returned while its
        // notifier was null satisfied the first half — and
        // KEEPING that shrink was what preserved the R3 #8
        // oracle (`findsNothing` before the pointer has been
        // anywhere), which is why this was a Stack of widgets
        // and not a custom render object gated in `paint`.
        //
        // 🚨★★★F-130 (2026-09-15) made it that render object
        // after all — `ToolCursorSprite`, its own boundary,
        // moving its inner layer by offset with no build, no
        // layout and no paint per move — because a Stack of
        // `Positioned`s still rebuilt three widgets, re-laid
        // this Stack out and re-recorded everything between
        // the shell boundary and here on every pointer event
        // (measured). The R3 #8 oracle did not die with the
        // shrink: it is `RenderToolCursorSprite.debugPosition`,
        // null for exactly the reason `findsNothing` used to
        // be.
        //
        // ⛔Do NOT boundary the underlay or the overlay. It
        // would be a real further win during a stroke, and
        // it would also blind the cost oracle, which counts
        // a painter mounted through `viewportUnderlayBuilder`
        // precisely because the paint walk still reaches it.
        child: SizedBox.expand(
          child: Stack(
            key: const ValueKey<String>('canvas-cursor-deck'),
            fit: StackFit.expand,
            // NO CLIP: a `Stack` clips only WHEN a child
            // overflows, so its clip layer would come and go
            // as the cursor crosses the panel edge — a layer
            // the tree does not need, since the `ClipRect`
            // one level up already owns that promise.
            //
            // ⚠️This used to carry a justification that was
            // simply FALSE: "a compositing-bits update
            // propagates past repaint boundaries by design".
            // It does not — `markNeedsCompositingBitsUpdate`
            // stops the moment `parent.isRepaintBoundary`
            // (rendering/object.dart:3206). The clip was
            // never the escalation path; the escalation was
            // ordinary `markNeedsPaint`, and it stops at the
            // shell boundary. Keeping the widget, dropping
            // the story.
            clipBehavior: Clip.none,
            children: [
              // ★The artwork layer sits on the DEVICE-PIXEL
              // grid — and as of R11 it does so BY
              // CONSTRUCTION, with nothing here to make it
              // true.
              //
              // An `IntegralLayerOffset` used to wrap this
              // boundary. It measured its own accumulated
              // offset after each frame and cancelled the
              // fraction, which worked in the settled state
              // and failed on the frame OF an ancestor
              // layout change — a post-frame measurement is
              // one frame behind exactly when a tool panel
              // opens or the active layer switches, which
              // are the moments the artwork was seen to hop
              // (#1106, device 2026-08-17). R11 quantizes
              // every app-chosen offset from the window
              // origin down, in LAYOUT, so this boundary is
              // integral on the change frame too;
              // `canvas_boundary_on_grid_test.dart` measures
              // it there.
              //
              // ⛔What is NOT retired: `#1101`'s in-picture
              // PAN snap (`renderSnappedViewport`). It owns
              // pan jitter — our own fractional-phase blits,
              // recorded inside the picture — which is a
              // different phenomenon from the layer offset
              // this paragraph is about.
              RepaintBoundary(
                key: const ValueKey<String>('canvas-content-boundary'),
                // The stage's floor (R3b): the BACKDROP fills the
                // panel, RGBA and project data (R28 #9 reversed) —
                // what a thinned cut reveals, on screen exactly as in
                // an export. An ABSENT backdrop is the checkerboard
                // (F-114). ↩️An alpha-preview toggle swapped every
                // plane for it, and went (F-146). The PASTEBOARD lies
                // on it where the pasteboard actually is, laid on the
                // picture's screen with the picture
                // (`stagePlaneParts`).
                child: _StageFloor(
                  backdropArgb: _state._stageBackdropArgb,
                  backdropNone: _state._stageBackdropNone,
                  child: _cursorDeck(context),
                ),
              ),
              ..._state._toolCursor.toolCursorLayers(),
            ],
          ),
        ),
      ),
    );
    if (hud == null || !_state.widget.drawsFlipHud) {
      return layer;
    }
    // Above the gesture layer, in the same box: the anchor
    // the gesture reports is already in these coordinates. It hears its
    // controller, so it is made again only for another (🔬F-657: a step
    // inside a cut made it again for none).
    return Stack(
      fit: StackFit.expand,
      children: [
        layer,
        keptWhileSame(
          _state._deckKept,
          #flipHud,
          ByIdentity(hud),
          () => FlipHudOverlay(controller: hud),
        ),
      ],
    );
  }

  /// The layer that owns pan and zoom, over [deck], working through the
  /// view as it is.
  Widget _gesturesOver(Widget deck) {
    final hud = _state.widget.flipHud;
    return CanvasViewportGestureLayer(
      viewport: _state._viewportState._viewport,
      onViewportChanged: _state._viewportState.setViewport,
      hold: _state._viewportState._held,
      rotationEnabled: _state.widget.allowViewRotation,
      // I-88: the 「회전」 key turns about the middle the turn buttons use.
      turnAnchor: () => _state._viewportState._viewportCenterAnchor,
      oneFingerAction: _state.widget.oneFingerAction,
      primaryPressPans: !_state.widget.runsTheSelectedTool,
      flipHud: hud,
      // PEN-7b: the control-mode touch slots — flip
      // dispatches shell actions, brush size drives the
      // tool state (both threaded from the workspace).
      onInvokeAction: _state.widget.onInvokeAction,
      onBrushSizeDragStart: _state.widget.onBrushSizeDragStart,
      onBrushSizeDragUpdate: _state.widget.onBrushSizeDragUpdate,
      onBrushSizeDragEnd: _state.widget.onBrushSizeDragEnd,
      // Asked when an event arrives: a content stroke (a sheet or conte
      // window's) used to rebuild this layer and the artwork under it
      // through a listenable builder, and a canvas stroke the whole panel,
      // for a value nothing here draws.
      strokeActive: () =>
          _state._strokeActive ||
          _state._selectionDragActive ||
          _state._textDragActive ||
          (_contentStrokeActive?.value ?? false),
      touchLocked: () => _state._modifierTouchDragActive,
      child: deck,
    );
  }
}

/// What the panel's box holds, from the back ([_PanelBuild._panelBox]).
enum _PanelPart { ground, canvas, furniture, pill }

/// Lays the panel's parts out — the view pill where it is seated, the others
/// over the whole box — with the canvas LAST: the view is framed clear of the
/// pill, and whether that stands under what the top edge holds is known as it
/// is seated ([_ViewPillSeat]).
///
/// ↩️The canvas was laid out first, and the frame that seated the pill showed
/// it framed by the answer before: 🔬a canvas opened fitted stood 34 higher
/// and a tenth larger for one frame (2026-12-29), and a sheet laid on the
/// floor stepped aside so (F-607 ②).
///
/// 🚨THE PILL IS THIS BOX'S OWN, not the furniture's: seated in a layout of
/// its own down there, it was laid out after the canvas again wherever a
/// panel that opened moved it — a child whose room has not changed is not
/// laid out with its parent.
///
/// The furniture runs in the box the strips' pills leave of the panel
/// ([CanvasFloorInsets.strips]); the canvas goes on under them.
class _PanelBoxLayout extends MultiChildLayoutDelegate {
  _PanelBoxLayout({
    required this.pillSeat,
    required this.roomIs,
    required this.pillStandsBelow,
  });

  final _ViewPillSeat pillSeat;

  /// Told the room the view has, and where the pill stands, before anything
  /// that reads them is laid out.
  final ValueChanged<Size> roomIs;
  final ValueChanged<bool> pillStandsBelow;

  @override
  void performLayout(Size size) {
    roomIs(size);
    final whole = BoxConstraints.tight(size);
    layoutChild(_PanelPart.ground, whole);
    layoutChild(_PanelPart.furniture, whole);
    if (hasChild(_PanelPart.pill)) {
      final pill = layoutChild(_PanelPart.pill, pillSeat.boundsIn(size));
      final seat = pillSeat.seated(pill, box: size);
      positionChild(_PanelPart.pill, seat.at);
      pillStandsBelow(seat.below);
    }
    layoutChild(_PanelPart.canvas, whole);
  }

  /// ⛔Not at every build: laid out, the box repaints the furniture with it
  /// (I-57).
  @override
  bool shouldRelayout(_PanelBoxLayout oldDelegate) =>
      oldDelegate.pillSeat != pillSeat;
}
