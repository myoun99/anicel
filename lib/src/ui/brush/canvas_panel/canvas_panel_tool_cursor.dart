part of '../brush_canvas_panel.dart';

/// The TOOL CURSOR — the cursor layers drawn for the active tool (brush,
/// fill, eyedropper, stamp preview) and which one is active — as its own
/// object.
///
/// 🚨A collaborator carved out of `_BrushCanvasPanelState` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: six State members shared.
/// It reaches the State through `_state` and rebuilds through `_rebuild`.
class _CanvasPanelToolCursor {
  _CanvasPanelToolCursor(this._state);

  final _BrushCanvasPanelState _state;

  /// Where the stamp would land, in CANVAS pixels.
  ///
  /// ⚠️CANVAS space, not viewport space, and that is the point: the painter
  /// draws its tiles in canvas coordinates, so a ghost stated in screen
  /// pixels would slide against the artwork at every zoom. The cursor
  /// overlay this replaced could state screen pixels because it lived on
  /// top of the canvas; nothing on that side of the transform can honour a
  /// layer.
  ///
  /// Centre-anchored, matching where a click actually drops it —
  /// [buildCutPasteDab] centres on `origin + size / 2` and the commit
  /// rounds from there.
  CutStampPreview _stampPreviewAt(Offset position, CutPiece piece) {
    final centre = _state._viewportState._viewport.viewportOffsetToCanvas(
      position,
    );
    final width = piece.stampWidth.toDouble();
    final height = piece.stampHeight.toDouble();
    return CutStampPreview(
      piece: piece,
      canvasRect: Rect.fromLTWH(
        centre.x - width / 2,
        centre.y - height / 2,
        width,
        height,
      ),
      opacity: _state._brush.cutStampOpacity,
      blendMode: _state._brush.cutStampBlendMode,
    );
  }

  /// R26 #23: the fill tool's own cursor icon (no sampling involved).
  bool get fillCursorActive =>
      _state.widget.toolCursorsEnabled &&
      _state._brush.tool == CanvasTool.fill;

  /// The brush/eraser tip outline — the selection tools own the pointer
  /// outright, and a held eyedropper is a tool switch now (I-15), so it
  /// never shares the pointer with the outline.
  bool get brushCursorActive =>
      _state.widget.toolCursorsEnabled &&
      canvasToolPaints(_state._brush.tool);

  /// Whether the eyedropper cursor + hover swatch are armed: the tool is
  /// the eyedropper — picked, or held (a mapped button or Alt switches to it
  /// for as long as it is held, I-15).
  bool get eyedropperCursorActive =>
      _state.widget.openColourSampler != null &&
      _state._brush.tool == CanvasTool.eyedropper &&
      _state.widget.onEyedropperPick != null;

  /// Whether a cursor the APP draws rides the aim of a pointer of [kind] —
  /// what makes its move cost a frame. ⛔Not the drawing tools by
  /// themselves: a cursor the system wears (I-54) moves without one.
  bool drawsAtTheAim(PointerDeviceKind kind) =>
      fillCursorActive && appDrawsLook(fillCursorLook(), kind) ||
      brushCursorActive &&
          appDrawsDrawingCursor(AppInput.settings.value.drawingCursor, kind);

  /// The aim where the app draws each cursor: nowhere while the pointer
  /// aiming is shown the system's own ([appDrawsLook]) — so a pen hovering
  /// an Android tablet is drawn the cursor its mouse is shown by the system.
  /// The swatch, the tip's outline and the stamp are the app's for every
  /// pointer.
  late final ValueListenable<Offset?> _aimed = _AimTheAppDraws(
    _state._toolCursorHover,
    (_) => true,
  );
  late final ValueListenable<Offset?> _eyedropperAim = _AimTheAppDraws(
    _state._toolCursorHover,
    (kind) => appDrawsLook(eyedropperCursorLook(), kind),
  );
  late final ValueListenable<Offset?> _fillAim = _AimTheAppDraws(
    _state._toolCursorHover,
    (kind) => appDrawsLook(fillCursorLook(), kind),
  );
  late final ValueListenable<Offset?> _penAim = _AimTheAppDraws(
    _state._toolCursorHover,
    (kind) => appDrawsDrawingCursor(DrawingCursor.pen, kind),
  );
  late final ValueListenable<Offset?> _crosshairAim = _AimTheAppDraws(
    _state._toolCursorHover,
    (kind) => appDrawsDrawingCursor(DrawingCursor.crosshair, kind),
  );

