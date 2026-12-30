// A STROKE THROUGH A FRAME'S STEPS IS ALL IN ITS PICTURE — at each write, and
// once the cel holds it.
//
// A frame that waits for its steps — a plug-in's, a lens blur's — takes what
// its live rows moved a write at a time, each once the steps have run: the
// dabs laid meanwhile go in with the next. So each picture a write leaves is
// the stroke as it was at some dab, laid whole — and the last, all of it.
//
// 🗣️유저 2026-12-30 (card a-stroke-under-a-lens-blur-misses-a-rectangle):
// 「중간에 비어있는 사각형같은게 있어서 그 공간에 있어야할 획부분이 안보이게
// 되」 · 「펜 떼도 남아있고 다른 프레임 갔다오면 채워져. 1프레임만 사각
// 빈공간 생겻다가 사라질때가있고 펜 떼도 쭉 남아있을때도있음」. A write that
// began between the lift and the build that hands its cel laid the frame with
// the stroke in neither. ↩️What a step writes was compared with the frame laid
// whole on frames without such steps alone (`a_step_writes_what_its_dabs_
// moved_test.dart`).
@Tags(['gpu'])
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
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
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/engine_chain_holds.dart';
import 'package:anicel/src/native/engine_frame_tools.dart';
import 'package:anicel/src/services/brush_frame_display_cache_service.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart'
    show FramePictureKey;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/an_effect_sampled.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/poll_until.dart' show waitPatience;
import '../../helpers/settle_async.dart';

