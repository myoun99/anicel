part of '../canvas_layer_stack_view.dart';

/// The canvas's screen on the engine (screen-on-the-engine c6): a frame's
/// rows folded into the engine's ([EngineRow]) and laid by the one
/// translator ([planCompositeTree]) onto the frame the engine keeps
/// ([GpuScreen]) — the world a frame's picture holds, the page and every
/// row's content ([StackedFrame.extent]) — and shown through the view's
/// camera onto a target: a [ScreenTexture]'s next ([ScreenTexture.present]).
///
/// 🚨★★★ONE PICTURE AT THE FRAME'S OWN RESOLUTION, RESAMPLED ONCE, AT EVERY
/// ZOOM: 유저 (D7-2-Q2, 2026-10-24) 「배율이 어떻든 항상 원본 한장 … 100%랑
/// 통일하되, 그런 문제는 통일한 이후 극한으로 해결하고싶어」, 10-25
/// 「원본기준으로 해서 쓸데없는 소재 없애고 거기서 극한 최적화 해야지」;
/// F-215 「on하든off하든 바뀌는게 없어야」. So no row is asked how it looks
/// at this zoom, and ink parked on the pasteboard composes with the rest
/// (유저 2026-08-15 「페이스트보드도 룰러할때 보이게」).
///
/// ↩️The stack composed into one buffer of the view at the frame's
/// resolution (2026-08-16), and past a side of 8192 fell to a walk of its
/// rows on the screen, the safety net 유저 asked for in place of anything
/// more (2026-09-16: 「안전망만 존재하면 문제없고」), until the engine kept a
/// frame in tiles: it has no such side.
final class EngineStackScreen {
  /// A screen of [composite]'s, laying cel numbers in [letters].
  EngineStackScreen(this._composite, this._letters);

  final GpuComposite _composite;
  final EngineLetters _letters;

  GpuScreen? _screen;

  /// The world pixels [_screen] keeps.
  Rect _kept = Rect.zero;

  /// The mask the range a fill holds is marked under.
  late final EngineRangeMask _range = EngineRangeMask(_composite);

  /// Where the kept frame was made again, lay by lay: what a show reads to
  /// draw again only what its target does not hold yet ([show]).
  final _Lays _lays = _Lays();

  /// Lays [frame] onto the kept frame over the world pixels [changed] —
  /// all of it the first time, and when the world the frame holds is not
  /// the one kept: a stroke past the page grows it. Where it changed is
  /// the caller's to say ([StackedFrame.movedSince]); null is everywhere.
  /// Its chains' puts are held in [holds], if any — for [standing]: the
  /// canvas, where it lays whole the frame that canvas stands on to draw,
  /// or the cut a frame made ahead is of ([EngineChainHolds.settleOnce]).
  ///
  /// Ends once the GPU has laid it, or fails by why it did not: the
  /// engine lays it with this isolate waiting for none of it
  /// ([GpuScreen.compose]).
  Future<void> compose(
    StackedFrame frame, {
    Rect? changed,
    EngineChainHolds? holds,
    Object? standing,
  }) {
    assert(standing == null || changed == null, 'a step is laid for none');
    return _laid(
      frame,
      holds,
      standing,
      changed,
      (screen, pool, plan, world) =>
          screen.compose(pool, plan, _edgesOf(changed ?? world)),
    );
  }

  /// Lays [frame] as [compose] does the first time, onto a screen nothing
  /// is laid on yet, but [over] the world pixels fresh alone: the rest is
  /// the film's kept frame, copied tile by tile as it is — a frame over the
  /// frame its ghosts lie on, which the tiles they do not reach show as it
  /// does. Over a film nothing is laid on, all of it; onto a screen laid
  /// on already, refused with the engine's reason. Ends as [compose] does,
  /// for the canvas [standing] stands for where it is the frame's picture
  /// laid anew, not a step patched into a copy.
  Future<void> composeOver(
    StackedFrame frame, {
    required ({EngineStackScreen film, Rect fresh}) over,
    EngineChainHolds? holds,
    Object? standing,
  }) {
    final under = over.film._screen;
    if (under == null) {
      return compose(frame, holds: holds, standing: standing);
    }
    return _laid(
      frame,
      holds,
      standing,
      // The first lay of a screen: all of it.
      null,
      (screen, pool, plan, _) =>
          screen.composeOver(under, pool, plan, _edgesOf(over.fresh)),
    );
  }

  /// Lays [frame] as [compose] does the first time — as [composeOver] does,
  /// where [over] says what over —, a part at a time: the chains a hold is
  /// to keep ([GpuComposite.runAChain]), as many at once as [pace] says,
  /// then the rest, each part once the GPU is through with the one before
  /// it and [next] was asked what of it goes now. Ends with whether it was laid: false where [next] gave it
  /// up, nothing on this screen — what its chains put meanwhile stays held
  /// in [holds] for [standing], and laying it again runs none of those.
  ///
  /// 🚨WHAT THE GPU WAS HANDED IT RUNS TO ITS END, WHOEVER COMES (card
  /// on-the-tablet-a-stroke-soon-after-another-waits-behind-a-blurred-cuts-
  /// frames, 2026-12-29 — 관제: 「흐림만의 규칙이 아니라 미리 만드는 그림
  /// 전부가 토막마다 손을 묻는 것으로」). ↩️A frame made ahead was one
  /// composite handed whole (H59 B2, 11-17): of a cut with two blurred rows,
  /// 143–243 ms of the Galaxy Tab S9+'s GPU, all of it ahead of the stroke
  /// that began under it.
  Future<bool> composeByParts(
    StackedFrame frame, {
    required NextPart Function() next,
    required PartsPace pace,
    ({EngineStackScreen film, Rect fresh})? over,
    EngineChainHolds? holds,
    Object? standing,
  }) {
    final under = over?.film._screen;
    final fresh = under == null ? null : over!.fresh;
    final laid = _plannedByParts(
      frame,
      _composite,
      _letters,
      maskOf: _range.of,
      holds: holds,
      standing: standing,
      within: fresh,
      next: next,
      pace: pace,
      run: (pool, plan, world) {
        final kept = _screenOver(world);
        _lays.made(null);
        return under == null
            ? kept.compose(pool, plan, _edgesOf(world))
            : kept.composeOver(under, pool, plan, _edgesOf(fresh!));
      },
    );
    _range.settle();
    return laid;
  }

