import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/settle_async.dart';

/// playback-plays-the-screen-material ③ (10-09): a RUN the canvas plays
/// changes frames WHOLE — a frame that is not there yet leaves the last
/// whole one on screen — and makes nothing itself: the run's maker makes
/// each frame's one picture (one-picture-per-frame ②-2), and the view
/// takes each as it lands ([FramePictureView]).
///
/// 유저 2026-10-08: 「재생했는데 재생바는 지나가고있는데 그림이 없어서
/// 비어있다던가」. Standing still the canvas shows a frame of the cut it
/// showed as it stands while its picture is made (`FramePictureView
/// .wholeFrames` off), and one of another cut — or any, on a file just
/// opened — not at all till then (Q5 · Q7 = blank); only a run holds a
/// frame back.
///
/// ↩️The canvas stacked a run's frame from its rows' images
/// (`CanvasLayerStackView.run`), each asked at the level of the view it was
/// seen through, until a frame became one picture.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 16, height: 16);
  const tileSize = defaultCelTileSize;
  const blue = 0xFF0000FF;
  const red = 0xFFFF0000;
  final screen = GlobalKey();

  final cut = Cut(
    id: const CutId('c'),
    name: 'c',
    duration: 3,
    canvasSize: canvasSize,
    layers: const [],
  );

  /// A cut after [cut], of its size.
  final next = Cut(
    id: const CutId('n'),
    name: 'n',
    duration: 3,
    canvasSize: canvasSize,
    layers: const [],
  );

  BrushFrameKey keyOf(String cel) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: cut.id,
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(cel)),
  );

  /// Two cels, each its colour over the whole canvas, and one with nothing
  /// in it.
  LayerFrameImageCache images() {
    final store = BrushFrameStore();
    for (final (cel, colour) in [('blue', blue), ('red', red)]) {
      inkCelIn(
        store,
        keyOf(cel),
        canvasSize: canvasSize,
        at: CanvasPoint(x: 8, y: 8),
        size: 14,
        tipShape: BrushTipShape.square,
        color: colour,
        tileSize: tileSize,
      );
    }
    return LayerFrameImageCache(frameStore: store);
  }

  /// A frame that is [cel]'s picture alone.
  List<CompositeNode<CanvasStackRow>> frameOf(String cel) => [
    CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(frameKey: keyOf(cel), opacity: 1),
    ),
  ];

  /// The cel each frame of the cut shows.
  const cels = ['blue', 'red', 'empty'];

  /// The run's frames' pictures, drawn of [cache]'s cels — frame 0 blue,
  /// 1 red, 2 a cel with nothing in it.
  FramePictures picturesOver(LayerFrameImageCache cache) {
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    return FramePictures(
      store: store,
      layerImages: cache,
      stackOf: (picture) => frameOf(cels[picture.frameIndex]),
      pageOf: (picture) => (
        canvasSize: picture.cut.canvasSize,
        pasteboardReach: PasteboardReach.none,
        paintPaper: picture.paintPaper,
        paperBackground: ProjectBackground.defaultBackground,
        look: null,
      ),
    );
  }

  DemandedPicture at(String cel, {bool paintPaper = true, Cut? of}) =>
      (
        cut: of ?? cut,
        frameIndex: cels.indexOf(cel),
        paintPaper: paintPaper,
        ghosts: FrameGhosts.none,
      );

  /// What a run's maker does for a frame: its one picture.
  Future<void> makePicture(
    WidgetTester tester,
    FramePictures pictures,
    String cel, {
    bool paintPaper = true,
  }) => tester.runAsync(
    () => pictures.make(
      at(cel, paintPaper: paintPaper),
      shouldAbort: () => false,
    ),
  );

  Future<void> pumpScreen(WidgetTester tester, Widget view) async {
    // One canvas pixel a device pixel at 100%: the middle is the middle.
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: screen,
            child: SizedBox(width: 16, height: 16, child: view),
          ),
        ),
      ),
    );
    // A screen's first frame opens its texture.
    await tester.pump();
  }

  /// The canvas playing a run: [cel]'s frame, as the run's maker made it.
  Future<void> pumpRun(
    WidgetTester tester,
    StackRun run,
    String cel, {
    CanvasViewport? viewport,
    bool paintPaper = true,
    CanvasStand? stood,
  }) => pumpScreen(
    tester,
    FramePictureView(
      run: run,
      picture: at(cel, paintPaper: paintPaper),
      nodes: frameOf(cel),
      viewport: viewport ?? CanvasViewport(),
      landing: PictureLanding.fitted,
      stood: stood,
    ),
  );

  /// The canvas standing still on [cel]'s frame — of [of], or of [cut]: its
  /// picture, made where the view misses it, and drawn as it stands until
  /// it is there where the view showed a picture of that cut last, or a
  /// view showed one of the file's frames (bare on a file just opened, Q7).
  /// ↩️The stack drew its rows' images, until no screen did
  /// (one-picture-per-frame ②-5b-1).
  Future<void> pumpStill(
    WidgetTester tester,
    StackRun run,
    String cel, {
    Cut? of,
  }) => pumpScreen(
    tester,
    FramePictureView(
      run: run,
      picture: at(cel, of: of),
      nodes: frameOf(cel),
      viewport: CanvasViewport(),
      landing: PictureLanding.fitted,
      laysWhatItMisses: true,
      wholeFrames: false,
    ),
  );

  /// A view that makes [cel]'s frame itself ([FramePictureView.
  /// laysWhatItMisses]) and changes frames whole, as a cut on the track
  /// stack does.
  Future<void> pumpMaking(WidgetTester tester, StackRun run, String cel) =>
      pumpScreen(
        tester,
        FramePictureView(
          run: run,
          picture: at(cel),
          nodes: frameOf(cel),
          viewport: CanvasViewport(),
          landing: PictureLanding.fitted,
          laysWhatItMisses: true,
        ),
      );

  /// The colour at the middle of what the last pump put on screen.
  Future<int> middle(WidgetTester tester) async {
    final render =
        screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final argb = await tester.runAsync(() async {
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      final rgba = data!.buffer.asUint8List();
      const o = (8 * 16 + 8) * 4;
      return (rgba[o + 3] << 24) |
          (rgba[o] << 16) |
          (rgba[o + 1] << 8) |
          rgba[o + 2];
    });
    return argb!;
  }

  /// 200 ms of real time, pumped as it passes: a lay ends once the GPU has
  /// laid it (`GpuScreen.compose`), and what is told of it under the test's
  /// clock goes on at a pump.
  Future<void> aWhile(WidgetTester tester) => lendBothClocks(
    tester,
    rounds: 8,
    beat: const Duration(milliseconds: 25),
  );

  ({StackRun run, ValueNotifier<int> landings}) runOver(
    FramePictures pictures,
  ) {
    final landings = ValueNotifier<int>(0);
    addTearDown(landings.dispose);
    return (run: (landings: landings, pictures: pictures), landings: landings);
  }

  testWidgets('🚨under a run, a frame whose picture is not there leaves the '
      'last whole frame on screen — and goes up when it lands', (
    tester,
  ) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, :landings) = runOver(pictures);
    await makePicture(tester, pictures, 'blue');
    final canvas = FrameOnCanvas();
    addTearDown(canvas.dispose);

    CanvasStand on(String stand) =>
        (canvas: canvas, stand: stand, carried: true);

    await pumpRun(tester, run, 'blue', stood: on('blue'));
    expect(await middle(tester), blue, reason: '⛔premise: blue is up');
    expect(standsOn(canvas), ('blue', onItsWay: false));

    await pumpRun(tester, run, 'red', stood: on('red'));
    expect(
      await middle(tester),
      blue,
      reason: 'red is not made yet: the whole frame before it stays',
    );
    expect(
      standsOn(canvas),
      ('blue', onItsWay: true),
      reason: 'and the playhead with it (D7-2-Q4, `FrameOnCanvas`)',
    );

    await makePicture(tester, pictures, 'red');
    landings.value += 1;
    await tester.pump();
    expect(await middle(tester), red, reason: 'it landed: the frame goes up');
    expect(standsOn(canvas), ('red', onItsWay: false));
  });

  /// 🔬The walk makes the pictures of the frames ahead one after another,
  /// under a run and with nothing playing, and each landing built the
  /// canvas again and drew a frame of it as it stood (Surface Pro 11,
  /// 12-20: 627 frames drawn in ten seconds of film at 24 a second).
  testWidgets('🚨a picture landing for another frame draws nothing: not '
      'where the frame is up, nor where it is still waited for', (
    tester,
  ) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, :landings) = runOver(pictures);
    await makePicture(tester, pictures, 'blue');
    await pumpRun(tester, run, 'blue');
    expect(await middle(tester), blue, reason: '⛔premise: blue is up');

    await makePicture(tester, pictures, 'empty');
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');
    landings.value += 1;
    expect(tester.binding.hasScheduledFrame, isFalse);

    await pumpRun(tester, run, 'red');
    await tester.pump();
    expect(await middle(tester), blue, reason: '⛔premise: red is waited for');
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');
    landings.value += 1;
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('🚨under a run the view makes nothing — the run\'s maker does',
      (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, landings: _) = runOver(pictures);

    await pumpRun(tester, run, 'red');
    await aWhile(tester);
    expect(
      pictures.has(at('red')),
      isFalse,
      reason: 'a run\'s frames are its maker\'s',
    );
  });

  testWidgets('a frame waits for nothing that will not come: one the maker '
      'gave up on is drawn as its cels stand, and one of nothing is its page '
      'alone — on its paper or not, and nothing of it made', (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, landings: _) = runOver(pictures);
    await makePicture(tester, pictures, 'blue');
    await pumpRun(tester, run, 'blue');
    expect(await middle(tester), blue, reason: '⛔premise');

    pictures.noteFailure(at('red'));
    await pumpRun(tester, run, 'red');
    expect(
      await middle(tester),
      red,
      reason: 'red was given up on: the frame goes up as its cels stand',
    );
    expect(pictures.store.peek(pictures.keyOf(at('red'))), isNull);

    await pumpRun(tester, run, 'empty');
    expect(
      await middle(tester),
      ProjectBackground.defaultPaperArgb,
      reason: 'a cel with nothing in it, on its paper, is the paper — '
          'nothing still to come',
    );
    expect(
      pictures.store.estimatedBytes,
      pictures.store.bytesOf(pictures.keyOf(at('blue'))),
      reason: 'and no picture of the paper is made: blue\'s is all there is',
    );

    await makePicture(tester, pictures, 'blue', paintPaper: false);
    await pumpRun(tester, run, 'blue', paintPaper: false);
    expect(await middle(tester), blue, reason: '⛔premise');
    await pumpRun(tester, run, 'empty', paintPaper: false);
    expect(
      await middle(tester),
      0,
      reason: 'a cel with nothing in it, on no paper, is nothing still to '
          'come',
    );
  });

  testWidgets('🎯a run\'s frame is its one picture whatever the view it is '
      'seen through — the one the warmer made (D7-2-Q2)', (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, landings: _) = runOver(pictures);
    // The canvas at 40%, over the middle the probe reads — where a row was
    // asked at half its size (↩️until no row image was made, ②-5b-1).
    final view = CanvasViewport(zoom: 0.4, panX: 5, panY: 5);

    await makePicture(tester, pictures, 'blue');
    await pumpRun(tester, run, 'blue', viewport: view);
    expect(await middle(tester), blue, reason: 'one picture, no level');
  });

  testWidgets('🚨the frame on screen is held for the view — the budget lets '
      'go of it only once the view lets go', (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, :landings) = runOver(pictures);
    final store = pictures.store;
    final blueKey = pictures.keyOf(at('blue'));
    await makePicture(tester, pictures, 'blue');
    await pumpRun(tester, run, 'blue');

    store.enforceBudget(maxBytes: 0, wantedAt: (_) => null);
    expect(store.peek(blueKey), isNotNull, reason: 'it is on screen');
    expect(await middle(tester), blue);

    await makePicture(tester, pictures, 'red');
    await pumpRun(tester, run, 'red');
    landings.value += 1;
    await tester.pump();
    expect(await middle(tester), red, reason: '⛔premise: red took its place');
    store.enforceBudget(maxBytes: 0, wantedAt: (_) => null);
    expect(store.peek(blueKey), isNull, reason: 'no screen holds it now');

    await tester.pumpWidget(const SizedBox());
    expect(store.pinnedBytes, 0, reason: 'a view gone holds nothing');
  });

  /// A pin is taken on the store it was taken from: the view handed the
  /// pictures of another store lets go of the first's hold at once.
  testWidgets('🚨a view handed another store lets go of the hold it took on '
      'the first', (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final first = picturesOver(cache);
    final second = picturesOver(cache);
    final (run: onFirst, landings: _) = runOver(first);
    final (run: onSecond, landings: _) = runOver(second);
    await makePicture(tester, first, 'blue');
    await makePicture(tester, second, 'blue');
    await pumpRun(tester, onFirst, 'blue');
    expect(
      first.store.pinnedBytes,
      first.store.bytesOf(first.keyOf(at('blue'))),
      reason: '⛔premise: the view holds the frame it shows',
    );

    await pumpRun(tester, onSecond, 'blue');

    expect(first.store.pinnedBytes, 0, reason: 'the first store\'s hold');
    expect(
      second.store.pinnedBytes,
      second.store.bytesOf(second.keyOf(at('blue'))),
      reason: 'held where it is shown from now',
    );
    expect(await middle(tester), blue);
  });

  testWidgets('standing still, a frame not made yet is not held back — it '
      'is drawn as it stands, and the view makes what it lacks', (
    tester,
  ) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, landings: _) = runOver(pictures);

    await pumpStill(tester, run, 'blue');
    await aWhile(tester);
    expect(
      await middle(tester),
      blue,
      reason: '⛔premise: its picture — the first frame of a file just '
          'opened stands bare till it comes (Q7)',
    );

    await pumpStill(tester, run, 'red');
    expect(
      await middle(tester),
      red,
      reason: 'no run: the frame asked for is the frame shown',
    );
    await aWhile(tester);
    expect(pictures.has(at('red')), isTrue, reason: 'the view made it');
    expect(await middle(tester), red);
  });

  testWidgets('🗣️standing still, the first frame of a file just opened '
      'stands bare till its picture comes — a view made again over a '
      'project on screen stands as it stood (the-standing-canvas-composes-'
      'a-frame-twice-before-its-picture-Q7 = blank)', (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, landings: _) = runOver(pictures);

    await pumpStill(tester, run, 'blue');
    expect(await middle(tester), 0, reason: 'bare, not drawn as it stands');
    await aWhile(tester);
    expect(pictures.has(at('blue')), isTrue, reason: 'the view made it');
    expect(await middle(tester), blue, reason: 'its picture came');

    await tester.pumpWidget(const SizedBox());
    await pumpStill(tester, run, 'red');
    expect(
      await middle(tester),
      red,
      reason: 'another view, the project on screen: drawn as it stands',
    );
  });

  testWidgets('🗣️standing still, a frame of another cut than the one it '
      'put on screen stands bare till its own picture comes — one of the '
      'same cut is drawn as it stands at once (the-standing-canvas-composes-'
      'a-frame-twice-before-its-picture-Q5 = blank)', (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final pictures = picturesOver(cache);
    final (:run, landings: _) = runOver(pictures);
    await pumpStill(tester, run, 'blue');
    await aWhile(tester);
    expect(await middle(tester), blue, reason: '⛔premise: its picture');

    await pumpStill(tester, run, 'red');
    expect(
      await middle(tester),
      red,
      reason: 'the same cut: drawn as it stands, its picture not there yet',
    );
    await aWhile(tester);

    await pumpStill(tester, run, 'blue', of: next);
    expect(
      await middle(tester),
      0,
      reason: 'bare — not the cut it left, nor drawn as it stands',
    );
    await aWhile(tester);
    expect(pictures.has(at('blue', of: next)), isTrue, reason: 'it made it');
    expect(await middle(tester), blue, reason: 'its picture came');
  });

  /// F-206 (유저 2026-09-28: 「스크럽하던 뭐던 존재하는게 보여야함」): the
  /// track stack's cuts make their own frames and change them whole, so a
  /// drag that parks one frame after another shows the last whole frame
  /// instead of a cut's bare paper.
  ///
  /// ↩️The stack made its rows and held them (its own `wholeFrames`), until
  /// the track stack's cuts showed their frames' one pictures
  /// (one-picture-per-frame ②-3).
  testWidgets('🚨changing frames whole is its own question: a view that makes '
      'its frames itself holds the last whole frame until its own make lands',
      (tester) async {
    final cache = images();
    addTearDown(cache.dispose);
    final (:run, landings: _) = runOver(picturesOver(cache));

    await pumpMaking(tester, run, 'blue');
    await aWhile(tester);
    expect(await middle(tester), blue, reason: '⛔premise: blue is up');

    await pumpMaking(tester, run, 'red');
    expect(
      await middle(tester),
      blue,
      reason: 'red is not made yet: the whole frame before it stays',
    );

    await aWhile(tester);
    expect(await middle(tester), red, reason: 'its own make landed: up');
  });
}