void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 4 * tileSize, height: 3 * tileSize);
  final page = canvasSize.canvasRect;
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
  final picture = (
    cut: Cut(
      id: key.cutId,
      name: 'Cut',
      duration: 1,
      canvasSize: canvasSize,
      layers: [
        for (final (cel, shown) in [
          (key, const FrameId('f')),
          (over, const FrameId('o')),
        ])
          Layer(
            id: cel.layerId,
            name: cel.layerId.value,
            frames: [Frame(id: shown, duration: 1)],
            timeline: {0: TimelineExposure.drawing(shown, length: 1)},
          ),
      ],
    ),
    frameIndex: 0,
    paintPaper: false,
    ghosts: FrameGhosts.none,
  );

  /// [effect] worn at a place of its own, [at]: run since the last there.
  ResolvedLayerEffect wornAt(String at, ResolvedLayerEffect effect) =>
      ResolvedLayerEffect(
        kind: effect.kind,
        values: effect.values,
        layers: effect.layers,
        plugin: effect.plugin,
        run: effect.run,
        worn: (owner: key.layerId, effect: EffectId(at), wearer: key.layerId),
      );
  ResolvedLayerEffect lens([Map<String, double> values = const {}]) => wornAt(
    'lens',
    fx(EffectKind.cameraLensBlur, {'blurRadius': 9, ...values}),
  );
  ResolvedLayerEffect plugin() => wornAt(
    'plugin',
    ResolvedLayerEffect(
      kind: EffectKind.plugin,
      plugin: shiftingFxPluginDescription,
      values: const [],
      run: fxPluginRunOf(
        // Ends in a later turn, as one the GPU runs does.
        ShiftingFxPlugin(
          by: 3,
          answersOnce: () => Zone.root.run(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          ),
        ),
      ),
    ),
  );

  /// The row the pen is on, its chain [effects].
  CompositeLeaf<CanvasStackRow> penOn(List<ResolvedLayerEffect> effects) =>
      CompositeLeaf(
        CanvasActiveLayerRow(opacity: 1, frameKey: key, effects: effects),
      );

  /// Ink in every tile, some of it not fully opaque.
  BitmapSurface aCel(int hue) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      for (var y = 0; y < 3; y += 1)
        for (var x = 0; x < 4; x += 1)
          TileCoord(x: x, y: y): BitmapTile(
            size: tileSize,
            pixels: Uint8List.fromList([
              for (var row = 0; row < tileSize; row += 1)
                for (var column = 0; column < tileSize; column += 1)
                  ...((column ~/ 16 + row ~/ 16).isEven
                      ? [hue, (column * 3) % 256, 90, 160]
                      : const [0, 0, 0, 0]),
            ]),
          ),
    },
  );

  /// A line across the page, over the tiles' edges.
  final dabs = [
    for (var i = 0; i < 10; i += 1)
      BrushDab(
        center: CanvasPoint(x: 40.0 + i * 46, y: 60.0 + i * 25),
        color: 0xFF102030,
        size: 30,
        opacity: 0.9,
        flow: 1,
        hardness: 0.6,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: i,
      ),
  ];

  /// A canvas standing on [nodes]' frame over [store], a stroke to be laid.
  Future<_Standing> standOn(
    WidgetTester tester,
    _Landings store,
    List<CompositeNode<CanvasStackRow>> nodes,
  ) async {
    final cels = BrushFrameStore();
    keepInAFile(cels, {key: aCel(200), over: aCel(40)});
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    addTearDown(store.dispose);
    final overlay = ActiveStrokeOverlayModel(tileSize: tileSize);
    addTearDown(overlay.dispose);
    final run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => nodes,
    );
    BitmapSurface thePensCel() => BrushFrameDisplayCacheService(
      frameStore: cels,
      canvasSize: canvasSize,
    ).prepareFramePreview(key).previewSurface;
    overlay.preBlendBase = thePensCel();
    // One view from the first build to the last, as the app's is.
    final screen = GlobalKey();
    final standing = _Standing(
      tester,
      cels: cels,
      overlay: overlay,
      thePensCel: thePensCel,
      dabs: dabs,
      stand: (live) => onAScreen(
        screen,
        size: page.size,
        under: const Color(0xFFFFFFFF),
        view: standingOn(
          run,
          key: ValueKey(store),
          picture: picture,
          nodes: nodes,
          viewport: CanvasViewport(),
          live: (
            activeSurfacePainter: live,
            floatOverlay: null,
            liftedRows: const {},
          ),
        ),
      ),
    );
    store.laidSoFar = () => standing.laid;
    standing.onScreen = () => shotOf(tester, screen);
    standing.framesOwn = () => switch (store.peek(
      run.pictures.keyOfStack(nodes, picture),
    )) {
      null => null,
      final own => pixelsOfPicture(own, page),
    };
    standing
      ..shown = () {
        final shown = run.pictures.keyOfStack(nodes, picture);
        return store.peek(keptByTheCanvas(tester, shown)) ?? store.peek(shown)!;
      }
      ..picture = () => pixelsOfPicture(standing.shown(), page);
    await standing.build();
    expect(
      await settleAsync(
        tester,
        () => store.bytesOf(run.pictures.keyOfStack(nodes, picture)) != null,
      ),
      isTrue,
      reason: 'LIVENESS: the frame\'s picture is made',
    );
    await theFrameIsShown(tester);
    return standing;
  }

  /// The frame [nodes] stack with [strokes] on the pen's cel, each of so
  /// many dabs, laid whole.
  Future<Uint8List> wholeAt(
    WidgetTester tester,
    List<CompositeNode<CanvasStackRow>> nodes,
    List<int> strokes,
  ) async {
    final store = _Landings();
    final standing = await standOn(tester, _Landings(), nodes);
    for (final count in strokes) {
      await standing.dab(count);
      await standing.lift();
    }
    // Another view, over a store of its own: nothing patched.
    final cels = standing.cels;
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    addTearDown(store.dispose);
    final run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => nodes,
    );
    await tester.pumpWidget(
      onAScreen(
        GlobalKey(),
        size: page.size,
        under: const Color(0xFFFFFFFF),
        view: standingOn(
          run,
          key: ValueKey(store),
          picture: picture,
          nodes: nodes,
          viewport: CanvasViewport(),
          live: (
            activeSurfacePainter: standing.painter(),
            floatOverlay: null,
            liftedRows: const {},
          ),
        ),
      ),
    );
    final shown = run.pictures.keyOfStack(nodes, picture);
    expect(
      await settleAsync(tester, () => store.bytesOf(shown) != null),
      isTrue,
      reason: 'LIVENESS: laid whole',
    );
    expect(store.landed, isEmpty, reason: '⛔premise: nothing patched');
    final pixels = pixelsOfPicture(store.peek(shown)!, page);
    await tester.pumpWidget(const SizedBox());
    return pixels;
  }

  final frames = <String, List<CompositeNode<CanvasStackRow>> Function()>{
    'under a lens blur': () => [
      penOn([lens()]),
    ],
    'under a plug-in': () => [
      penOn([plugin()]),
    ],
    'under a blur, a lens blur and a plug-in': () => [
      penOn([
        fx(EffectKind.blur, const {'blurriness': 8}),
        lens(),
        plugin(),
      ]),
    ],
    'under a lens blur, in a folder under another': () => [
      CompositeGroup(
        children: [
          penOn([lens()]),
        ],
        opacity: 1,
        blendMode: LayerBlendMode.normal,
        effects: [
          wornAt('folder', fx(EffectKind.cameraLensBlur, {'blurRadius': 4})),
        ],
      ),
    ],
    _readByAnother: () => [
      penOn(const []),
      CompositeReadsRows(
        node: CompositeLeaf(
          CanvasLayerImageRequest(
            frameKey: over,
            opacity: 0.6,
            effects: [
              fx(
                EffectKind.cameraLensBlur,
                {'blurRadius': 7, 'blurFocalDistance': 128},
                layers: {'blurMapLayer': key.layerId},
              ),
            ],
          ),
        ),
        rows: {
          key.layerId: [penOn(const [])],
        },
      ),
    ],
  };

  for (final MapEntry(key: where, value: nodesOf) in frames.entries) {
    testWidgets('a stroke $where: each write leaves the frame as it was at a '
        'dab, and the last all of it', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final nodes = nodesOf();
      final store = _Landings();
      final standing = await standOn(tester, store, nodes);
      for (var i = 0; i < dabs.length; i += 1) {
        await standing.dab(1);
        await tester.pump();
        // The writes and the dabs come across one another.
        await _turnsFor(tester, Duration(milliseconds: i % 3 * 7));
      }
      await theFrameIsShown(tester);
      final landed = [...store.landed];
      expect(
        landed.last.at,
        dabs.length,
        reason: 'the last write holds the whole stroke',
      );
      // A row that wears no step is laid as it is by the time the write goes
      // in, where the write reaches: a dab come meanwhile is in it as far as
      // that — 🔬on a Mac each time (검증/맥 2026-12-31, card
      // the-rounds-apple-tests-run-on-the-users-mac), and the next write
      // has the rest of it.
      final laidAsItIs = where == _readByAnother;
      final whole = {
        for (final at in {
          for (final (:at, :by, pixels: _) in landed)
            for (var dab = at; dab <= (laidAsItIs ? by : at); dab += 1) dab,
        })
          at: await wholeAt(tester, nodes, [at]),
      };
      for (final (:at, :by, :pixels) in landed) {
        expect(
          _apart(pixels, [
            for (var dab = at; dab <= (laidAsItIs ? by : at); dab += 1)
              whole[dab]!,
          ]),
          isEmpty,
          reason: 'written at dab $at of ${dabs.length}, in at $by',
        );
      }
    });

    for (final (what, next, built) in [
      ('', false, false),
      (
        ', the next stroke begun before the build that hands its cel',
        true,
        false,
      ),
      (', that build come before the write ends', false, true),
    ]) {
      testWidgets('a stroke $where that lifts while a write is on its '
          'way$what: no write leaves the frame without it', (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        final nodes = nodesOf();
        final store = _Landings();
        final standing = await standOn(tester, store, nodes);
        await standing.dab(4);
        await tester.pump();
        expect(store.onTheirWay, 1, reason: '⛔premise: on its way');
        await standing.dab(4);
        await tester.pump();
        expect(store.landed, isEmpty, reason: '⛔premise: on its way still');
        await standing.lift();
        if (next) {
          await standing.dab(2);
        }
        if (built) {
          await standing.build();
          expect(store.landed, isEmpty, reason: '⛔premise: on its way still');
        }
        // The app's turns go on, no build yet but that one.
        final gone = DateTime.now().add(waitPatience);
        while (store.onTheirWay > 0 && DateTime.now().isBefore(gone)) {
          await _turnsFor(tester, const Duration(milliseconds: 5));
        }
        expect(store.onTheirWay, 0, reason: 'LIVENESS: it has ended');
        final before = store.landed.length;
        await standing.build();
        await theFrameIsShown(tester);
        final landed = [...store.landed];
        final held = standing.picture();
        final own = standing.framesOwn();
        final atFour = await wholeAt(tester, nodes, [4]);
        expect(
          _apart(held, [
            await wholeAt(tester, nodes, next ? [8, 2] : [8]),
          ]),
          isEmpty,
          reason: 'the picture holds the strokes',
        );
        if (own != null) {
          expect(
            _apart(own, [
              await wholeAt(tester, nodes, [8]),
            ]),
            isEmpty,
            reason: 'the frame\'s key answers with what its cel holds',
          );
        }
        if (built) {
          return;
        }
        for (final (:at, :pixels, by: _) in landed.take(before)) {
          expect(at, 4, reason: 'no write begins before the build');
          expect(_apart(pixels, [atFour]), isEmpty);
        }
      });
    }
  }

  // Card a-stroke-under-a-lens-blur-lags-the-pen, 2026-12-31.
  for (final (what, another, nodesOf) in [
    ('the picture shown', false, frames.values.first),
    for (final MapEntry(key: where, value: nodesOf) in frames.entries)
      (
        'a picture of its own, another screen holding the one shown: $where',
        true,
        nodesOf,
      ),
  ]) {
    testWidgets('🚨a stroke\'s last write is on the screen once it is in, '
        'nothing after it asking for a paint: into $what', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final nodes = nodesOf();
      final store = _Landings();
      final standing = await standOn(tester, store, nodes);
      final before = standing.shown();
      if (another) {
        addTearDown(before.hold().release);
      }
      await standing.dab(1);
      await tester.pump();
      expect(store.onTheirWay, 1, reason: '⛔premise: on its way');
      while (tester.binding.hasScheduledFrame) {
        await tester.pump();
      }
      final without = await standing.onScreen();
      final gone = DateTime.now().add(waitPatience);
      while (store.onTheirWay > 0 && DateTime.now().isBefore(gone)) {
        await _turnsFor(tester, const Duration(milliseconds: 5));
      }
      expect(store.landed, hasLength(1), reason: 'LIVENESS: it went in');
      expect(identical(standing.shown(), before), !another);
      // As the app's own frames come: one asked for, or none.
      for (var frame = 0; frame < 20; frame += 1) {
        await _turnsFor(tester, const Duration(milliseconds: 2));
        if (tester.binding.hasScheduledFrame) {
          await tester.pump();
        }
      }
      expect(differences(without, await standing.onScreen()), isNotEmpty);
    });
  }

  for (final (what, first) in <(String, _Write)>[
    ('goes in nowhere', (_) async => null),
    ('throws', (_) => Future.error(StateError('a write that would not go'))),
  ]) {
    testWidgets('🚨what a write that $what was to lay goes in with the next — '
        'asked for once the stroke goes on, not at each paint', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final nodes = [
        penOn([lens()]),
      ];
      final store = _Landings();
      final standing = await standOn(tester, store, nodes);
      final said = <Object>[];
      final reports = FlutterError.onError;
      FlutterError.onError = (details) => said.add(details.exception);
      addTearDown(() => FlutterError.onError = reports);
      store.instead = first;
      await standing.dab(5);
      await tester.pump();
      await _turnsFor(tester, const Duration(milliseconds: 5));
      expect(store.instead, isNull, reason: '⛔premise: it was asked');
      if (what == 'throws') {
        for (var paint = 0; paint < 4; paint += 1) {
          tester.renderObject(theFrameScreenIn(theFramesPicture()))
              .markNeedsPaint();
          await tester.pump();
          await _turnsFor(tester, const Duration(milliseconds: 5));
        }
        expect(store.asked, 1);
        expect(said, hasLength(1));
      }
      // Its last dabs, far from the first.
      await standing.dab(5);
      await tester.pump();
      await theFrameIsShown(tester);
      FlutterError.onError = reports;
      expect(
        _apart(standing.picture(), [
          await wholeAt(tester, nodes, [10]),
        ]),
        isEmpty,
      );
    });
  }
}

