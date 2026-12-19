import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/native/engine_frame_tools.dart' show EngineFrameTools;
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart'
    show PromotedStrokeTile;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/picture_writes.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart'
    show FramePictureKey;
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/an_effect_sampled.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/settle_async.dart';

/// 🔬F-620 (S5_BA cut 352, 2026-11-19): a value dragged on the canvas — a
/// cel number's box, a lane's colour wheel — moved the frame's key at each
/// value, and the canvas composed the frame twice a value: drawn as it
/// stands, and again as its key's picture. The frame drawn as it stands is
/// kept as that picture where it is the one the store would lay — every
/// cel in hand, the live rows showing nothing no cel stores — and the
/// store lays it where it is not, as ever.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: 2 * tileSize);
  const viewSize = Size(3.0 * tileSize, 2.5 * tileSize);
  const fill = [0x30, 0x60, 0x90, 0xFF];
  const under = Color(0xFF203040);
  final view = CanvasViewport(panX: tileSize / 2, panY: tileSize / 4);
  const world = Rect.fromLTWH(0, 0, 2.0 * tileSize, 2.0 * tileSize);

  BrushFrameKey celOf(String layer) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    frameId: const FrameId('f'),
  );
  final inked = celOf('inked');
  final empty = celOf('empty');
  // Kept in the file, and read by no one.
  final unread = celOf('unread');
  final cut = Cut(
    id: inked.cutId,
    name: 'Cut',
    duration: 1,
    canvasSize: canvasSize,
    layers: [
      for (final cel in [inked, empty, unread])
        Layer(
          id: cel.layerId,
          name: 'Layer',
          frames: [Frame(id: cel.frameId, duration: 1)],
          timeline: {0: TimelineExposure.drawing(cel.frameId, length: 1)},
        ),
    ],
  );
  final frame = (
    cut: cut,
    frameIndex: 0,
    paintPaper: false,
    ghosts: FrameGhosts.none,
  );
  final screen = GlobalKey();

  BitmapTile tileOf(List<int> colour) => BitmapTile(
    size: tileSize,
    pixels: Uint8List.fromList([
      for (var at = 0; at < tileSize * tileSize; at += 1) ...colour,
    ]),
  );

  /// The tree a canvas stands: [drawn] as stored at [opacity] — the value
  /// a hand drags — in a folder of its own where it is [blurred], and the
  /// row a pen is on over [empty].
  List<CompositeNode<CanvasStackRow>> treeOf({
    double opacity = 1,
    BrushFrameKey? drawn,
    bool blurred = false,
  }) {
    final row = CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(frameKey: drawn ?? inked, opacity: opacity),
    );
    return [
      if (blurred)
        CompositeGroup<CanvasStackRow>(
          children: [row],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: [
            fx(EffectKind.blur, {'blurriness': 3}),
          ],
        )
      else
        row,
      CompositeLeaf<CanvasStackRow>(
        CanvasActiveLayerRow(opacity: 1, frameKey: empty),
      ),
    ];
  }

  BitmapSurface aCelOf(List<int> colour) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      for (var ty = 0; ty < 2; ty += 1)
        for (var tx = 0; tx < 2; tx += 1)
          TileCoord(x: tx, y: ty): tileOf(colour),
    },
  );

  /// A canvas's run over the cels kept in a file, its store saying what it
  /// laid, on a file put on screen already; the row a pen is on drawn by a
  /// painter whose stroke on its way is [overlay].
  ({StackRun run, StoreTellingItsWrites store, LiveRows live}) standing(
    ActiveStrokeOverlayModel overlay,
  ) {
    final cels = BrushFrameStore();
    keepInAFile(cels, {
      inked: aCelOf(fill),
      unread: aCelOf(const [0x90, 0x30, 0x60, 0xFF]),
    });
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    final store = StoreTellingItsWrites();
    addTearDown(store.dispose);
    final run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => treeOf(),
    );
    run.pictures.putOnScreen();
    return (
      run: run,
      store: store,
      live: (
        activeSurfacePainter: BitmapSurfacePainter(
          surface: BitmapSurface(canvasSize: canvasSize, tileSize: tileSize),
          overlayModel: overlay,
          showTransparentBackground: false,
          lineage: 'a-frame-drawn-as-it-stands-is-kept',
        ),
        floatOverlay: null,
        liftedRows: const {},
      ),
    );
  }

  ActiveStrokeOverlayModel anOverlay() {
    final overlay = ActiveStrokeOverlayModel(tileSize: tileSize)
      ..preBlendBase = BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
      );
    addTearDown(overlay.dispose);
    return overlay;
  }

  Widget shown(
    StackRun run,
    LiveRows live,
    List<CompositeNode<CanvasStackRow>> nodes, {
    DemandedPicture? at,
  }) => onAScreen(
    screen,
    size: viewSize,
    under: under,
    view: standingOn(
      run,
      picture: at ?? frame,
      nodes: nodes,
      viewport: view,
      live: live,
    ),
  );

  /// The cel read into hand, and the engine's tools open: a paint lays the
  /// frame from the first.
  Future<void> theCelsRead(WidgetTester tester, StackRun run) async {
    await itsToolsOpen(tester, run.pictures.store);
    await tester.runAsync(() => run.pictures.readInStack(treeOf(), frame));
    expect(
      run.pictures.allInHand(treeOf(), frame),
      isTrue,
      reason: '⛔premise: the cel is in hand',
    );
  }

  /// [tree] handed to the canvas, and its key once its picture is there.
  Future<FramePictureKey> handed(
    WidgetTester tester,
    ({StackRun run, StoreTellingItsWrites store, LiveRows live}) standing,
    List<CompositeNode<CanvasStackRow>> tree, {
    DemandedPicture? at,
  }) async {
    await tester.pumpWidget(shown(standing.run, standing.live, tree, at: at));
    final key = standing.run.pictures.keyOfStack(tree, at ?? frame);
    expect(
      await settleAsync(tester, () => standing.store.holds(key)),
      isTrue,
      reason: 'LIVENESS: the frame has its picture',
    );
    await tester.pump();
    return key;
  }

  testWidgets('🚨a value dragged on a drawn row: each frame drawn as it '
      'stands is kept as its key\'s picture, and the store lays none of '
      'them again — the first, painted before its screen had a texture to '
      'lay it on, it lays as ever', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    final first = await handed(tester, canvas, treeOf());
    expect(canvas.store.laid, [first], reason: 'made once it was painted');
    // As the frame statistics count it (PictureWrites, H67).
    MeasurementMode.debugWindow.value = true;
    addTearDown(MeasurementMode.reset);
    final before = PictureWrites.counted;

    for (final opacity in [0.75, 0.5, 0.25]) {
      final tree = treeOf(opacity: opacity);
      final key = await handed(tester, canvas, tree);
      expect(
        pixelsOfPicture(canvas.store.peek(key)!, world),
        pixelsOfFrame(canvas.run.pictures.drawingNow(tree, frame).frame, world),
        reason: 'what is kept is the frame the store would lay ($opacity)',
      );
    }

    expect(canvas.store.laid, [first], reason: 'each value kept as it stood');
    expect(
      PictureWrites.counted.whole - before.whole,
      3,
      reason: 'each value laid whole on the view\'s own screen',
    );
    await tester.pumpWidget(const SizedBox());
  });

  // 🔬A blur value dragged 60 steps on S5_BA cut 352 held 3.6 GB of the
  // values passed over (card a-blur-value-drag-grows-memory-by-gigabytes,
  // Surface, 2026-11-20): each value drawn as it stands is laid whole for
  // the canvas, which stands on that alone (`EngineChainHolds.settleOnce`).
  testWidgets('🚨a value dragged on a blurred folder: the canvas holds the '
      'folder as it stands at the value now alone', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    final holds = canvas.run.pictures.heldNodes;
    Future<int> heldOnceWeighed() async {
      final weighed = Completer<void>();
      holds.onceWeighed(weighed.complete);
      await tester.runAsync(() => weighed.future);
      return holds.heldBytes;
    }

    await handed(tester, canvas, treeOf(blurred: true));
    final one = await heldOnceWeighed();
    expect(one, greaterThan(0), reason: '⛔premise: the folder is held');

    for (final opacity in [0.75, 0.5, 0.25]) {
      await handed(tester, canvas, treeOf(opacity: opacity, blurred: true));
    }

    expect(
      canvas.store.laid,
      hasLength(1),
      reason: '⛔premise: each value drawn as it stands',
    );
    expect(await heldOnceWeighed(), one, reason: 'the values passed over');
    await tester.pumpWidget(const SizedBox());
  });

  // 🔬A blur value dragged 180 steps over S5_BA cut 352 held a picture of
  // every value passed over — the store 444 → 4,088 MB, none let go 4 s
  // after the release (card an-effect-drag-fills-the-frame-pictures-line,
  // 2026-12-17, test VM).
  testWidgets('🚨a value dragged: the picture of each value passed over is '
      'let go as the canvas leaves it — one picture a frame — but where '
      'another screen holds it', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    final first = await handed(tester, canvas, treeOf());
    // Shown on another screen too.
    canvas.store.retainPin(first);
    addTearDown(() => canvas.store.releasePin(first));

    final passed = [
      for (final opacity in [0.75, 0.5, 0.25])
        await handed(tester, canvas, treeOf(opacity: opacity)),
    ];

    expect(
      [for (final key in passed) canvas.store.holds(key)],
      [false, false, true],
      reason: 'the values passed over let go, the one shown held',
    );
    expect(
      canvas.store.holds(first),
      isTrue,
      reason: 'one another screen holds stays',
    );
    await tester.pumpWidget(const SizedBox());
    expect(
      canvas.store.holds(passed.last),
      isTrue,
      reason: 'a screen that goes leaves its frame as it is',
    );
  });

  // 검증/메인PC 12-17: the value taken from the store as it is (`_take`)
  // and the frame drawn as it stands (`_standAsStored`) leave the picture
  // shown before as a value kept as it stood does.
  testWidgets('🚨a value another screen holds already: the canvas takes it '
      'from the store, and the picture it leaves for it is let go', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    await handed(tester, canvas, treeOf());
    final other = await handed(tester, canvas, treeOf(opacity: 0.5));
    // Shown on another screen too, while the canvas goes back.
    canvas.store.retainPin(other);
    final left = await handed(tester, canvas, treeOf());
    canvas.store.releasePin(other);

    expect(
      await handed(tester, canvas, treeOf(opacity: 0.5)),
      other,
      reason: '⛔premise: the value the store held, taken',
    );
    expect(canvas.store.holds(left), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a value whose making gave up, drawn as it stands: the '
      'picture the canvas leaves for it is let go', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    final first = await handed(tester, canvas, treeOf());
    final tree = treeOf(opacity: 0.5);
    canvas.run.pictures.noteFailureAt(
      canvas.run.pictures.keyOfStack(tree, frame),
      cels: const [],
    );

    await tester.pumpWidget(shown(canvas.run, canvas.live, tree));
    await tester.pump();

    expect(canvas.store.holds(first), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a frame the canvas itself gave up on for a cel refused this '
      'moment is made once that cel reads', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    final pictures = canvas.run.pictures;
    await itsToolsOpen(tester, pictures.store);
    final cels = pictures.layerImages.frameStore;
    final kept = File(cels.bakedSnapshotForSave().cold[unread]!.filePath);
    final away = kept.renameSync('${kept.path}.away');
    final tree = treeOf(drawn: unread);
    final key = pictures.keyOfStack(tree, frame);
    final reported = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = reported);
    await tester.pumpWidget(shown(canvas.run, canvas.live, tree));
    expect(
      await settleAsync(tester, () => pictures.gaveUpAt(key)),
      isTrue,
      reason: '⛔premise: its own making threw',
    );
    FlutterError.onError = reported;

    away.renameSync(kept.path);
    // As the app reads it again: the store, then its note taken back.
    expect(cels.bakedSurfaceOrNull(unread), isNotNull);
    pictures.layerImages.unreadable.clear(unread);

    expect(pictures.keyOfStack(tree, frame), key, reason: 'the cel it was');
    expect(await handed(tester, canvas, tree), key);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame left for another frame is left as it is: its window '
      'is the line\'s to keep', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    final first = await handed(tester, canvas, treeOf());

    final next = await handed(
      tester,
      canvas,
      treeOf(opacity: 0.5),
      at: (
        cut: cut,
        frameIndex: 1,
        paintPaper: false,
        ghosts: FrameGhosts.none,
      ),
    );

    expect(next, isNot(first), reason: '⛔premise: another picture');
    expect(canvas.store.holds(first), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a frame whose cels are still in their file is laid by the '
      'store — it stands without them meanwhile', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    final first = await handed(tester, canvas, treeOf());
    canvas.store.laid.clear();
    // The row shows a cel no one read yet.
    final tree = treeOf(drawn: unread);
    expect(
      canvas.run.pictures.allInHand(tree, frame),
      isFalse,
      reason: '⛔premise: the cel is in its file',
    );

    final key = await handed(tester, canvas, tree);

    expect(key, isNot(first), reason: '⛔premise');
    expect(canvas.store.laid, [key]);
    await tester.pumpWidget(const SizedBox());
  });

  // 🔬Cut 23 (보드/인프라 12-18, card a-stroke-wipes-the-paint-of-a-tile-it-
  // ends-in): a drawing linked to a name another holds stood its rider's
  // cel in no hand — a look held it, the band's walk — and the canvas's
  // read took it from the look before the frame was asked of. Asked then,
  // the frame stood without it was kept under the key that signs it, and
  // the rider's paint stayed off the canvas till a stroke laid its block.
  testWidgets('🚨a frame stood without a cel its read takes in at once is '
      'laid by the store — not kept as it stood', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    await handed(tester, canvas, treeOf());
    canvas.store.laid.clear();
    final looked = await tester.runAsync(
      () => canvas.run.pictures.layerImages.frameStore.lookAhead(
        unread,
        canvasSize: canvasSize,
      ),
    );
    final tree = treeOf(drawn: unread);
    expect(looked, isNotNull, reason: '⛔premise: a look holds the cel');
    expect(
      canvas.run.pictures.allInHand(tree, frame),
      isFalse,
      reason: '⛔premise: in no hand of the canvas\'s',
    );

    final key = await handed(tester, canvas, tree);

    expect(
      pixelsOfPicture(canvas.store.peek(key)!, world),
      pixelsOfFrame(canvas.run.pictures.drawingNow(tree, frame).frame, world),
      reason: 'the picture under the key is the frame of the cels it signs',
    );
    expect(canvas.store.laid, [key], reason: 'the store laid it');
    // Held to here: a look holds its cel only while its asker does.
    expect(looked, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  void aStepShown(ActiveStrokeOverlayModel overlay) =>
      overlay.showResultTiles([
        PromotedStrokeTile(
          TileCoord(x: 0, y: 0),
          tileOf(const [0xFF, 0x00, 0x00, 0xFF]),
          1,
        ),
      ]);

  testWidgets('🚨a value handed while a step is on its way: the frame stands '
      'with the step, which is no part of the key\'s picture — the store '
      'lays it as the cels store it', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final overlay = anOverlay();
    final canvas = standing(overlay);
    await theCelsRead(tester, canvas.run);
    await handed(tester, canvas, treeOf());
    aStepShown(overlay);
    await lendBothClocks(tester, rounds: 2);
    canvas.store.laid.clear();
    final tree = treeOf(opacity: 0.5);

    await tester.pumpWidget(shown(canvas.run, canvas.live, tree));
    final key = canvas.run.pictures.keyOfStack(tree, frame);
    expect(
      await settleAsync(tester, () => canvas.store.laid.contains(key)),
      isTrue,
      reason: 'the frame as it stands holds the step: the store lays the '
          'frame instead',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a step come before the GPU is through with the frame stood: '
      'the screen holds the step by then — the store lays the key', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final overlay = anOverlay();
    final canvas = standing(overlay);
    await theCelsRead(tester, canvas.run);
    await handed(tester, canvas, treeOf());
    canvas.store.laid.clear();
    final tree = treeOf(opacity: 0.5);

    // Stood on and laid with nothing on its way — the GPU not through with
    // it while the test's clock runs ...
    await tester.pumpWidget(shown(canvas.run, canvas.live, tree));
    // ... and laid again with a step.
    aStepShown(overlay);
    await tester.pump();
    final key = canvas.run.pictures.keyOfStack(tree, frame);
    expect(
      await settleAsync(tester, () => canvas.store.laid.contains(key)),
      isTrue,
      reason: 'the first composition is not what the screen holds',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a screen let go of before the GPU is through with the frame '
      'stood on it is kept as no picture — the store lays the key', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final canvas = standing(anOverlay());
    await theCelsRead(tester, canvas.run);
    await handed(tester, canvas, treeOf());
    canvas.store.laid.clear();
    final tree = treeOf(opacity: 0.5);
    final key = canvas.run.pictures.keyOfStack(tree, frame);

    // Stood on, the GPU not through with it while the test's clock runs ...
    await tester.pumpWidget(shown(canvas.run, canvas.live, tree));
    // ... when the engine's tools go, and the screen with them.
    canvas.store.letGoWithItsTools();
    // Its composition comes with no frame painted since: nothing stood anew.
    final came = await tester.runAsync(
      () => pollUntil(() {
        turnThePumpedClock(tester);
        return canvas.store.laid.contains(key) || canvas.store.holds(key);
      }),
    );

    expect(came, isTrue, reason: 'LIVENESS: its composition came');
    expect(
      canvas.store.laid,
      contains(key),
      reason: 'the screen the frame stood on went with the tools',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the store keeps no screen under a key it has a picture of, or '
      'lays one of: one picture a key', (tester) async {
    final (:run, :store, live: _) = standing(anOverlay());
    await theCelsRead(tester, run);
    final EngineFrameTools(:composite, :letters) = store.toolsOpen!;
    final key = run.pictures.keyOfStack(treeOf(), frame);
    final drawn = run.pictures.drawingNow(treeOf(), frame).frame;
    final screen = EngineStackScreen(composite, letters);

    final onItsWay = store.lay(key, drawn);
    expect(store.keepLaid(key, screen), isNull, reason: 'one on its way');
    await tester.runAsync(() => onItsWay);
    expect(store.holds(key), isTrue, reason: '⛔premise: laid');
    expect(store.keepLaid(key, screen), isNull, reason: 'one there');

    final another = run.pictures.keyOfStack(treeOf(opacity: 0.5), frame);
    expect(
      store.keepLaid(another, screen),
      isNotNull,
      reason: '⛔CONTROL: a key with none is kept',
    );
    expect(store.holds(another), isTrue);
  });
}
