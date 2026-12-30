import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuSheets;
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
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
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/screen_texture.dart' show ScreenTexture;
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/viewport_canvas_transform.dart'
    show renderSnappedViewport;
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show PicturesLeftUp, debugOpenEngineScreen;
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/a_shown_surface.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/settle_async.dart';

/// 🚨★★★THE CANVAS'S PICTURE STANDS TILL THE SCREEN THAT TAKES ITS PLACE
/// PUTS ONE UP (F-599, 유저 2026-11-16: the conte's run showed a black
/// frame on the canvas at every cut it crossed; F-365-Q2 「컷을 넘을 때도
/// 직전 그림을 남기고」). A screen made anew has no texture at its first
/// paint, and none of its frames finished for a few after: the floor under
/// it showed. The picture handed on is the canvas's own, on its paper —
/// never one off it (the ghosts over the frame, a track over the stage).
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: 2 * tileSize);
  const viewSize = Size(3.0 * tileSize, 2.5 * tileSize);
  const fill = [0x30, 0x60, 0x90, 0xFF];
  const other = [0x90, 0x30, 0x60, 0xFF];
  const under = Color(0xFF203040);
  const underRgba = [0x20, 0x30, 0x40, 0xFF];
  final view = CanvasViewport(panX: tileSize / 2, panY: tileSize / 4);

  const inked = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('inked'),
    pictureId: PictureId.first(FrameId('f')),
  );
  final cut = Cut(
    id: inked.cutId,
    name: 'Cut',
    duration: 1,
    canvasSize: canvasSize,
    layers: [
      Layer(
        id: inked.layerId,
        name: 'Layer',
        frames: [Frame(id: inked.pictureId.cel, duration: 1)],
        timeline: {0: TimelineExposure.drawing(inked.pictureId.cel, length: 1)},
      ),
    ],
  );
  DemandedPicture frameOf({required bool paper}) => (
    cut: cut,
    frameIndex: 0,
    paintPaper: paper,
    ghosts: FrameGhosts.none,
  );
  final screen = GlobalKey();

  List<CompositeNode<CanvasStackRow>> treeOf() => [
    const CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(frameKey: inked, opacity: 1),
    ),
  ];

  /// The frame's picture, its cel all [colour].
  StackRun aRunOf(List<int> colour) {
    final cels = BrushFrameStore();
    keepInAFile(cels, {
      inked: BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
        tiles: {
          for (var ty = 0; ty < 2; ty += 1)
            for (var tx = 0; tx < 2; tx += 1)
              TileCoord(x: tx, y: ty): BitmapTile(
                size: tileSize,
                pixels: Uint8List.fromList([
                  for (var at = 0; at < tileSize * tileSize; at += 1)
                    ...colour,
                ]),
              ),
        },
      ),
    });
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    return runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => treeOf(),
    );
  }

  final LiveRows live = (
    activeSurfacePainter: BitmapSurfacePainter(
      surface: BitmapSurface(canvasSize: canvasSize, tileSize: tileSize),
      showTransparentBackground: false,
      lineage: 'a-screen-taking-the-place',
    ),
    floatOverlay: null,
    liftedRows: const {},
  );

  /// The canvas, one screen on it: [run]'s, by [key] — on its paper where
  /// [paper] says, as the canvas's own picture is — through [through]
  /// where a test names a view, carrying what is drawn over the canvas
  /// where [carries] says, as the editing canvas's does — [size] big where
  /// a test names one.
  Widget theCanvas(
    StackRun run,
    Key key, {
    required PictureUpView pictureUp,
    required PicturesLeftUp leftUp,
    bool paper = true,
    CanvasViewport? through,
    bool carries = false,
    Size size = viewSize,
    CanvasStand? stood,
  }) => onAScreen(
    screen,
    size: size,
    under: under,
    view: PictureUpViewScope(
      view: pictureUp,
      together: PicturesUpTogether(),
      picturesLeftUp: leftUp,
      child: standingOn(
        run,
        key: key,
        picture: frameOf(paper: paper),
        nodes: treeOf(),
        viewport: through ?? view,
        live: live,
        carriesTheOverlays: carries,
        stood: stood,
      ),
    ),
  );

  List<int> onThePage(Shot shot) {
    const x = tileSize * 5 ~/ 4;
    const y = tileSize * 3 ~/ 4;
    final at = (y * shot.width + x) * 4;
    return shot.rgba.sublist(at, at + 4);
  }

  Future<void> upIn(WidgetTester tester, StackRun run, {bool paper = true}) =>
      settleAsync(
        tester,
        () => run.pictures.allInHand(treeOf(), frameOf(paper: paper)),
      ).then((inHand) async {
        expect(inHand, isTrue, reason: 'LIVENESS: the cel is read');
        // A screen of a file just opened stands bare till its frame's
        // picture comes, in real time: waited for, not given rounds — two
        // were what the Surface needed and too few on lavapipe (the-bundle-
        // pr-ci-is-red-on-two-frame-screen-tests-on-linux).
        await theFrameIsShown(tester);
      });

  testWidgets('🚨a screen that takes the place of the canvas\'s picture '
      'stands on the picture left up till it has put one up', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictureUp = PictureUpView();
    addTearDown(pictureUp.dispose);
    final leftUp = PicturesLeftUp();
    final first = aRunOf(fill);
    final next = aRunOf(other);
    final canvas = FrameOnCanvas();
    addTearDown(canvas.dispose);
    await tester.pumpWidget(
      theCanvas(
        first,
        const ValueKey('first'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        stood: (canvas: canvas, stand: 'first', carried: false),
      ),
    );
    await upIn(tester, first);
    expect(
      onThePage(await shotOf(tester, screen)),
      fill,
      reason: '⛔premise: the first screen shows its picture',
    );
    expect(
      GpuSheets.debugLive,
      1,
      reason: 'its frames are drawn from the sheets its texture keeps '
          '(ScreenTexture.sheetsOn)',
    );
    final oneScreen = ScreenTexture.liveBytes;

    await tester.pumpWidget(
      theCanvas(
        next,
        const ValueKey('next'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        stood: (canvas: canvas, stand: 'next', carried: false),
      ),
    );
    expect(
      onThePage(await shotOf(tester, screen)),
      fill,
      reason: 'the screen made anew has put none up: the picture left up '
          'stands — not the floor under it',
    );
    expect(
      standsOn(canvas),
      ('first', onItsWay: true),
      reason: 'and the playhead where it stood for it (D7-2-Q4)',
    );
    expect(
      ScreenTexture.liveBytes,
      oneScreen,
      reason: 'on the texture left up, its own from here: none is opened '
          'beside it (EngineScreenTexture.took)',
    );

    await upIn(tester, next);
    expect(
      onThePage(await shotOf(tester, screen)),
      other,
      reason: 'up, the screen shows its own, and the picture left up goes',
    );
    expect(standsOn(canvas), ('next', onItsWay: false));
    expect(
      ScreenTexture.liveBytes,
      oneScreen,
      reason: 'up, the picture left up is freed — not kept till the screen '
          'goes',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨what is drawn over the canvas stands with the picture a '
      'screen took the place of — drawn through another zoom — till its own '
      'is up', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictureUp = PictureUpView();
    addTearDown(pictureUp.dispose);
    final leftUp = PicturesLeftUp();
    final first = aRunOf(fill);
    final next = aRunOf(other);
    await tester.pumpWidget(
      theCanvas(
        first,
        const ValueKey('first'),
        pictureUp: pictureUp,
        leftUp: leftUp,
      ),
    );
    await upIn(tester, first);
    final oneScreen = ScreenTexture.liveBytes;

    // Zoomed since: no pan stands the frame up at this view (`panSince`),
    // it stands as it was drawn.
    final zoomed = view.copyWith(zoom: 2);
    await tester.pumpWidget(
      theCanvas(
        next,
        const ValueKey('next'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        through: zoomed,
        carries: true,
      ),
    );
    expect(
      [...onThePage(await shotOf(tester, screen)), ScreenTexture.liveBytes],
      [...fill, oneScreen],
      reason: '⛔premise: the picture left up stands, on the texture the '
          'screen took for its own',
    );
    expect(
      pictureUp.standing(zoomed),
      renderSnappedViewport(view, 1),
      reason: 'what is drawn over the canvas stands where the picture up '
          'was drawn — on a texture taken over as on one beside the '
          'screen\'s own (PictureSeenThrough.standsIn) — not at the view '
          'as it is, over a picture of another zoom',
    );

    await upIn(tester, next);
    expect(
      pictureUp.standing(zoomed),
      renderSnappedViewport(zoomed, 1),
      reason: 'its own up, they stand with that',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a screen that took the place of the canvas\'s picture tells '
      'what is drawn over the canvas once — its own coming up through the '
      'same view builds none of it again', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictureUp = PictureUpView();
    addTearDown(pictureUp.dispose);
    final leftUp = PicturesLeftUp();
    final first = aRunOf(fill);
    final next = aRunOf(other);
    var told = 0;
    pictureUp.addListener(() => told += 1);
    await tester.pumpWidget(
      theCanvas(
        first,
        const ValueKey('first'),
        pictureUp: pictureUp,
        leftUp: leftUp,
      ),
    );
    await upIn(tester, first);
    expect(told, 0, reason: '⛔premise: the first carries none of it');

    await tester.pumpWidget(
      theCanvas(
        next,
        const ValueKey('next'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        carries: true,
      ),
    );
    expect(
      onThePage(await shotOf(tester, screen)),
      fill,
      reason: '⛔premise: the picture left up stands',
    );
    expect(
      told,
      greaterThan(0),
      reason: '⛔premise: the clock of what is drawn over the canvas has '
          'been told of it — it is heard here',
    );
    told = 0;

    await upIn(tester, next);
    expect(
      onThePage(await shotOf(tester, screen)),
      other,
      reason: '⛔premise: its own is up',
    );
    expect(
      told,
      0,
      reason: 'the picture taken was told as it was stood on '
          '(_standingIn): the screen\'s own, up through the view that one '
          'was drawn through, moves nothing — ⛔its overlays built again '
          'with nothing moved (_tellTheOverlays)',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a screen too big for the texture left up stands on it beside '
      'its own — its own open, its frame drawn and not yet up — and lets it '
      'go once that is up', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictureUp = PictureUpView();
    addTearDown(pictureUp.dispose);
    final leftUp = PicturesLeftUp();
    final first = aRunOf(fill);
    final next = aRunOf(other);
    final canvas = FrameOnCanvas();
    addTearDown(canvas.dispose);
    await tester.pumpWidget(
      theCanvas(
        first,
        const ValueKey('first'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        stood: (canvas: canvas, stand: 'first', carried: false),
      ),
    );
    await upIn(tester, first);
    final oneScreen = ScreenTexture.liveBytes;

    // The next screen's texture puts a frame up once the GPU has finished
    // it, as the app's do — and the test is its GPU: drawn, a frame is not
    // up till it lets go.
    final finished = Completer<void>();
    final opens = Completer<void>();
    final opener = debugOpenEngineScreen;
    addTearDown(() => debugOpenEngineScreen = opener);
    debugOpenEngineScreen = (_, width, height) async {
      await opens.future;
      final surface = shownSurfaceOf(width, height);
      final id = shownScreens.length + 1;
      shownScreens[id] = surface;
      return ScreenTexture.debugOnSurface(
        surface,
        id: id,
        done: () => finished.future.then((_) => null),
      );
    };
    const bigger = Size(8.0 * tileSize, 2.5 * tileSize);
    await tester.runAsync(
      () => next.pictures.make(frameOf(paper: true), shouldAbort: () => false),
    );
    expect(
      next.pictures.has(frameOf(paper: true)),
      isTrue,
      reason: '⛔premise: its picture is there, as a run\'s is made ahead',
    );
    await tester.pumpWidget(
      theCanvas(
        next,
        const ValueKey('next'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        size: bigger,
        stood: (canvas: canvas, stand: 'next', carried: false),
      ),
    );
    expect(
      standsOn(canvas),
      ('first', onItsWay: true),
      reason: 'its picture there and its texture still to open, the playhead '
          'stands where it stood for the picture left up (D7-2-Q4)',
    );
    opens.complete();
    expect(
      await settleAsync(
        tester,
        () =>
            ScreenTexture.liveBytes > oneScreen &&
            next.pictures.allInHand(treeOf(), frameOf(paper: true)),
      ),
      isTrue,
      reason: '⛔premise: the texture left up is not the one this screen '
          'would open, so its own is opened beside it — and its frame can '
          'be drawn',
    );
    final beside = ScreenTexture.liveBytes;
    // Its frame is drawn on its own texture — the cel is opaque, and a
    // texture nothing is drawn on holds no texel that is — and painted:
    // the GPU ends none of it.
    final own = shownScreens.values.last;
    bool drawnOn() {
      final texels = own.read();
      for (var alpha = 3; alpha < texels.length; alpha += 4) {
        if (texels[alpha] == 0xFF) {
          return true;
        }
      }
      return false;
    }

    expect(
      await settleAsync(tester, drawnOn),
      isTrue,
      reason: '⛔premise: its frame is drawn on its own texture',
    );
    await tester.pump();
    expect(
      [...onThePage(await shotOf(tester, screen)), ScreenTexture.liveBytes],
      [...fill, beside],
      reason: 'the GPU has not finished its frame: the picture left up '
          'stands, kept beside its own texture — not what that one holds',
    );

    finished.complete();
    await lendBothClocks(tester, rounds: 2);
    expect(
      [...onThePage(await shotOf(tester, screen)), ScreenTexture.liveBytes],
      [...other, beside - oneScreen],
      reason: 'up, the screen shows its own, and the picture left up is freed',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a picture off its paper — the ghosts over the frame, a track '
      'over the stage — takes none', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final pictureUp = PictureUpView();
    addTearDown(pictureUp.dispose);
    final leftUp = PicturesLeftUp();
    final first = aRunOf(fill);
    final next = aRunOf(other);
    await tester.pumpWidget(
      theCanvas(
        first,
        const ValueKey('first'),
        pictureUp: pictureUp,
        leftUp: leftUp,
      ),
    );
    await upIn(tester, first);
    expect(
      onThePage(await shotOf(tester, screen)),
      fill,
      reason: '⛔premise: the first screen shows its picture',
    );

    await tester.pumpWidget(
      theCanvas(
        next,
        const ValueKey('next'),
        pictureUp: pictureUp,
        leftUp: leftUp,
        paper: false,
      ),
    );
    expect(
      onThePage(await shotOf(tester, screen)),
      underRgba,
      reason: 'off its paper, the screen stands on no picture left up',
    );
    await tester.pumpWidget(const SizedBox());
  });
}