/// One write through a frame's steps, in a store's place.
typedef _Write = Future<FramePictureKey?> Function(Rect rect);

/// A canvas standing on a frame, and the stroke laid on it.
final class _Standing {
  _Standing(
    this.tester, {
    required this.cels,
    required this.overlay,
    required this.thePensCel,
    required this.dabs,
    required this.stand,
  });

  final WidgetTester tester;
  final BrushFrameStore cels;
  final ActiveStrokeOverlayModel overlay;
  final BitmapSurface Function() thePensCel;
  final List<BrushDab> dabs;
  final Widget Function(BitmapSurfacePainter live) stand;

  /// What the screen it stands on shows.
  late final Future<Shot> Function() onScreen;

  /// The canvas's picture ([picture]), itself.
  late final EngineFramePicture Function() shown;

  /// What the canvas's picture holds now: its own where it shows what no
  /// cel stores, else the frame's.
  late final Uint8List Function() picture;

  /// What the frame's own key answers with, if anything: what every other
  /// screen of the frame shows — a play, a shot, the frame come back to.
  late final Uint8List? Function() framesOwn;

  /// How many dabs are laid.
  int laid = 0;

  BrushLiveStrokeRasterizer _stroke = _aStroke();
  static BrushLiveStrokeRasterizer _aStroke() => BrushLiveStrokeRasterizer(
    pasteboard: const CanvasSize(
      width: 4 * defaultCelTileSize,
      height: 3 * defaultCelTileSize,
    ).pasteboardAt(PasteboardReach.whole),
    tileSize: defaultCelTileSize,
  );