  /// Lays what [parts] show on a target of [size] texels, its view's corner
  /// on the first of them ([showStack]), onto the kept frame: its world
  /// pixels are those texels — where they show otherwise than they did last,
  /// alone. Of a screen of another engine's tools than this one's, nothing
  /// ([isOnTheToolsOf]). Why it was not laid is what the next show of it
  /// fails by.
  ///
  /// 🗣️F-215-Q1 (유저 2026-10-08): 「둘 다 카메라 해상도로」 — a conte's
  /// picture is its camera's pixels laid on the page, and no one camera over
  /// the canvas shows those ([StackedPrint]).
  void layShown(
    List<ScreenStackPart> parts,
    (int, int) size, {
    required double devicePixelRatio,
  }) {
    final stack = _Stacked(size, devicePixelRatio, (0, 0))..lay(parts);
    final (columns, rows) = size;
    final world = Rect.fromLTWH(0, 0, columns.toDouble(), rows.toDouble());
    final whole = _edgesOf(world);
    final held = _screen != null && world == _kept ? _shown : null;
    var (:moved, lent: _, :drawn, held: _) = stack.toShow(held, null, whole);
    if (moved != null) {
      // No tile of a kept frame is moved.
      drawn = [
        [whole],
      ];
    }
    _shown = stack.keptAs(whole);
    final boxes = drawn.flattened.toList();
    if (boxes.isEmpty) {
      return;
    }
    final changed = boxes.reduce(_round);
    final screen = _screenOver(world);
    _lays.made(
      changed == whole
          ? null
          : Rect.fromLTRB(
              changed.$1.toDouble(),
              changed.$2.toDouble(),
              changed.$3.toDouble(),
              changed.$4.toDouble(),
            ),
    );
    unawaited(
      screen.composeShown(stack._steps, changed).then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          // It keeps no canvas it failed on (`Screen::compose`).
          _shown = null;
        },
      ),
    );
  }

  /// What the kept frame holds of the parts laid on it last ([layShown]).
  _ShownOn? _shown;

  /// Whether this screen is of the tools [other] is: the one's frame can be
  /// laid on the other ([layShown]).
  bool isOnTheToolsOf(EngineStackScreen other) =>
      identical(_composite, other._composite);

  /// Another screen of this one's tools, nothing laid on it yet.
  EngineStackScreen another() => EngineStackScreen(_composite, _letters);

  /// [frame]'s rows planned ([_planned]) and handed to [lay] with the kept
  /// frame — made again over the world the frame holds where it is not the
  /// one kept: what [lay] ends by. Its chains' puts are held in [holds], if
  /// any, for the canvas [standing] stands for, if any. The kept frame is
  /// made again over the world pixels [changed], all of it where null
  /// ([_Lays.made]).
  ///
  /// Throws [FrameKernelsToCome], nothing laid, where the frame has an
  /// effect chain and the chains' kernels are not compiled yet.
  Future<void> _laid(
    StackedFrame frame,
    EngineChainHolds? holds,
    Object? standing,
    Rect? changed,
    Future<void> Function(
      GpuScreen screen,
      GpuPool pool,
      GpuPlan plan,
      Rect world,
    )
    lay,
  ) {
    final stages = FxPluginStages.recording;
    final laid = _planned(
      frame,
      _composite,
      _letters,
      maskOf: _range.of,
      holds: holds,
      standing: standing,
      run: (pool, plan, world) {
        if (stages != null && stages.aRoundComesAfter) {
          // On no screen: a round with a plug-in's step still to run runs
          // the chains the next one reads, and the screen stays on what it
          // holds (🗣️I-132-Q34 a). ↩️Laid onto a screen of its own and let
          // go of till 2026-11-25 — the whole canvas composited for no one
          // (`Composite::run_chains` has what it cost).
          return _composite.runChains(pool, plan, _edgesOf(world));
        }
        final kept = _screenOver(world);
        // Told as it is asked, whether or not the engine lays it. A lay
        // that fails leaves no canvas, and the next lays all of it
        // (`Screen::compose`): the pixels told changed made again, and
        // every other as it was — what a lay of them alone leaves. A
        // frame shown meanwhile is given up, its target holding nothing
        // known (`ScreenTexture.present`).
        _lays.made(changed);
        return lay(kept, pool, plan, world);
      },
      doneOf: (laid) => laid,
    );
    _range.settle();
    return laid;
  }

  /// Runs what [frame] is laid from — its steps run apart, where a recording
  /// is waited for ([FxPluginStages.recordedThrough]), and its chains, held
  /// in [holds] — and lays it nowhere: what a stroke on it will read, ready
  /// before the pen is down.
  Future<void> runWhatItReads(StackedFrame frame, {EngineChainHolds? holds}) {
    final ran = _planned(
      frame,
      _composite,
      _letters,
      maskOf: _range.of,
      holds: holds,
      run: (pool, plan, world) =>
          _composite.runChains(pool, plan, _edgesOf(world)),
      doneOf: (ran) => ran,
    );
    _range.settle();
    return ran;
  }

  /// The screen kept, made again where it is not of [world].
  GpuScreen _screenOver(Rect world) {
    if (_screen case final screen? when world == _kept) {
      return screen;
    }
    _screen?.free();
    _kept = world;
    // Another canvas: nothing a target holds is of it.
    _lays.made(null);
    return _screen = GpuScreen(_composite, _edgesOf(world));
  }

  /// The kept frame through [viewport] at [devicePixelRatio] onto [target]
  /// of [size] texels, columns by rows, one a device pixel — the camera a
  /// view's content stands under ([applyViewportTransform]), landed as
  /// [landing] says ([landedViewport]: its pan snapped to whole device
  /// pixels, or where it falls: fitted for the canvas seen through no
  /// camera) — the view's corner on the texel [corner] of
  /// it, columns by rows: a target that holds room around its view stands
  /// the view inside (`_RenderFrameScreen`). Its work is handed to the
  /// engine, waited for by none ([GpuScreen.showStack]).
  ///
  /// 🚨DRAWN WHERE IT DIFFERS ALONE, where [target] still holds this
  /// screen's frame through this very camera ([GpuSurface.kept]): the texels
  /// that read a tile made again since ([_Lays.since]) — the kept frame
  /// differs nowhere else, a lay making again the tiles its rect meets,
  /// whole (`Screen::compose`) —, and nothing where none was. A stroke's
  /// step draws its dabs' tiles, not the screen. What the view holds alone
  /// (below) through any other camera, on a target that holds another's
  /// frame or none known, and past the lays kept apart.
  ///
  /// 🗣️유저 2026-11-21, on a Galaxy Tab (card
  /// the-galaxy-tab-canvas-went-slow-on-build-1095): 「캔버스조작, 즉
  /// 팬이나 줌이나 스트로크가 너무 느려졋어」, and nothing else of the app
  /// slow. ↩️Every frame drew every texel of its target — the box, its
  /// room to pan and what its sides' step spares: 1536×3072 for a window
  /// of 1080×2424, read off an emulator (2026-11-22) —, each by a thread
  /// of the composite's walk, a stroke's step as a zoom's.
  ///
  /// 🚨MOVED WHERE THE CAMERA IS ITS OWN PANNED BY WHOLE TEXELS ([_movedBy]):
  /// the frame [target] holds is moved by them ([GpuComposite.move]) and
  /// what the pan uncovers is drawn, with what differs as above — the
  /// frame then the one drawn whole through this camera, byte for byte.
  /// 🗣️유저 2026-11-23, build 1099's photographs of that tablet:
  /// 「처음은 100미만 팬,줌」 — 🔬a frame past the margin a pan's screen
  /// spares drew all of its 3584×2560 texels again at × 0.63, 43 ms of its
  /// GPU (rust/src/kernels/composite/moved.rs has the rest).
  ///
  /// 🚨THROUGH ANOTHER CAMERA, WHAT THE VIEW HOLDS ALONE ([holding]): the
  /// texels its box and the margin a pan spares lie on — the rest of
  /// [target] on the first show after through its own camera panned, as
  /// what it does not hold ([_outside]) — and what [target] holds is told
  /// on it ([heldIn]): a pan the frame drawn last serves stands it within
  /// that alone (`_RenderFrameScreen._servedByTheFrameDrawnLast`). Null, the
  /// whole of it — what a view of no room asks (`frame_shots.dart`).
  ///
  /// 🚨THROUGH THE CAMERA AS IT STANDS, WHAT CHANGED WHERE IT IS HELD: a
  /// show that moves nothing draws the texels that read a tile made again
  /// within what its target holds, and holds no more than that — the rest
  /// is a pan's, which needs it. 🔬Card the-start-of-every-stroke-stalls-
  /// on-the-galaxy-tab (검증/메인PC's readings of build 1106, 2026-12-03):
  /// the first step of the first stroke after the app opened drew 3.1M
  /// texels every time — 36–76 ms of that tablet's GPU —, the steps of the
  /// strokes after it a box round their dabs. 🗣️유저 2026-12-04: 「갤탭 1106
  /// 아직도 스트로크 첫부분 멈칫해서 느린거 아직도해결안됫는데」. ↩️The show
  /// after a frame through another camera drew the rest whatever it was
  /// (53e9c2cd3, 11-24): a stroke's first step, an open's fit among them.
  /// ⛔Not the rest drawn at rest, ahead of a hand (tried 12-04, never
  /// landed): a run's frames are each a picture of their own, drawn as the
  /// view holds alone — it would have been drawn between every two of
  /// them, the next drawing none of it —, and a drag's frames drawn as
  /// they stand would have had it ahead of the step after every pause.
  /// 🔬A zoom's frame draws its target whole at every step, and its cost is
  /// the texels it draws, every one alike, the camera's taps on a canvas
  /// drawn over (S5 cut 352, every row shown, × 0.85 on an RTX 4080: 1.6
  /// ms walking alone, 4.2 located, 10.7 with Blend's taps — 관제 ·
  /// 브러시/렌더링 2026-11-24, card the-galaxy-tab-canvas-went-slow-on-build-
  /// 1095): the Galaxy Tab's 2960 × 1848 with its margin is 6.77M of the
  /// 9.17M its 3584 × 2560 holds.
  ///
  /// 🚨WHAT [target] HOLDS NOTHING OF, IT TAKES FROM THE TARGET THE FRAME
  /// BEFORE WAS DRAWN ON ([last]) where that one holds this screen's frame
  /// through this camera or its own panned: its texels stored on [target],
  /// moved as its own would be, and what differs drawn — the frame then the
  /// one drawn whole, byte for byte, as above. 🗣️유저 2026-11-22 (card
  /// the-first-stroke-after-a-file-opens-comes-late): 「스트로크 첫부분
  /// 항상멈칫」. A screen's frames are drawn on three targets in turn
  /// (`ScreenTurns`): ↩️once a camera had changed and come to rest, two of
  /// them held frames through cameras gone, and the two frames after — a
  /// stroke's first — each drew every texel the view holds (🔬
  /// rust/src/kernels/composite/moved.rs has the measure). ⛔Not frames
  /// drawn on the two at rest, ahead of a hand: a stroke begun as a pinch
  /// ends would wait behind them all the same.
  void show(
    GpuSurface target,
    (int, int) size, {
    required CanvasViewport viewport,
    required double devicePixelRatio,
    required PictureLanding landing,
    (int, int) corner = (0, 0),
    (int, int, int, int)? holding,
    GpuSurface? last,
  }) => showStack(
    [StackedScreen(this, viewport: viewport, landing: landing)],
    target,
    size,
    devicePixelRatio: devicePixelRatio,
    corner: corner,
    holding: holding,
    last: last,
  );

  /// [parts] — screens' frames, each through its own camera, and what is
  /// laid with them — shown onto [target] bottom to top, as one picture by
  /// one plan of the engine's ([GpuScreen.showStack]): [show]
  /// is this with one frame, and everything it says of a target held,
  /// moved and drawn where it differs is said here of the stack. A stack's
  /// screens are of one engine's pictures (`kept::laid` refuses two
  /// pools). Drawn from the sheets [sheetsOn] gives of that engine where
  /// the target's view keeps them between its frames ([GpuSheets]); by the
  /// walk over the screens' tiles where it keeps none.
  ///
  /// 🗣️유저 (card a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에
  /// 섞어 그린다(근본)」 — the two cuts of an O.L are mixed on one target,
  /// each from its one kept picture, as an export mixes them. ↩️Each was
  /// shown on a texture of its own, a panel's size, and Flutter laid the
  /// two (🔬198 MB at 4608 × 3584, opened as the playhead came into the
  /// O.L and freed as it left — the step the Surface measured heavy).
  ///
  /// 🚨HELD, MOVED AND DRAWN WHERE IT DIFFERS AS ONE FRAME IS ([_toShow]):
  /// a target holds the stack where it holds every one of its parts —
  /// each screen's frame as of a lay, each through a camera, the stack of
  /// the same shape — and serves a show whose every
  /// camera is its own moved by the same whole texels; the texels drawn
  /// again are those that read a tile any of its screens made again since.
  /// A stroke on a frame an O.L shows draws its dabs' tiles, not the
  /// screen. ⚠️A checker lies in the target's own cells ([StackChecker]):
  /// a stack that lays one is moved by nothing — what a pan moves of it
  /// would be the cells moved.
  ///
  /// Each part lands as it says, through its own view ([landedViewport]):
  /// a picture as the view it is shot through lands, what is laid at its
  /// edge as that picture, and what stands for the painters' planes fitted
  /// as they paint them.
  ///
  /// [ants] lie over all of it, and are drawn again by themselves
  /// ([_Stacked._antsAgain]).
  static void showStack(
    List<ScreenStackPart> parts,
    GpuSurface target,
    (int, int) size, {
    required double devicePixelRatio,
    (int, int) corner = (0, 0),
    (int, int, int, int)? holding,
    GpuSurface? last,
    GpuSheets Function(GpuEngine engine)? sheetsOn,
    AntsOver? ants,
  }) {
    final stack = _Stacked(size, devicePixelRatio, corner)
      ..lay(parts)
      ..layOver(ants);
    // Asked of the whole stack, not of a group in it: a unit's planes are
    // laid before its picture (`CanvasTrackStackView`).
    if (stack._screens.isEmpty) {
      throw ArgumentError('a stack shown shows no frame');
    }
    final (columns, rows) = size;
    final asked = _within(
      holding ?? (0, 0, columns, rows),
      (0, 0, columns, rows),
    );
    // Read before the draw, which forgets it.
    final (:moved, :lent, :drawn, :held) = stack.toShow(
      target.kept,
      last?.kept,
      asked,
    );
    final composite = stack.composite;
    if (moved != null) {
      composite.move(target, moved, from: lent ? last : null);
    }
    // The debug window's switches, told each show as a timed engine is told
    // each frame (`ScreenTexture`): the composite and the engine are made
    // again, which forgets them.
    composite.readsThroughAWindow(MeasurementMode.tentWindow.value);
    composite.engine.makesPicturesUnder(
      MeasurementMode.compositeVariant.value,
    );
    final sheets = sheetsOn?.call(composite.engine);
    for (final rects in drawn) {
      GpuScreen.showStack(
        composite,
        target,
        stack._steps,
        rects: rects,
        sheets: sheets,
        over: stack._over,
      );
    }
    // A move of its own uncovers texels it draws: a show that drew none
    // moved none, or took the frame before as it is.
    if (drawn.isNotEmpty) {
      // For the frame statistics ([ScreenAsked]).
      ScreenAsked.shown(
        _asked(moved, [...drawn.flattened], stack.scale, stack.mode),
      );
    }
    target.kept = stack.keptAs(held);
  }

  /// Whether [target] shows [parts] already, [laid] as [showStack] lays them
  /// — it would draw nothing more there, a move uncovering texels it draws
  /// —, over all the texels `holding` names: what a frame drawn ahead is put
  /// up by (`ScreenTexture.putUpAhead`).
  static bool isShownOn(
    List<ScreenStackPart> parts,
    GpuSurface target,
    (int, int) size,
    ({
      double devicePixelRatio,
      (int, int) corner,
      (int, int, int, int) holding,
    })
    laid,
  ) {
    final (:devicePixelRatio, :corner, :holding) = laid;
    final (columns, rows) = size;
    final asked = _within(holding, (0, 0, columns, rows));
    final (moved: _, lent: _, :drawn, :held) = (_Stacked(
      size,
      devicePixelRatio,
      corner,
    )..lay(parts)).toShow(target.kept, null, asked);
    return drawn.isEmpty && _within(asked, held) == asked;
  }

  /// The texels a target [kept] says it holds of a stack's frames
  /// ([GpuSurface.kept]), [left, top, right, bottom) — null where it says
  /// none: never shown on, or a frame given up on it.
  static (int, int, int, int)? heldIn(Object? kept) =>
      kept is _ShownOn ? kept.held : null;

  /// The ask of a show that moved what its target held by [moved], if at
  /// all, and drew [drawn], none empty, at the display's [scale] in [mode]
  /// ([ScreenAsked]): the box round what it drew, and how many texels its
  /// walks drew — the move's are copied, not drawn.
  static ScreenAsk _asked(
    (int, int)? moved,
    List<(int, int, int, int)> drawn,
    double scale,
    GpuSampling mode,
  ) {
    var (left, top, right, bottom) = drawn.first;
    var texels = 0;
    for (final (fromX, fromY, toX, toY) in drawn) {
      (left, top) = (fromX < left ? fromX : left, fromY < top ? fromY : top);
      (right, bottom) = (toX > right ? toX : right, toY > bottom ? toY : bottom);
      texels += (toX - fromX) * (toY - fromY);
    }
    return (
      columns: right - left,
      rows: bottom - top,
      texels: texels,
      moved: moved,
      scale: scale,
      mode: mode,
    );
  }

  /// What a frame over the world [extent] will keep: a tile for each it
  /// meets ([GpuScreen.bytes]).
  static int bytesOver(Rect extent) {
    if (extent.isEmpty) {
      return gpuTileBytes;
    }
    int span(double from, double to) =>
        floorDiv(to.ceil() - 1, gpuTileSide) -
        floorDiv(from.floor(), gpuTileSide) +
        1;
    return span(extent.left, extent.right) *
        span(extent.top, extent.bottom) *
        gpuTileBytes;
  }

  /// What [frame] will weigh laid afresh ([compose]) on [composite]: a
  /// tile for each the engine makes of it — of those its rows lay anything
  /// on in the world it holds, each the engine's pictures keep none for
  /// yet — by the engine's own count of the plan it lays
  /// ([GpuPlan.tilesMade]), weighed on its thread; [bytesOver] is every
  /// tile the world meets.
  ///
  /// Fails by [FrameKernelsToCome], nothing weighed, where [compose] would
  /// throw it.
  static Future<int> bytesToMake(
    StackedFrame frame,
    GpuComposite composite,
    EngineLetters letters,
  ) async {
    final tiles = await _planned(
      frame,
      composite,
      letters,
      // Weighed ahead, a frame is its cels as they are stored: no hand is
      // on it, so no row of it holds a range.
      maskOf: (_) => throw StateError('a frame weighed ahead holds no range'),
      holds: null,
      run: (pool, plan, world) => plan.tilesMade(pool, _edgesOf(world)),
    );
    return tiles * gpuTileBytes;
  }

  /// The bytes the kept frame holds on the GPU ([GpuScreen.bytes]) — none
  /// before a frame is laid.
  int get bytes => _screen?.bytes ?? 0;

  /// The world pixels the kept frame holds — none before a frame is laid.
  @visibleForTesting
  Rect get debugWorld => _kept;

  /// The world pixels this kept frame shows otherwise than [other]'s, as a
  /// show handed over now reads them ([GpuScreen.apartFrom]): empty where
  /// nowhere, null where the engine does not tell — and where either has
  /// let go of its frame, whose slots may be another's by now.
  Rect? _apartFrom(EngineStackScreen other) {
    final (mine, theirs) = (_screen, other._screen);
    if (mine == null || theirs == null) {
      return null;
    }
    return switch (mine.apartFrom(theirs)) {
      null => null,
      (final left, final top, final right, final bottom)
          when left < right && top < bottom =>
        Rect.fromLTRB(
          left.toDouble(),
          top.toDouble(),
          right.toDouble(),
          bottom.toDouble(),
        ),
      _ => Rect.zero,
    };
  }

  /// Frees the kept frame; before its executor is.
  void free() {
    _screen?.free();
    _screen = null;
    _shown = null;
    _range.free();
  }
}