  /// The ONE region the canvas says its system cursor in, around the tool's
  /// layers at the tool's entrance ([_PanelBuild._toolEntrance]): the tool's
  /// while the tool has one, and whatever lies deeper everywhere else (the
  /// text tool's beam).
  ///
  /// ↩️It was three regions — the brush's, the fill's and the eyedropper's —
  /// siblings of the tools inside the deck, one algorithm under three keys.
  ///
  /// 🗣️F-285 (유저 2026-10-17): 「카메라 레이어에선 그냥 기본커서로. 이런식으로
  /// 도구가 연관이 없는 곳에선 기본커서. 트랜스폼fx든 뭐 그런거 전부」. A control
  /// over the tools — the standing row's box, what is adjusted on the canvas
  /// — takes the pointer before the tool's entrance can, so this region is
  /// not hit there and nothing of the tool's shows: the system's default.
  /// ↩️10-04 it read 「도구커서랑 추가로 os커서도 보임. 다른 레이어랑 법 통일해서
  /// 도구커서만 보이게」: the app's outline, drawn at an aim the census still
  /// wrote over the box, beside the system's arrow. I-54 first made this
  /// region an ANCESTOR of the whole deck so the box wore the tool's cursor;
  /// the user's answer was the default instead, and the census stopped
  /// writing over a control with it.
  ///
  /// ⛔It says nothing about the pointer LEAVING. The three said that as
  /// well, unconditionally, and so overruled the census's own law — a
  /// departing device releases its own hold only — whenever a tool cursor
  /// was up. The census says it alone now.
  Widget region(Widget deck) =>
      SlicedValueListenableBuilder<
        AppInputSettings,
        (DrawingCursor, CursorHand)
      >(
        valueListenable: AppInput.settings,
        slice: (settings) => (settings.drawingCursor, settings.cursorHand),
        builder: (context, settings) => MouseRegion(
          key: const ValueKey<String>('canvas-tool-cursor-region'),
          cursor: _systemCursor(
            settings.drawingCursor,
            hand: settings.cursorHand,
            devicePixelRatio: View.of(context).devicePixelRatio,
          ),
          opaque: false,
          hitTestBehavior: HitTestBehavior.translucent,
          child: deck,
        ),
      );

  /// The system cursor over the canvas for the tool in [hand].
  MouseCursor _systemCursor(
    DrawingCursor drawing, {
    required CursorHand hand,
    required double devicePixelRatio,
  }) {
    // R26 #22 · #23: the eyedropper and the fill wear their OWN icons, not
    // a crosshair — as the system's cursor where the system takes a picture
    // (F-441), riding the aim as the app's for a pointer the system shows
    // none (유저, F-130: 「앱 커서만 최대한 가볍게」).
    if (eyedropperCursorActive) {
      return lookSystemCursor(
        eyedropperCursorLook().heldBy(hand),
        devicePixelRatio: devicePixelRatio,
      );
    }
    if (fillCursorActive) {
      return lookSystemCursor(
        fillCursorLook().heldBy(hand),
        devicePixelRatio: devicePixelRatio,
      );
    }
    if (brushCursorActive) {
      return drawingSystemCursor(
        drawing,
        devicePixelRatio: devicePixelRatio,
        hand: hand,
      );
    }
    return MouseCursor.defer;
  }

  /// R27 #17: the last pointer position seen on the canvas — hovers AND
  /// button-held moves alike.
  ///
  /// The eyedropper's icon and swatch only appeared once a fresh hover
  /// event reached their tracker. Entering the tool from a HELD button
  /// (the pen's barrel / right-click mapping) captures the pointer at the
  /// press, so no hover ever arrives — leaving the system cursor hidden
  /// (the tracker's `MouseCursor.none` was mounted regardless) and nothing
  /// drawn in its place: the "커서가 사라짐" report. Seeding from here on
  /// the first frame the cursor armed gave the icon somewhere to be.
  ///
  /// ⛔THE EYEDROPPER SEED IS GONE TOO (F-130, 2026-09-15). It copied the
  /// aim into a second notifier — position plus the colour sampled under
  /// it — because the swatch and the icon read that second notifier. They
  /// read the aim itself now, and the swatch samples in its own `paint`;
  /// the position the census already holds IS where they appear, on the
  /// first frame the tool arms, with nothing to copy and no seed to guard.
  /// R27 #17 stays fixed by construction, the way R3 #8 does below.