  BitmapSurfacePainter painter() => BitmapSurfacePainter(
    surface: thePensCel(),
    overlayModel: overlay,
    showTransparentBackground: false,
    lineage: 'a-stroke-through-steps',
  );

  /// The canvas built, the pen's row as committed.
  Future<void> build() => tester.pumpWidget(stand(painter()));

  /// The stroke's next [count] dabs laid, no frame drawn.
  Future<void> dab(int count) async {
    for (var i = 0; i < count; i += 1) {
      final from = overlay.dabs.length;
      overlay.dabs.add(dabs[laid]);
      laid += 1;
      overlay.updateRegion(
        source: _stroke,
        region: _stroke.blendFrom(overlay.dabs, from: from)!,
      );
    }
  }

  /// The pen lifts: the cel takes the tiles the overlay showed, and the
  /// overlay lets go of the stroke, in one call — the build comes after.
  Future<void> lift() async {
    final shown = overlay.landedTiles;
    final surface = thePensCel().putTiles([
      for (final MapEntry(key: coord, value: (:tile, revision: _))
          in shown.entries)
        (coord: coord, tile: tile),
    ]);
    for (final MapEntry(key: coord, value: (:tile, :revision))
        in shown.entries) {
      overlay.takeTileImageAt(coord, revision: revision, landing: tile);
    }
    cels
      ..storeBakedSurface(_pensCel, surface)
      ..markCelEdited(_pensCel);
    overlay
      ..reset()
      ..preBlendBase = surface;
    _stroke = _aStroke();
  }