/// [rect], of whole pixels, as the engine's edges: [left, top, right,
/// bottom).
(int, int, int, int) _edgesOf(Rect rect) => (
  rect.left.floor(),
  rect.top.floor(),
  rect.right.ceil(),
  rect.bottom.ceil(),
);

/// The camera a frame is shown through, as the engine is handed it
/// ([GpuShowScreen]): a texel to the canvas's pixel, the mode it is read
/// in, and the target's texels, columns by rows — and [at], the texel the
/// view's corner stands on less the pan's whole device pixels
/// ([_throughOf]).
typedef _Through = ({
  List<double> inverse,
  GpuSampling mode,
  (int, int) size,
  (int, int) at,
});

/// What a target keeps of a stack of frames ([GpuSurface.kept]): each
/// screen's whose, as of which lay of its, through which camera, the
/// cameras of what is laid on a canvas with them, the stack's shape
/// ([_Stacked]), and over which of its texels, [left, top,
/// right, bottom) — what a show through another camera drew
/// ([EngineStackScreen.showStack]'s `holding`), or all of them.
typedef _ShownOn = ({
  List<_ScreenAt> screens,
  List<_Through> carried,
  Object shape,
  (int, int, int, int) held,
  _AntsOn? ants,
});

/// The ants a target shows over its stack: which — [says] another where
/// they lie otherwise —, and the squares of it they lie on.
typedef _AntsOn = ({Object says, List<SquaresMet> squares});

/// The ants [all] over what a target shows ([EngineStackScreen.showStack]),
/// as [view] lays them on the app's canvas, [phase] along their march.
///
/// ⛔No [ScreenStackPart]: they lie over the stack and are none of its
/// shape — a line that moves is drawn again where it was and where it is, and
/// the stack under it stands.
final class AntsOver {
  const AntsOver(this.all, {required this.view, required this.phase});

  final List<Ants> all;
  final CanvasViewport view;
  final double phase;
}

/// What a target shows of frames laid one over another
/// ([EngineStackScreen.showStack]), bottom to top.
sealed class ScreenStackPart {
  const ScreenStackPart();
}

/// [screen]'s frame through [viewport] — the camera a view's content
/// stands under, as [EngineStackScreen.show] takes it —, landed as
/// [landing] says, laid whole — or its pixels [piece] alone, which the
/// target shows and no more of it ([GpuShowScreen.piece]).
final class StackedScreen extends ScreenStackPart {
  const StackedScreen(
    this.screen, {
    required this.viewport,
    required this.landing,
    this.piece,
  });

  final EngineStackScreen screen;
  final CanvasViewport viewport;
  final PictureLanding landing;
  final (int, int, int, int)? piece;
}

/// [screen]'s frame — a raster of [size] pixels
/// ([EngineStackScreen.layShown]) — laid over [laid], logical pixels and to
/// a part of one, and read as [quality] says: as a page lays the print of it
/// (`paintSheetImageIn`).
///
/// 🚨AS WIDE AND AS TALL AS THAT SAYS, each by its own: a raster's height is
/// whole pixels, and the frame's it is a print of a part of one. Scaled by
/// the one for both, the brush switch moved a picture's foot (F-215, 유저
/// 2026-10-01: 「on하든 off하든 바뀌는게 없어야」).
final class StackedPrint extends ScreenStackPart {
  const StackedPrint(
    this.screen, {
    required this.size,
    required this.laid,
    required this.quality,
  });

  final EngineStackScreen screen;
  final CanvasSize size;
  final Rect laid;
  final FilterQuality quality;
}

/// [paint] over the whole target, moved by no view: the floor the canvas
/// lies on (`StageFloor`), laid under all of it.
///
/// 🚨THE CANVAS'S OWN PICTURE HAS ITS FLOOR IN IT, WHEREVER IT IS SHOWN: in
/// the app's frames, where Flutter lays the same floor under it, and
/// beneath the window, where nothing lies under it (`PlaceBeneath`).
/// 관제 2026-12-23 (card the-backdrop-is-black-while-the-canvas-is-seen-
/// beneath-the-window): 「배경색 · 체크무늬 · 반투명 페이스트보드를 두 길이
/// 같은 코드로 그리게 해서, 다를 수가 없게 합니다」. ↩️Flutter laid the one and
/// the engine another under each picture it put beneath, a second pass over
/// all of it at every step.
final class StackedFloor extends ScreenStackPart {
  const StackedFloor(this.paint);

  final StackPaint paint;
}

/// [paint] over the quadrilateral [corners] of the canvas [viewport]
/// shows, landed as [landing] says, its edges anti-aliased by what they
/// cover of each texel ([GpuShowQuad]) — or, [onTheGrid], an upright
/// rect's edges cut where the texels' middles decide, as the display cuts
/// the canvas's own edge where it samples nearest (`cutOnThePixelGrid`).
final class StackedQuad extends ScreenStackPart {
  const StackedQuad(
    this.corners,
    this.paint, {
    required this.viewport,
    required this.landing,
    this.onTheGrid = false,
  });

  final StackCorners corners;
  final StackPaint paint;
  final CanvasViewport viewport;
  final PictureLanding landing;
  final bool onTheGrid;
}

/// [argb] (`0xAARRGGBB`) over the whole target but the quadrilateral
/// [corners] of the canvas [viewport] shows, landed as [landing] says: what
/// a camera view dims past the camera's frame (`cameraDim`).
final class StackedAllBut extends ScreenStackPart {
  const StackedAllBut(
    this.corners,
    this.argb, {
    required this.viewport,
    required this.landing,
  });