  /// 🚨★★D34 PROBE — **the ONE writer of the aim, and it says who wrote it.**
  ///
  /// 유저 재보고 (2026-08-23): the ring still appears on a pinch after the
  /// promoted-touch gate and the seed guard both shipped. Four candidate
  /// paths were eliminated from source (a finger writing the aim; a
  /// promoted mouse arriving as an app event; the zoom re-mapping the
  /// position; the seed republishing a stale one) — so if it still happens
  /// there is a FIFTH route I have not read, and no amount of further
  /// reading has found it.
  ///
  /// ★So stop reading and measure. Every write goes through here and names
  /// itself; the Input Inspector prints the line the moment the ring
  /// appears, and whichever source is on that line IS the answer.
  ///
  /// ⚠️This became possible only after H21 — the card used to freeze on the
  /// first build-time probe, which is exactly why the same question cost
  /// three wrong guesses yesterday. The instrument had to be repaired
  /// before it could be believed.
  ///
  /// Costs nothing while the inspector is hidden: [InputInspector.note]
  /// returns on the visibility check before touching anything.
  void setToolCursorHover(_Aim? aim, String source) {
    if (InputInspector.visible.value && _state._toolCursorHover.value != aim) {
      final where = aim == null
          ? 'null'
          : '(${aim.at.dx.round()},${aim.at.dy.round()})';
      InputInspector.note(
        'aim $source -> $where'
        ' held=${_state._tap.aimIsHeld} touch=${CanvasTouchContacts.appWideCount}/${CanvasTouchContacts.count}'
        ' draws=${AppInput.touchDraws}',
      );
    }
    _state._toolCursorHover.value = aim;
  }

  /// 🐛유저, R3 #8: 선택툴 누르고 필이나 지우개나 다른툴누르면 커서가 사라짐.
  ///
  /// A tool cursor hides the system one and draws itself at the last
  /// position the census reported — and the census only reports on real
  /// pointer EVENTS. Arming a cursor while the pointer sits still (which is
  /// exactly what pressing a tool button does) therefore hid the system
  /// cursor and drew nothing in its place, until the hand moved. Flutter
  /// synthesises enter/exit for a freshly mounted region but never a hover,
  /// so there is nothing to wait for: the position we already know IS the
  /// answer.
  /// 🚨★★D34 (유저 2026-08-23, 실기): 「확대축소시 매번 보이는게아니라
  /// **생겼다 없었다** 하고 … **남아있으면 다음 터치시 계속 남아있고,
  /// 사라지고나서 터치하면 비교적 커서 안생기는거같아.** 다만 커서 생길때는
  /// **2핑거 조작후 0.5초정도 뒤에 생기는느낌** … 커서 생긴상태에서 손뗄때도
  /// 생겼을때는 **커서가 존재하는채로 순간이동**」
  ///
  /// ⛔THIS RAN FROM `build()`, AND IT RESURRECTED A DEAD AIM. All five of
  /// those observations are this one line:
  ///
  /// * a zoom changes the viewport, so the panel REBUILDS — and every
  ///   rebuild re-publishes the stale position (생겼다 없었다);
  /// * it fires on a rebuild rather than on an event, so it lands a beat
  ///   late (0.5초 뒤에 생기는 느낌);
  /// * what it republishes is wherever the pointer last WAS, so the ring
  ///   comes back somewhere else entirely (순간이동);
  /// * once non-null it early-returns, and a refused finger clears nothing,
  ///   so it stays (남아있으면 계속);
  /// * after a real clear `_lastCanvasPointer` is null too, so there is
  ///   nothing left to resurrect (사라지고나서 터치하면 안 생김).
  ///
  /// ⚠️The D34 write gate does NOT cover this: that one stops a promoted
  /// mouse from WRITING the position, while this republishes one already
  /// stored. Two different verbs on the same field.
  ///
  /// ★So the seed asks whether anyone still HOLDS the aim. It exists for
  /// R3 #8 — arming a cursor while the pointer sits still, which is exactly
  /// what pressing a tool button does — and there the mouse or pen IS on
  /// the glass, so [_state._tap.aimIsHeld] is true and that fix is untouched. What it
  /// must never do is put a ring back for a pointer that has left, at
  /// coordinates nobody is pointing at any more.
  // ⛔THE SEED IS GONE. It existed because the aim lived in TWO fields: the
  // notifier the ring reads, and a plain `_lastCanvasPointer` that kept the
  // position while no cursor was armed — so arming one later had to copy
  // the second into the first, from `build()`.
  //
  // 🚨That copy is the whole D34 tail. It republished a position nobody was
  // pointing at any more (#1184), and it undid the touch-landed clear one
  // frame later (#1189) — because clearing one field never cleared the
  // other. Three fixes, one shape.
  //
  // ★The notifier holds the aim unconditionally now, and every cursor is
  // already mounted behind its own `brushCursorActive` gate: the value
  // simply being there IS the arming. R3 #8's report — 「선택툴 누르고 필이나
  // 지우개나 다른툴누르면 커서가 사라짐」 — stays fixed, by construction
  // rather than by a build-time copy.

