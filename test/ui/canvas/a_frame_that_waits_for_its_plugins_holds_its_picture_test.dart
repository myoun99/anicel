import 'dart:async';
import 'dart:typed_data';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_plugin_run.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart';
import 'package:anicel/src/native/engine_chain_holds.dart';
import 'package:anicel/src/native/engine_frame_tools.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/brush_frame_display_cache_service.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart'
    show PromotedStrokeTile;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/media/viewer_page_loading.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/frame_wait_mark.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart'
    show FramePictureKey;
import 'package:anicel/src/ui/widgets/still_raster.dart' show TickSceneLayer;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart'
    show GpuComposite, GpuRefused, debugKernelsCompiledHere;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/a_shown_surface.dart';
import '../../helpers/an_effect_sampled.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/settle_async.dart';

/// 🗣️I-132-Q34 a (유저 2026-10-30): 「머문다 — … 결과가 올 때까지 그
/// 프레임의 직전 완성 그림에 머문다」 — a canvas standing on a frame that
/// holds a plugin's step past a cel's own pixels never draws it as it
/// stands, where the step would be drawn as if off: what it shows is the
/// frame's picture, made waiting for the plugin, and a stroke's steps go
/// into it one patch at a time — a stroke shown late by the plugin's time.
/// Beside each, the same frame with no plugin, as it always was.
///
/// A frame whose effect chain's kernels are still to be compiled waits as
/// well (🗣️관제 2026-11-10 18:14, gpu-canonical-store ⑦: 「선 = UI 스레드가
/// 직접 하는 커널 컴파일 0개(시작 · S5 열기)」): the thread its frames are
/// built on compiles none of them — the screen stays on the picture it
/// showed while they are compiled off it, and shows the frame once they
/// are.
///
/// While a frame waits for the engine so — its tools still to be opened,
/// kernels still to be compiled — its place is marked (🗣️유저 2026-11-10,
/// gpu-canonical-store-Q12: 「캔버스 자리에 준비 중 표시를 둔다」); while it
/// waits for a plugin it is not.
void main() {
  const tileSize = defaultCelTileSize;
  // ⚠️Wide enough that a folder drawn whole with a plugin's reach on it
  // is held: none is past a page ([HeldSubtreeRasters]).
  const canvasSize = CanvasSize(width: 8 * tileSize, height: 8 * tileSize);
  const viewSize = Size(3.0 * tileSize, 2.5 * tileSize);
  const under = Color(0xFF203040);
  const stroke = [0x40, 0x00, 0x00, 0xFF];
  const ink = [0x00, 0x40, 0x00, 0xFF];
  const other = [0x00, 0x00, 0x40, 0xFF];
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('inked'),
    pictureId: PictureId.first(FrameId('f')),
  );
  const over = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('over'),
    pictureId: PictureId.first(FrameId('o')),
  );
  final cut = Cut(
    id: key.cutId,
    name: 'Cut',
    duration: 1,
    canvasSize: canvasSize,
    layers: [
      Layer(
        id: key.layerId,
        name: 'Inked',
        frames: [Frame(id: key.pictureId.cel, duration: 1)],
        timeline: {0: TimelineExposure.drawing(key.pictureId.cel, length: 1)},
      ),
      Layer(
        id: over.layerId,
        name: 'Over',
        frames: [Frame(id: over.pictureId.cel, duration: 1)],
        timeline: {0: TimelineExposure.drawing(over.pictureId.cel, length: 1)},
      ),
    ],
  );
  ResolvedLayerEffect aPlugin(ShiftingFxPlugin runner) => ResolvedLayerEffect(
    kind: EffectKind.plugin,
    plugin: shiftingFxPluginDescription,
    values: const [],
    run: fxPluginRunOf(runner),
  );
  const live = CompositeLeaf<CanvasStackRow>(
    CanvasActiveLayerRow(opacity: 1, frameKey: key),
  );

  /// The row a pen is on, in a folder whose chain is [effects].
  List<CompositeNode<CanvasStackRow>> inAFolder(
    List<ResolvedLayerEffect> effects,
  ) => [
    CompositeGroup<CanvasStackRow>(
      children: const [live],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
      effects: effects,
    ),
  ];

  /// The cel of the row a pen is on in [nodes], a row of its own there.
  BrushFrameKey theCelPenIsOn(List<CompositeNode<CanvasStackRow>> nodes) {
    for (final node in nodes) {
      if (node case CompositeLeaf(
        payload: CanvasActiveLayerRow(:final frameKey?),
      )) {
        return frameKey;
      }
    }
    return key;
  }

  /// The row a pen is on, under a folder whose chain is [effects] holding
  /// another row, [over].
  List<CompositeNode<CanvasStackRow>> overThePen(
    List<ResolvedLayerEffect> effects,
  ) => [
    live,
    CompositeGroup<CanvasStackRow>(
      children: const [
        CompositeLeaf(CanvasLayerImageRequest(frameKey: over, opacity: 1)),
      ],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
      effects: effects,
    ),
  ];

  group('a frame waits for its plugins', () {
    final runs = aPlugin(ShiftingFxPlugin(by: 1));
    final runsNot = ResolvedLayerEffect(
      kind: EffectKind.plugin,
      plugin: shiftingFxPluginDescription,
      values: const [],
    );
    // ↩️Not at a cel's head, while a plugin there ran on the CPU over the
    // cel's own pixels as the cel was read — until it was a step of the
    // chain (float-warp-resamples-in-the-c-engine (2), 2026-11-11).
    test('where a folder\'s or an adjustment\'s chain, or a row\'s anywhere '
        'in it, runs one — not where nothing runs it', () {
      expect(waitsForItsSteps(inAFolder([runs])), isTrue);
      expect(
        waitsForItsSteps([
          CompositeAdjustment<CanvasStackRow>(
            children: const [live],
            effects: [runs],
            mix: 1,
          ),
        ]),
        isTrue,
      );
      final blur = ResolvedLayerEffect(kind: EffectKind.blur, values: [3]);
      for (final row in <CanvasStackRow>[
        for (final effects in [
          [blur, runs],
          [runs],
        ]) ...[
          CanvasActiveLayerRow(opacity: 1, frameKey: key, effects: effects),
          CanvasLayerImageRequest(frameKey: key, opacity: 1, effects: effects),
        ],
      ]) {
        expect(
          waitsForItsSteps([CompositeLeaf(row)]),
          isTrue,
          reason: '$row',
        );
      }

      expect(waitsForItsSteps(inAFolder([runsNot])), isFalse);
      expect(waitsForItsSteps(inAFolder([blur])), isFalse);
      expect(
        waitsForItsSteps([
          CompositeLeaf(
            CanvasLayerImageRequest(
              frameKey: key,
              opacity: 1,
              effects: [runsNot],
            ),
          ),
        ]),
        isFalse,
      );
    });

    // 🗣️lens-blur-sends-every-band-in-one-submit-Q1 a (유저 2026-12-18):
    // 「렌즈도 플러그인처럼 따로 돈다(항상)」 — its frame waits as a plugin's.
    test('where a chain runs a camera lens blur, as one runs a plugin', () {
      final lens = fx(EffectKind.cameraLensBlur, {'blurRadius': 5});
      expect(waitsForItsSteps(inAFolder([lens])), isTrue);
      expect(
        waitsForItsSteps([
          CompositeLeaf(
            CanvasLayerImageRequest(frameKey: key, opacity: 1, effects: [lens]),
          ),
        ]),
        isTrue,
      );
    });
  });

  /// A tile of [colour] wherever [inside] holds, clear elsewhere.
  BitmapTile tileOf(
    TileCoord coord,
    List<int> colour,
    bool Function(Offset at) inside,
  ) {
    final pixels = Uint8List(tileSize * tileSize * 4);
    for (var y = 0; y < tileSize; y += 1) {
      for (var x = 0; x < tileSize; x += 1) {
        final at = Offset(
          coord.x * tileSize + x + 0.5,
          coord.y * tileSize + y + 0.5,
        );
        if (inside(at)) {
          pixels.setRange(
            (y * tileSize + x) * 4,
            (y * tileSize + x) * 4 + 4,
            colour,
          );
        }
      }
    }
    return BitmapTile(size: tileSize, pixels: pixels);
  }

  /// A canvas standing on [nodes]' frame — its one row inked from a quarter
  /// of a tile to half of one, across and down, or its cel blank where
  /// [penOnABlankCel] — over [store]; what [screen] shows, the overlay its
  /// pen's steps are shown by, and a hand of the pen's row anew — on the
  /// nodes it is handed, over another store's pictures where it is handed
  /// one, at the frame it is handed where it is: the frame's nodes moved,
  /// where it is handed none (a view tells the two apart, `FramePictureView`
  /// letting go of the picture its frame left) —, on paper or on none, where
  /// it is told. Where [parked], the frame
  /// is shown as the track stack shows a cut it parks on instead: whole,
  /// made where it is missed, nothing of it drawn live. Where [justOpened],
  /// the frame is a file's first, nothing of it on screen yet (Q7);
  /// elsewhere a view put one of the file's frames on screen before. Where
  /// [readAnew], the pen's row is handed next with tiles of its cel read
  /// again, as they were.
  Future<
    ({
      EngineFramePictureStore<FramePictureKey> store,
      FramePictureKey picture,
      ActiveStrokeOverlayModel overlay,
      Future<void> Function([
        List<CompositeNode<CanvasStackRow>>? nodes,
        EngineFramePictureStore<FramePictureKey>? laidBy,
        int? frame,
        bool? onPaper,
      ])
      handAnew,
    })
  >
  standOn(
    WidgetTester tester,
    GlobalKey screen,
    List<CompositeNode<CanvasStackRow>> nodes, {
    EngineFramePictureStore<FramePictureKey>? laidBy,
    bool penOnABlankCel = false,
    bool parked = false,
    bool justOpened = false,
    bool readAnew = false,
    CanvasStand Function()? stood,
    ValueNotifier<bool>? inHand,
  }) async {
    final cels = BrushFrameStore();
    keepInAFile(cels, {
      if (!penOnABlankCel)
        key: BitmapSurface(
          canvasSize: canvasSize,
          tileSize: tileSize,
          tiles: {
            TileCoord(x: 0, y: 0): tileOf(
              TileCoord(x: 0, y: 0),
              ink,
              (at) => const Rect.fromLTRB(
                tileSize / 4,
                tileSize / 4,
                tileSize / 2,
                tileSize / 2,
              ).contains(at),
            ),
          },
        ),
      over: BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
        tiles: {
          TileCoord(x: 0, y: 1): tileOf(
            TileCoord(x: 0, y: 1),
            other,
            (at) => const Rect.fromLTRB(
              tileSize / 4,
              tileSize * 5 / 4,
              tileSize / 2,
              tileSize * 3 / 2,
            ).contains(at),
          ),
        },
      ),
    });
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    var standing = nodes;
    BitmapSurface thePensCel() => BrushFrameDisplayCacheService(
      frameStore: cels,
      canvasSize: canvasSize,
    ).prepareFramePreview(theCelPenIsOn(standing)).previewSurface;
    // Pre-blended on its cel, as every stroke of the app's is: a step's
    // tile is the row's own where it lands, on the engine's screen too.
    final overlay = ActiveStrokeOverlayModel(tileSize: tileSize)
      ..preBlendBase = thePensCel();
    addTearDown(overlay.dispose);
    BitmapSurface readBefore() {
      final cel = thePensCel();
      return BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
        tiles: {
          for (final MapEntry(key: coord, value: tile) in cel.tiles.entries)
            coord: BitmapTile(
              size: tileSize,
              pixels: tile.readPixels((_, straight) => Uint8List.fromList(straight)),
            ),
        },
      );
    }

    BitmapSurfacePainter aPainter({bool before = false}) => BitmapSurfacePainter(
      surface: before ? readBefore() : thePensCel(),
      overlayModel: overlay,
      showTransparentBackground: false,
      lineage: key.cel,
    );
    final store = laidBy ?? aStoreOfPictures();
    addTearDown(store.dispose);
    // Asked each time a screen asks for its picture. ⚠️One that asks again for
    // what was given up on asks for ever, in the turn the app is in: no clock
    // ends that, and the test would never say so.
    var asked = 0;
    bool handIsOnIt() {
      if ((asked += 1) > 40) {
        throw StateError('a screen asks for its picture for ever');
      }
      return inHand?.value ?? false;
    }

    StackRun runBy(EngineFramePictureStore<FramePictureKey> store) {
      final run = runOver(
        images,
        store,
        canvasSize: canvasSize,
        stackOf: (_) => standing,
        framesInFlight: handIsOnIt,
      );
      // A file on screen already, unless [justOpened]: one just opened
      // stands bare till its first frame's picture comes (the-standing-
      // canvas-composes-a-frame-twice-before-its-picture-Q7).
      if (!justOpened) {
        run.pictures.putOnScreen();
      }
      return run;
    }

    var run = runBy(store);
    inHand?.addListener(() => run.pictures.giveUpWhatNobodyWaitsFor());
    var paper = false;
    DemandedPicture atFrame(int frame) => (
      cut: cut,
      frameIndex: frame,
      paintPaper: paper,
      ghosts: FrameGhosts.none,
    );
    var shown = atFrame(0);
    // The pasteboard left of the page in view.
    final viewport = CanvasViewport(panX: tileSize / 2, panY: tileSize / 4);
    Future<void> standWith(BitmapSurfacePainter painter) => tester.pumpWidget(
      onAScreen(
        screen,
        size: viewSize,
        under: under,
        view: parked
            ? FramePictureView(
                run: run,
                picture: shown,
                nodes: standing,
                viewport: viewport,
                landing: PictureLanding.fitted,
                laysWhatItMisses: true,
              )
            : standingOn(
                run,
                picture: shown,
                nodes: standing,
                viewport: viewport,
                live: (
                  activeSurfacePainter: painter,
                  floatOverlay: null,
                  liftedRows: const {},
                ),
                stood: stood?.call(),
              ),
      ),
    );
    await standWith(aPainter(before: readAnew));
    return (
      store: store,
      picture: run.pictures.keyOfStack(nodes, shown),
      overlay: overlay,
      handAnew: ([nodes, laidBy, frame, onPaper]) {
        paper = onPaper ?? paper;
        standing = nodes ?? standing;
        if (laidBy != null) {
          run = runBy(laidBy);
        }
        if (frame != null || onPaper != null) {
          shown = atFrame(frame ?? shown.frameIndex);
        }
        return standWith(aPainter());
      },
    );
  }

  /// The row a pen is on wearing [effect].
  List<CompositeNode<CanvasStackRow>> wears(ResolvedLayerEffect effect) => [
    CompositeLeaf(
      CanvasActiveLayerRow(opacity: 1, frameKey: key, effects: [effect]),
    ),
  ];

  /// A step of the pen over the tile at [coord].
  Future<void> aStep(
    WidgetTester tester,
    ActiveStrokeOverlayModel overlay,
    TileCoord coord,
  ) async {
    overlay.showResultTiles([
      PromotedStrokeTile(coord, tileOf(coord, stroke, (_) => true), 1),
    ]);
    await tester.pump();
  }

  bool onlyTheScreen(Shot shot) {
    for (var at = 0; at < shot.rgba.length; at += 4) {
      if (Color.fromARGB(
            shot.rgba[at + 3],
            shot.rgba[at],
            shot.rgba[at + 1],
            shot.rgba[at + 2],
          ) !=
          under) {
        return false;
      }
    }
    return true;
  }

  /// The mark a place stands while a frame shown in it waits for the engine
  /// ([FrameWaitMark]) — stood for the test that asks, as the app stands it
  /// (`flutter_test_config.dart` says why the corpus does not).
  final theMark = find.byType(ViewerPageLoading);
  void theMarkStands() {
    FrameWaitMark.debugStands = true;
    addTearDown(() => FrameWaitMark.debugStands = false);
  }

  /// The frames a place's word is heard after, and its mark built or taken
  /// down in — and the one the mark's last turn had asked for.
  Future<void> theMarkFollows(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  for (final (name, waits) in [
    ('waits for a plugin', true),
    ('runs none', false),
  ]) {
    List<CompositeNode<CanvasStackRow>> nodesOf() =>
        inAFolder(waits ? [aPlugin(ShiftingFxPlugin(by: 2))] : const []);

    testWidgets('a frame that $name, its picture not there yet: '
        '${waits ? 'nothing drawn as it stands' : 'drawn as it stands'}, '
        'and its place not marked', (tester) async {
      theMarkStands();
      final screen = GlobalKey();
      final nodes = nodesOf();
      expect(waitsForItsSteps(nodes), waits, reason: '⛔premise');
      final store = StoreLayingNothing();
      await itsToolsOpen(tester, store);
      await standOn(tester, screen, nodes, laidBy: store);
      await tester.pump();

      expect(onlyTheScreen(await shotOf(tester, screen)), waits);
      // 🗣️관제 2026-11-10 23:05: the mark is of the engine's getting ready,
      // and a plugin's result is not that.
      await theMarkFollows(tester);
      expect(theMark, findsNothing);
    });
  }

  /// A canvas standing on a frame that waits for a plugin — or for
  /// [effect]'s step, where it is handed one —, its picture made, over
  /// [store]; and the screen it is on.
  Future<
    ({
      GlobalKey screen,
      ActiveStrokeOverlayModel overlay,
      Future<void> Function([List<CompositeNode<CanvasStackRow>>? nodes])
      handAnew,
    })
  >
  standingMade(
    WidgetTester tester,
    _WritesWhenLet store, [
    ResolvedLayerEffect? effect,
  ]) async {
    final screen = GlobalKey();
    final (picture: picture, :overlay, :handAnew, store: _) = await standOn(
      tester,
      screen,
      inAFolder([effect ?? aPlugin(ShiftingFxPlugin(by: 2))]),
      laidBy: store,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    await lendBothClocks(tester, rounds: 2);
    return (screen: screen, overlay: overlay, handAnew: handAnew);
  }

  testWidgets('a frame that waits for a plugin: one write at a time, the '
      'steps meanwhile going in together, in the next', (tester) async {
    final store = _WritesWhenLet();
    addTearDown(store.dispose);
    final (:overlay, handAnew: _, screen: _) = await standingMade(
      tester,
      store,
    );

    await aStep(tester, overlay, TileCoord(x: 0, y: 0));
    expect(store.asked, hasLength(1), reason: 'the first is on its way');
    await aStep(tester, overlay, TileCoord(x: 1, y: 1));
    await aStep(tester, overlay, TileCoord(x: 2, y: 2));
    expect(store.asked, hasLength(1), reason: 'the others wait behind it');

    store.letOneGo();
    expect(
      await settleAsync(tester, () => store.asked.length == 2),
      isTrue,
      reason: 'the next goes once the first is in',
    );
    final next = store.asked.last.rect;
    expect(
      next.contains(const Offset(tileSize * 1.5, tileSize * 1.5)) &&
          next.contains(const Offset(tileSize * 2.5, tileSize * 2.5)),
      isTrue,
      reason: 'the steps that waited, in one',
    );
    store.letAllGo();
    await lendBothClocks(tester, rounds: 2);
    await tester.pumpWidget(const SizedBox());
  });

  // 🚨A WRITE THAT HAS RUN GOES IN THOUGH THE FRAME MOVED ON MEANWHILE
  // (관제 12-19 03:2x, I-132-Q34 a's 「직전 완성 그림」), a plug-in's step and a
  // lens's alike — ↩️it went in nowhere, and a hand that drew again before
  // a lens blur had run saw none of its strokes till it stopped (🔬Galaxy
  // Tab, 12-19). No older one goes in over a newer.
  for (final (what, step, another) in [
    (
      'a plugin',
      () => aPlugin(ShiftingFxPlugin(by: 2)),
      () => aPlugin(ShiftingFxPlugin(by: 3)),
    ),
    (
      'a camera lens blur',
      () => fx(EffectKind.cameraLensBlur, {'blurRadius': 5}),
      () => fx(EffectKind.cameraLensBlur, {'blurRadius': 6}),
    ),
  ]) {
    testWidgets('a frame that waits for $what: a write the pen moved on '
        'from while it ran goes in, shown as the canvas\'s own till the '
        'next, which takes all that moved since', (tester) async {
      final store = _WritesWhenLet();
      addTearDown(store.dispose);
      final (:screen, :overlay, :handAnew) = await standingMade(
        tester,
        store,
        step(),
      );

      await aStep(tester, overlay, TileCoord(x: 0, y: 0));
      expect(store.asked, hasLength(1), reason: '⛔premise: on its way');
      // The pen's row handed anew and stepped on again before it goes in:
      // the frame it was asked for stands no more.
      await handAnew();
      await aStep(tester, overlay, TileCoord(x: 2, y: 2));
      final before = await shotOf(tester, screen);

      store.letOneGo();
      expect(
        await settleAsync(tester, () => store.went.isNotEmpty),
        isTrue,
        reason: 'LIVENESS: answered',
      );
      expect(store.went, [true], reason: 'newer than the picture shown');
      expect(
        store.lastTo!.standingFor,
        isNotNull,
        reason: 'the canvas\'s own: the frame\'s key answers with the '
            'frame alone',
      );
      await lendBothClocks(tester, rounds: 2);
      expect(
        differences(before, await shotOf(tester, screen)),
        isNotEmpty,
        reason: 'shown before the next has run',
      );
      expect(
        await settleAsync(tester, () => store.asked.length == 2),
        isTrue,
        reason: 'the next goes once it is in',
      );
      expect(
        store.asked.last.rect.contains(
          const Offset(tileSize * 2.5, tileSize * 2.5),
        ),
        isTrue,
        reason: 'what moved meanwhile',
      );
      store.letAllGo();
      await lendBothClocks(tester, rounds: 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a frame that waits for $what: a write whose stroke was '
        'taken back while it ran goes in as the canvas\'s own, the frame\'s '
        'key answering with the frame once the next is in', (tester) async {
      final store = _WritesWhenLet();
      addTearDown(store.dispose);
      final (:overlay, handAnew: _, screen: _) = await standingMade(
        tester,
        store,
        step(),
      );

      await aStep(tester, overlay, TileCoord(x: 0, y: 0));
      expect(store.asked, hasLength(1), reason: '⛔premise: on its way');
      // The live rows show nothing no cel stores now: what the write went
      // through is no picture of the frame.
      overlay.reset();
      await tester.pump();

      store.letOneGo();
      expect(
        await settleAsync(tester, () => store.went.isNotEmpty),
        isTrue,
        reason: 'LIVENESS: answered',
      );
      expect(store.went, [true]);
      expect(store.lastTo!.standingFor, isNotNull, reason: 'the canvas\'s own');
      expect(
        await settleAsync(tester, () => store.asked.length == 2),
        isTrue,
        reason: 'the stroke taken back goes in the next',
      );
      store.letOneGo();
      expect(
        await settleAsync(tester, () => store.went.length == 2),
        isTrue,
        reason: 'LIVENESS: answered',
      );
      expect(store.went.last, isTrue);
      expect(
        store.lastTo!.standingFor,
        isNull,
        reason: 'nothing moved since it was asked: the frame\'s',
      );
      store.letAllGo();
      await lendBothClocks(tester, rounds: 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a frame that waits for $what: a write whose canvas took a '
        'newer picture meanwhile goes in nowhere', (tester) async {
      final store = _WritesWhenLet();
      addTearDown(store.dispose);
      final (:screen, :overlay, :handAnew) = await standingMade(
        tester,
        store,
        step(),
      );

      await aStep(tester, overlay, TileCoord(x: 0, y: 0));
      expect(store.asked, hasLength(1), reason: '⛔premise: on its way');
      final before = await shotOf(tester, screen);
      // Taken back: with ink in hand no picture takes the place of the one it
      // is in.
      overlay.reset();
      await handAnew(inAFolder([another()]));
      expect(
        await settleAsync(
          tester,
          () async =>
              differences(before, await shotOf(tester, screen)).isNotEmpty,
        ),
        isTrue,
        reason: '⛔premise: the frame\'s newer picture taken',
      );
      final newer = await shotOf(tester, screen);

      store.letOneGo();
      expect(
        await settleAsync(tester, () => store.went.isNotEmpty),
        isTrue,
        reason: 'LIVENESS: answered',
      );
      expect(store.went.first, isFalse);
      await lendBothClocks(tester, rounds: 2);
      expect(differences(newer, await shotOf(tester, screen)), isEmpty);
      store.letAllGo();
      await lendBothClocks(tester, rounds: 2);
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 🚨A ROW THE PEN IS NOT ON IS THE SAME PICTURE AT EVERY STEP (float-warp-
  // resamples-in-the-c-engine (2) ⓒ, 관제 2026-11-11): the frame is recorded
  // again at each write the pen's steps make, and a plug-in's step met in it
  // was run again each time — past a blur, 4 steps, 4 runs more (🔬11-11).
  final aBlur = ResolvedLayerEffect(
    kind: EffectKind.blur,
    values: const [2, 0],
  );

  /// The pen's row, and over it the other's, whose chain is [effects] —
  /// reading the pen's row where it [readsThePensRow] (a lens's blur map).
  List<CompositeNode<CanvasStackRow>> beside(
    List<ResolvedLayerEffect> effects, {
    bool readsThePensRow = false,
  }) {
    final row = CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(frameKey: over, opacity: 1, effects: effects),
    );
    return [
      live,
      if (readsThePensRow)
        CompositeReadsRows(
          node: row,
          rows: {
            key.layerId: [live],
          },
        )
      else
        row,
    ];
  }

  /// A canvas standing on [beside]'s frame for [effects], its picture
  /// made, over a store that lets every write go.
  Future<
    ({
      _WritesWhenLet store,
      ActiveStrokeOverlayModel overlay,
      Future<void> Function([
        List<CompositeNode<CanvasStackRow>>? nodes,
        int? frame,
      ])
      handAnew,
    })
  >
  standingBeside(
    WidgetTester tester,
    List<ResolvedLayerEffect> effects, {
    bool readsThePensRow = false,
  }) async {
    final store = _WritesWhenLet()..letAllGo();
    addTearDown(store.dispose);
    final (:picture, :overlay, :handAnew, store: _) = await standOn(
      tester,
      GlobalKey(),
      beside(effects, readsThePensRow: readsThePensRow),
      laidBy: store,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    await lendBothClocks(tester, rounds: 2);
    return (
      store: store,
      overlay: overlay,
      handAnew: ([nodes, frame]) => handAnew(nodes, null, frame),
    );
  }

  /// The pen's steps over a few tiles — [tiles] where a test names them —
  /// each let land.
  Future<void> stepsOf(
    WidgetTester tester,
    ActiveStrokeOverlayModel overlay, {
    List<(int, int)> tiles = const [(0, 0), (1, 1), (2, 2), (1, 0)],
  }) async {
    for (final (x, y) in tiles) {
      await aStep(tester, overlay, TileCoord(x: x, y: y));
      await lendBothClocks(tester, rounds: 4);
    }
  }

  // ↩️A plugin at the head of a cel's chain was the CPU's, run where the
  // cel was shown and kept nowhere, until it was a step of the chain
  // (float-warp-resamples-in-the-c-engine (2) C, 2026-11-11).
  for (final (where, count, blurred) in [
    ('a plugin at the head of its chain', 1, false),
    ('a plugin past a blur', 1, true),
    ('a plugin over what another made, past a blur,', 2, true),
  ]) {
    testWidgets('$where on a row the pen is not on runs once, however many '
        'steps the pen makes elsewhere', (tester) async {
      final runners = [
        for (var at = 0; at < count; at += 1) ShiftingFxPlugin(by: 1),
      ];
      List<int> runs() => [for (final runner in runners) runner.renders];
      final (:store, :overlay, handAnew: _) = await standingBeside(tester, [
        if (blurred) aBlur,
        for (final runner in runners) aPlugin(runner),
      ]);
      expect(runs(), everyElement(1), reason: '⛔premise: run for the picture');

      await stepsOf(tester, overlay);

      expect(
        store.went.where((went) => went),
        isNotEmpty,
        reason: 'LIVENESS: the steps went in — the frame recorded again',
      );
      expect(runs(), everyElement(1));
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 🚨WHAT A KEPT STEP WAS RUN OVER IS ITS CEL, THE EFFECTS BEFORE IT AND
  // ITS OWN SAMPLE (`FxPluginStages`): any of them another, it runs again.
  ResolvedLayerEffect brightened(double by) =>
      fx(EffectKind.brightnessContrast, {'brightness': by});
  // Sampled and bound at [frame] as every route samples one
  // (`sampleLayerEffectAt`, `deviceFxBinding`).
  ResolvedLayerEffect aPluginAt(
    FxPluginRunner runner,
    int frame, {
    FxPluginTold? told,
  }) => ResolvedLayerEffect(
    kind: EffectKind.plugin,
    plugin: shiftingFxPluginDescription,
    values: const [],
    frame: frame,
    worn: shiftingFxPluginWorn,
    run: fxPluginRunOf(runner, frame: frame, told: told),
  );
  for (final (what, changed) in [
    (
      'a value before it',
      (ShiftingFxPlugin runner) => [
        aBlur,
        brightened(30),
        aPluginAt(runner, 0),
      ],
    ),
    (
      'its own sample',
      (ShiftingFxPlugin runner) => [
        aBlur,
        brightened(10),
        aPluginAt(runner, 1),
      ],
    ),
  ]) {
    testWidgets('a plugin on a row the pen is not on runs again where $what '
        'is another', (tester) async {
      final runner = ShiftingFxPlugin(by: 1);
      final (:handAnew, store: _, overlay: _) = await standingBeside(tester, [
        aBlur,
        brightened(10),
        aPluginAt(runner, 0),
      ]);
      expect(runner.renders, 1, reason: '⛔premise: run for the picture');

      await handAnew(beside(changed(runner)));

      expect(
        await settleAsync(tester, () => runner.renders > 1),
        isTrue,
        reason: 'run again',
      );
      expect(runner.renders, 2);
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 🚨A STEP BEFORE IT THAT READS ANOTHER ROW reads what the plan does not
  // name — a lens's blur map, the pen's row here — so it is kept nowhere,
  // and run again: each picture of that row is another input, and so is
  // what it made to the plugin past it. ↩️Till the lens ran apart
  // (🗣️lens-blur-sends-every-band-in-one-submit-Q1 a, 2026-12-18) nothing
  // past the lens was kept at all; the lens here read no map, its row
  // reading none ([CompositeReadsRows]), and ran the plugin again anyway.
  for (final reader in [
    fx(
      EffectKind.cameraLensBlur,
      {'blurRadius': 5, 'blurFocalDistance': 128},
      layers: {'blurMapLayer': key.layerId},
    ),
    fx(
      EffectKind.displacementMap,
      const {},
      layers: {'displacementLayer': key.layerId},
    ),
  ]) {
    testWidgets('a plugin past a ${reader.kind.label} that reads the pen\'s '
        'row runs again as the pen steps', (tester) async {
      final runner = ShiftingFxPlugin(by: 1);
      final (:overlay, store: _, handAnew: _) = await standingBeside(
        tester,
        [reader, aPlugin(runner)],
        readsThePensRow: true,
      );
      expect(runner.renders, 1, reason: '⛔premise: run for the picture');

      await stepsOf(tester, overlay);

      expect(runner.renders, greaterThan(1));
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 🚨A KEPT STEP IS SHOWN AS ONE RUN IS: told how it went each time it is
  // shown (`FxPluginRun.told`) — a plugin that failed, failed again.
  testWidgets('a plugin that failed on a row the pen is not on is told so '
      'at every picture it is kept for', (tester) async {
    final tells = <bool>[];
    final (:overlay, store: _, handAnew: _) = await standingBeside(tester, [
      aBlur,
      ResolvedLayerEffect(
        kind: EffectKind.plugin,
        plugin: shiftingFxPluginDescription,
        values: const [],
        run: fxPluginRunOf(
          ShiftingFxPlugin(by: 0, fails: true),
          told: ({required failed}) => tells.add(failed),
        ),
      ),
    ]);
    final first = tells.length;
    expect(first, greaterThan(0), reason: '⛔premise: run, and told');

    await stepsOf(tester, overlay);

    expect(tells.length, greaterThan(first), reason: 'told again, kept');
    expect(tells, everyElement(isTrue));
    await tester.pumpWidget(const SizedBox());
  });

  // 🚨A CLOSED RUNNER'S RUN TELLS NOBODY (card a-closed-plugin-runners-run-
  // tells-no-one, 2026-11-13; `FxPluginRun.tell`): the frame's picture, and
  // the step kept for it, are told again as each is shown — by a run whose
  // build the list let go, of nothing.
  testWidgets('a plugin that failed on a row the pen is not on, its runner '
      'closed since, is told of by none of the pictures it is kept for', (
    tester,
  ) async {
    final tells = <bool>[];
    final runner = ShiftingFxPlugin(by: 0, fails: true);
    final (:overlay, :store, handAnew: _) = await standingBeside(tester, [
      aBlur,
      ResolvedLayerEffect(
        kind: EffectKind.plugin,
        plugin: shiftingFxPluginDescription,
        values: const [],
        run: fxPluginRunOf(
          runner,
          told: ({required failed}) => tells.add(failed),
        ),
      ),
    ]);
    final first = tells.length;
    expect(first, greaterThan(0), reason: '⛔premise: run, and told');

    runner.close();
    await stepsOf(tester, overlay);

    expect(
      store.went.where((went) => went),
      isNotEmpty,
      reason: 'LIVENESS: the steps went in — the frame recorded again',
    );
    expect(tells.length, first);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame\'s picture its plugin failed on, shown again once '
      'that plugin\'s runner is closed, tells nobody', (tester) async {
    final tells = <bool>[];
    final runner = ShiftingFxPlugin(by: 0, fails: true);
    final store = _WritesWhenLet()..letAllGo();
    addTearDown(store.dispose);
    final nodes = beside([
      aBlur,
      ResolvedLayerEffect(
        kind: EffectKind.plugin,
        plugin: shiftingFxPluginDescription,
        values: const [],
        worn: shiftingFxPluginWorn,
        run: fxPluginRunOf(
          runner,
          told: ({required failed}) => tells.add(failed),
        ),
      ),
    ]);
    final (:picture, overlay: _, handAnew: _, store: _) = await standOn(
      tester,
      GlobalKey(),
      nodes,
      laidBy: store,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    void shownAgain() => (store.peek(picture)!.hold()
          ..tellAs(pluginStepsOf(nodes)))
        .release();
    final made = tells.length;
    shownAgain();
    expect(tells.length, made + 1, reason: '⛔premise: told again, shown');
    expect(tells.last, isTrue);

    runner.close();
    shownAgain();

    expect(tells.length, made + 1);
    await tester.pumpWidget(const SizedBox());
  });

  // What a picture tells again is what its steps told as it was made AND as
  // each was composed in since (`EngineFramePicture._told`, 9106b7200): a
  // step that drew over what the pen put tells that, not its making's.
  testWidgets('a frame\'s picture shown again after a pen\'s step went in '
      'tells what its plugin told of that step', (tester) async {
    final tells = <bool>[];
    final store = _WritesWhenLet()..letAllGo();
    addTearDown(store.dispose);
    final nodes = <CompositeNode<CanvasStackRow>>[
      CompositeLeaf(
        CanvasActiveLayerRow(
          opacity: 1,
          frameKey: key,
          effects: [
            ResolvedLayerEffect(
              kind: EffectKind.plugin,
              plugin: shiftingFxPluginDescription,
              values: const [],
              worn: shiftingFxPluginWorn,
              run: fxPluginRunOf(
                _DrawsOverTheStroke(stroke),
                told: ({required failed}) => tells.add(failed),
              ),
            ),
          ],
        ),
      ),
    ];
    final (:picture, :overlay, handAnew: _, store: _) = await standOn(
      tester,
      GlobalKey(),
      nodes,
      laidBy: store,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    expect(tells.last, isTrue, reason: '⛔premise: no stroke, it fails');

    await aStep(tester, overlay, TileCoord(x: 0, y: 0));
    await lendBothClocks(tester, rounds: 4);
    expect(store.went, contains(true), reason: 'LIVENESS: the step went in');
    expect(tells.last, isFalse, reason: '⛔premise: over the stroke, draws');

    tells.clear();
    (store.peek(store.lastTo!)!.hold()..tellAs(pluginStepsOf(nodes)))
        .release();

    expect(tells, [false]);
    await tester.pumpWidget(const SizedBox());
  });

  /// The columns [colour] shows in on [shot].
  Set<int> inkColumnsOf(Shot shot, {List<int> colour = ink}) => {
    for (var at = 0; at < shot.rgba.length; at += 4)
      if (shot.rgba[at] == colour[0] &&
          shot.rgba[at + 1] == colour[1] &&
          shot.rgba[at + 2] == colour[2] &&
          shot.rgba[at + 3] == colour[3])
        at ~/ 4 % shot.width,
  };

  // 🚨THE PLACE A STEP IS KEPT IN IS THE PEN'S FRAME'S (🗣️유저 2026-10-27,
  // Q3 = c: 「편집 중인 프레임의 위 폴더만」; card a-stroke-step-reads-back-
  // and-pictures-each-tile-it-moved, 관제 2026-11-13): the frame beside the
  // one drawn on, made ahead between two strokes, asks the same cel under
  // its own moment — it runs its own, and the place stays the pen's.
  // ↩️It took the place, and each stroke's first write ran the frame's
  // plug-ins again (🔬a stroke's first ink 26–32 ms → 552–680 ms, S5_BA cut
  // 352, 11-13).
  testWidgets('a frame made ahead between two strokes runs its plugin at '
      'its own moment and takes no place: the next stroke runs none', (
    tester,
  ) async {
    final runner = _ShiftsByItsFrame();
    List<CompositeNode<CanvasStackRow>> at(int frame) =>
        beside([aPluginAt(runner, frame)]);
    final (:store, :overlay, :handAnew) = await standingBeside(tester, [
      aPluginAt(runner, 0),
    ]);
    expect(runner.renders, 1, reason: '⛔premise: run for the picture');
    Future<void> written() async => expect(
      await settleAsync(tester, () => store.went.length == store.asked.length),
      isTrue,
      reason: 'LIVENESS: every write asked went',
    );
    // The frame after it stood on and left: the cel's place holds that
    // frame's moment now, and the first frame's picture is there still —
    // nothing is laid as the canvas comes back to it.
    await handAnew(at(1), 1);
    expect(
      await settleAsync(tester, () => runner.renders == 2),
      isTrue,
      reason: '⛔premise: the frame after it, laid',
    );
    await lendBothClocks(tester, rounds: 2);
    await handAnew(at(0), 0);
    await lendBothClocks(tester, rounds: 4);
    expect(runner.renders, 2, reason: '⛔premise: its picture is there');

    await stepsOf(tester, overlay);
    await written();
    expect(store.went, contains(true), reason: 'LIVENESS: the steps went in');
    expect(
      runner.renders,
      3,
      reason: 'run for the stroke\'s first write, and kept by it for every '
          'step after',
    );

    // The frame two on, made ahead as a walk makes it: the same cel, at
    // its own moment.
    final view = tester.widget<FramePictureView>(theFramesPicture());
    final ahead = (await tester.runAsync(
      () => view.run.pictures.pictureOf(at(2), (
        cut: cut,
        frameIndex: 2,
        paintPaper: false,
        ghosts: FrameGhosts.none,
      ), shouldAbort: () => false),
    ))!;
    addTearDown(ahead.release);
    expect(runner.renders, 4, reason: 'run at its own moment, for it');
    // What the plugin makes at that moment — three to the right — is laid.
    final row = pixelsOfPicture(
      ahead,
      const Rect.fromLTWH(0, tileSize * 5 / 4, tileSize * 1.0, 1),
    );
    expect(inkColumnsOf((rgba: row, width: tileSize), colour: other), {
      for (var x = tileSize ~/ 4; x < tileSize ~/ 2; x += 1) x + 3,
    });

    final went = store.went.length;
    await stepsOf(tester, overlay, tiles: const [(3, 1), (2, 1), (3, 2)]);
    await written();
    expect(
      store.went.skip(went),
      contains(true),
      reason: 'LIVENESS: the next stroke\'s steps went in',
    );
    expect(runner.renders, 4);
    await tester.pumpWidget(const SizedBox());
  });

  // Card one-lens-is-run-twice-for-one-frame (2026-12-31): an effect laid on
  // the pen's row ran for the frame's picture and again to be written into the
  // one shown, which is of the row without it.
  testWidgets('🎯an effect laid on the pen\'s row runs once, for the picture of '
      'the frame that wears it — its cel read again meanwhile, the one shown '
      'is written nothing', (tester) async {
    final screen = GlobalKey();
    final (:picture, overlay: _, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [live],
      readAnew: true,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    // The run asked for first ends first.
    final answers = <Completer<void>>[];
    final runner = ShiftingFxPlugin(
      by: 3,
      answersOnce: () => (answers..add(Completer<void>())).last.future,
    );
    await handAnew([
      CompositeLeaf(
        CanvasActiveLayerRow(
          opacity: 1,
          frameKey: key,
          effects: [aPlugin(runner)],
        ),
      ),
    ]);
    await lendBothClocks(tester, rounds: 8);
    expect(answers, isNotEmpty, reason: '⛔premise');
    answers.first.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(
      differences(before, await shotOf(tester, screen)),
      isNotEmpty,
      reason: 'the row that wears it',
    );
    expect(runner.renders, 1);

    await handAnew(const [live]);
    await lendBothClocks(tester, rounds: 8);
    expect(
      differences(before, await shotOf(tester, screen)),
      isEmpty,
      reason: 'the row without it, as it was',
    );
  });

  // Only what waits is waited for.
  testWidgets('🎯the pen\'s row handed otherwise, with nothing in it that '
      'waits, is seen so in the frame it is handed in', (tester) async {
    final screen = GlobalKey();
    final (:picture, overlay: _, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [live],
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    await handAnew(const [
      CompositeLeaf(CanvasActiveLayerRow(opacity: 0.4, frameKey: key)),
    ]);
    expect(differences(before, await shotOf(tester, screen)), isNotEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️관제 2026-12-31: 「잉크는 기다리지 않는다」 — on a frame just stepped to,
  // its cel the one of the frame before.
  // What a run let go of at a test's end is a lay still to come, however busy
  // the machine: its screen is freed as it lands.
  Future<void> laysItsLast(
    WidgetTester tester,
    EngineFramePictureStore<FramePictureKey> store,
  ) async =>
      expect(await settleAsync(tester, () => !store.debugIsLaying), isTrue);

  testWidgets('🎯a stroke on a frame stepped to, its effect run anew at that '
      'moment, is seen before the run ends', (tester) async {
    final screen = GlobalKey();
    final answers = <Completer<void>>[];
    var held = false;
    final runner = ShiftingFxPlugin(
      by: 0,
      answersOnce: () => held
          ? (answers..add(Completer<void>())).last.future
          : Future.value(),
    );
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      wears(aPluginAt(runner, 0)),
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await lendBothClocks(tester, rounds: 8);
    held = true;
    await handAnew(wears(aPluginAt(runner, 1)), null, 1);
    await lendBothClocks(tester, rounds: 8);
    expect(answers, isNotEmpty, reason: '⛔premise: run at its own moment');
    final before = await shotOf(tester, screen);
    // Not the run of what the ink goes in through: of the row as the picture
    // shown has it.
    held = false;
    await aStep(tester, overlay, TileCoord(x: 1, y: 0));
    expect(
      await settleAsync(
        tester,
        () async =>
            differences(before, await shotOf(tester, screen)).isNotEmpty,
      ),
      isTrue,
    );
    expect(answers.single.isCompleted, isFalse, reason: '⛔premise');
    for (final answer in answers) {
      answer.complete();
    }
    await laysItsLast(tester, store);
    await tester.pumpWidget(const SizedBox());
  });

  // The picture of a value passed over is shown — of the frame stood on alone.
  testWidgets('🎯the picture of a frame stepped from, come late, is not shown '
      'on the one stepped to', (tester) async {
    final screen = GlobalKey();
    final passed = Completer<void>();
    final ends = Completer<void>();
    final (:picture, overlay: _, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [live],
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    await handAnew(
      wears(
        aPlugin(ShiftingFxPlugin(by: 3, answersOnce: () => passed.future)),
      ),
    );
    await lendBothClocks(tester, rounds: 4);
    await handAnew(
      wears(aPlugin(ShiftingFxPlugin(by: 5, answersOnce: () => ends.future))),
      null,
      1,
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    passed.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    ends.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(
      differences(before, await shotOf(tester, screen)),
      isNotEmpty,
      reason: 'LIVENESS: its own picture came',
    );
    await tester.pumpWidget(const SizedBox());
  });

  // The pen on another cel there: its ink goes into the picture shown still,
  // the frame's stepped from.
  for (final (where, coord) in [
    ('beside its drawing', TileCoord(x: 1, y: 0)),
    // Where the frame stepped to has none: what the ink leaves as it is taken
    // back is that frame's.
    ('over its drawing', TileCoord(x: 0, y: 0)),
  ]) {
  testWidgets('🚨a stroke begun and let go of on a frame stepped to, its '
      'picture to come, is in nothing the frame stepped from is shown by — '
      '$where', (tester) async {
    final screen = GlobalKey();
    final ends = Completer<void>();
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [live],
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    var runs = 0;
    final runner = ShiftingFxPlugin(
      by: 3,
      answersOnce: () => runs++ == 0 ? ends.future : Future.value(),
    );
    await handAnew(
      [
        CompositeLeaf(
          CanvasActiveLayerRow(
            opacity: 1,
            frameKey: over,
            effects: [aPlugin(runner)],
          ),
        ),
      ],
      null,
      1,
    );
    await lendBothClocks(tester, rounds: 4);
    await aStep(tester, overlay, coord);
    await lendBothClocks(tester, rounds: 8);
    expect(runs, greaterThan(1), reason: '⛔premise: the ink went through');
    overlay.reset();
    await tester.pump();
    await lendBothClocks(tester, rounds: 8);
    expect(ends.isCompleted, isFalse, reason: '⛔premise');
    expect(
      store.bytesOf(picture),
      isNull,
      reason: 'what the ink went through answers no screen of that frame',
    );
    await handAnew(const [live], null, 0);
    await lendBothClocks(tester, rounds: 4);
    // The next picture's turn comes after the one on its way.
    ends.complete();
    await laysItsLast(tester, store);
    await lendBothClocks(tester, rounds: 8);
    expect(differences(before, await shotOf(tester, screen)), isEmpty);

    // The frame's own again: a stroke begun and let go of on it leaves the
    // picture what every screen of the frame is shown by.
    await aStep(tester, overlay, coord);
    await tester.pump();
    expect(store.bytesOf(picture), isNull, reason: '⛔premise: ink in it');
    overlay.reset();
    await tester.pump();
    await lendBothClocks(tester, rounds: 4);
    expect(store.bytesOf(picture), isNotNull);
    await tester.pumpWidget(const SizedBox());
  });
  }

  // The rows stayed on are of a pen on another cel: drawn with this one's, the
  // row it was on would be seen without its drawing.
  testWidgets('🎯a pen gone to another row as an effect is laid takes nothing '
      'of the row it was on off the screen', (tester) async {
    final screen = GlobalKey();
    final ends = Completer<void>();
    const bare = CompositeLeaf<CanvasStackRow>(
      CanvasActiveLayerRow(opacity: 1, frameKey: over),
    );
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [
        live,
        CompositeLeaf(CanvasLayerImageRequest(frameKey: over, opacity: 1)),
      ],
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final before = inkColumnsOf(await shotOf(tester, screen), colour: ink);
    expect(before, isNotEmpty, reason: '⛔premise');

    await handAnew([
      CompositeLeaf(
        CanvasLayerImageRequest(
          frameKey: key,
          opacity: 1,
          effects: [
            aPlugin(ShiftingFxPlugin(by: 0, answersOnce: () => ends.future)),
          ],
        ),
      ),
      bare,
    ]);
    await lendBothClocks(tester, rounds: 4);
    final coord = TileCoord(x: 0, y: 0);
    overlay.showResultTiles([
      PromotedStrokeTile(
        coord,
        tileOf(coord, stroke, (at) => at.dx > tileSize * 3 / 4),
        1,
      ),
    ]);
    await tester.pump();
    await lendBothClocks(tester, rounds: 8);
    expect(ends.isCompleted, isFalse, reason: '⛔premise');
    expect(inkColumnsOf(await shotOf(tester, screen), colour: ink), before);
    ends.complete();
    await laysItsLast(tester, store);
    await tester.pumpWidget(const SizedBox());
  });

  // It stays on the picture before for as long as one is to come: past that
  // the canvas would show the row without its effect, and say nothing.
  testWidgets('🎯an effect laid on the pen\'s row whose picture the graphics '
      'device refused is not waited for: the canvas says so, by why', (
    tester,
  ) async {
    final refused = GpuRefused('a job too large');
    final store = StoreWhoseLaysThrow(refused)..throws = false;
    await itsToolsOpen(tester, store);
    final (:picture, overlay: _, :handAnew, store: _) = await standOn(
      tester,
      GlobalKey(),
      const [live],
      laidBy: store,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final place = FrameWaitPlace.of(
      tester.element(find.byType(FramePictureView)),
    )!;
    expect(place.refused.value, isEmpty, reason: '⛔premise');

    store.throws = true;
    await handAnew([
      CompositeLeaf(
        CanvasActiveLayerRow(
          opacity: 1,
          frameKey: key,
          effects: [aPlugin(ShiftingFxPlugin(by: 3))],
        ),
      ),
    ]);
    expect(
      await settleAsync(tester, () => place.refused.value.isNotEmpty),
      isTrue,
    );
    expect(place.refused.value.single.why, same(refused));
    expect(tester.takeException(), same(refused));
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️I-132-Q34 a (유저 2026-10-30): 「결과가 올 때까지 그 프레임의 직전 완성
  // 그림에 머문다」 — a result finished meanwhile is that picture.
  testWidgets('🎯a value of an effect on the pen\'s row, dragged: each run is '
      'seen as it ends, one at a time, and the last is the value\'s', (
    tester,
  ) async {
    final screen = GlobalKey();
    final answers = <Completer<void>>[];
    final ran = <ShiftingFxPlugin>[];
    var held = false;
    List<CompositeNode<CanvasStackRow>> at(int by) => [
      CompositeLeaf(
        CanvasActiveLayerRow(
          opacity: 1,
          frameKey: key,
          effects: [
            aPlugin(
              (ran..add(
                    ShiftingFxPlugin(
                      by: by,
                      answersOnce: () => held
                          ? (answers..add(Completer<void>())).last.future
                          : Future.value(),
                    ),
                  ))
                  .last,
            ),
          ],
        ),
      ),
    ];
    final inHand = ValueNotifier(true);
    addTearDown(inHand.dispose);
    final (:picture, overlay: _, :handAnew, :store) = await standOn(
      tester,
      screen,
      at(12),
      inHand: inHand,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await lendBothClocks(tester, rounds: 8);
    final theLast = await shotOf(tester, screen);

    await handAnew(at(1));
    await lendBothClocks(tester, rounds: 8);
    held = true;
    var shown = await shotOf(tester, screen);
    for (var by = 2; by < 12; by += 1) {
      await handAnew(at(by));
      await lendBothClocks(tester, rounds: 4);
      expect(
        differences(shown, await shotOf(tester, screen)),
        isEmpty,
        reason: 'the value $by: none ended',
      );
      expect(answers, hasLength(by ~/ 2), reason: 'one run at a time');
      // One ends every other value, the frame at a value past it by then.
      if (by.isOdd) {
        answers.last.complete();
        await lendBothClocks(tester, rounds: 8);
        final now = await shotOf(tester, screen);
        expect(
          differences(shown, now),
          isNotEmpty,
          reason: 'the value $by: one ended',
        );
        shown = now;
      }
    }
    await handAnew(at(12));
    await lendBothClocks(tester, rounds: 4);
    expect(answers, hasLength(6), reason: '⛔premise: one of before runs');
    // 🗣️관제 2026-12-31 (card a-tamabokes-radius-dragged-shows-its-last-
    // picture-seconds-late): 「값이 정해진 순간(손을 뗌 · 숫자 입력 ·
    // 되돌리기)에는 앞의 실행을 멈추는 것」 — it ends where it is, seen by
    // no one, and the value's own is the next.
    // ⛔Held, and not asked a beat after the one before it ended: free to
    // run, the value's own was up within the beat (a Mac, five of six runs,
    // 2027-01-03).
    inHand.value = false;
    answers.last.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(answers, hasLength(7), reason: 'the value\'s own runs');
    expect(differences(shown, await shotOf(tester, screen)), isEmpty);
    answers.last.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(differences(theLast, await shotOf(tester, screen)), isEmpty);
    expect([
      for (final one in ran)
        if (one.givenUp > 0) one.by,
    ], [11]);
  });

  testWidgets('🎯a value typed while the run of the one before it is on its '
      'way: that one is given up where it is, and never seen', (tester) async {
    final screen = GlobalKey();
    final answers = <Completer<void>>[];
    final ran = <int, ShiftingFxPlugin>{};
    List<CompositeNode<CanvasStackRow>> at(int by) => inAFolder([
      aPlugin(
        ran[by] = ShiftingFxPlugin(
          by: by,
          answersOnce: () => by == 1
              ? Future.value()
              : (answers..add(Completer<void>())).last.future,
        ),
      ),
    ]);
    final (:picture, overlay: _, :handAnew, :store) = await standOn(
      tester,
      screen,
      at(1),
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await lendBothClocks(tester, rounds: 8);
    final before = await shotOf(tester, screen);
    await handAnew(at(12));
    await lendBothClocks(tester, rounds: 8);
    expect(answers, hasLength(1), reason: '⛔premise: on its way');

    await handAnew(at(24));
    await lendBothClocks(tester, rounds: 4);
    answers[0].complete();
    await lendBothClocks(tester, rounds: 8);
    expect(ran[12]!.givenUp, 1);
    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    expect(answers, hasLength(2), reason: 'the value typed runs next');
    answers[1].complete();
    await lendBothClocks(tester, rounds: 8);
    expect(ran[24]!.givenUp, 0);
    expect(differences(before, await shotOf(tester, screen)), isNotEmpty);
  });

  /// The pen's row wearing a plugin that reads no moment, [by] its value: the
  /// first there from the start, each of the rest ending as [ends] says.
  List<CompositeNode<CanvasStackRow>> Function(int by) valuesOf(
    Map<int, Completer<void>> ends,
  ) => (by) => wears(
    aPluginAt(
      ShiftingFxPlugin(
        by: by,
        readsTheMoment: false,
        answersOnce: () => ends[by]?.future ?? Future.value(),
      ),
      0,
    ),
  );

  // The picture of a value passed over is shown while the next is to come
  // ([FramePictureView] passes it on) — but none that takes what is seen now
  // off the screen.
  testWidgets('🎯the picture of a value passed over takes no ink in hand off '
      'the screen', (tester) async {
    final screen = GlobalKey();
    final ends = {5: Completer<void>(), 9: Completer<void>()};
    final at = valuesOf(ends);
    final inHand = ValueNotifier(true);
    addTearDown(inHand.dispose);
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      at(1),
      inHand: inHand,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await lendBothClocks(tester, rounds: 8);
    await handAnew(at(5));
    await lendBothClocks(tester, rounds: 4);
    await handAnew(at(9));
    await lendBothClocks(tester, rounds: 4);
    final bare = await shotOf(tester, screen);
    await aStep(tester, overlay, TileCoord(x: 1, y: 0));
    await lendBothClocks(tester, rounds: 8);
    final inked = await shotOf(tester, screen);
    expect(differences(bare, inked), isNotEmpty, reason: '⛔premise: seen');
    ends[5]!.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(differences(inked, await shotOf(tester, screen)), isEmpty);

    overlay.reset();
    ends[9]!.complete();
    await laysItsLast(tester, store);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🎯the picture of a value passed over on a frame stepped from is '
      'not shown on the one stepped to, though its row is one at both', (
    tester,
  ) async {
    final screen = GlobalKey();
    final ends = {5: Completer<void>(), 9: Completer<void>()};
    final at = valuesOf(ends);
    final inHand = ValueNotifier(true);
    addTearDown(inHand.dispose);
    final (:picture, overlay: _, :handAnew, :store) = await standOn(
      tester,
      screen,
      at(1),
      inHand: inHand,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await lendBothClocks(tester, rounds: 8);
    await handAnew(at(5));
    await lendBothClocks(tester, rounds: 4);
    await handAnew(at(9), null, 1);
    await lendBothClocks(tester, rounds: 4);
    final before = await shotOf(tester, screen);
    ends[5]!.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    ends[9]!.complete();
    await laysItsLast(tester, store);
    await lendBothClocks(tester, rounds: 4);
    expect(
      differences(before, await shotOf(tester, screen)),
      isNotEmpty,
      reason: 'LIVENESS: its own picture came',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🎯a value given and taken back, a stroke begun and let go of '
      'between: the picture shown is the frame\'s still, none made anew', (
    tester,
  ) async {
    final screen = GlobalKey();
    final ends = {5: Completer<void>()};
    final at = valuesOf(ends);
    final before = at(1);
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      before,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await lendBothClocks(tester, rounds: 8);
    final stood = await shotOf(tester, screen);
    await handAnew(at(5));
    await lendBothClocks(tester, rounds: 4);
    await aStep(tester, overlay, TileCoord(x: 0, y: 0));
    await lendBothClocks(tester, rounds: 8);
    expect(
      differences(stood, await shotOf(tester, screen)),
      isNotEmpty,
      reason: '⛔premise: the ink is seen',
    );
    overlay.reset();
    await tester.pump();
    await lendBothClocks(tester, rounds: 8);
    await handAnew(before);
    expect(nothingOnItsWay(tester), isTrue);
    expect(differences(stood, await shotOf(tester, screen)), isEmpty);

    ends[5]!.complete();
    await laysItsLast(tester, store);
    await tester.pumpWidget(const SizedBox());
  });

  // The paper changed under it: the picture shown is of the one before, and
  // that one's again as it is changed back.
  testWidgets('🚨a stroke begun and let go of as the paper is another, its '
      'picture to come, is in nothing the paper before is shown by', (
    tester,
  ) async {
    final screen = GlobalKey();
    final ends = Completer<void>();
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [live],
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    var runs = 0;
    final runner = ShiftingFxPlugin(
      by: 3,
      answersOnce: () => runs++ == 0 ? ends.future : Future.value(),
    );
    await handAnew(wears(aPlugin(runner)), null, null, true);
    await lendBothClocks(tester, rounds: 4);
    await aStep(tester, overlay, TileCoord(x: 0, y: 0));
    await lendBothClocks(tester, rounds: 8);
    expect(runs, greaterThan(1), reason: '⛔premise: the ink went through');
    overlay.reset();
    await tester.pump();
    await lendBothClocks(tester, rounds: 8);
    expect(ends.isCompleted, isFalse, reason: '⛔premise');
    expect(store.bytesOf(picture), isNull);

    await handAnew(const [live], null, null, false);
    await lendBothClocks(tester, rounds: 4);
    ends.complete();
    await laysItsLast(tester, store);
    await lendBothClocks(tester, rounds: 8);
    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  // 🚨What a pen drew while the picture of the row that wears the effect was
  // on its way went into the one shown, and the stroke gone with nothing left
  // of it, that one answered for the row without the effect.
  testWidgets('🎯a stroke taken back while the picture of an effect just laid '
      'is on its way leaves none of the effect in the row without it', (
    tester,
  ) async {
    final screen = GlobalKey();
    final (:picture, :overlay, :handAnew, :store) = await standOn(
      tester,
      screen,
      const [live],
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: '⛔premise',
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    // The frame's own picture is asked for first, and is long in coming.
    final itsOwn = Completer<void>();
    var asked = 0;
    final runner = ShiftingFxPlugin(
      by: 3,
      answersOnce: () => (asked += 1) == 1 ? itsOwn.future : Future.value(),
    );
    await handAnew([
      CompositeLeaf(
        CanvasActiveLayerRow(
          opacity: 1,
          frameKey: key,
          effects: [aPlugin(runner)],
        ),
      ),
    ]);
    await lendBothClocks(tester, rounds: 8);
    expect(asked, 1, reason: '⛔premise');
    await aStep(tester, overlay, TileCoord(x: 0, y: 0));
    await lendBothClocks(tester, rounds: 8);
    expect(
      differences(before, await shotOf(tester, screen)),
      isNotEmpty,
      reason: 'the ink waits for no other picture',
    );
    overlay.reset();
    await tester.pump();
    await lendBothClocks(tester, rounds: 8);

    await handAnew(const [live]);
    // The next picture's turn comes after the one on its way.
    itsOwn.complete();
    await lendBothClocks(tester, rounds: 8);
    expect(differences(before, await shotOf(tester, screen)), isEmpty);
  });

  // 🚨A PLUG-IN THAT READS NO MOMENT IS ONE STEP AT EVERY FRAME (card
  // a-plugin-step-is-keyed-by-a-moment-it-may-not-read): its runs are
  // signed alike at every frame (`FxPluginRun`), so a frame the pen goes
  // to and back from reads what the pen's frame kept, and a frame asked
  // ahead IS the pen's frame's picture — one key, nothing to make.
  testWidgets('a plugin that reads no moment runs once for every frame '
      'its cel stands at alike', (tester) async {
    final runner = ShiftingFxPlugin(by: 3, readsTheMoment: false);
    List<CompositeNode<CanvasStackRow>> at(int frame) =>
        beside([aPluginAt(runner, frame)]);
    final (:store, :overlay, :handAnew) = await standingBeside(tester, [
      aPluginAt(runner, 0),
    ]);
    expect(runner.renders, 1, reason: '⛔premise: run for the picture');
    await handAnew(at(1), 1);
    await lendBothClocks(tester, rounds: 4);
    await handAnew(at(0), 0);
    await lendBothClocks(tester, rounds: 4);

    await stepsOf(tester, overlay);
    expect(
      await settleAsync(tester, () => store.went.length == store.asked.length),
      isTrue,
      reason: 'LIVENESS: every write asked went',
    );
    expect(store.went, contains(true), reason: 'LIVENESS: the steps went in');

    final pictures = tester
        .widget<FramePictureView>(theFramesPicture())
        .run
        .pictures;
    DemandedPicture frame(int index) => (
      cut: cut,
      frameIndex: index,
      paintPaper: false,
      ghosts: FrameGhosts.none,
    );
    expect(
      pictures.keyOfStack(at(2), frame(2)),
      pictures.keyOfStack(at(0), frame(0)),
      reason: 'the frame two on is the pen\'s frame\'s picture',
    );
    expect(runner.renders, 1);
    await tester.pumpWidget(const SizedBox());
  });

  // 🚨ONE PICTURE, TOLD AS THE FRAME IT IS SHOWN FOR (`EngineFramePicture.
  // tellAs`, card the-first-stroke-on-a-frame-come-to-runs-its-plugins-once
  // ③): a plug-in that reads no moment draws its cel alike at every frame,
  // so the frames share the picture — and the one it goes to, by a view or
  // handed out, hears how its steps went, not the one it was made for.
  Future<
    ({
      Map<int, List<bool>> heard,
      ShiftingFxPlugin runner,
      List<CompositeNode<CanvasStackRow>> Function(int frame) at,
      Future<void> Function([
        List<CompositeNode<CanvasStackRow>>? nodes,
        int? frame,
      ])
      handAnew,
    })
  >
  failedAtTheFirst(WidgetTester tester) async {
    final runner = ShiftingFxPlugin(by: 0, fails: true, readsTheMoment: false);
    final heard = <int, List<bool>>{};
    ResolvedLayerEffect sampleAt(int frame) => aPluginAt(
      runner,
      frame,
      told: ({required failed}) => (heard[frame] ??= []).add(failed),
    );
    final (store: _, overlay: _, :handAnew) = await standingBeside(tester, [
      sampleAt(0),
    ]);
    expect(heard[0], isNotEmpty, reason: '⛔premise: made, and told');
    expect(heard[0]!.last, isTrue, reason: '⛔fixture: it fails');
    return (
      heard: heard,
      runner: runner,
      at: (int frame) => beside([sampleAt(frame)]),
      handAnew: handAnew,
    );
  }

  testWidgets('a plugin that reads no moment and failed is told so at another '
      'frame of its cel the view goes to, its picture the first frame\'s', (
    tester,
  ) async {
    final (:heard, :runner, :at, :handAnew) = await failedAtTheFirst(tester);
    // Another frame first, its cel wearing none.
    await handAnew(beside(const []), 3);
    await lendBothClocks(tester, rounds: 4);
    final runs = runner.renders;

    await handAnew(at(1), 1);
    await lendBothClocks(tester, rounds: 4);

    expect(runner.renders, runs, reason: '⛔premise: the first frame\'s');
    expect(heard[1], [true]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a plugin that reads no moment and failed is told so at another '
      'frame of its cel its picture is handed out for', (tester) async {
    final (:heard, :runner, :at, handAnew: _) = await failedAtTheFirst(tester);
    final runs = runner.renders;
    final pictures = tester
        .widget<FramePictureView>(theFramesPicture())
        .run
        .pictures;

    final handed = (await tester.runAsync(
      () => pictures.pictureOf(at(2), (
        cut: cut,
        frameIndex: 2,
        paintPaper: false,
        ghosts: FrameGhosts.none,
      ), shouldAbort: () => false),
    ))!;
    addTearDown(handed.release);

    expect(runner.renders, runs, reason: '⛔premise: the first frame\'s');
    expect(heard[2], [true]);
    await tester.pumpWidget(const SizedBox());
  });

  /// What [screen] shows once [nodes]' frame stands there, its picture
  /// made.
  Future<Shot> shownOnceMade(
    WidgetTester tester,
    List<CompositeNode<CanvasStackRow>> nodes,
  ) async {
    final screen = GlobalKey();
    final (:store, :picture, overlay: _, handAnew: _) = await standOn(
      tester,
      screen,
      nodes,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    await lendBothClocks(tester, rounds: 2);
    return shotOf(tester, screen);
  }

  // 🚨Over the pen's row as well as round it: a folder that holds no row the
  // pen is on is drawn whole and held for the pen's steps
  // ([HeldSubtreeRasters]), and one held with its step drawn as if off
  // would be cut from by the next round, which then never met the step.
  for (final (where, nodesOf, colour) in [
    ('round the pen\'s row', inAFolder, ink),
    ('over the pen\'s row', overThePen, other),
  ]) {
    testWidgets('a frame that waits for a plugin $where is shown as its '
        'plugin made it', (tester) async {
      final asDrawn = inkColumnsOf(
        await shownOnceMade(tester, nodesOf(const [])),
        colour: colour,
      );
      expect(asDrawn, isNotEmpty, reason: '⛔CONTROL: the ink, as drawn');

      final shown = inkColumnsOf(
        await shownOnceMade(
          tester,
          nodesOf([aPlugin(ShiftingFxPlugin(by: 2))]),
        ),
        colour: colour,
      );

      // Two canvas pixels to the right, as many of the screen's each.
      final by = 2 * tester.view.devicePixelRatio.round();
      expect(shown, {for (final column in asDrawn) column + by});
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a frame that waits for a plugin, handed another whose picture '
      'is not there yet, stays on the picture it showed', (tester) async {
    final screen = GlobalKey();
    final (:store, :picture, overlay: _, :handAnew) = await standOn(
      tester,
      screen,
      inAFolder([aPlugin(ShiftingFxPlugin(by: 2))]),
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    await lendBothClocks(tester, rounds: 2);
    final before = await shotOf(tester, screen);
    expect(onlyTheScreen(before), isFalse, reason: '⛔premise: it is shown');

    await handAnew(inAFolder([aPlugin(ShiftingFxPlugin(by: 3))]));
    await tester.pump();

    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  /// What a frame is laid with, on a composite of its own whose effect
  /// chains' kernels are still to be compiled — every other kernel the app
  /// compiles ahead compiled, and off this isolate, as the app compiles
  /// them — and how many kernels this thread had built by then.
  Future<({EngineFrameTools tools, int built})> toolsWhoseChainsAreToCome(
    WidgetTester tester,
  ) async {
    AppKernels.debugCompileHere = false;
    addTearDown(() => AppKernels.debugCompileHere = true);
    final composite = (await tester.runAsync(() async {
      await compileAppKernelsAhead();
      // Showing on screens as a test's are laid ([shownSurfaceOf]), which
      // is not on every platform as the app's own are.
      final screen = shownSurfaceOf(1, 1);
      final bgra = screen.bgra;
      screen.free();
      return GpuComposite.opening(appGpuEngine, bgra: bgra);
    }))!;
    // ⚠️Before the store that lays with it is made: freed after it.
    addTearDown(() {
      // ⚠️Freed only once its chains' compile is through: one on its way
      // holds it. Every test here waits for that; one that failed before
      // it leaves the composite to the process.
      if (!composite.chainsAreToCome) {
        composite.free();
      }
    });
    final letters = (await tester.runAsync(
      () => EngineLetters.open(composite),
    ))!;
    // Nor has the engine them: the app's own composite compiled its chains
    // in the list, and a kernel the engine keeps is any composite's, with
    // nothing to compile (rust/src/device.rs, `Kernels`).
    appGpuEngine.debugForgetKernels();
    expect(composite.chainsAreToCome, isTrue, reason: '⛔premise');
    return (
      tools: EngineFrameTools(composite: composite, letters: letters),
      built: debugKernelsCompiledHere,
    );
  }

  final blurs = fx(EffectKind.blur, {'blurriness': 3});

  // 🗣️gpu-canonical-store-Q12 (유저 2026-11-10): 「캔버스 자리에 준비 중 표시를
  // 둔다」 — its place is marked while it waits, and nothing turns once the
  // frame is shown (🗣️관제 2026-11-10 23:05: 「준비가 끝나면 표시가 프레임을
  // 돌리지 않는다」).
  testWidgets('a frame whose chain\'s kernels are still to be compiled, '
      'nothing shown yet: nothing drawn till they are, none compiled here, '
      'and its place marked till it is shown', (tester) async {
    theMarkStands();
    final (:tools, :built) = await toolsWhoseChainsAreToCome(tester);
    final screen = GlobalKey();
    // No picture comes: what is shown is the frame as it stands.
    final store = StoreLayingNothing(tools: () async => tools);
    await itsToolsOpen(tester, store);
    await standOn(tester, screen, inAFolder([blurs]), laidBy: store);
    await theMarkFollows(tester);

    // ⚠️Before the real clock is lent a turn: the compile, asked for by the
    // paint above, is through within one where the driver kept its kernels.
    expect(theMark, findsOneWidget);
    expect(onlyTheScreen(await shotOf(tester, screen)), isTrue);
    expect(
      tester.layers.whereType<TickSceneLayer>(),
      isEmpty,
      reason: 'no layer of a texture nothing was presented on',
    );
    expect(debugKernelsCompiledHere, built);

    expect(
      await settleAsync(
        tester,
        () async => !onlyTheScreen(await shotOf(tester, screen)),
      ),
      isTrue,
      reason: 'LIVENESS: shown once they are compiled',
    );
    expect(
      tester.layers.whereType<TickSceneLayer>().map((tick) => tick.size),
      [tester.getSize(find.byType(FramePictureView))],
      reason:
          'the texture shown is on a tick as large as the view — what is '
          'painted over it stays over it only where it is told it reaches '
          '(a-tick-layer-can-be-made-without-its-box)',
    );
    expect(debugKernelsCompiledHere, built);
    await theMarkFollows(tester);
    expect(theMark, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️gpu-canonical-store-Q15 (유저 2026-11-11): 「준비가 끝난 뒤에 그림을
  // 띄운다 — 그때까지 고리」 — a frame the engine could show already is kept
  // from the screen all the same, while a press on it would still stop the
  // app for a kernel's compile.
  testWidgets('a frame the app holds for its engine, its tools open and '
      'nothing to wait for: nothing of it on the screen till the app is let '
      'go', (tester) async {
    holdTheAppForItsEngine();
    addTearDown(debugLetTheAppGo);
    final screen = GlobalKey();
    final store = StoreLayingNothing();
    await itsToolsOpen(tester, store);
    await standOn(tester, screen, inAFolder(const []), laidBy: store);
    await tester.pump();

    expect(onlyTheScreen(await shotOf(tester, screen)), isTrue);

    debugLetTheAppGo();
    await tester.pump();

    expect(
      onlyTheScreen(await shotOf(tester, screen)),
      isFalse,
      reason: 'drawn as it stands, by the word alone — nothing handed anew',
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame handed another whose chain\'s kernels are still to be '
      'compiled stays on the picture it showed till they are', (tester) async {
    final (:tools, :built) = await toolsWhoseChainsAreToCome(tester);
    final screen = GlobalKey();
    final store = StoreLayingNothing(tools: () async => tools);
    await itsToolsOpen(tester, store);
    final canvas = FrameOnCanvas();
    addTearDown(canvas.dispose);
    Object playhead = 'before';
    final (store: _, picture: _, overlay: _, :handAnew) = await standOn(
      tester,
      screen,
      inAFolder(const []),
      laidBy: store,
      stood: () => (canvas: canvas, stand: playhead, carried: false),
    );
    await tester.pump();
    final before = await shotOf(tester, screen);
    expect(onlyTheScreen(before), isFalse, reason: '⛔premise: it is shown');

    playhead = 'after';
    await handAnew(inAFolder([blurs]));

    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    expect(
      standsOn(canvas),
      ('before', onItsWay: true),
      reason: 'and the playhead with it (D7-2-Q4, `FrameOnCanvas`)',
    );
    expect(
      await settleAsync(
        tester,
        () async =>
            differences(before, await shotOf(tester, screen)).isNotEmpty,
      ),
      isTrue,
      reason: 'LIVENESS: the frame handed is shown once they are compiled',
    );
    expect(standsOn(canvas), ('after', onItsWay: false));
    expect(debugKernelsCompiledHere, built);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame whose chain\'s kernels are still to be compiled has '
      'its picture made once they are, its store saying it waits till '
      'then', (tester) async {
    final (:tools, :built) = await toolsWhoseChainsAreToCome(tester);
    final store = StoreTellingItsWrites(tools: () async => tools);
    await itsToolsOpen(tester, store);
    final saidToWait = <bool>[];
    store.waits.addListener(() => saidToWait.add(store.waitsForKernels));
    final (store: _, :picture, overlay: _, handAnew: _) = await standOn(
      tester,
      GlobalKey(),
      inAFolder([blurs]),
      laidBy: store,
    );
    expect(store.laid, contains(picture), reason: '⛔premise: on its way');
    expect(store.bytesOf(picture), isNull, reason: '⛔premise: not made yet');

    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: made once they are compiled',
    );
    expect(tester.takeException(), isNull);
    expect(debugKernelsCompiledHere, built);
    expect(saidToWait, [true, false]);
    await tester.pumpWidget(const SizedBox());
  });

  // A blank cel lays no picture, so none of its row's chain: the frame's
  // picture is made with the kernels still to come, and it is the pen's
  // first step that names the chain — where a step is written into the
  // picture shown.
  testWidgets('a pen\'s first step on a blank cel under a blur, the '
      'chain\'s kernels still to be compiled: the screen stays as it was '
      'till they are', (tester) async {
    final (:tools, :built) = await toolsWhoseChainsAreToCome(tester);
    final screen = GlobalKey();
    final store = StoreTellingItsWrites(tools: () async => tools);
    await itsToolsOpen(tester, store);
    final (store: _, :picture, :overlay, handAnew: _) = await standOn(
      tester,
      screen,
      [
        CompositeLeaf<CanvasStackRow>(
          CanvasActiveLayerRow(opacity: 1, frameKey: key, effects: [blurs]),
        ),
        const CompositeLeaf(
          CanvasLayerImageRequest(frameKey: over, opacity: 1),
        ),
      ],
      laidBy: store,
      penOnABlankCel: true,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    await lendBothClocks(tester, rounds: 2);
    expect(
      tools.composite.chainsAreToCome,
      isTrue,
      reason: '⛔premise: made with no chain laid',
    );
    final before = await shotOf(tester, screen);
    expect(onlyTheScreen(before), isFalse, reason: '⛔premise: it is shown');

    await aStep(tester, overlay, TileCoord(x: 0, y: 0));

    expect(
      store.patched,
      isNotEmpty,
      reason: '⛔premise: the step was to be written into the picture',
    );
    expect(differences(before, await shotOf(tester, screen)), isEmpty);
    expect(
      await settleAsync(
        tester,
        () async =>
            differences(before, await shotOf(tester, screen)).isNotEmpty,
      ),
      isTrue,
      reason: 'LIVENESS: the step is shown once they are compiled',
    );
    expect(debugKernelsCompiledHere, built);
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️관제 2026-11-11 00:28: 「컴파일이 실패한 뒤 … 고리가 영원히 돌거나 직전
  // 그림에 영원히 머문다. 실제 실패가 그 끝나지 않는 재시도로 가지 않는지」
  // — a compile that ends in an error ends the wait as one that ends well
  // does: it is said by name, once, and the frame is laid by its paint all
  // the same, which compiles what it runs or says why it cannot (as a frame
  // the driver refuses is said, `ScreenTexture.present`).

  /// The chains' compile a test ends in an error ([GpuComposite
  /// .debugChainsCompile]) — made in [zone], the zone of what waits for it:
  /// an error goes to no listener of another zone's.
  Completer<void> theChainsCompileToFail({Zone? zone}) {
    final failed = (zone ?? Zone.current).run(Completer<void>.new);
    GpuComposite.debugChainsCompile = () => failed.future;
    addTearDown(() => GpuComposite.debugChainsCompile = null);
    return failed;
  }

  testWidgets('a frame whose chain\'s kernels could not be compiled off '
      'this isolate: said by name, laid by its paint all the same, its '
      'place marked no more and nothing turning', (tester) async {
    theMarkStands();
    final (:tools, :built) = await toolsWhoseChainsAreToCome(tester);
    final failed = theChainsCompileToFail();
    final screen = GlobalKey();
    // No picture comes: what waits for the compile is the paint alone.
    final store = StoreLayingNothing(tools: () async => tools);
    await itsToolsOpen(tester, store);
    await standOn(tester, screen, inAFolder([blurs]), laidBy: store);
    await theMarkFollows(tester);
    expect(theMark, findsOneWidget, reason: '⛔premise: marked while it waits');
    expect(
      onlyTheScreen(await shotOf(tester, screen)),
      isTrue,
      reason: '⛔premise: nothing drawn yet',
    );

    final failure = StateError('the chains would not compile');
    failed.completeError(failure);
    // The word of it, then the paint it asks for.
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), same(failure));
    expect(
      await settleAsync(
        tester,
        () async => !onlyTheScreen(await shotOf(tester, screen)),
      ),
      isTrue,
      reason: 'LIVENESS: laid by its paint',
    );
    expect(
      debugKernelsCompiledHere,
      greaterThan(built),
      reason: 'compiled where the frame is run, as before any compiled ahead',
    );
    await theMarkFollows(tester);
    expect(theMark, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull, reason: 'said once');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a cut parked on whose picture waits for kernels that could '
      'not be compiled: its making fails once and is said by name, its '
      'store waits no more, its place is marked no more — and the frame is '
      'drawn as it stands', (tester) async {
    theMarkStands();
    final (:tools, built: _) = await toolsWhoseChainsAreToCome(tester);
    // What waits is the store's line, in no one's zone.
    final failed = theChainsCompileToFail(zone: Zone.root);
    final store = StoreTellingItsWrites(tools: () async => tools);
    await itsToolsOpen(tester, store);
    final saidToWait = <bool>[];
    store.waits.addListener(() => saidToWait.add(store.waitsForKernels));
    final screen = GlobalKey();
    final (store: _, :picture, overlay: _, handAnew: _) = await standOn(
      tester,
      screen,
      [
        CompositeGroup<CanvasStackRow>(
          children: const [
            CompositeLeaf(CanvasLayerImageRequest(frameKey: over, opacity: 1)),
          ],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: [blurs],
        ),
      ],
      laidBy: store,
      parked: true,
    );
    expect(
      await settleAsync(tester, () => store.waitsForKernels),
      isTrue,
      reason: 'LIVENESS: its line stands behind the compile',
    );
    await theMarkFollows(tester);
    expect(theMark, findsOneWidget, reason: '⛔premise: marked while it waits');

    final failure = StateError('the chains would not compile');
    failed.completeError(failure);

    expect(
      await settleAsync(
        tester,
        () async => !onlyTheScreen(await shotOf(tester, screen)),
      ),
      isTrue,
      reason: 'LIVENESS: drawn as it stands, its making given up',
    );
    expect(tester.takeException(), same(failure));
    expect(saidToWait, [true, false]);
    expect(store.bytesOf(picture), isNull, reason: 'no picture of it was made');
    expect(
      store.laid.where((key) => key == picture),
      hasLength(1),
      reason: 'asked for once: not made again and again',
    );
    await theMarkFollows(tester);
    expect(theMark, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull, reason: 'said once');
    await tester.pumpWidget(const SizedBox());
  });

  /// A canvas standing on a frame over a store whose tools are still to be
  /// opened, the app's engine open by then for the screen it shows through
  /// — and what opens them, or says they will not be: in no one's zone, as
  /// the app's are opened — an error goes to no listener of another zone's.
  Future<
    ({
      EngineFramePictureStore<FramePictureKey> store,
      Completer<EngineFrameTools> opened,
      EngineFrameTools tools,
    })
  >
  standingBeforeItsTools(WidgetTester tester) async {
    final tools = (await tester.runAsync(() => appEngineFrameTools))!;
    final opened = Zone.root.run(Completer<EngineFrameTools>.new);
    final store = StoreLayingNothing(tools: () => opened.future);
    await standOn(tester, GlobalKey(), inAFolder(const []), laidBy: store);
    await theMarkFollows(tester);
    return (store: store, opened: opened, tools: tools);
  }

  testWidgets('a frame whose engine\'s tools are still to be opened marks '
      'its place till they are, and nothing turns once they are', (
    tester,
  ) async {
    theMarkStands();
    final (:store, :opened, :tools) = await standingBeforeItsTools(tester);
    expect(theMark, findsOneWidget);

    await tester.runAsync(() {
      opened.complete(tools);
      return store.tools;
    });
    await theMarkFollows(tester);

    expect(theMark, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️유저 2026-11-11: 「캔버스든 타임라인이든 구분안두고 … 공용창 띄워서」 ·
  // gpu-canonical-store-Q16 「창 한가운데 하나」 — the app stands behind its
  // one wait window while it is held, and a place whose
  // frames wait meanwhile, as they do for their tools, turns no mark under
  // it.
  testWidgets('a place whose frames wait stands no mark while the app is '
      'held for its engine, and its own once the app is let go', (
    tester,
  ) async {
    theMarkStands();
    holdTheAppForItsEngine();
    addTearDown(debugLetTheAppGo);
    final (:store, :opened, :tools) = await standingBeforeItsTools(tester);
    expect(theMark, findsNothing);

    debugLetTheAppGo();
    await theMarkFollows(tester);
    expect(theMark, findsOneWidget, reason: 'its tools are still to come');

    await tester.runAsync(() {
      opened.complete(tools);
      return store.tools;
    });
    await theMarkFollows(tester);
    expect(theMark, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame whose engine would not open marks its place no more: '
      'nothing waits for tools that will not come', (tester) async {
    theMarkStands();
    final (:store, :opened, tools: _) = await standingBeforeItsTools(tester);
    expect(theMark, findsOneWidget, reason: '⛔premise: marked till then');

    opened.completeError(StateError('no engine'));
    expect(
      await settleAsync(tester, () => !store.toolsAreToCome),
      isTrue,
      reason: 'LIVENESS: found unable to open',
    );
    await theMarkFollows(tester);

    expect(theMark, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a canvas taken down with its place while it is marked says '
      'nothing to a place that is gone', (tester) async {
    theMarkStands();
    await standingBeforeItsTools(tester);
    expect(theMark, findsOneWidget, reason: '⛔premise: marked');

    await tester.pumpWidget(const SizedBox());

    expect(tester.takeException(), isNull);
  });

  /// A cut parked on: one row, shown whole.
  const parkedOn = <CompositeNode<CanvasStackRow>>[
    CompositeLeaf(CanvasLayerImageRequest(frameKey: over, opacity: 1)),
  ];

  // The store's line stands behind kernels still to be compiled
  // ([EngineFramePictureStore.waitsForKernels]): the place is marked where
  // nothing of the frame is drawn till its picture is there, and not where
  // the frame is drawn as it stands meanwhile — it is on the screen.
  for (final (name, nodesOf, parked, marked) in [
    ('a canvas standing on it', () => inAFolder(const []), false, false),
    ('a cut parked on, shown whole', () => parkedOn, true, true),
    (
      'a canvas standing on it, where it waits for a plugin besides',
      () => inAFolder([aPlugin(ShiftingFxPlugin(by: 2))]),
      false,
      true,
    ),
  ]) {
    testWidgets('a frame whose picture is on its way behind kernels still to '
        'be compiled, $name: its place '
        '${marked ? 'marked while they are' : 'not marked'}', (tester) async {
      theMarkStands();
      final store = _OnItsWayAndTold();
      await itsToolsOpen(tester, store);
      await standOn(
        tester,
        GlobalKey(),
        nodesOf(),
        laidBy: store,
        parked: parked,
      );
      await theMarkFollows(tester);
      expect(theMark, findsNothing, reason: 'on its way alone marks nothing');

      store.said.value = true;
      await theMarkFollows(tester);
      expect(theMark, marked ? findsOneWidget : findsNothing);

      store.said.value = false;
      await theMarkFollows(tester);
      expect(theMark, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a cut parked on whose picture is there, its store\'s line '
      'behind kernels still to be compiled: its place not marked', (
    tester,
  ) async {
    theMarkStands();
    final store = _MadeAndTold();
    await itsToolsOpen(tester, store);
    final (store: _, :picture, overlay: _, handAnew: _) = await standOn(
      tester,
      GlobalKey(),
      parkedOn,
      laidBy: store,
      parked: true,
    );
    expect(
      await settleAsync(tester, () => store.bytesOf(picture) != null),
      isTrue,
      reason: 'LIVENESS: its picture is made',
    );
    await lendBothClocks(tester, rounds: 2);

    store.said.value = true;
    await theMarkFollows(tester);

    expect(theMark, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  // 🚨A MAKING THAT THREW IS NOT ASKED FOR AGAIN (🗣️관제 2026-11-11: 「실제
  // 실패가 그 끝나지 않는 재시도로 가지 않는지」). A screen that draws nothing
  // of its frame till its picture is there asked for the picture again the
  // moment its making had thrown, for as long as it threw, and said so by
  // name each time. It is drawn as its cels stand, as a frame the warmer's
  // making threw at is (`FramePictures.noteFailure`, 2026-10-24: 「a frame
  // whose making threw is drawn as its cels stand」).
  testWidgets('a cut parked on whose picture\'s making throws: asked for '
      'once, said by name once, and drawn as it stands', (tester) async {
    final failure = StateError('the driver refused');
    final store = StoreWhoseLaysThrow(failure);
    await itsToolsOpen(tester, store);
    final screen = GlobalKey();
    await standOn(tester, screen, parkedOn, laidBy: store, parked: true);

    expect(
      await settleAsync(
        tester,
        () async => !onlyTheScreen(await shotOf(tester, screen)),
      ),
      isTrue,
      reason: 'LIVENESS: drawn as it stands',
    );
    await lendBothClocks(tester, rounds: 4);

    expect(store.laid, hasLength(1));
    expect(tester.takeException(), same(failure));
    expect(tester.takeException(), isNull, reason: 'said once');
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  // 🚨Card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas:
  // 「알림이 한 번 뜬 뒤로는 앱이 말없이 앞 그림에 멈춘다」. ⚠️Its making is
  // its own here: under the app a warmer makes the frame too, and notes it.
  testWidgets('a cut parked on whose picture the graphics device refused says '
      'so in its place, by why, for as long as it stands there', (
    tester,
  ) async {
    final refused = GpuRefused('a job too large');
    final store = StoreWhoseLaysThrow(refused);
    await itsToolsOpen(tester, store);
    final screen = GlobalKey();
    await standOn(tester, screen, parkedOn, laidBy: store, parked: true);
    final place = FrameWaitPlace.of(
      tester.element(find.byType(FramePictureView)),
    )!;

    expect(
      await settleAsync(tester, () => place.refused.value.isNotEmpty),
      isTrue,
    );
    expect(place.refused.value.single.why, same(refused));
    expect(tester.takeException(), same(refused));

    // The place stays; its frame goes.
    await tester.pumpWidget(
      onAScreen(screen, size: viewSize, under: under, view: const SizedBox()),
    );
    await tester.pump();
    expect(place.refused.value, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️the-standing-canvas-composes-a-frame-twice-before-its-picture-Q7 =
  // blank (유저 2026-11-18): a file just opened stands bare till its first
  // frame's picture comes — nothing of it drawn meanwhile, so its place is
  // marked while that picture waits behind kernels still to be compiled,
  // as a cut parked on is (gpu-canonical-store-Q12).
  testWidgets('a file just opened, its first frame bare till its picture '
      'comes, marks its place while the picture waits behind kernels still '
      'to be compiled', (tester) async {
    theMarkStands();
    final store = _OnItsWayAndTold();
    await itsToolsOpen(tester, store);
    final screen = GlobalKey();
    await standOn(tester, screen, parkedOn, laidBy: store, justOpened: true);
    store.said.value = true;
    await theMarkFollows(tester);

    expect(theMark, findsOneWidget);
    expect(onlyTheScreen(await shotOf(tester, screen)), isTrue);

    store.said.value = false;
    await theMarkFollows(tester);
    expect(theMark, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame taken down while its place is marked marks it no '
      'more, and hears its store no more', (tester) async {
    theMarkStands();
    final store = _OnItsWayAndTold();
    await itsToolsOpen(tester, store);
    final screen = GlobalKey();
    await standOn(tester, screen, parkedOn, laidBy: store, parked: true);
    store.said.value = true;
    await theMarkFollows(tester);
    expect(theMark, findsOneWidget, reason: '⛔premise: marked');
    expect(store.said.isHeard, isTrue, reason: '⛔premise: heard');

    // The place stays; its frame goes.
    await tester.pumpWidget(
      onAScreen(screen, size: viewSize, under: under, view: const SizedBox()),
    );
    await theMarkFollows(tester);

    expect(theMark, findsNothing);
    expect(store.said.isHeard, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame handed another store\'s pictures marks its place by '
      'that store — its tools till they are opened, then its line — and '
      'hears the one it had no more', (tester) async {
    theMarkStands();
    final tools = (await tester.runAsync(() => appEngineFrameTools))!;
    final opened = Completer<EngineFrameTools>();
    final had = _OnItsWayAndTold();
    final handed = _OnItsWayAndTold(tools: () => opened.future);
    addTearDown(handed.dispose);
    await itsToolsOpen(tester, had);
    final (store: _, picture: _, overlay: _, :handAnew) = await standOn(
      tester,
      GlobalKey(),
      parkedOn,
      laidBy: had,
      parked: true,
    );
    await theMarkFollows(tester);
    expect(theMark, findsNothing, reason: '⛔premise: not marked');
    expect(had.said.isHeard, isTrue, reason: '⛔premise: heard');

    await handAnew(null, handed);
    await theMarkFollows(tester);

    expect(had.said.isHeard, isFalse);
    expect(theMark, findsOneWidget, reason: 'its tools are still to be opened');

    await tester.runAsync(() {
      opened.complete(tools);
      return handed.tools;
    });
    await theMarkFollows(tester);
    expect(theMark, findsNothing, reason: 'opened, and its line waits not');

    handed.said.value = true;
    await theMarkFollows(tester);
    expect(theMark, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

/// Says its line waits for kernels still to be compiled
/// ([EngineFramePictureStore.waitsForKernels]) when a test has it say so
/// ([said]).
mixin _ToldToSayItWaits on EngineFramePictureStore<FramePictureKey> {
  final _Said said = _Said();

  @override
  bool get waitsForKernels => said.value;

  @override
  Listenable get waits => _news;
  late final Listenable _news = Listenable.merge([super.waits, said]);
}

/// What a store told to says ([_ToldToSayItWaits]), and whether any view
/// hears it.
class _Said extends ValueNotifier<bool> {
  _Said() : super(false);

  bool get isHeard => hasListeners;
}

/// A store whose lays stay on their way.
class _OnItsWayAndTold = StoreLayingNothing with _ToldToSayItWaits;

/// A store whose pictures are made.
class _MadeAndTold = StoreTellingItsWrites with _ToldToSayItWaits;

/// A plugin that moves every pixel right by one more than the frame it
/// is run at: what it makes at one moment is not what it makes at another.
/// Hands its input back where a pixel of it is [colour]; fails elsewhere.
final class _DrawsOverTheStroke implements FxPluginRunner {
  _DrawsOverTheStroke(this.colour);

  final List<int> colour;

  @override
  Future<void>? get toCome => null;

  @override
  bool get readsTheMoment => true;

  @override
  FxPluginReach? reach(
    Float64List values,
    FxPluginMoment moment,
    CanvasSize paper,
  ) => evenFxPluginReach(0);

  @override
  Future<FxPluginMade?> render({
    required FxPluginInput input,
    required Float64List values,
    required FxPluginMoment moment,
    FxPluginSince? since,
  }) async {
    final pixels = fxPluginInputPixels(input);
    if (pixels == null) {
      return null;
    }
    for (var at = 0; at < pixels.length; at += 4) {
      if (pixels[at] == colour[0] &&
          pixels[at + 1] == colour[1] &&
          pixels[at + 2] == colour[2] &&
          pixels[at + 3] == colour[3]) {
        return (tiles: fxPluginTilesOf(input, pixels), far: 0);
      }
    }
    return null;
  }

  @override
  void close() {}

  @override
  bool get closed => false;
}

final class _ShiftsByItsFrame implements FxPluginRunner {
  int renders = 0;

  @override
  Future<void>? get toCome => null;

  @override
  bool get readsTheMoment => true;

  @override
  FxPluginReach? reach(
    Float64List values,
    FxPluginMoment moment,
    CanvasSize paper,
  ) => evenFxPluginReach(moment.frameIndex + 1);

  @override
  Future<FxPluginMade?> render({
    required FxPluginInput input,
    required Float64List values,
    required FxPluginMoment moment,
    FxPluginSince? since,
  }) {
    renders += 1;
    return ShiftingFxPlugin(
      by: moment.frameIndex + 1,
    ).render(input: input, values: values, moment: moment);
  }

  @override
  void close() {}

  @override
  bool get closed => false;
}

/// A store whose writes through a frame's plugins go on when let
/// ([letOneGo]), saying what each was asked and whether it went in.
class _WritesWhenLet extends EngineFramePictureStore<FramePictureKey> {
  _WritesWhenLet() : super(tools: () => appEngineFrameTools);

  final List<({Rect rect, Completer<void> go})> asked = [];
  final List<bool> went = [];

  /// Where the last patch that went in left its picture.
  FramePictureKey? lastTo;
  int _let = 0;
  bool _allGo = false;

  void letOneGo() => asked[_let++].go.complete();

  void letAllGo() {
    _allGo = true;
    while (_let < asked.length) {
      letOneGo();
    }
  }

  @override
  Future<FramePictureKey?> patchThrough({
    required WriteThrough<FramePictureKey>? Function() into,
    EngineChainHolds? holds,
  }) async {
    final go = Completer<void>();
    asked.add((rect: into()!.rect, go: go));
    if (_allGo) {
      letOneGo();
    }
    await go.future;
    final did = await super.patchThrough(into: into, holds: holds);
    went.add(did != null);
    lastTo = did ?? lastTo;
    return did;
  }
}
