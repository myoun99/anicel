/// The test lays a frame on the app's engine, which compiles the frame's
/// kernels where it is first laid on: the bound is this file's own
/// (`timeline_grid_tile_generation_test.dart` says why).
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart' show StackRun;
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/theme/app_colors_rederive.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/settle_async.dart';

/// 🚨THE WHOLE APP PAINTED AGAIN ASKS THE CANVAS'S ENGINE A FRAME, whatever
/// of the canvas changed: [rederiveEverything] marks every render object
/// to paint, and the canvas's picture, marked, draws its frame again on
/// its engine — once.
///
/// What stands on it: a real reset takes the whole adapter, the canvas
/// engine's device with the screen's, and where the screen stands again
/// `main` has the whole app painted again (`LostScreen.stoodAgain` →
/// [rederiveEverything], pinned by its source in
/// `the_screen_standing_again_paints_everything_again_test.dart`). The
/// frame asked by that repaint is what hears the engine's device gone —
/// every frame of a screen waits for its engine (`ScreenTexture.present`),
/// and a wait on a device gone says so by name
/// (`a_screen_frame_is_up_once_the_gpu_has_finished_it_test.dart`), which
/// opens another engine
/// (`the_first_refusal_of_a_gone_device_opens_another_engine_test.dart`)
/// — for a canvas nobody touches.
///
/// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-
/// driver-on-the-main-pc): 「고쳣으면 메시지안뜨고 알아서 재개하는
/// 방향성아닌가?」 — and their answer to that card's Q4, 「지금대로 — 다음
/// 조작이 듣고 그때 되살린다」: no heartbeat asks an engine at rest, so
/// this repaint is the one ask a resting canvas makes after a reset.
/// 🔬검증/서피스 2026-12-01: the test door (`GpuEngine.debugLose`) takes
/// the canvas engine's device alone — no screen stands again — and 55
/// steps of a playhead inside a hold heard nothing; the first step onto
/// another picture did.
///
/// ⛔MEASURED BY THE FRAMES THE SCREEN PUTS UP, NOT BY A LOSS HEARD: a
/// widget test shows no texture and reads each screen back as its scene is
/// built (`EngineScreenTexture.shownOver`, `debugLayerOfScreen`), and that
/// read asks the engine too. 🔬2026-12-01: a pin on the whole app that
/// lost the engine and counted the engines asked for went green with the
/// picture box drawing nothing when marked — the read of the timeline's
/// grid had heard the loss, a path the app does not have.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: tileSize);
  const viewSize = Size(2.0 * tileSize, 1.0 * tileSize);
  const under = Color(0xFF000000);
  const red = [0xFF, 0x00, 0x00, 0xFF];

  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );
  final cut = Cut(
    id: key.cutId,
    name: 'Cut',
    duration: 1,
    canvasSize: canvasSize,
    layers: const [],
  );
  // No paper: the screen shows the cel alone.
  final frame = (
    cut: cut,
    frameIndex: 0,
    paintPaper: false,
    ghosts: FrameGhosts.none,
  );
  final screen = GlobalKey();

  /// A cel of red, its bytes here.
  BitmapSurface aRedCel() => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      for (var tx = 0; tx < 2; tx += 1)
        TileCoord(x: tx, y: 0): BitmapTile(
          size: tileSize,
          pixels: Uint8List.fromList([
            for (var i = 0; i < tileSize * tileSize; i += 1) ...red,
          ]),
        ),
    },
  );

  List<CompositeNode<CanvasStackRow>> nodes() => [
    const CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(frameKey: key, opacity: 1),
    ),
  ];

  Future<void> standOn(WidgetTester tester, StackRun run) => tester.pumpWidget(
    onAScreen(
      screen,
      size: viewSize,
      under: under,
      view: standingOn(
        run,
        picture: frame,
        nodes: nodes(),
        viewport: CanvasViewport(),
        live: (activeSurfacePainter: null, floatOverlay: null, liftedRows: {}),
      ),
    ),
  );

  List<int> pixelAt(Shot shot, int x, int y) =>
      shot.rgba.sublist((y * shot.width + x) * 4, (y * shot.width + x) * 4 + 4);

  testWidgets('🚨painted again with nothing of it changed, the frame on '
      'screen asks its engine a frame — one, and at rest none', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    final images = LayerFrameImageCache(
      frameStore: BrushFrameStore()..storeBakedSurface(key, aRedCel()),
    );
    addTearDown(images.dispose);
    final run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => nodes(),
    );
    await standOn(tester, run);
    final shown = run.pictures.keyOfStack(nodes(), frame);
    expect(
      await settleAsync(tester, () => store.peek(shown) != null),
      isTrue,
      reason: '⛔premise: the frame\'s picture is made',
    );
    await standOn(tester, run);
    expect(
      pixelAt(await shotOf(tester, screen), 20, 8),
      red,
      reason: '⛔premise: it is shown',
    );

    // A window in which nothing is asked: the frame up is the last.
    await lendBothClocks(tester, rounds: 12);
    final ups = ScreenTexture.upsCounted;
    await lendBothClocks(tester, rounds: 12);
    expect(
      ScreenTexture.upsCounted,
      ups,
      reason: '⛔premise: at rest the canvas asks its engine nothing',
    );

    rederiveEverything();

    expect(
      await settleAsync(tester, () => ScreenTexture.upsCounted > ups),
      isTrue,
      reason: 'marked to paint, the picture drew its frame on its engine',
    );
    await lendBothClocks(tester, rounds: 12);
    expect(ScreenTexture.upsCounted, ups + 1, reason: 'once');
    expect(
      pixelAt(await shotOf(tester, screen), 20, 8),
      red,
      reason: 'and shows what it showed',
    );
  });
}