  /// The brush cursor's outline for [tip] and the viewport as it is now —
  /// null where it is too small to read.
  BrushCursorShape? _brushShape(PoisedTip tip) => brushCursorShape(
    viewport: _state._viewportState._viewport,
    size: tip.size,
    roundness: tip.roundness,
    angleDegrees: tip.angleDegrees,
  );

  /// The composite colour under a panel-local point, for the eyedropper's
  /// swatch — or null while the tool has no sampler.
  int? _sampleAt(Offset viewportPosition) => _state._colourAt?.call(
    _state._viewportState._viewport.viewportOffsetToCanvas(viewportPosition),
  );

  /// The tool cursors' VISUALS, for the deck above the artwork: a sprite
  /// per cursor (`ToolCursorSprite`, moved by layer offset — 유저, F-130:
  /// 「앱 커서만 최대한 가볍게」), and the stamp's ghost publisher.
  ///
  /// They used to be `Positioned` siblings of the canvas inside one Stack,
  /// which is what made a hover cost a full re-record of the layer stack.
  /// Their TRACKERS stay down there on purpose (see the deck's comment):
  /// those are full-bleed `MouseRegion`s that decide hit-testing and which
  /// system cursor wins, and moving them would reorder both for no gain.
  /// ↩️There are no trackers now: the census tracks and ONE region says the
  /// system cursor ([region]), both at the tool's entrance — so over a
  /// control neither hears the pointer, and these draw nothing there
  /// (F-285).
  ///
  /// ⚠️CONTRACT for every widget returned here: it either paints nothing or
  /// carries its own `RepaintBoundary`. A sprite IS its own boundary, and
  /// paints nothing while the aim is null — which used to be a
  /// `SizedBox.shrink()` returned from a builder, so that `find.byKey(...)`
  /// answered `findsNothing` before the pointer had been anywhere. That
  /// assertion was the standing oracle for R3 #8 (선택툴 누르고 다른 툴 누르면
  /// 커서가 사라짐); F-130 moved it to `RenderToolCursorSprite.debugPosition`,
  /// which is null for exactly the same reason, so a sprite could be
  /// mounted once and moved without a build.
  ///
  /// 🚨EACH CURSOR IS A TICK of its dock's still region ([TickLayer.heard]):
  /// drawn live between the region's strata, so a cursor moving keeps the
  /// region's image. 🗣️F-428 (유저 2026-10-21): 「타임시트 용지패널의
  /// 헤더부분 … 펜으로 호버해서 움직이면 그쪽 칸 라인만 진해졌다 연해졌다
  /// 반복함」 — ↩️a cursor moving was a change of the region's, so every move
  /// drew the sheet live and every pause took its image again, and an image
  /// is not the paint it was taken of ([StillRaster]): the head's lines
  /// came out darker one way and lighter the other.
  ///
  /// Each handed back while what it is built from is the same
  /// ([keptWhileSame]) — the objects it hears, which are the panel's for its
  /// life but the brush the host hands it. 🔬F-657 (12-11): a step inside a
  /// cut builds the deck again for the picture it shows, and the cursor
  /// came with it, for a tool that had not changed.
  List<Widget> toolCursorLayers() {
    final aim = _aimed;
    final brush = _state.widget.brushToolState;
    final slot = _state.widget.cutPieceSlot;
    Widget tick(Symbol which, Object? facts, Widget Function() cursor) =>
        keptWhileSame(
          _kept,
          which,
          facts,
          () => Positioned.fill(child: TickLayer.heard(child: cursor())),
        );
    return [
      if (eyedropperCursorActive) ...[
        // The hover SWATCH: its pixels change with the colour under the
        // pointer, so its picture is re-recorded per move — a disc — and
        // it samples in its own paint, once per frame.
        // …and the colour under a resting aim changes as the view moves.
        tick(
          #eyedropperSwatch,
          null,
          () => _inTheHand(
            (hand) => ListenableBuilder(
              listenable: _state._viewportState.moved,
              builder: (context, _) => ToolCursorSprite(
                key: const ValueKey<String>('eyedropper-hover-swatch'),
                position: aim,
                look: eyedropperSwatchLook(
                  position: aim,
                  sample: _sampleAt,
                ).heldBy(hand),
              ),
            ),
          ),
        ),
        // R26 #22: the eyedropper ICON as the cursor. Its tip is the hot
        // spot, so the glyph hangs up-left of the point being sampled. The
        // app draws it only for a pointer the system does not show it
        // (F-441); the swatch is the app's for every pointer — it is the
        // colour under the aim, drawn again as that moves: in the app's
        // frames, and the icon with it.
        tick(
          #eyedropperIcon,
          null,
          () => _inTheHand(
            (hand) => ToolCursorSprite(
              key: const ValueKey<String>('eyedropper-cursor-icon'),
              position: _eyedropperAim,
              look: eyedropperCursorLook().heldBy(hand),
            ),
          ),
        ),
      ],
      // R26 #23: the fill tool wears the bucket — the app's only for a
      // pointer the system does not show it (F-441).
      if (fillCursorActive)
        tick(
          #fill,
          null,
          () => _inTheHand(
            (hand) => ToolCursorSprite(
              key: const ValueKey<String>('fill-cursor-icon'),
              position: _fillAim,
              look: fillCursorLook().heldBy(hand),
              over: _state._picturesUp,
            ),
          ),
        ),
      // The stamp wears the PIECE, for the same reason the brush wears its
      // footprint: without it the only way to learn where a stamp lands is
      // to drop it and undo. It matters more here — a stamp puts down a
      // whole drawing, not a dot.
      // 🚨★★★F-33 (유저): the stamp's ghost is not a widget above the canvas
      // — 「레이어 블렌드모드나 **합성같은게 다** 반영되는」. This branch
      // publishes the AIM and draws nothing; the panel lays the ghost from
      // it as the click's own bytes on the stroke overlay, which the layer's
      // paint reaches (brush-fidelity-Q9).
      //
      // ⛔It still MOUNTS here: unmounted with the tool, the publisher clears
      // the aim and the ghost goes with it. ↩️It mounted for the decoded
      // image's sake first — [CutPieceImageHost] owned it, and the reference
      // went in the dispose that freed it — until brush-fidelity-Q9 (유저
      // 2026-10-18 「통일하면 좋음」) laid the ghost from the piece's bytes.
      if (canvasToolStamps(_state._brush.tool) && slot != null)
        keptWhileSame(
          _kept,
          #stamp,
          (ByIdentity(slot), ByIdentity(brush)),
          () => ListenableBuilder(
            listenable: slot,
            builder: (context, _) {
              final piece = slot.piece;
              if (piece == null) {
                return CutStampPreviewPublisher(
                  sink: _state._stampPreview,
                  preview: null,
                );
              }
              // The ghost wears the stamp's opacity and blend, so it hears
              // the brush as well as the aim — the panel no longer rebuilds
              // for either (H40 ②) — and stands where the aim is on the
              // canvas, so it hears the view.
              return ListenableBuilder(
                listenable: Listenable.merge([
                  aim,
                  brush,
                  _state._viewportState.moved,
                ]),
                builder: (context, _) {
                  final position = aim.value;
                  return CutStampPreviewPublisher(
                    sink: _state._stampPreview,
                    preview: position == null
                        ? null
                        : _stampPreviewAt(position, piece),
                  );
                },
              );
            },
          ),
        ),
      // The painting tools wear the cursor the user chose (I-54): an outline
      // of the tip that follows the pointer, so a stroke can be aimed before
      // it starts — or a pen or a crosshair of one size, which the app draws
      // only for a pointer the system cannot show it.
      if (brushCursorActive)
        tick(#brush, ByIdentity(brush), () => _drawingCursor(aim, brush)),
    ];
  }

  /// What [toolCursorLayers] holds as built, and from what
  /// ([keptWhileSame]).
  final Map<Symbol, Kept<Object?>> _kept = {};

  Widget _drawingCursor(
    ValueListenable<Offset?> aim,
    ValueListenable<BrushToolState>? brush,
  ) =>
      SlicedValueListenableBuilder<
        AppInputSettings,
        (DrawingCursor, CursorHand)
      >(
        valueListenable: AppInput.settings,
        slice: (settings) => (settings.drawingCursor, settings.cursorHand),
        builder: (context, settings) => switch (settings.drawingCursor) {
          DrawingCursor.brush => _brushCursor(aim, brush),
          DrawingCursor.pen => ToolCursorSprite(
            key: const ValueKey<String>('pen-cursor-overlay'),
            position: _penAim,
            look: penCursorLook().heldBy(settings.cursorHand),
            over: _state._picturesUp,
          ),
          DrawingCursor.crosshair => ToolCursorSprite(
            key: const ValueKey<String>('crosshair-cursor-overlay'),
            position: _crosshairAim,
            look: crosshairCursorLook(),
            over: _state._picturesUp,
          ),
          DrawingCursor.none => const SizedBox.shrink(),
        },
      );

  /// [sprite] of a tool in the hand it is held in (I-192,
  /// [ToolCursorLook.heldBy]) — made again as that hand changes.
  Widget _inTheHand(Widget Function(CursorHand hand) sprite) =>
      SlicedValueListenableBuilder<AppInputSettings, CursorHand>(
        valueListenable: AppInput.settings,
        slice: (settings) => settings.cursorHand,
        builder: (context, settings) => sprite(settings.cursorHand),
      );

  /// The brush cursor. The tip's footprint — size, roundness, angle, as the
  /// pen at the aim is held ([poisedTip], F-176-Q7) — through the view's
  /// zoom, turn and flips is the one thing it SHOWS, so it hears the brush,
  /// the pen's pose and the view for itself and rebuilds only when the
  /// outline they make changes: the panel around it no longer rebuilds for
  /// the brush (H40 ②, see [BrushCanvasPanel.brushToolState]), nor for the
  /// view — and a pan moves no outline.
  Widget _brushCursor(
    ValueListenable<Offset?> aim,
    ValueListenable<BrushToolState>? brush,
  ) {
    final pose = _state._penPose;
    return SlicedListenableBuilder<BrushCursorShape?>(
      listenable: Listenable.merge([
        brush,
        pose,
        _state._viewportState.moved,
      ]),
      slice: () => _brushShape(poisedTip(_state._brush.shape, pose.value)),
      builder: (context, shape) => ToolCursorSprite(
        key: const ValueKey<String>('brush-cursor-overlay'),
        position: aim,
        look: brushCursorLook(shape),
        over: _state._picturesUp,
      ),
    );
  }
}

/// The ONE aim the census writes: where the pointer aiming the tool is, and
/// what kind of pointer it is — which says whether the system shows it a
/// cursor of its own ([systemShowsCursorFor]). One value, so the kind can
/// never be another pointer's.
typedef _Aim = ({Offset at, PointerDeviceKind kind});

/// The aim where the app draws a cursor: nowhere while the pointer aiming is
/// one the system shows that cursor ([_draws] false for its kind).
class _AimTheAppDraws implements ValueListenable<Offset?> {
  _AimTheAppDraws(this._aim, this._draws);

  final ValueListenable<_Aim?> _aim;
  final bool Function(PointerDeviceKind kind) _draws;

  @override
  Offset? get value {
    final aim = _aim.value;
    return aim == null || !_draws(aim.kind) ? null : aim.at;
  }

  @override
  void addListener(VoidCallback listener) => _aim.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _aim.removeListener(listener);
}
