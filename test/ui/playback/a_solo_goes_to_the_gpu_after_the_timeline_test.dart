import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart' as film;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/screen_texture.dart' show ScreenTexture;
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show PicturesLeftUp, debugOpenEngineScreen;
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/widgets/asked_as_the_scene_is_built.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/settle_async.dart';

/// 🚨★★★THE PICTURE OF OTHER ROWS GOES TO THE GPU AFTER THE TIMELINE'S (cards
/// a-solos-composite-takes-the-most-of-it and a-frames-build-takes-a-fifth-
/// of-a-second-under-the-hand): the rows and the button pressed are laid as
/// the scene of the app's frame is built, after every paint, so the canvas
/// whose rows are others, or shown another way, waits for that — and nothing
/// else does: a stroke's frames, the playhead's and a run's go as they are
/// painted.
///
/// Asked where the timeline's rows are laid ([AskedAsTheSceneIsBuilt]): how
/// many frames the canvas had asked for by then.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: tileSize);
  const viewSize = Size(2.0 * tileSize, 1.0 * tileSize);
  final screen = GlobalKey();

  BrushFrameKey celOf(String row) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(row),
    pictureId: PictureId.first(FrameId('$row-f')),
  );

  film.Layer rowOf(
    String id, {
    bool seen = true,
    double opacity = 1,
  }) => film.Layer(
    id: LayerId(id),
    name: id,
    isVisible: seen,
    opacity: opacity,
    frames: [Frame(id: FrameId('$id-f'), duration: 1)],
    timeline: {
      0: TimelineExposure.drawing(FrameId('$id-f'), length: 1),
    },
  );

  DemandedPicture frameOf(List<film.Layer> rows, {String cut = 'c'}) => (
    cut: Cut(
      id: CutId(cut),
      name: 'Cut',
      duration: 1,
      canvasSize: canvasSize,
      layers: rows,
    ),
    frameIndex: 0,
    paintPaper: true,
    ghosts: FrameGhosts.none,
  );

  List<CompositeNode<CanvasStackRow>> treeOf(List<film.Layer> rows) => [
    for (final row in rows)
      if (row.isVisible)
        CompositeLeaf<CanvasStackRow>(
          CanvasLayerImageRequest(
            frameKey: celOf(row.id.value),
            opacity: row.opacity,
          ),
        ),
  ];

  BitmapSurface aCel(int shade) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: tileSize,
        pixels: Uint8List.fromList([
          for (var at = 0; at < tileSize * tileSize; at += 1)
            ...[shade, shade, shade, 0xFF],
        ]),
      ),
    },
  );

  LiveRows liveWith({ActiveStrokeOverlayModel? stroke}) => (
    activeSurfacePainter: BitmapSurfacePainter(
      surface: BitmapSurface(canvasSize: canvasSize, tileSize: tileSize),
      overlayModel: stroke,
      showTransparentBackground: false,
      lineage: 'a-solo-goes-after',
    ),
    floatOverlay: null,
    liftedRows: const {},
  );

  /// A stroke with one dab down.
  ActiveStrokeOverlayModel aStroke() {
    final cel = BitmapSurface(canvasSize: canvasSize, tileSize: tileSize);
    final dabs = [
      BrushDab(
        center: CanvasPoint(x: 40, y: 40),
        color: 0xFFFF0000,
        size: 12,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      ),
    ];
    final laid = BrushLiveStrokeRasterizer(
      pasteboard: canvasSize.pasteboardAt(PasteboardReach.whole),
      tileSize: tileSize,
    );
    final overlay = ActiveStrokeOverlayModel(tileSize: tileSize)
      ..blendMode = BrushBlendMode.color
      ..preBlendBase = cel;
    addTearDown(overlay.dispose);
    overlay.dabs.addAll(dabs);
    return overlay
      ..updateRegion(source: laid, region: laid.blendFrom(dabs, from: 0)!);
  }

  ScreenTexture? opened;
  late int askedAsTheSceneWasBuilt;
  late bool onItsWayAsTheSceneWasBuilt;
  late PictureUpView pictureUp;
  late FrameOnCanvas canvas;
  late StackRun run;

  /// What the next frame of the app's shows: [rows], [live] on them — a run
  /// where none is —, stood on at [stand].
  Widget shows(
    List<film.Layer> rows, {
    LiveRows? live,
    bool plays = false,
    Object stand = 'here',
    CanvasViewport? through,
    String cut = 'c',
    Key key = const ValueKey('canvas'),
  }) {
    final picture = frameOf(rows, cut: cut);
    final viewport = through ?? CanvasViewport();
    final stood = (canvas: canvas, stand: stand, carried: false);
    final view = plays
        ? FramePictureView(
            key: key,
            run: run,
            picture: picture,
            nodes: treeOf(rows),
            viewport: viewport,
            landing: PictureLanding.fitted,
            carriesTheOverlays: true,
            stood: stood,
          )
        : standingOn(
            run,
            key: key,
            picture: picture,
            nodes: treeOf(rows),
            viewport: viewport,
            live: live ?? liveWith(),
            carriesTheOverlays: true,
            stood: stood,
          );
    return onAScreen(
      screen,
      size: viewSize,
      under: const Color(0xFF203040),
      view: PictureUpViewScope(
        view: pictureUp,
        together: PicturesUpTogether(),
        picturesLeftUp: PicturesLeftUp(),
        child: Stack(
          children: [
            Positioned.fill(child: view),
            Positioned.fill(
              child: _TheTimeline(
                () {
                  askedAsTheSceneWasBuilt = opened?.askedLast ?? 0;
                  onItsWayAsTheSceneWasBuilt =
                      canvas.screen?.isOnItsWay ?? false;
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester, List<film.Layer> rows) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final opener = debugOpenEngineScreen;
    addTearDown(() => debugOpenEngineScreen = opener);
    debugOpenEngineScreen = (engine, width, height) async =>
        opened = await opener(engine, width, height);
    pictureUp = PictureUpView();
    addTearDown(pictureUp.dispose);
    canvas = FrameOnCanvas();
    addTearDown(canvas.dispose);
    final cels = BrushFrameStore();
    keepInAFile(cels, {celOf('a'): aCel(0x30), celOf('b'): aCel(0x90)});
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (frame) => treeOf(frame.cut.layers),
    );
    await tester.pumpWidget(shows(rows));
    await settleAsync(
      tester,
      () => run.pictures.allInHand(treeOf(rows), frameOf(rows)),
    );
    await theFrameIsShown(tester);
    expect(opened!.askedLast, isPositive, reason: '⛔premise: it is drawn');
  }

  /// How many frames the canvas asked for in the app's frame that shows
  /// [next]: by the time its scene was built, and in all.
  Future<({int before, int all})> askedBy(
    WidgetTester tester,
    Widget next,
  ) async {
    final had = opened!.askedLast;
    await tester.pumpWidget(next);
    return (
      before: askedAsTheSceneWasBuilt - had,
      all: opened!.askedLast - had,
    );
  }

  final rows = [rowOf('a'), rowOf('b')];
  final solo = [rowOf('a', seen: false), rowOf('b')];

  testWidgets('🎯an eye shut, a solo, an opacity: asked for once the scene '
      'is built, in the same frame of the app\'s', (tester) async {
    await open(tester, rows);
    expect(await askedBy(tester, shows(solo)), (before: 0, all: 1));
    expect(
      onItsWayAsTheSceneWasBuilt,
      isTrue,
      reason: 'what waits for the canvas waits for this picture too',
    );
    await theFrameIsShown(tester);
    expect(
      await askedBy(tester, shows(rows)),
      (before: 0, all: 1),
      reason: 'and back',
    );
    await theFrameIsShown(tester);
    expect(
      await askedBy(tester, shows([rowOf('a', opacity: 0.5), rowOf('b')])),
      (before: 0, all: 1),
    );
    await theFrameIsShown(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a stroke in hand is never behind the timeline', (
    tester,
  ) async {
    await open(tester, rows);
    final live = liveWith(stroke: aStroke());
    expect(
      await askedBy(tester, shows(rows, live: live)),
      (before: 1, all: 1),
      reason: 'its first step',
    );
    await theFrameIsShown(tester);
    expect(
      await askedBy(tester, shows(solo, live: live)),
      (before: 1, all: 1),
      reason: 'an eye shut under it',
    );
    await theFrameIsShown(tester);
    expect(
      await askedBy(tester, shows(solo)),
      (before: 1, all: 1),
      reason: 'the frame its pen lifts in',
    );
    await theFrameIsShown(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a paint after a solo\'s goes as it is painted', (tester) async {
    await open(tester, rows);
    await tester.pumpWidget(shows(solo));
    await theFrameIsShown(tester);
    expect(
      await askedBy(
        tester,
        shows(solo, through: CanvasViewport(panX: 0, panY: 0, zoom: 2)),
      ),
      (before: 1, all: 1),
    );
    await theFrameIsShown(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🎯another cut, a row more, a row moved: after it too', (
    tester,
  ) async {
    await open(tester, rows);
    for (final (said, next) in [
      ('a row more', shows([...rows, rowOf('c')])),
      ('a row less', shows(rows)),
      ('a row moved', shows([...rows.reversed])),
      (
        'another cut, stood on elsewhere',
        shows([rowOf('d'), rowOf('e')], cut: 'other', stand: 'there'),
      ),
    ]) {
      expect(await askedBy(tester, next), (before: 0, all: 1), reason: said);
      await theFrameIsShown(tester);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨the first picture of a canvas: as it is painted', (
    tester,
  ) async {
    await open(tester, rows);
    // Its screen is there from when the test says.
    final opener = debugOpenEngineScreen;
    final handed = Completer<void>();
    var isThere = false;
    debugOpenEngineScreen = (engine, width, height) async {
      final screen = await opener(engine, width, height);
      isThere = true;
      await handed.future;
      return screen;
    };
    await tester.pumpWidget(shows(rows, key: const ValueKey('another')));
    expect(
      await settleAsync(tester, () => isThere),
      isTrue,
      reason: '⛔premise',
    );
    expect(opened!.askedLast, 0, reason: '⛔premise');
    handed.complete();
    await tester.idle();
    await tester.pumpWidget(shows(rows, key: const ValueKey('another')));
    expect((askedAsTheSceneWasBuilt, opened!.askedLast), (1, 1));
    await theFrameIsShown(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨a canvas gone by the time the scene is built asks for '
      'nothing', (tester) async {
    await open(tester, rows);
    final stands = ValueNotifier(true);
    addTearDown(stands.dispose);
    Widget whileItStands(Widget app) => ValueListenableBuilder(
      valueListenable: stands,
      builder: (context, stands, _) => stands ? app : const SizedBox(),
    );
    await tester.pumpWidget(whileItStands(shows(rows)));
    await theFrameIsShown(tester);
    final had = opened!.askedLast;
    // Before the canvas's own call after the frame.
    tester.binding.addPostFrameCallback((_) {
      stands.value = false;
      tester.binding.buildOwner!
        ..buildScope(tester.binding.rootElement!)
        ..finalizeTree();
    });
    await tester.pumpWidget(whileItStands(shows(solo)));
    expect(find.byType(FramePictureView), findsNothing, reason: '⛔premise');
    expect(opened!.askedLast, had);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a playhead moved over the same rows and a run: as they are '
      'painted', (tester) async {
    await open(tester, rows);
    expect(
      await askedBy(tester, shows(rows, stand: 'there')),
      (before: 1, all: 1),
      reason: 'the playhead is elsewhere',
    );
    await theFrameIsShown(tester);
    for (final shown in [rows, solo]) {
      await tester.runAsync(
        () => run.pictures.make(frameOf(shown), shouldAbort: () => false),
      );
    }
    await tester.pumpWidget(shows(rows, plays: true, stand: 'there'));
    await theFrameIsShown(tester);
    expect(
      await askedBy(tester, shows(solo, plays: true, stand: 'there')),
      (before: 1, all: 1),
      reason: 'a run waits for no timeline',
    );
    await theFrameIsShown(tester);
    await tester.pumpWidget(const SizedBox());
  });
}

/// Where the timeline's rows are laid: as the scene of each of the app's
/// frames is built.
class _TheTimeline extends LeafRenderObjectWidget {
  const _TheTimeline(this.asked);

  final VoidCallback asked;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTimeline(
    asked,
  );
}

class _RenderTimeline extends RenderBox {
  _RenderTimeline(this._asked);

  final VoidCallback _asked;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.addLayer(_AskedLayer(_asked));
}

class _AskedLayer extends OffsetLayer with AskedAsTheSceneIsBuilt {
  _AskedLayer(this._asked);

  final VoidCallback _asked;

  @override
  bool asksAnew() {
    _asked();
    return false;
  }
}