  final StackCorners corners;
  final int argb;
  final CanvasViewport viewport;
  final PictureLanding landing;
}

/// [parts] laid together and then over what is under them at [opacity],
/// 65535 whole — a cut's share of an O.L —, cut to each of [within].
final class StackedGroup extends ScreenStackPart {
  const StackedGroup(
    this.parts, {
    this.opacity = 65535,
    this.within = const [],
  });

  final List<ScreenStackPart> parts;
  final int opacity;
  final List<StackedOutline> within;
}

/// A quadrilateral's four corners in order, either way round, on a canvas:
/// a convex one.
typedef StackCorners = (Offset, Offset, Offset, Offset);

/// [rect]'s corners, clockwise from its top left.
StackCorners stackCornersOf(Rect rect) =>
    (rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft);

/// The quadrilateral [corners] of the canvas [viewport] shows, landed as
/// [landing] says — cut on the screen by [cut] where one is named: the
/// outline on the view's logical pixels, the device's ratio to them, and
/// the outline it cuts at (a shot's, `shotClipOnScreen`).
final class StackedOutline {
  const StackedOutline(
    this.corners, {
    required this.viewport,
    required this.landing,
    this.cut,
  });

  final StackCorners corners;
  final CanvasViewport viewport;
  final PictureLanding landing;
  final List<Offset> Function(List<Offset> outline, double devicePixelRatio)?
  cut;
}

/// What a [StackedQuad] or a [StackedFloor] lays.
sealed class StackPaint {
  const StackPaint();

  /// As the engine lays it on a target whose view's corner is on the texel
  /// [corner], at [devicePixelRatio] texels a logical pixel.
  GpuQuadPaint on((int, int) corner, double devicePixelRatio);
}

/// A colour, its alpha its strength: straight `0xAARRGGBB`.
final class StackColour extends StackPaint {
  const StackColour(this.argb);

  final int argb;

  @override
  GpuQuadPaint on((int, int) corner, double devicePixelRatio) =>
      GpuQuadPaint.colour(gpuColourOf(argb));
}

/// A checker of [light] and [dark] (`0xAARRGGBB`): [dark] in the cells
/// whose column + row is odd, cells [cell] logical pixels a side from the
/// view's corner — the target's own grid, not the canvas's
/// (`paintAbsentPlane`'s: one cell grid for every absent plane on screen).
final class StackChecker extends StackPaint {
  const StackChecker({
    required this.light,
    required this.dark,
    required this.cell,
  });

  final int light;
  final int dark;
  final double cell;

  @override
  GpuQuadPaint on((int, int) corner, double devicePixelRatio) {
    final (x, y) = corner;
    return GpuQuadPaint.checker(
      light: gpuColourOf(light),
      dark: gpuColourOf(dark),
      cell: cell * devicePixelRatio,
      origin: (x.toDouble(), y.toDouble()),
    );
  }
}

/// A stack laid for a show ([EngineStackScreen.showStack]): the engine's
/// steps, each part's camera, and what a target is told it holds.
final class _Stacked {
  _Stacked(this.size, this.devicePixelRatio, this.corner);

  final (int, int) size;
  final double devicePixelRatio;
  final (int, int) corner;

  final List<GpuShowStep> _steps = [];
  final List<_ScreenAt> _screens = [];

  /// The cameras of what is laid on a canvas but is no screen's frame — a
  /// quadrilateral, an outline —, in the order they are laid.
  final List<_Through> _carried = [];

  /// The stack as it lies on its cameras, whatever whole texels they are
  /// panned by: a part's kind and strength, and a quadrilateral's corners
  /// and paint off its camera's corner texel ([_Through.at]).
  final List<Object> _shape = [];

  /// Whether a part lies in the target's own cells ([StackChecker]).
  bool _anchored = false;

  /// The ants over it all ([layOver]) as the engine takes them, and as a
  /// target is told it shows them: none where there are none.
  GpuLines? _over;
  _AntsOn? _ants;

  /// The composite the show runs on: its first screen's — every screen of
  /// a stack is of one engine's pictures.
  GpuComposite get composite => _screens.first.of._composite;

  /// The display's scale and the mode of the first screen's camera: the
  /// show's for the frame statistics ([ScreenAsked]).
  double get scale => _scale!;
  double? _scale;
  GpuSampling get mode => _screens.first.through.mode;

  /// Lays [ants] over what is laid.
  void layOver(AntsOver? ants) {
    if (ants == null || ants.all.isEmpty) {
      return;
    }
    final AntsOver(:all, :view, :phase) = ants;
    final on = (
      view: view,
      scale: devicePixelRatio,
      corner: corner,
      size: size,
    );
    final laid = [for (final each in all) each.laid(on: on)];
    _over = GpuLines(
      [for (final each in laid) each.turns],
      half: AntsStrip.aPixel * devicePixelRatio / 2,
      period: antsDashes.period * devicePixelRatio,
      on: antsDashes.on * devicePixelRatio,
      from: phase * devicePixelRatio,
      light: gpuColourOf(0xFFFFFFFF),
      dark: gpuColourOf(antsColour.toARGB32()),
    );
    _ants = (
      says: (ByList(all), on, phase),
      squares: [for (final each in laid) ...each.squares],
    );
  }

