import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cut_the_engine_refuses.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/the_places_failures_say.dart';

/// 🚨A CANVAS SHOWS NO OTHER FRAME'S PICTURE FOR ONE THE GRAPHICS DEVICE
/// REFUSED (card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-
/// canvas, 검증/메인PC 2026-12-25, a Galaxy Tab): stood on a cut whose effect
/// asks for more than the card draws at once, the canvas stayed on the
/// picture of the cut before it. It stands on the page of the frame it is
/// on, under the warning that says it was refused.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const viewSize = Size(16, 16);
  const fill = [0x30, 0x60, 0x90, 0xFF];
  const paper = [0xFF, 0xFF, 0xFF, 0xFF];
  const under = Color(0xFF203040);
  final screen = GlobalKey();

  BrushFrameKey celOf(String cut, String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: CutId(cut),
    layerId: const LayerId('row'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  Cut cutOf(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 2,
    canvasSize: refusedCanvas,
    layers: [
      Layer(
        id: const LayerId('row'),
        name: 'Row',
        frames: [
          for (final frame in ['good', 'bad'])
            Frame(id: FrameId(frame), duration: 1),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('good'), length: 1),
          1: const TimelineExposure.drawing(FrameId('bad'), length: 1),
        },
      ),
    ],
  );
  final cuts = {for (final id in ['a', 'b']) id: cutOf(id)};

  /// The 'good' frame of a cut, blue where the screen looks, or its 'bad'
  /// one, which the engine refuses.
  DemandedPicture at(String cut, String frame, {bool paintPaper = true}) => (
    cut: cuts[cut]!,
    frameIndex: frame == 'good' ? 0 : 1,
    paintPaper: paintPaper,
    ghosts: FrameGhosts.none,
  );

  /// The row under the wave that reads all of it, and — [penOn] — the row a
  /// pen is on over it, nothing in its cel.
  List<CompositeNode<CanvasStackRow>> treeOf(
    String cut,
    String frame, {
    bool penOn = false,
  }) => [
    CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(
        frameKey: celOf(cut, frame),
        opacity: 1,
        effects: frame == 'good'
            ? const []
            : resolveLayerEffectsAt(
                effects: [readsAllOfIt],
                frameIndex: 0,
                blocks: null,
                worn: null,
              ),
      ),
    ),
    if (penOn)
      CompositeLeaf<CanvasStackRow>(
        CanvasActiveLayerRow(opacity: 1, frameKey: celOf(cut, 'pen')),
      ),
  ];

  StackRun aRun() {
    final cels = BrushFrameStore();
    keepInAFile(cels, {
      for (final cut in cuts.keys) ...{
        celOf(cut, 'good'): BitmapSurface(
          canvasSize: refusedCanvas,
          tileSize: tileSize,
          tiles: {
            TileCoord(x: 0, y: 0): BitmapTile(
              size: tileSize,
              pixels: Uint8List.fromList([
                for (var at = 0; at < tileSize * tileSize; at += 1) ...fill,
              ]),
            ),
          },
        ),
        celOf(cut, 'bad'): inkTooFarApart(tileSize),
      },
    });
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    return runOver(
      images,
      store,
      canvasSize: refusedCanvas,
      stackOf: (picture) => treeOf(
        picture.cut.id.value,
        picture.frameIndex == 0 ? 'good' : 'bad',
      ),
    );
  }

  LiveRows aPenInHand(String cut) => (
    activeSurfacePainter: BitmapSurfacePainter(
      surface: BitmapSurface(canvasSize: refusedCanvas, tileSize: tileSize),
      showTransparentBackground: false,
      lineage: celOf(cut, 'pen').cel,
    ),
    floatOverlay: null,
    liftedRows: const {},
  );

  /// What the canvas shows, one colour all over.
  Future<List<int>> shows(WidgetTester tester) async {
    final shot = await shotOf(tester, screen);
    final first = shot.rgba.sublist(0, 4);
    for (var at = 0; at < shot.rgba.length; at += 4) {
      expect(shot.rgba.sublist(at, at + 4), first, reason: 'one colour');
    }
    return first;
  }

  /// Runs [body] with what the app reports heard here: a frame refused is
  /// reported, and nothing else is.
  Future<void> hearingTheRefusals(Future<void> Function() body) async {
    final reported = <Object>[];
    final was = FlutterError.onError;
    FlutterError.onError = (details) => reported.add(details.exception);
    final (:said, stop: _) = hearTheirPlaces();
    try {
      await body();
    } finally {
      FlutterError.onError = was;
    }
    expect(said.first, (of: 'cb', frame: 1), reason: 'by the frame it is of');
    expect(said, everyElement(isNotNull));
    expect(
      reported,
      everyElement(
        isA<GpuRefused>().having((why) => why.ofMoreThanAPage, 'why', isTrue),
      ),
    );
    expect(reported, isNotEmpty, reason: '⛔premise: refused');
  }

  for (final (canvas, penOn) in [
    ('a canvas a pen draws on', true),
    ('a canvas nothing is drawn live on', false),
  ]) {
    final pens = {
      if (penOn)
        for (final cut in cuts.keys) cut: aPenInHand(cut),
    };

    Widget standing(
      StackRun run,
      String cut,
      String frame, {
      bool paintPaper = true,
    }) => onAScreen(
      screen,
      size: viewSize,
      under: under,
      view: FramePictureView(
        run: run,
        picture: at(cut, frame, paintPaper: paintPaper),
        nodes: treeOf(cut, frame, penOn: penOn),
        viewport: CanvasViewport(),
        landing: PictureLanding.fitted,
        live: pens[cut],
        laysWhatItMisses: true,
        wholeFrames: false,
      ),
    );

    Future<void> standsOnTheRefused(
      WidgetTester tester,
      StackRun run,
      String cut, {
      bool paintPaper = true,
    }) async {
      await tester.pumpWidget(standing(run, cut, 'bad', paintPaper: paintPaper));
      final key = run.pictures.keyOfStack(
        treeOf(cut, 'bad', penOn: penOn),
        at(cut, 'bad', paintPaper: paintPaper),
      );
      expect(
        await settleAsync(tester, () => run.pictures.refusalAt(key) != null),
        isTrue,
        reason: '⛔premise: the engine refuses it',
      );
      await lendBothClocks(tester, rounds: 4);
    }

    testWidgets('🚨$canvas shows the page of a frame refused — not the cut it '
        'came from, nor the frame before', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final run = aRun();
      await hearingTheRefusals(() async {
        await tester.pumpWidget(standing(run, 'a', 'good'));
        await theFrameIsShown(tester);
        expect(await shows(tester), fill, reason: '⛔premise: the first cut');

        await standsOnTheRefused(tester, run, 'b');
        expect(await shows(tester), paper, reason: 'another cut');
        (run.landings as ValueNotifier<int>).value += 1;
        expect(
          tester.binding.hasScheduledFrame,
          isFalse,
          reason: "another frame's picture landing draws nothing of it again",
        );

        await tester.pumpWidget(standing(run, 'a', 'good'));
        await theFrameIsShown(tester);
        expect(await shows(tester), fill, reason: 'back on a frame it draws');

        await standsOnTheRefused(tester, run, 'a');
        expect(await shows(tester), paper, reason: 'the same cut');
        await tester.pumpWidget(const SizedBox());
      });
    });

    testWidgets('$canvas shows what lies under it where the frame refused '
        'draws no paper', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final run = aRun();
      await hearingTheRefusals(() async {
        await tester.pumpWidget(standing(run, 'a', 'good', paintPaper: false));
        await theFrameIsShown(tester);
        expect(await shows(tester), fill, reason: '⛔premise: the first cut');

        await standsOnTheRefused(tester, run, 'b', paintPaper: false);
        expect(await shows(tester), [0x20, 0x30, 0x40, 0xFF]);
        await tester.pumpWidget(const SizedBox());
      });
    });
  }
}
