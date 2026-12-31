import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';

/// 🚨THE FLOOR'S SCREEN IS ROUNDED UP A FINE STEP (card an-empty-project-
/// holds-timeline-screens-and-idle-slots ⓑ, 관제 12-12 17:25): an empty
/// project in the Surface's window held its canvas's screen at 3584×2560 ×
/// three surfaces, 105 MiB, for a box of 2736×1742. The coarse step is for
/// a box a dock drags a pixel at a time; the floor's is sized by the
/// window. ⛔Not a picture laid on a floor panel's paper — a conte's
/// drawing live — which the paper's zoom sizes.
void main() {
  opensTheEnginesScreens();

  // What a whole box's screen holds past it: `_screenRoom` of the view.
  const room = 3 * 128;
  int steppedUp(int side, int step) => (side + step - 1) ~/ step * step;

  // Records the sides of every screen of the engine's opened — by whom, no
  // stack says: one asked for as a frame is laid out opens past that frame.
  List<(int, int)> heardOpening() {
    final opened = <(int, int)>[];
    final open = debugOpenEngineScreen;
    debugOpenEngineScreen = (engine, width, height) {
      opened.add((width, height));
      return open(engine, width, height);
    };
    addTearDown(() => debugOpenEngineScreen = open);
    return opened;
  }

  testWidgets('🚨the canvas on the floor of an empty project in the '
      "Surface's window opens its screen a 64 px step past its box", (
    tester,
  ) async {
    final opened = heardOpening();
    tester.view.physicalSize = const Size(2880, 1814);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();

    final box = tester.getSize(
      theFrameScreenIn(
        find
            .descendant(
              of: find.byType(CanvasFloorInsets),
              matching: find.byType(FramePictureView),
            )
            .first,
      ),
    );
    final (width, height) = (
      (box.width * 1.5).ceil() + room,
      (box.height * 1.5).ceil() + room,
    );
    expect(
      (steppedUp(width, 512), steppedUp(height, 512)),
      isNot((steppedUp(width, 64), steppedUp(height, 64))),
      reason: '⛔premise: the coarse step holds this box otherwise',
    );
    expect(
      opened,
      contains((steppedUp(width, 64), steppedUp(height, 64))),
      reason:
          'the floor is sized by the window, no dock: its screen is '
          'rounded up the fine step',
    );
  });


  // The sides a whole box's screen opens at, at a window's ratio of one,
  // [onTheFloor] or not and [placedOnPanel] where named.
  Future<List<(int, int)>> openedFor(
    WidgetTester tester, {
    required bool onTheFloor,
    Offset? placedOnPanel,
  }) async {
    final opened = heardOpening();
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    const canvasSize = CanvasSize(width: 256, height: 256);
    final cut = Cut(
      id: const CutId('c'),
      name: 'Cut',
      duration: 1,
      canvasSize: canvasSize,
      layers: const [],
    );
    final images = LayerFrameImageCache(frameStore: BrushFrameStore());
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    final Widget view = FramePictureView(
      run: runOver(
        images,
        store,
        canvasSize: canvasSize,
        stackOf: (_) => const [],
      ),
      picture: (
        cut: cut,
        frameIndex: 0,
        paintPaper: true,
        ghosts: FrameGhosts.none,
      ),
      nodes: const [],
      viewport: CanvasViewport(),
      landing: PictureLanding.fitted,
      live: (
        activeSurfacePainter: BitmapSurfacePainter(
          surface: BitmapSurface(canvasSize: canvasSize, tileSize: 256),
          showTransparentBackground: false,
          lineage: 'a-whole-box',
        ),
        floatOverlay: null,
        liftedRows: const {},
      ),
      laysWhatItMisses: true,
      wholeFrames: false,
      placedOnPanel: placedOnPanel,
    );
    await tester.pumpWidget(
      onAScreen(
        GlobalKey(),
        size: const Size(700, 500),
        under: const Color(0xFF203040),
        view: onTheFloor
            ? CanvasFloorInsets(insets: EdgeInsets.zero, child: view)
            : view,
      ),
    );
    await tester.pump();
    return opened;
  }

  // What the coarse step opens the box [openedFor] lays at, told from what
  // the fine one would.
  (int, int) coarselyStepped() {
    final (width, height) = (700 + room, 500 + room);
    expect(
      (steppedUp(width, 512), steppedUp(height, 512)),
      isNot((steppedUp(width, 64), steppedUp(height, 64))),
      reason: '⛔premise: the fine step holds this box otherwise',
    );
    return (steppedUp(width, 512), steppedUp(height, 512));
  }

  testWidgets('⛔a whole box off the floor keeps the coarse step', (
    tester,
  ) async {
    expect(
      await openedFor(tester, onTheFloor: false),
      [coarselyStepped()],
      reason:
          'a box a dock sizes opens a screen once a coarse step as it is '
          'dragged (관제 2026-11-09 E②)',
    );
  });

  testWidgets("⛔a picture laid on a floor panel's paper keeps the coarse "
      'step', (tester) async {
    expect(
      await openedFor(
        tester,
        onTheFloor: true,
        placedOnPanel: const Offset(40, 30),
      ),
      [coarselyStepped()],
      reason:
          "the paper's zoom sizes it, on the floor as in a dock: only the "
          "floor panel's own box is the window's",
    );
  });
}