  static const _pensCel = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('inked'),
    pictureId: PictureId.first(FrameId('f')),
  );
}

/// The app's turns gone on with for [time], no frame drawn: what ends in
/// the real event loop, and what waits on it on the test's own clock.
Future<void> _turnsFor(WidgetTester tester, Duration time) async {
  await tester.runAsync(() => Future<void>.delayed(time));
  turnThePumpedClock(tester);
}

/// A store that keeps what each write through a frame's steps left its
/// picture as, how many dabs were laid when it was asked, and how many by the
/// time it was in.
class _Landings extends EngineFramePictureStore<FramePictureKey> {
  _Landings() : super(tools: () => appEngineFrameTools);

  int Function() laidSoFar = () => 0;
  int onTheirWay = 0;
  int asked = 0;

  /// What the next write does instead, once.
  _Write? instead;
  final List<({int at, int by, Uint8List pixels})> landed = [];

  @override
  Future<FramePictureKey?> patchThrough({
    required ({
      FramePictureKey from,
      FramePictureKey to,
      StackedFrame frame,
    })?
    Function()
    into,
    required Rect rect,
    EngineChainHolds? holds,
  }) async {
    onTheirWay += 1;
    asked += 1;
    final at = laidSoFar();
    try {
      if (instead case final instead?) {
        this.instead = null;
        return await instead(rect);
      }
      final to = await super.patchThrough(into: into, rect: rect, holds: holds);
      if (to != null) {
        landed.add((
          at: at,
          by: laidSoFar(),
          pixels: pixelsOfPicture(
            peek(to)!,
            const CanvasSize(
              width: 4 * defaultCelTileSize,
              height: 3 * defaultCelTileSize,
            ).canvasRect,
          ),
        ));
      }
      return to;
    } finally {
      onTheirWay -= 1;
    }
  }
}

/// The frame whose pen's row wears no step, read by another's.
const _readByAnother = 'read by the lens blur of a row over it';

/// Where [a] — pixels of the page — is as none of [any] is: the box of it,
/// and how many pixels.
String _apart(Uint8List a, List<Uint8List> any) {
  const across = 4 * defaultCelTileSize;
  var count = 0;
  Rect? box;
  for (var at = 0; at < a.length; at += 4) {
    if (any.any(
      (b) =>
          a[at] == b[at] &&
          a[at + 1] == b[at + 1] &&
          a[at + 2] == b[at + 2] &&
          a[at + 3] == b[at + 3],
    )) {
      continue;
    }
    count += 1;
    final pixel = Rect.fromLTWH(
      at ~/ 4 % across + 0.0,
      at ~/ 4 ~/ across + 0.0,
      1,
      1,
    );
    box = box?.expandToInclude(pixel) ?? pixel;
  }
  return count == 0 ? '' : '$count pixels in $box';
}