  /// Lays [parts], bottom to top.
  void lay(List<ScreenStackPart> parts) {
    for (final part in parts) {
      switch (part) {
        case StackedScreen(
          :final screen,
          :final viewport,
          :final landing,
          :final piece,
        ):
          _scale ??= displayScaleOf(viewport.zoom, devicePixelRatio);
          _layScreen(
            screen,
            _throughOf(viewport, devicePixelRatio, landing, corner, size),
            piece: piece,
          );
        case final StackedPrint print:
          _scale ??= displayScaleOf(
            print.laid.width / print.size.width,
            devicePixelRatio,
          );
          _layScreen(
            print.screen,
            _overWhereLaid(print, devicePixelRatio, corner, size),
          );
        case StackedFloor(:final paint):
          _layQuad(_whole, paint);
        case StackedQuad(
          :final corners,
          :final paint,
          :final viewport,
          :final landing,
          :final onTheGrid,
        ):
          _layQuad(
            _cornersOn(corners, viewport, landing, onTheGrid: onTheGrid),
            paint,
          );
        case StackedAllBut(
          :final corners,
          :final argb,
          :final viewport,
          :final landing,
        ):
          final at = _cornersOn(corners, viewport, landing);
          _steps.add(GpuShowAllBut(at.corners, gpuColourOf(argb)));
          _shape.add((#allBut, argb, at.shape));
        case StackedGroup(:final parts, :final opacity, :final within):
          _steps.add(const GpuShowOpen());
          _shape.add(#open);
          lay(parts);
          for (final outline in within) {
            final at = _outlineOn(outline);
            _steps.add(GpuShowWithin(at.corners));
            _shape.add((#within, at.shape));
          }
          _steps.add(GpuShowClose(opacity: opacity));
          _shape.add((#close, opacity));
      }
    }
  }

  void _layScreen(
    EngineStackScreen screen,
    _Through through, {
    (int, int, int, int)? piece,
  }) {
    final shown =
        screen._screen ??
        (throw StateError('a screen is shown before a frame is laid on it'));
    _screens.add((of: screen, lay: screen._lays.last, through: through));
    _steps.add(
      GpuShowScreen(
        shown,
        inverse: through.inverse,
        sampling: through.mode,
        piece: piece,
      ),
    );
    _shape.add((#screen, piece));
  }

  /// The whole target, off its own corner: a floor of one colour is where
  /// it was, whatever the cameras over it are moved by.
  _Landed get _whole {
    final (columns, rows) = size;
    return _landedOff((
      (0, 0),
      (columns * 256, 0),
      (columns * 256, rows * 256),
      (0, rows * 256),
    ), (0, 0));
  }

  void _layQuad(_Landed at, StackPaint paint) {
    _steps.add(GpuShowQuad(at.corners, paint.on(corner, devicePixelRatio)));
    switch (paint) {
      case StackColour(:final argb):
        _shape.add((#colour, at.shape, argb));
      case StackChecker(:final light, :final dark, :final cell):
        _anchored = true;
        // From where the view's corner stands: a view made smaller may keep
        // every camera on its texel, and its cells begin elsewhere.
        _shape.add((#checker, at.shape, light, dark, cell, corner));
    }
  }

  /// [outline] on the target ([_cornersOn]) — cut on the screen where it
  /// names how: on the view's logical pixels, and back on the texels off
  /// the camera's corner texel, so a cut that lands on whole device pixels
  /// lands on whole texels of it.
  _Landed _outlineOn(StackedOutline outline) {
    final landed = _cornersOn(
      outline.corners,
      outline.viewport,
      outline.landing,
    );
    final cut = outline.cut;
    if (cut == null) {
      return landed;
    }
    final (x, y) = corner;
    final (a, b, c, d) = landed.corners;
    final cutAt = cut([
      for (final (cx, cy) in [a, b, c, d])
        Offset((cx - x) / devicePixelRatio, (cy - y) / devicePixelRatio),
    ], devicePixelRatio);
    // An outline cut to fewer corners holds its last twice: two corners in
    // one place make no edge (`Outline`, mod.rs).
    final four = [
      for (var i = 0; i < 4; i += 1)
        cutAt[i < cutAt.length ? i : cutAt.length - 1],
    ];
    final (atX, atY) = landed.at;
    (int, int) off(Offset p) => (
      ((p.dx * devicePixelRatio + x - atX) * 256).round(),
      ((p.dy * devicePixelRatio + y - atY) * 256).round(),
    );
    return _landedOff(
      (off(four[0]), off(four[1]), off(four[2]), off(four[3])),
      landed.at,
    );
  }

  /// [corners] of the canvas [viewport] shows, on the target: each where
  /// the camera through it, landed as [landing] says, lands it, on the
  /// engine's Q.8 off the camera's corner texel and that texel added whole
  /// — so a camera panned by whole texels lands each the same Q.8 off its
  /// own corner ([_Landed.shape]), and the quadrilateral moved by them is
  /// the one laid through it. [onTheGrid], each edge on the texel boundary
  /// the texels' middles decide, `ceil(e − ½)` ([StackedQuad.onTheGrid]).
  _Landed _cornersOn(
    StackCorners corners,
    CanvasViewport viewport,
    PictureLanding landing, {
    bool onTheGrid = false,
  }) {
    final through = _throughOf(
      viewport,
      devicePixelRatio,
      landing,
      corner,
      size,
    );
    _carried.add(through);
    final [a, b, c, d, e, f] = through.inverse;
    final (atX, atY) = through.at;
    // The camera's own move, as [_movedBy] reads it.
    final ownX = c + a * atX + b * atY;
    final ownY = f + d * atX + e * atY;
    final turned = a * e - b * d;
    int q8(double texels) =>
        onTheGrid ? (texels - 0.5).ceil() * 256 : (texels * 256).round();
    (int, int) offTheCorner(Offset point) {
      final (x, y) = (point.dx - ownX, point.dy - ownY);
      return (q8((e * x - b * y) / turned), q8((a * y - d * x) / turned));
    }

    final (p, q, r, s) = corners;
    return _landedOff((
      offTheCorner(p),
      offTheCorner(q),
      offTheCorner(r),
      offTheCorner(s),
    ), through.at);
  }

  /// Corners [off] a camera's corner texel [at], on Q.8, on the target.
  static _Landed _landedOff(
    ((int, int), (int, int), (int, int), (int, int)) off,
    (int, int) at,
  ) {
    final (atX, atY) = at;
    (double, double) onTarget((int, int) q8) =>
        (q8.$1 / 256 + atX, q8.$2 / 256 + atY);
    return (
      corners: (
        onTarget(off.$1),
        onTarget(off.$2),
        onTarget(off.$3),
        onTarget(off.$4),
      ),
      shape: off,
      at: at,
    );
  }


  /// What a target holding the stack over its texels [held] is told
  /// ([GpuSurface.kept]).
  _ShownOn keptAs((int, int, int, int) held) => (
    screens: _screens,
    carried: _carried,
    shape: _told,
    held: held,
    ants: _ants,
  );

  /// The stack's shape ([_shape]), laid.
  late final _ShapeOf _told = _ShapeOf([_anchored, ..._shape]);

  /// What a show onto a target holding what [kept] says does, [holding]
  /// the texels its view holds, [last] what the target the frame before
  /// was drawn on says it holds: the move of what the target holds — or,
  /// where it holds nothing of this stack's that moves to these cameras
  /// ([_serving]), or holds it panned and the frame before's serves it with
  /// fewer texels to draw, of what the frame before's does ([lent]), by
  /// nothing too; none where neither does —, the texels it draws then,
  /// [left, top, right, bottom) each — those of one show none over another
  /// ([GpuScreen.showStack]) —, and those it holds after. [holding] alone,
  /// unless one of the two holds this stack through these cameras or
  /// their own panned. Through these cameras, the texels that read a tile
  /// made again since, or held otherwise by a screen shown in the place of
  /// the one held ([_shownOtherwise]), within what that one holds — no
  /// more held then. Panned, what it does not hold once moved ([_outside])
  /// — what a pan uncovers, and what a show through another camera left of
  /// it — and those that read such a tile: all of it held then. And either
  /// way those the ants lie on, or lay ([_antsAgain]).
  /// Nothing drawn where none of these is.
  ({
    (int, int)? moved,
    bool lent,
    List<List<(int, int, int, int)>> drawn,
    (int, int, int, int) held,
  })
  toShow(Object? kept, Object? last, (int, int, int, int) holding) {
    final (fromX, _, toX, _) = holding;
    final own = _serving(kept);
    final mine = own == null ? null : _showFrom(own, lent: false);
    // Its own where it lies: nothing to take, nothing to move.
    if (mine != null && mine.moved == null) {
      return mine;
    }
    // 🚨ITS OWN PANNED, THE FRAME BEFORE'S WHERE THAT DRAWS LESS (card
    // the-first-stroke-after-launch-holds-one-screen-61-ms-on-the-surface,
    // 브러시/렌더링 12-15): a pan come to rest leaves the camera as it
    // stands on the target drawn on last alone, the other two holding the
    // pan's frames before it — and a stroke's first frame moved its own
    // and drew all its pan uncovered: 🔬Surface Pro 11, 검증/서피스 12-15,
    // a scrollbar dragged 35 px at × 1.65 — 756k texels drawn, beside the
    // move. ↩️Its own was taken whenever it served (11-24 till then).
    final before = _serving(last);
    final theirs = before == null ? null : _showFrom(before, lent: true);
    return switch ((mine, theirs)) {
      (final mine?, final theirs?) =>
        _texels(theirs.drawn) < _texels(mine.drawn) ? theirs : mine,
      (final mine?, null) => mine,
      (null, final theirs?) => theirs,
      (null, null) => (
        moved: null,
        lent: false,
        drawn: [
          if (fromX < toX) [holding],
        ],
        held: holding,
      ),
    };
  }

  /// What a show does with what a target serves it with ([_serving]) —
  /// [lent], the target the frame before was drawn on's — as [toShow]
  /// says.
  ({
    (int, int)? moved,
    bool lent,
    List<List<(int, int, int, int)>> drawn,
    (int, int, int, int) held,
  })
  _showFrom(
    ({
      (int, int) by,
      (int, int, int, int)? changed,
      (int, int, int, int) held,
      _AntsOn? ants,
    })
    serving, {
    required bool lent,
  }) {
    final (columns, rows) = size;
    final (:by, :changed, held: (left, top, right, bottom), :ants) = serving;
    final (dx, dy) = by;
    // Its own, where they lie: nothing to move.
    final still = !lent && dx == 0 && dy == 0;
    final stillHeld = _within(
      (left + dx, top + dy, right + dx, bottom + dy),
      (0, 0, columns, rows),
    );
    if (dx == 0 && dy == 0) {
      // Through the cameras as they stand: what changed, where it is held.
      final within = changed == null ? null : _within(changed, stillHeld);
      return (
        moved: still ? null : by,
        lent: lent,
        drawn: [
          if (within case (final fromX, _, final toX, _) when fromX < toX)
            [within],
          ..._antsAgain(ants, by, stillHeld),
        ],
        held: stillHeld,
      );
    }
    final whole = (0, 0, columns, rows);
    return (
      moved: by,
      lent: lent,
      drawn: [
        for (final rect in _outside(stillHeld, size)) [rect],
        if (changed != null) [changed],
        ..._antsAgain(ants, by, whole),
      ],
      held: whole,
    );
  }

  /// The texels of [within] drawn again for the ants, a show's each, on a
  /// target that shows them as [were], moved [by]: the squares they lay on
  /// and those they lie on now — none where they lie as they did.
  List<List<(int, int, int, int)>> _antsAgain(
    _AntsOn? were,
    (int, int) by,
    (int, int, int, int) within,
  ) {
    final now = _ants;
    if (were?.says == now?.says) {
      return const [];
    }
    final (before, after) = (were?.squares ?? const [], now?.squares ?? const []);
    // Moved, a square lies on no other's own: each kind by a show of its own.
    final shows = by == (0, 0)
        ? [
            SquaresMet.boxesOf([...before, ...after]),
          ]
        : [SquaresMet.boxesOf(before, by: by), SquaresMet.boxesOf(after)];
    return [
      for (final boxes in shows)
        if ([
          for (final box in boxes)
            if (_within(box, within) case final met when met.$1 < met.$3) met,
        ]
            case final met when met.isNotEmpty)
          met,
    ];
  }

  /// What a target that says it holds [kept] ([GpuSurface.kept]) serves
  /// this stack's show with: the whole texels every camera of it moves by
  /// to this one's ([_movedBy]) — one for them all —, the texels that read
  /// a tile any of its screens shows otherwise than the one that target
  /// holds in its place ([_shownOtherwise]), null where none does, the
  /// texels it holds and the ants it shows — null where it serves none:
  /// nothing known of it, another stack, a camera that is not its own panned
  /// by those texels, one panned off the target, a screen behind by more
  /// lays than are kept apart, one the engine does not tell apart from the
  /// one held in its place, or a pan of what lies in the target's own cells.
  ({
    (int, int) by,
    (int, int, int, int)? changed,
    (int, int, int, int) held,
    _AntsOn? ants,
  })?
  _serving(Object? kept) {
    if (kept is! _ShownOn ||
        kept.shape != _told ||
        kept.screens.length != _screens.length ||
        kept.carried.length != _carried.length) {
      return null;
    }
    (int, int)? by;
    bool movedAlike(_Through from, _Through to) {
      final moved = _movedBy(from, to);
      if (moved == null || (by != null && moved != by)) {
        return false;
      }
      by = moved;
      return true;
    }

    for (final (i, now) in _screens.indexed) {
      if (!movedAlike(kept.screens[i].through, now.through)) {
        return null;
      }
    }
    for (final (i, now) in _carried.indexed) {
      if (!movedAlike(kept.carried[i], now)) {
        return null;
      }
    }
    final (dx, dy) = by!;
    final (columns, rows) = size;
    if (dx.abs() >= columns ||
        dy.abs() >= rows ||
        (_anchored && (dx != 0 || dy != 0))) {
      return null;
    }
    (int, int, int, int)? changed;
    for (final (i, now) in _screens.indexed) {
      final again = _shownOtherwise(kept.screens[i], now.of);
      if (again == null) {
        return null;
      }
      if (again.isEmpty) {
        continue;
      }
      final texels = _texelsReading(_tilesMet(again), now.through);
      if (texels == null) {
        continue;
      }
      changed = changed == null ? texels : _round(changed, texels);
    }
    return (by: by!, changed: changed, held: kept.held, ants: kept.ants);
  }
}

/// The world pixels [now] shows otherwise than a target holds the screen
/// [was] says: where that screen was made again since the target took it
/// ([_Lays.since]) and, where [now] is another, where the two hold their
/// tiles apart ([EngineStackScreen._apartFrom]) — empty where nowhere,
/// null where either is not told.
///
/// ↩️ANOTHER SCREEN WAS DRAWN WHOLE till 2026-12-13 (card
/// playback-over-green-frames-is-slow-on-the-tab): a playback shows each
/// frame's own picture, so each frame drew all of its target — on the
/// Galaxy Tab S9 a panel of 3090 × 2041, 84–116 ms of its GPU a frame of a
/// cut whose camera stands still —, though a cut's frames hold most of
/// their tiles together (F-610 「같은 타일은 한 벌만」): its paper and every
/// row no frame of it changes.
Rect? _shownOtherwise(_ScreenAt was, EngineStackScreen now) {
  final since = was.of._lays.since(was.lay);
  if (since == null || identical(was.of, now)) {
    return since;
  }
  final apart = now._apartFrom(was.of);
  if (apart == null || since.isEmpty) {
    return apart;
  }
  return apart.isEmpty ? since : apart.expandToInclude(since);
}

/// The box round [a] and [b], [left, top, right, bottom) each.
(int, int, int, int) _round(
  (int, int, int, int) a,
  (int, int, int, int) b,
) => (
  a.$1 < b.$1 ? a.$1 : b.$1,
  a.$2 < b.$2 ? a.$2 : b.$2,
  a.$3 > b.$3 ? a.$3 : b.$3,
  a.$4 > b.$4 ? a.$4 : b.$4,
);

/// A stack's parts as it lies ([_Stacked._shape]), equal to another's by
/// what each holds.
final class _ShapeOf {
  const _ShapeOf(this.parts);

  final List<Object> parts;

  @override
  bool operator ==(Object other) =>
      other is _ShapeOf && listEquals(other.parts, parts);

  @override
  int get hashCode => Object.hashAll(parts);
}

/// A quadrilateral landed on a target ([_Stacked._cornersOn]): its corners
/// there, the same off its camera's corner texel on Q.8 — what a stack's
/// shape holds of it —, and that texel.
typedef _Landed = ({
  GpuCorners corners,
  ((int, int), (int, int), (int, int), (int, int)) shape,
  (int, int) at,
});

/// A screen of a stack as a target is told it holds it: whose frame, as of
/// which lay of its ([_Lays.last]), through which camera.
typedef _ScreenAt = ({EngineStackScreen of, int lay, _Through through});

/// The steps of a pixel the engine reads a camera's entries in: Q.20, each
/// rounded to the nearest, halves away from zero
/// (rust/src/kernels/shared/resample.rs, `ResampleMap::new`) — 2^20.
const double _cameraSteps = 1048576;

/// [value] on the engine's grid of a camera's entries ([_cameraSteps]):
/// what the engine reads it as.
double _onTheGrid(double value) =>
    (value * _cameraSteps).roundToDouble() / _cameraSteps;

/// The camera through [viewport] at [devicePixelRatio], landed as [landing]
/// says ([landedViewport]) and read in the mode its scale's law gives it
/// ([filterQualityLanded]), onto a target of [size] texels, the view's
/// corner on its texel [corner] ([EngineStackScreen.showStack]).
///
/// 🚨ON THE ENGINE'S GRID, ITS PAN WHOLE TEXELS OF IT: every entry is one
/// the engine reads as it is ([_onTheGrid]), and what moves with the pan
/// moves by whole texels of the turn and the scale on that grid — [at],
/// the corner less the pan's whole device pixels (the snapped pan less its
/// phase, [renderSnappedViewport]), times them. So a camera panned by
/// whole device pixels reads at each texel exactly what its own did that
/// many texels back — the engine works a camera in integers, a texel's
/// middle linear in its column and row (resample.wgsl,
/// `resample_locate`) — and a frame moved by them ([GpuComposite.move]) is
/// the one drawn whole through it, byte for byte. ↩️Till 2026-11-23 the
/// engine rounded the camera's move apart from its turn and scale: a
/// camera panned read parts of a texel in millions off its own moved, and
/// no frame could be moved. ⚠️Where the canvas is read moves off where the
/// engine read the view's own camera till then by a part in two million of
/// a canvas pixel for each texel [at] lies from the target's first, at
/// most — 0.005 of one ten thousand texels off.
_Through _throughOf(
  CanvasViewport viewport,
  double devicePixelRatio,
  PictureLanding landing,
  (int, int) corner,
  (int, int) size,
) {
  // Landed smooth, the pan keeps its part of a texel: what is left of it
  // once its whole texels are taken off is the camera's own move below.
  final snapped = landedViewport(viewport, devicePixelRatio, landing);
  final camera = viewportInverseTransformMatrix(snapped).storage;
  // A texel is a device pixel, the camera's unit a logical one.
  final per = 1 / devicePixelRatio;
  final scale = displayScaleOf(viewport.zoom, devicePixelRatio);
  final phase = samplingPhaseFor(scale);
  final pannedX = (snapped.panX * devicePixelRatio - phase).round();
  final pannedY = (snapped.panY * devicePixelRatio - phase).round();
  return _onItsGrid(
    (camera[0] * per, camera[4] * per, camera[1] * per, camera[5] * per),
    move: (camera[12], camera[13]),
    panned: (pannedX, pannedY),
    mode: gpuSamplingOf(filterQualityLanded(scale, landing)),
    corner: corner,
    size: size,
  );
}

/// The camera [print] is laid through ([_throughOf]): none of its landing's
/// snap, and each side its own scale.
_Through _overWhereLaid(
  StackedPrint print,
  double devicePixelRatio,
  (int, int) corner,
  (int, int) size,
) {
  final StackedPrint(size: raster, :laid, :quality) = print;
  final a = raster.width / (laid.width * devicePixelRatio);
  final d = raster.height / (laid.height * devicePixelRatio);
  final (left, top) = (
    laid.left * devicePixelRatio,
    laid.top * devicePixelRatio,
  );
  return _onItsGrid(
    (a, 0, 0, d),
    move: (-left * a, -top * d),
    panned: (left.round(), top.round()),
    mode: gpuSamplingOf(quality),
    corner: corner,
    size: size,
  );
}

/// A camera's [turn] — the canvas pixels a texel is, across and down — and
/// [move], with the whole texels it is [panned] by told apart
/// ([_throughOf]).
_Through _onItsGrid(
  (double, double, double, double) turn, {
  required (double, double) move,
  required (int, int) panned,
  required GpuSampling mode,
  required (int, int) corner,
  required (int, int) size,
}) {
  final (a, b, c, d) = turn;
  final (moveX, moveY) = move;
  final (pannedX, pannedY) = panned;
  // The view's pixel a texel is: the texel less the corner.
  final (cornerX, cornerY) = corner;
  final (atX, atY) = (cornerX + pannedX, cornerY + pannedY);
  // The camera's own move: what is left of it with the pan's whole
  // texels taken off.
  final ownX = _onTheGrid(moveX + a * pannedX + b * pannedY);
  final ownY = _onTheGrid(moveY + c * pannedX + d * pannedY);
  final [gridA, gridB, gridC, gridD] = [a, b, c, d].map(_onTheGrid).toList();
  return (
    inverse: [
      gridA,
      gridB,
      ownX - gridA * atX - gridB * atY,
      gridC,
      gridD,
      ownY - gridC * atX - gridD * atY,
    ],
    mode: mode,
    size: size,
    at: (atX, atY),
  );
}

/// By how many texels the camera [b] is [a] moved, where it is: every
/// texel of [b] reads what the one of [a] that many back did
/// ([_throughOf]) — (0, 0) where they are one camera, and null where some
/// texel of [b] reads what none of [a] does, a part of a texel off it or
/// turned or scaled. The mode is not asked — it is the scale's, which the
/// inverse holds.
(int, int)? _movedBy(_Through a, _Through b) {
  final [aa, ab, ac, ad, ae, af] = a.inverse;
  final [ba, bb, bc, bd, be, bf] = b.inverse;
  if (a.size != b.size) {
    return null;
  }
  if (aa != ba || ab != bb || ad != bd || ae != be) {
    return null;
  }
  final (fromX, fromY) = a.at;
  final (toX, toY) = b.at;
  // Each camera's own move, exactly: every entry is on the grid.
  final ownAlike =
      ac + aa * fromX + ab * fromY == bc + ba * toX + bb * toY &&
      af + ad * fromX + ae * fromY == bf + bd * toX + be * toY;
  return ownAlike ? (toX - fromX, toY - fromY) : null;
}

/// [rect] within [bounds], both [left, top, right, bottom): none of it
/// where they do not meet — an empty one at the target's corner.
(int, int, int, int) _within(
  (int, int, int, int) rect,
  (int, int, int, int) bounds,
) {
  final (left, top, right, bottom) = rect;
  final (fromLeft, fromTop, toRight, toBottom) = bounds;
  final (fromX, fromY) = (
    left.clamp(fromLeft, toRight),
    top.clamp(fromTop, toBottom),
  );
  final (toX, toY) = (
    right.clamp(fromX, toRight),
    bottom.clamp(fromY, toBottom),
  );
  return toX == fromX || toY == fromY ? (0, 0, 0, 0) : (fromX, fromY, toX, toY);
}

/// The texels of a target of [size] that hold nothing outside [held] —
/// within it ([_within]): a band of columns either side of it and one of
/// rows above and under it, less the columns' — [left, top, right, bottom)
/// each, none along a side it reaches; all of the target where [held] is
/// empty. A move of a target holding all of it holds what the texels moved
/// land on, so what it uncovers is this of that.
List<(int, int, int, int)> _outside(
  (int, int, int, int) held,
  (int, int) size,
) {
  final (columns, rows) = size;
  final (left, top, right, bottom) = held;
  if (left == right || top == bottom) {
    return [(0, 0, columns, rows)];
  }
  return [
    if (left > 0) (0, 0, left, rows),
    if (right < columns) (right, 0, columns, rows),
    if (top > 0) (left, 0, right, top),
    if (bottom < rows) (left, bottom, right, rows),
  ];
}

/// How many texels [boxes] cover, each [left, top, right, bottom) — those
/// two of them cover counted twice, for two of [toShow]'s shows draw them.
int _texels(List<List<(int, int, int, int)>> shows) => shows.flattened.fold(
  0,
  (sum, box) => sum + (box.$3 - box.$1) * (box.$4 - box.$2),
);

/// How many lays a canvas's screen holds apart ([_Lays]): what a target
/// falls behind by — two frames' lays, two textures being drawn on in
/// turn (`_AlternatedTextures`, every platform's since Android's window
/// went, 2026-11-23). One behind by more is
/// drawn whole ([_Lays.since]) — the bound costs a whole frame, never a
/// wrong one.
///
/// 🔬The Galaxy Tab's slowest frame of a pen at work laid 41–54 strokes'
/// steps, the frames between 5–14 (build 1099, 유저's photographs
/// 2026-11-23, card the-galaxy-tab-canvas-went-slow-on-build-1095): two
/// such frames are some 110 lays. ↩️Held eight deep (2026-11-22, a few
/// lays a frame on this PC), its window fell behind by more at every
/// slow frame of a stroke there: it was drawn whole — 3584×2560 texels,
/// 43 ms of that tablet's GPU —, the steps piled up meanwhile, and the
/// next was drawn whole again.
const int screenLaysKeptApart = 256;

/// WHERE A KEPT FRAME WAS MADE AGAIN, LAY BY LAY: each lay numbered from
/// one, the newest [screenLaysKeptApart] of them held with the world pixels each made
/// again — null, all of them.
final class _Lays {
  final _newest = TheNewest<({int lay, Rect? where})>(screenLaysKeptApart);

  /// The lay made last, by number; none yet, 0.
  int get last => _last;
  int _last = 0;

  /// A lay made the kept frame again over the world pixels [where] — all
  /// of it where null.
  void made(Rect? where) {
    _last += 1;
    _newest.add((lay: _last, where: where));
  }

  /// The world pixels made again by the lays after [lay]: empty where
  /// there was none, and null where it is not told — one of them made all
  /// of it again, or is held apart no more.
  Rect? since(int lay) {
    if (_newest.first.lay > lay + 1) {
      return null;
    }
    Rect? again;
    // Numbered one after another: those after [lay] are the last of them.
    for (final (lay: _, :where) in _newest.skip(
      _newest.length - (_last - lay),
    )) {
      if (where == null) {
        return null;
      }
      // A lay over no pixel made nothing again (`Screen::compose`).
      if (!where.isEmpty) {
        again = again?.expandToInclude(where) ?? where;
      }
    }
    return again ?? Rect.zero;
  }
}

/// The tiles of a kept frame the world pixels [where] meet, whole: what a
/// lay over them makes again (`Screen::compose`).
Rect _tilesMet(Rect where) => squaresMet(where, gpuTileSide.toDouble());

/// The texels of a target shown [through] a camera whose read reaches the
/// canvas pixels [where] — [left, top, right, bottom), null where none
/// does: those a texel's middle lands within the mode's reach of
/// ([GpuSampling.reach]), found by the camera turned about — a canvas
/// pixel to the texel — as the box round where its corners land. A
/// camera that turns about to none is one the engine refuses
/// (`Screen::show`): its frame is given up, and no target is left
/// holding one through it to come here.
///
/// A texel is taken where any of it lies in that box, its middle or not:
/// the half a texel that spares is what the engine's own arithmetic may
/// differ from this by — it reads the camera rounded to Q.20 and lands a
/// middle on Q.16, a part of a texel in tens of thousands.
(int, int, int, int)? _texelsReading(Rect where, _Through through) {
  final (columns, rows) = through.size;
  final [a, b, c, d, e, f] = through.inverse;
  final turned = a * e - b * d;
  final read = where.inflate(through.mode.reach.toDouble());
  double acrossOf(double x, double y) =>
      (e * (x - c) - b * (y - f)) / turned;
  double downOf(double x, double y) => (a * (y - f) - d * (x - c)) / turned;
  final corners = [
    (read.left, read.top),
    (read.right, read.top),
    (read.left, read.bottom),
    (read.right, read.bottom),
  ];
  final across = [for (final (x, y) in corners) acrossOf(x, y)]..sort();
  final down = [for (final (x, y) in corners) downOf(x, y)]..sort();
  final left = across.first.floor().clamp(0, columns).toInt();
  final top = down.first.floor().clamp(0, rows).toInt();
  final right = across.last.ceil().clamp(0, columns).toInt();
  final bottom = down.last.ceil().clamp(0, rows).toInt();
  return left >= right || top >= bottom ? null : (left, top, right, bottom);
}

/// The box all a fill reads of [frame] lies in ([FillReads.drawn]), in the
/// space its seed is in: the canvas, or [space], the artwork of a row posed
/// on it — null where the frame draws nothing.
DirtyRegion? fillDrawnOf(
  StackedFrame frame,
  EngineLetters letters, {
  GuideTransform? space,
}) {
  final pass = _FrameReading(frame._painter);
  final ink = treeInkOn(
    frame._painter.page.canvasSize.canvasRect,
    mapCompositeLeaves<_PaintRow, EngineRow>(
      pass._rootNodes,
      (row) => pass._engineRowOf(row, _noRangeHeld, letters),
    ),
  );
  if (ink.isEmpty) {
    return null;
  }
  if (space == null) {
    return DirtyRegion.wholePixelsOf(ink);
  }
  final back = canvasToArtwork(space);
  return back == null
      ? null
      // A posed read takes in a pixel of the canvas round each of its own
      // ([GpuFloodPicture.posed]).
      : DirtyRegion.wholePixelsOf(placedRectBounds(back, ink.inflate(2)));
}

/// A frame read for a fill is its cels as they are stored: no hand is on it,
/// so no row of it holds a range.
GpuMask _noRangeHeld(FloodFillRegion _) =>
    throw StateError('a frame a fill reads holds no range');

/// The picture a fill pressed on [frame] reads, over the pixels [box] of
/// the space its seed is in — the canvas, or [space], the artwork of a row
/// posed on it: [frame]'s rows as a screen lays them ([_planned]) — blends,
/// folders, effects and letters as they show (🗣️유저
/// gpu-canonical-store-Q1, 2026-11-06: 「화면과 똑같은 그림을 읽는다」), on
/// no paper where the frame's page paints none (🗣️I-163-Q6, 2026-11-05:
/// 「지금 합성에서 종이만 뺀다」) — kept on the GPU for every press that
/// floods it and freed by whoever asked. Its chains' puts are held in
/// [holds], if any, as a screen's are.
///
/// 🚨★★★THE PICTURE LIES IN THE SEED'S SPACE (I-36, 🗣️유저 2026-09-24:
/// 「이 과정에서 법 다른거 통일」 — one law for the fill on a posed row and
/// off one): the seed and the dab of a posed row are in its artwork, so
/// what shows is carried there whole — one read of the canvas's picture
/// through the pose, as a row posed on the canvas is read — and the
/// region a flood finds is the one its colour lands on. ↩️Each row was
/// carried into the seed's space by itself and summed there
/// (`LazyCanvasRasterRgb`, till 2026-11-12), which no folder's chain or
/// blend could follow.
///
/// 🗣️lens-blur-sends-every-band-in-one-submit-Q3 b (유저 2026-12-18):
/// 「켠 채 읽는다(화면과 같은 그림)」 — each step run apart in it, a plug-in's
/// and a lens blur's, as it shows: the press records it through them
/// (`fillReadsOf`, [FxPluginStages.recordedThrough]). ↩️Drawn as if
/// off, a press waiting for no round of them: the session's rule as the
/// fill came to the engine (2026-11-12, 6bd7706fb), never the user's.
///
/// Throws [FrameKernelsToCome], nothing read, where the frame has an effect
/// chain and the chains' kernels are not compiled yet.
GpuFloodPicture fillPictureOf(
  StackedFrame frame,
  GpuComposite composite,
  EngineLetters letters,
  DirtyRegion box, {
  GuideTransform? space,
  EngineChainHolds? holds,
}) {
  final extent = (
    box.left,
    box.top,
    box.rightExclusive,
    box.bottomExclusive,
  );
  return _planned(
    frame,
    composite,
    letters,
    maskOf: _noRangeHeld,
    holds: holds,
    reads: space == null ? box.rect : null,
    run: (pool, plan, world) => switch (space) {
      null => GpuFloodPicture(composite, pool, plan, extent),
      // Nothing shows past the world the frame holds — its page and every
      // row's content —, however far the pose lands the box.
      final space => GpuFloodPicture.posed(
        composite,
        pool,
        plan,
        extent,
        toCanvas: gpuRowInverse(space),
        within: _edgesOf(world),
      ),
    },
  );
}

/// [frame]'s rows planned by the one translator ([planCompositeTree]) on
/// the ledger's tiles and handed to [run] with the pool those are on and
/// the world the frame holds — its page and every row's content: [run]'s
/// answer. The range a fill holds on a row is marked under the mask
/// [maskOf] gives its cover, and each node's chain is held in [holds], if
/// any, as what the node shows ([_FrameReading._pictureOf]) on this paper
/// ([_holding]) — and what its plug-ins' steps make kept past it where
/// those are the pen's frame's ([EngineChainHolds.ofThePensFrame]). Those
/// are weighed — laid for [standing], if anything
/// ([EngineChainHolds.settleOnce]) — once [run]'s work is done: when
/// [doneOf] its answer ends, where the engine runs it with no one waiting
/// ([GpuScreen.compose]) — as it is answered, with none. [reads] is what
/// [run] reads of the canvas, where that is not of the world.
///
/// 🚨ONE PLANNING: what a screen keeps ([EngineStackScreen._laid]) and what
/// a fill reads ([fillPictureOf]) are the same rows by the same law
/// ([_FramePlan.anew]) — a frame drawn live laid again over what moved,
/// where that is all that did ([_FramePlan.again]).
///
/// Throws [FrameKernelsToCome], nothing run, where the frame has an effect
/// chain and the chains' kernels are not compiled yet.
T _planned<T>(
  StackedFrame frame,
  GpuComposite composite,
  EngineLetters letters, {
  required GpuMask Function(FloodFillRegion cover) maskOf,
  required EngineChainHolds? holds,
  required T Function(GpuPool pool, GpuPlan plan, Rect world) run,
  Future<void>? Function(T ran)? doneOf,
  Object? standing,
  Rect? reads,
}) {
  final rows = frame._painter;
  final pass = _FrameReading(rows);
  final on = (
    composite: composite,
    letters: letters,
    maskOf: maskOf,
    holds: holds,
    reads: reads,
  );
  final stages = FxPluginStages.recording;
  final ledger = EngineTileLedger.instance;
  return ledger.held((hold) {
    Future<void>? done;
    GpuPlan? again;
    try {
      again = stages == null ? rows.plan?.again(pass, on, hold) : null;
      if (again == null) {
        rows.keeps(_FramePlan.anew(pass, on, hold, stages));
      }
      final laid = rows.plan!;
      final plan = again ?? laid.plan;
      // Not run while its chains' kernels are still to be compiled: the
      // run would compile them here, the app stopped meanwhile.
      FrameKernelsToCome.throwIfNamedBy(plan, composite);
      final ran = run(ledger.pool, plan, laid.world);
      done = doneOf?.call(ran);
      return ran;
    } finally {
      again?.free();
      if (stages != null || !(rows.plan?.isWorthKeeping ?? false)) {
        rows.keeps(null);
      }
      holds?.settleOnce(done, standing: standing);
    }
  });
}

/// What of a frame laid a part at a time goes to the engine now
/// ([EngineStackScreen.composeByParts]).
enum NextPart {
  /// The next part, and it is asked again once that is through.
  one,

  /// All that is left, in one: someone waits for it.
  rest,

  /// None: it is given up, or gives way to another.
  none,
}

/// How much of a frame laid a part at a time goes to the engine at once
/// ([EngineStackScreen.composeByParts]): what it takes [a part] at most to
/// be through with, as the last ones took — one step of it, a chain or the
/// laying of them all, where they take longer.
///
/// 🔬A STEP EACH TIME COST THE QUICK GPU WHAT THE SLOW ONE NEEDS (main PC
/// under other work, 2026-12-29, a page of 1920×1080 under n blurred rows,
/// handed whole and a step at a time, 80 frames each): 12.5 → 16.0 ms a
/// frame at one row, 17.2 → 27.6 at two, 27.0 → 45.5 at six — some 3 ms a
/// part for its end to be heard and the next to be handed, the GPU still.
/// There a whole frame is through within a picture or two of the screen's.
/// 🔢The part is 브러시/렌더링's to pick (no rule of the user's): 16 ms,
/// one picture of a 60 Hz screen, which is what a pen that comes down may
/// wait for what was handed ahead of it.
final class PartsPace {
  PartsPace({required this.part});

  /// How long a part may take.
  final Duration part;

  /// What one step took of late, in microseconds — none before the first.
  double? _each;

  /// How many steps go at once now.
  int get atOnce => switch (_each) {
    null => 1,
    final each => math.max(1, part.inMicroseconds ~/ math.max(1, each)),
  };

  /// [steps] handed at once took [so] long.
  void took(int steps, Duration so) {
    final each = so.inMicroseconds / steps;
    _each = switch (_each) {
      null => each,
      final before => (before + each) / 2,
    };
  }
}

/// [frame] planned as [_planned] plans one laid whole — no row of it drawn
/// live, its plan kept by none —, its chains run a part at a time and then
/// [run], as [next] says ([EngineStackScreen.composeByParts]): over the
/// world, or [within] of it. Its tiles stay where the plan reads them, and
/// the plan, till it ends.
Future<bool> _plannedByParts(
  StackedFrame frame,
  GpuComposite composite,
  EngineLetters letters, {
  required GpuMask Function(FloodFillRegion cover) maskOf,
  required EngineChainHolds? holds,
  required Object? standing,
  required Rect? within,
  required NextPart Function() next,
  required PartsPace pace,
  required Future<void> Function(GpuPool pool, GpuPlan plan, Rect world) run,
}) {
  final stages = FxPluginStages.recording;
  final ledger = EngineTileLedger.instance;
  return ledger.heldTill((hold) async {
    final through = Completer<void>();
    _FramePlan? planned;
    try {
      try {
        planned = _FramePlan.anew(
          _FrameReading(frame._painter),
          (
            composite: composite,
            letters: letters,
            maskOf: maskOf,
            holds: holds,
            reads: null,
          ),
          hold,
          stages,
        );
      } finally {
        // In the turn that named them: another plan names its own in the
        // next ([EngineChainHolds.settleOnce]).
        holds?.settleOnce(through.future, standing: standing);
      }
      final _FramePlan(:plan, :world, :chainsToRun) = planned;
      FrameKernelsToCome.throwIfNamedBy(plan, composite);
      final pool = ledger.pool;
      final extent = _edgesOf(within ?? world);
      final watch = Stopwatch()..start();
      var left = chainsToRun;
      var part = next();
      // The laying of them all is a step of the last part.
      while (part == NextPart.one && pace.atOnce <= left) {
        final steps = pace.atOnce;
        watch.reset();
        await Future.wait([
          for (var step = 0; step < steps; step += 1)
            composite.runAChain(pool, plan, extent),
        ]);
        pace.took(steps, watch.elapsed);
        left -= steps;
        part = next();
      }
      if (part == NextPart.none) {
        return false;
      }
      watch.reset();
      await (stages != null && stages.aRoundComesAfter
          // On no screen, as [EngineStackScreen._laid] has it.
          ? composite.runChains(pool, plan, _edgesOf(world))
          : run(pool, plan, world));
      pace.took(left + 1, watch.elapsed);
      return true;
    } finally {
      planned?.plan.free();
      through.complete();
    }
  });
}

/// The holding of the chains [pass] plans on [engine] ([ChainHolding]): a
/// node's, on [paper], under what the node it came from shows ([origins])
/// — none for one that shows a row drawn live
/// ([_FrameReading._pictureOf]).
///
/// Five, the engine among them, and not bundled to fit: [holds] are the
/// app's and outlive an engine, keeping a hold for the engine they are
/// asked of ([EngineChainHolds.under]), and [engine] is the composite's
/// this frame is planned on — a hold is its engine's for its life, so
/// the two are named apart where a frame is planned and nowhere held
/// together (🗣️관제 2026-11-14 08:14: the reason stands here, the wide
/// signatures' ceiling where it stood).
ChainHolding? _holding(
  EngineChainHolds? holds,
  GpuEngine engine,
  _FrameReading pass,
  Map<CompositeNode<EngineRow>, CompositeNode<_PaintRow>> origins,
  Rect paper,
) {
  if (holds == null) {
    return null;
  }
  return (
    // What it shows, on the paper.
    shownBy: (node) => switch (origins[node]) {
      final origin? => switch (pass._pictureOf(origin)) {
        final picture? => (picture: picture, paper: paper),
        null => null,
      },
      null => null,
    },
    under: (shown) => holds.under(engine, shown),
    keeps: holds.keeps,
  );
}

extension on _FrameReading {
  /// [row] as the engine lays it: the paper a solid over the page, a
  /// surface row its slot ([_slotOf]) — its tiles as its painter shows
  /// them, a live stroke's in their place ([BitmapSurfacePainter
  /// .shownSurface]), kept under its cel's lineage, what a hand holds over
  /// them ([_heldOver]) and the range a fill holds
  /// on it, marked under the mask [maskOf] gives its cover ([_markOn]); a
  /// name tag its plate in [letters], laid as a row's picture is.
  EngineRow _engineRowOf(
    _PaintRow row,
    GpuMask Function(FloodFillRegion cover) maskOf,
    EngineLetters letters,
  ) => switch (row) {
    _PaintPaper() => EngineSolid(
      argb: _painter.page.paperBackground.paintedArgb,
      rect: DirtyRegion.fromLTBR(
        left: _painter.page.canvasSize.canvasRect.left.floor(),
        top: _painter.page.canvasSize.canvasRect.top.floor(),
        rightExclusive: _painter.page.canvasSize.canvasRect.right.ceil(),
        bottomExclusive: _painter.page.canvasSize.canvasRect.bottom.ceil(),
      ),
    ),
    _PaintCelSurface(:final lineage) => _engineTilesOf(
      row,
      maskOf,
      lineage: lineage,
    ),
    final _SurfaceRow row => _engineTilesOf(row, maskOf),
    // Normal, whatever the row's blend (🗣️F-387-Q5); its opacity and chain
    // its folder's ([nameTagRows]).
    _PaintNameTag(:final tag) => switch (letters.seNameTagPlate(
      tag,
      _painter.page.canvasSize,
    )) {
      final plate => EngineTiles(
        lineage: plate,
        surface: plate,
        placement: tag.placement,
      ),
    },
  };

  EngineTiles _engineTilesOf(
    _SurfaceRow row,
    GpuMask Function(FloodFillRegion cover) maskOf, {
    Object? lineage,
  }) {
    final slot = _slotOf(row);
    final painter = slot.painter;
    return EngineTiles(
      lineage: lineage ?? painter.lineage ?? BrushFrameKey.noCel,
      surface: painter.shownSurface,
      placement: row.placement,
      opacity: row.opacity,
      blendMode: row.blendMode,
      effects: row.effects,
      keyedBy: _keptOf(row),
      tint: _tintOf(row),
      held: _heldOver(slot),
      mark: _markOn(slot, maskOf),
    );
  }

  /// [row]'s tint as its page shows it: the finishing panel's one colour
  /// on a row it looks at (🗣️I-213, [ShiageLook]), else the row's own — an
  /// onion ghost's, which keeps its peg's colour under the look too.
  int? _tintOf(_SurfaceRow row) => switch (_painter.page.look) {
    final look? when _looksAt(look, row) => look.oneColour ?? row.tint,
    _ => row.tint,
  };

  /// The key run [row] is shown through: the colours the finishing panel
  /// picked alone on a row it looks at (🗣️I-213 ⑦, [ShiageLook.kept]).
  List<KeyRgbaTables> _keptOf(_SurfaceRow row) =>
      switch (_painter.page.look) {
        final look? when _looksAt(look, row) => look.kept,
        _ => const [],
      };

  /// Whether [look] looks at [row] — an onion ghost no look's, a row of
  /// the frame where the eyedropper's law names its layer.
  static bool _looksAt(ShiageLook look, _SurfaceRow row) => switch (row) {
    _PaintCelSurface(ghost: true) => false,
    // The row the pen is on is the row stood on.
    _PaintActiveSurface() => look.looks(look.activeLayerId),
    _PaintCelSurface(:final frameKey) => look.looks(frameKey?.layerId),
    _PaintLiftedSurface(:final frameKey) => look.looks(frameKey.layerId),
  };

  /// What the page's look marks over the frame (🗣️I-213 ④⑥, [PixelMark]):
  /// each row it looks at, its pixels as it lays them keyed to what a check
  /// looks for, where the row lies, in the check's colour — on top of every
  /// row, as a check is read.
  ///
  /// Each told by [told], as every row is ([_FramePlan.anew]).
  List<CompositeNode<EngineRow>> _marks(
    EngineRow Function(
      _PaintRow row,
      EngineRow Function(_FrameReading pass) as,
    )
    told,
  ) {
    final look = _painter.page.look;
    final marks = look?.marks ?? const <PixelMark>[];
    if (look == null || marks.isEmpty) {
      return const [];
    }
    return [
      for (final node in preorderNodes(_painter.nodes))
        if (node case CompositeLeaf(
          payload: final _SurfaceRow row,
        ) when _looksAt(look, row))
          for (final mark in marks)
            CompositeLeaf(told(row, (pass) => pass._markOf(row, mark))),
    ];
  }

  /// [row]'s pixels keyed by [mark], laid where it lies, in its colour.
  EngineTiles _markOf(_SurfaceRow row, PixelMark mark) {
    final painter = _slotOf(row).painter;
    return EngineTiles(
      lineage: switch (row) {
        _PaintCelSurface(:final lineage?) => lineage,
        _ => painter.lineage ?? BrushFrameKey.noCel,
      },
      surface: painter.shownSurface,
      placement: row.placement,
      keyedBy: mark.keys,
      tint: mark.argb,
    );
  }

  /// The range a fill holds on [slot]'s row, marked over the row
  /// ([FillRangeMark]) — none where it holds none.
  EngineMark? _markOn(
    _SurfaceSlot slot,
    GpuMask Function(FloodFillRegion cover) maskOf,
  ) => switch (slot.painter.overlayModel?.fillRange) {
    null => null,
    final range => EngineMark(
      mask: maskOf(range.cover),
      past: range.cover.reach,
      bounds: range.bounds,
      shift: range.shift,
    ),
  };

  /// What a hand holds over [slot]'s row: each float its painter draws over
  /// it ([BitmapSurfacePainter.floatsOver]), by the tiles it holds, in the
  /// row's own pixels — under the row's own opacity and effects, as what it
  /// lands as (유저 확정 A: 「프리뷰는 원래 그런거」: a half-opacity row
  /// previews a transform at half opacity).
  List<EngineHeld> _heldOver(_SurfaceSlot slot) => [
    for (final (:preview, :canvasToRow) in slot.painter.floatsOver(slot.shown))
      for (final held in preview.heldTiles) _engineHeldOf(held, canvasToRow),
  ];
}

/// [held] as the engine lays it over its row, which [canvasToRow] takes the
/// space of its preview into — none where the two are one.
EngineHeld _engineHeldOf(HeldTiles held, Matrix4? canvasToRow) => EngineHeld(
  // A float's tiles are no cel's: kept by the tile, as long as it lives.
  lineage: BrushFrameKey.noCel,
  tiles: held.tiles,
  toHeld: rowToHeld(held, canvasToRow),
  laying: held.laying,
);
