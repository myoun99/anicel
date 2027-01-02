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

import 'package:anicel/src/core/stroke_times.dart';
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
import 'package:anicel/src/native/plan_plugins.dart' show LensStepInput;
import 'package:anicel/src/services/brush_frame_display_cache_service.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/fx_plugin_stages.dart';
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
  const read = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('read'),
    pictureId: PictureId.first(FrameId('r')),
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
          (read, const FrameId('r')),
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
  ResolvedLayerEffect plugin({
    int by = 3,
    Future<void> Function()? answersOnce,
    bool goesThrough = false,
  }) => wornAt(
    'plugin',
    ResolvedLayerEffect(
      kind: EffectKind.plugin,
      plugin: shiftingFxPluginDescription,
      values: const [],
      run: fxPluginRunOf(
        // Ends in a later turn, as one the GPU runs does.
        ShiftingFxPlugin(
          by: by,
          goesThrough: goesThrough,
          answersOnce:
              answersOnce ??
              () => Zone.root.run(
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
    var handed = nodes;
    final run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => handed,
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
      pen: key,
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
          nodes: handed,
          viewport: CanvasViewport(),
          live: live == null
              ? null
              : (
                  activeSurfacePainter: live,
                  floatOverlay: null,
                  liftedRows: const {},
                ),
        ),
      ),
    );
    store.laidSoFar = () => standing.laid;
    standing.holds = run.pictures.heldNodes;
    standing.handAnew = (nodes) {
      handed = nodes;
      return standing.build();
    };
    standing.onScreen = () => shotOf(tester, screen);
    standing.framesOwn = () => switch (store.peek(
      run.pictures.keyOfStack(handed, picture),
    )) {
      null => null,
      final own => pixelsOfPicture(own, page),
    };
    standing
      ..shown = () {
        final shown = run.pictures.keyOfStack(handed, picture);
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
  /// many dabs, laid whole — [read]'s cel holding a stroke of so many.
  Future<Uint8List> wholeAt(
    WidgetTester tester,
    List<CompositeNode<CanvasStackRow>> nodes,
    List<int> strokes, {
    int readAt = 0,
  }) async {
    final store = _Landings();
    final readFrom = await standOn(tester, _Landings(), nodes);
    await readFrom.dab(readAt);
    await readFrom.lift();
    final standing = await standOn(tester, _Landings(), nodes);
    standing.cels.storeBakedSurface(read, readFrom.thePensCel());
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

  /// The pen's row, wearing nothing, under a row whose lens blurs by [map].
  List<CompositeNode<CanvasStackRow>> readByALens(
    CompositeLeaf<CanvasStackRow> map,
  ) => [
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
        key.layerId: [map],
      },
    ),
  ];

  /// That frame, the lens's map a stored cel ([read]): what a write of the
  /// frame leaves, its ink and what the lens read each of a time of its own.
  final readFromACel = readByALens(
    const CompositeLeaf(CanvasLayerImageRequest(frameKey: read, opacity: 1)),
  );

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
    _readByAnother: () => readByALens(penOn(const [])),
  };

  // 🚨A ROW THAT WEARS NO STEP IS WHOLE AS IT IS BY THE TIME A WRITE IS IN, and
  // what a step made is of when the write was asked for: its ink waits for
  // no other row's lens, and a dab come meanwhile is not cut off at the edge
  // of what the write was asked for (검증/맥 2026-12-31, card
  // the-rounds-apple-tests-run-on-the-users-mac — a Mac's writes and dabs
  // came across one another so each time).
  for (final painted in [false, true]) {
    testWidgets('a write lays the ink of a row that wears no step whole as it '
        'is by then, what reads it as it was: a dab '
        '${painted ? '' : 'not '}painted meanwhile', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final nodes = readByALens(penOn(const []));
      final store = _Landings();
      final standing = await standOn(tester, store, nodes);
      await standing.dab(2);
      await tester.pump();
      expect(store.onTheirWay, 1, reason: '⛔premise: on its way');
      await standing.dab(1);
      if (painted) {
        await tester.pump();
      }
      expect(store.landed, isEmpty, reason: '⛔premise: on its way still');
      final tooLate = DateTime.now().add(waitPatience);
      while (store.landed.isEmpty && DateTime.now().isBefore(tooLate)) {
        await _turnsFor(tester, const Duration(milliseconds: 2));
      }
      // The hand stands still from here: what is asked for by now is all.
      if (tester.binding.hasScheduledFrame) {
        await tester.pump();
      }
      await theFrameIsShown(tester);

      final (:at, :by, :pixels) = store.landed.first;
      expect((at, by), (2, 3), reason: '⛔premise');
      expect(
        _apart(pixels, await wholeAt(tester, readFromACel, [by], readAt: at)),
        isEmpty,
      );
      expect(
        _apart(
          await wholeAt(tester, readFromACel, [by], readAt: by),
          await wholeAt(tester, nodes, [by]),
        ),
        isEmpty,
        reason: '⛔premise: a stored cel is read as the pen\'s row is',
      );
      expect(
        _apart(
          store.landed.last.pixels,
          await wholeAt(tester, nodes, [by]),
        ),
        isEmpty,
        reason: 'what reads it has caught up, no dab come after',
      );
    });
  }

  // 🚨★★★INK WAITS FOR NO LENS (관제 2026-12-31, card a-stroke-drawn-before-a-
  // lens-picture-comes-is-not-seen): a tamaboke laid on a MacBook Neo, a
  // stroke of 2 s begun half a second after was first seen at 2.54 s, whole.
  for (final (ended, endsAt) in [
    ('after the stroke has landed', 10),
    ('while it is drawn', 4),
  ]) {
    testWidgets('🎯a stroke on a row an effect was just laid on is seen dab by '
        'dab on the row as it was, the effect\'s run ended $ended, and in the '
        'picture that comes then', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final bare = [penOn(const [])];
      final standing = await standOn(tester, _Landings(), bare);
      final asDrawn = <Shot>[];
      Future<void> drawnOn(
        _Standing standing,
        Future<void> Function(int laid) then,
      ) async {
        for (final count in [2, 2, 3, 3]) {
          await standing.dab(count);
          await tester.pump();
          await then(standing.laid);
        }
        await standing.lift();
        await standing.build();
        await tester.pump();
      }

      await drawnOn(
        standing,
        (_) async => asDrawn.add(await standing.onScreen()),
      );
      await theFrameIsShown(tester);
      asDrawn.add(await standing.onScreen());
      final worn = await standOn(tester, _Landings(), [
        penOn([plugin()]),
      ]);
      await drawnOn(worn, (_) async {});
      await theFrameIsShown(tester);
      final withTheEffect = await worn.onScreen();
      expect(
        _apart(withTheEffect.rgba, asDrawn.last.rgba),
        isNotEmpty,
        reason: '⛔premise',
      );

      final ends = Completer<void>();
      var runs = 0;
      final under = await standOn(tester, _Landings(), bare);
      await under.handAnew([
        penOn([
          plugin(
            answersOnce: () {
              runs += 1;
              return ends.future;
            },
          ),
        ]),
      ]);
      await _turnsFor(tester, const Duration(milliseconds: 20));
      expect(runs, 1, reason: '⛔premise: on its way');
      final seen = <Shot>[];
      await drawnOn(under, (laid) async {
        if (laid == endsAt) {
          ends.complete();
          await _turnsFor(tester, const Duration(milliseconds: 60));
          await tester.pump();
        }
        seen.add(await under.onScreen());
        expect(runs, 1, reason: 'the ink runs no effect');
      });
      if (!ends.isCompleted) {
        seen.add(await under.onScreen());
        ends.complete();
      }
      for (final (i, shot) in seen.indexed) {
        expect(_apart(shot.rgba, asDrawn[i].rgba), isEmpty, reason: 'at $i');
      }
      // Frame by frame to the picture that holds both: each is all of the one
      // or all of the other — the stroke gone from none, and in none twice.
      final shown = <bool>[];
      final tooLate = DateTime.now().add(waitPatience);
      while (!shown.contains(true) && DateTime.now().isBefore(tooLate)) {
        await _turnsFor(tester, const Duration(milliseconds: 2));
        await tester.pump();
        final now = (await under.onScreen()).rgba;
        final worn = _apart(now, withTheEffect.rgba).isEmpty;
        if (!worn) {
          expect(
            _apart(now, asDrawn.last.rgba),
            isEmpty,
            reason: 'the frame ${shown.length} on',
          );
        }
        shown.add(worn);
      }
      expect(shown, contains(true), reason: 'LIVENESS: its picture came');
      await theFrameIsShown(tester);
      expect(
        _apart((await under.onScreen()).rgba, withTheEffect.rgba),
        isEmpty,
      );
    });
  }

  // Its picture came while the ink held it back, and nothing is handed anew:
  // no cel took the stroke.
  testWidgets('🎯a stroke let go of with none of it landed, an effect just laid '
      'run while it was drawn, leaves the effect\'s picture', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final worn = await standOn(tester, _Landings(), [
      penOn([plugin()]),
    ]);
    await theFrameIsShown(tester);
    final withTheEffect = (await worn.onScreen()).rgba;
    final ends = Completer<void>();
    final standing = await standOn(tester, _Landings(), [penOn(const [])]);
    final bare = (await standing.onScreen()).rgba;
    expect(_apart(bare, withTheEffect), isNotEmpty, reason: '⛔premise');
    await standing.handAnew([
      penOn([plugin(answersOnce: () => ends.future)]),
    ]);
    await _turnsFor(tester, const Duration(milliseconds: 20));
    await standing.dab(4);
    await tester.pump();
    ends.complete();
    await _turnsFor(tester, const Duration(milliseconds: 60));
    await tester.pump();
    final drawn = (await standing.onScreen()).rgba;
    expect(_apart(drawn, bare), isNotEmpty, reason: '⛔premise');
    expect(_apart(drawn, withTheEffect), isNotEmpty, reason: '⛔premise');

    standing.overlay.reset();
    await theFrameIsShown(tester);
    await tester.pump();
    expect(_apart((await standing.onScreen()).rgba, withTheEffect), isEmpty);
  });

  // The picture of a value passed over is shown while the next is to come —
  // but not over a stroke it has none of.
  for (final landed in [false, true]) {
    testWidgets('🎯the picture of a value passed over takes no stroke '
        '${landed ? 'landed since' : 'in hand'} off the screen', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final passed = Completer<void>();
      final ends = Completer<void>();
      var runs = 0;
      final standing = await standOn(tester, _Landings(), [penOn(const [])]);
      await standing.handAnew([
        penOn([
          plugin(
            answersOnce: () {
              runs += 1;
              return passed.future;
            },
          ),
        ]),
      ]);
      await _turnsFor(tester, const Duration(milliseconds: 20));
      expect(runs, 1, reason: '⛔premise: on its way');
      await standing.handAnew([
        penOn([plugin(by: 5, answersOnce: () => ends.future)]),
      ]);
      await standing.dab(4);
      await tester.pump();
      if (landed) {
        await standing.lift();
        await standing.build();
        await tester.pump();
      }
      final drawn = (await standing.onScreen()).rgba;

      passed.complete();
      for (var turn = 0; turn < 12; turn += 1) {
        await _turnsFor(tester, const Duration(milliseconds: 8));
        await tester.pump();
        expect(_apart((await standing.onScreen()).rgba, drawn), isEmpty);
      }
      expect(ends.isCompleted, isFalse, reason: '⛔premise');
      ends.complete();
      if (!landed) {
        await standing.lift();
        await standing.build();
      }
      await theFrameIsShown(tester);
      expect(
        _apart((await standing.onScreen()).rgba, drawn),
        isNotEmpty,
        reason: 'LIVENESS: the picture of the value come to',
      );
    });
  }

  for (final theEffectFirst in [true, false]) {
    testWidgets('🎯an effect just laid and a stroke drawn before its picture '
        'came, taken back, the ${theEffectFirst ? 'effect' : 'stroke'} first: '
        'nothing of either is left', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final bare = [penOn(const [])];
      final standing = await standOn(tester, _Landings(), bare);
      Future<Uint8List> seen() async => (await standing.onScreen()).rgba;
      final blank = await seen();
      final celBefore = standing.thePensCel();
      final ends = Completer<void>();
      Future<void> theStrokeTakenBack() async {
        standing.cels
          ..storeBakedSurface(key, celBefore)
          ..markCelEdited(key);
        standing.overlay.preBlendBase = celBefore;
        await standing.build();
        await tester.pump();
      }

      await standing.handAnew([
        penOn([plugin(answersOnce: () => ends.future)]),
      ]);
      await _turnsFor(tester, const Duration(milliseconds: 20));
      await standing.dab(4);
      await tester.pump();
      await standing.lift();
      await standing.build();
      await tester.pump();
      final stroke = await seen();
      expect(_apart(stroke, blank), isNotEmpty, reason: '⛔premise');

      if (theEffectFirst) {
        await standing.handAnew(bare);
        await tester.pump();
        expect(_apart(await seen(), stroke), isEmpty);
        ends.complete();
        await theFrameIsShown(tester);
        expect(_apart(await seen(), stroke), isEmpty);
        await theStrokeTakenBack();
      } else {
        await theStrokeTakenBack();
        expect(_apart(await seen(), blank), isEmpty);
        ends.complete();
        await theFrameIsShown(tester);
        expect(_apart(await seen(), blank), isNotEmpty, reason: 'the effect');
        await standing.handAnew(bare);
      }
      await theFrameIsShown(tester);
      expect(_apart(await seen(), blank), isEmpty);
    });
  }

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
      for (final (:at, :by, :pixels) in landed) {
        expect(
          _apart(
            pixels,
            where == _readByAnother
                ? await wholeAt(tester, readFromACel, [by], readAt: at)
                : await wholeAt(tester, nodes, [at]),
          ),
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
          _apart(
            held,
            await wholeAt(tester, nodes, next ? [8, 2] : [8]),
          ),
          isEmpty,
          reason: 'the picture holds the strokes',
        );
        if (own != null) {
          expect(
            _apart(own, await wholeAt(tester, nodes, [8])),
            isEmpty,
            reason: 'the frame\'s key answers with what its cel holds',
          );
        }
        if (built) {
          return;
        }
        for (final (:at, :pixels, by: _) in landed.take(before)) {
          expect(at, 4, reason: 'no write begins before the build');
          expect(_apart(pixels, atFour), isEmpty);
        }
      });
    }
  }

  // What every other screen of the frame asks for holds what its cels hold:
  // a dab no cel holds is this canvas's alone, laid with a write or not.
  for (final MapEntry(key: where, value: nodesOf) in frames.entries) {
    testWidgets('a stroke lifted $where, the next begun while its write is on '
        'its way: the frame\'s key answers without it', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final nodes = nodesOf();
      final store = _Landings();
      final standing = await standOn(tester, store, nodes);
      await standing.dab(4);
      await standing.lift();
      await standing.build();
      expect(store.onTheirWay, 1, reason: '⛔premise: on its way');
      await standing.dab(2);
      final gone = DateTime.now().add(waitPatience);
      while (store.onTheirWay > 0 && DateTime.now().isBefore(gone)) {
        await _turnsFor(tester, const Duration(milliseconds: 5));
      }
      expect(store.landed, hasLength(1), reason: 'LIVENESS: it went in');
      final own = standing.framesOwn();
      if (own != null) {
        expect(_apart(own, await wholeAt(tester, nodes, [4])), isEmpty);
      }
    });
  }

  // 🔬검증/맥 2027-01-01 (card a-stroke-on-a-lens-frame-just-stepped-to-waits-
  // for-its-picture): the first stroke on a frame stepped to was seen 394 ms
  // after the pen, 71 in place: a frame made ahead keeps no step for a pen.
  group('a frame come to rest on, its picture made ahead,', () {
    /// What each lens blur run from here on is told changed since the last:
    /// null, run whole.
    List<Object?> lensRuns() {
      final heard = <Object?>[];
      LensStepInput.debugRunSince = heard.add;
      addTearDown(() => LensStepInput.debugRunSince = null);
      return heard;
    }

    /// A canvas that stands on a frame under a lens, nothing of the lens kept
    /// for the pen: as on one a walk made.
    Future<_Standing> come(
      WidgetTester tester,
      _Landings store,
      List<CompositeNode<CanvasStackRow>> nodes,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final standing = await standOn(tester, store, nodes);
      FxPluginStages.letGoOf(standing.overlay.preBlendBase!);
      return standing;
    }

    Future<void> rests(WidgetTester tester, int milliseconds) async {
      await tester.pump(Duration(milliseconds: milliseconds));
      await _turnsFor(tester, const Duration(milliseconds: 40));
      await theFrameIsShown(tester);
    }

    testWidgets('🎯has its lens run before the pen is down, and the first '
        'stroke runs it round its dabs alone', (tester) async {
      final runs = lensRuns();
      final nodes = [
        penOn([lens()]),
      ];
      final store = _Landings();
      final standing = await come(tester, store, nodes);
      final own = runs.length;
      expect(own, greaterThan(0), reason: '⛔premise: run for its picture');
      final shown = (await standing.onScreen()).rgba;

      await rests(tester, 99);
      expect(runs, hasLength(own), reason: 'not at rest yet');
      final base = standing.overlay.preBlendBase!;
      expect(FxPluginStages.debugKeepsOn(base), isFalse);
      await rests(tester, 2);
      expect(runs.skip(own), [null], reason: 'whole, once');
      expect(FxPluginStages.debugKeepsOn(base), isTrue);
      expect(store.asked, 0, reason: 'no write');
      expect(_apart((await standing.onScreen()).rgba, shown), isEmpty);

      await standing.dab(4);
      await tester.pump();
      await theFrameIsShown(tester);
      expect(runs.skip(own + 1), isNotEmpty, reason: '⛔premise: it ran');
      expect(runs.skip(own + 1), everyElement(isNotNull));
      expect(
        _apart(standing.picture(), await wholeAt(tester, nodes, [4])),
        isEmpty,
      );
    });

    testWidgets('has its other folders run through their chains too, and '
        'held for the pen', (tester) async {
      final standing = await come(tester, _Landings(), [
        CompositeGroup(
          children: const [
            CompositeLeaf(CanvasLayerImageRequest(frameKey: over, opacity: 1)),
          ],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: [
            fx(EffectKind.blur, const {'blurriness': 8}),
          ],
        ),
        penOn([lens()]),
      ]);
      expect(standing.holds.heldBytes, greaterThan(0), reason: '⛔premise');
      standing.holds.clear();
      await rests(tester, 101);
      expect(standing.holds.heldBytes, greaterThan(0));
    });

    testWidgets('and left before it rested, has nothing run; left after, '
        'keeps nothing of what was', (tester) async {
      final runs = lensRuns();
      final nodes = [
        penOn([lens()]),
      ];
      final standing = await come(tester, _Landings(), nodes);
      final own = runs.length;
      await standing.handAnew([penOn(const [])]);
      await rests(tester, 200);
      expect(runs, hasLength(own), reason: 'left at once');

      await standing.handAnew(nodes);
      await theFrameIsShown(tester);
      FxPluginStages.letGoOf(standing.overlay.preBlendBase!);
      final again = runs.length;
      await rests(tester, 101);
      expect(runs, hasLength(again + 1), reason: '⛔premise: run ahead');
      await standing.handAnew([penOn(const [])]);
      await rests(tester, 200);
      await standing.handAnew(nodes);
      await theFrameIsShown(tester);
      expect(
        runs,
        hasLength(again + 2),
        reason: 'its picture found none of it kept, and ran it',
      );
    });

    testWidgets('and a stroke begun before it rested: runs its lens itself, '
        'once', (tester) async {
      final runs = lensRuns();
      final nodes = [
        penOn([lens()]),
      ];
      final standing = await come(tester, _Landings(), nodes);
      final own = runs.length;
      await standing.dab(4);
      // The app's next frame, long before the rest would be over.
      await tester.pump();
      await rests(tester, 200);
      expect(runs.skip(own), [null]);
      expect(
        _apart(standing.picture(), await wholeAt(tester, nodes, [4])),
        isEmpty,
      );
    });

    // 관제 2027-01-01: 「아무도 청하지 않은 일이 다음 프레임의 그림이나 첫 획을
    // 100ms 기다리게 하면 안 됩니다」.
    testWidgets('has it run as what nobody waits for yet, and a stroke waits '
        'for none of it: it is given up, and the stroke runs its own',
        (tester) async {
      final ends = [Completer<void>()..complete(), Completer<void>()];
      var runs = 0;
      final shifts = plugin(answersOnce: () {
        runs += 1;
        return ends[runs == 2 ? 1 : 0].future;
      });
      final runner = shifts.run!.runner as ShiftingFxPlugin;
      final nodes = [
        penOn([shifts]),
      ];
      final standing = await come(tester, _Landings(), nodes);
      // Held past the case, what comes after it waits for it for good.
      addTearDown(() => ends.last.isCompleted ? null : ends.last.complete());
      expect(runner.lastTold?.isAhead ?? false, isFalse, reason: 'for it');
      await tester.pump(const Duration(milliseconds: 101));
      await _turnsFor(tester, const Duration(milliseconds: 40));
      expect(runs, 2, reason: '⛔premise: on its way');
      final told = runner.lastTold!;
      expect(told.isAhead, isTrue);
      await standing.dab(4);
      await tester.pump();
      expect(told.isSo, isTrue);
      ends.last.complete();
      await theFrameIsShown(tester);
      expect(runs, 3, reason: 'ahead it is run no further');
      expect(runner.lastTold?.isAhead ?? false, isFalse);
      expect(
        _apart(standing.picture(), await wholeAt(tester, nodes, [4])),
        isEmpty,
      );
    });

    testWidgets('🚨left while it waits for its plug-in to be compiled, holds '
        'no stroke of the frame come to', (tester) async {
      final shifts = plugin();
      final runner = shifts.run!.runner as ShiftingFxPlugin;
      final compiles = Completer<void>();
      final store = _Landings();
      final standing = await come(tester, store, [
        penOn([shifts]),
      ]);
      runner.toCome = compiles.future;
      await tester.pump(const Duration(milliseconds: 101));
      await _turnsFor(tester, const Duration(milliseconds: 40));

      final next = [
        penOn([lens()]),
      ];
      await standing.handAnew(next);
      await theFrameIsShown(tester);
      await standing.dab(4);
      await tester.pump();
      await theFrameIsShown(tester);
      expect(compiles.isCompleted, isFalse, reason: '⛔premise: waits still');
      expect(store.landed, isNotEmpty);
      expect(
        _apart(standing.picture(), await wholeAt(tester, next, [4])),
        isEmpty,
      );
      compiles.complete();
      // The canvas is gone by now: what it waited for comes to nobody.
      await _turnsFor(tester, const Duration(milliseconds: 40));
    });

    for (final goesThrough in [false, true]) {
      testWidgets('left while it is run, keeps nothing of it'
          '${goesThrough ? ', though it went through' : ''}', (tester) async {
        final ends = [Completer<void>()..complete(), Completer<void>()];
        var runs = 0;
        final nodes = [
          penOn([
            plugin(
              goesThrough: goesThrough,
              answersOnce: () {
                runs += 1;
                return ends[runs == 2 ? 1 : 0].future;
              },
            ),
          ]),
        ];
        final standing = await come(tester, _Landings(), nodes);
        // Held past the case, what comes after it waits for it for good.
        addTearDown(() => ends.last.isCompleted ? null : ends.last.complete());
        expect(runs, 1, reason: '⛔premise');
        await tester.pump(const Duration(milliseconds: 101));
        await _turnsFor(tester, const Duration(milliseconds: 40));
        expect(runs, 2, reason: '⛔premise: on its way');
        final base = standing.overlay.preBlendBase!;
        await standing.handAnew([penOn(const [])]);
        // The frame come to stands by now: nothing is left once more behind
        // the run, to let go of what it is late with.
        await rests(tester, 200);
        ends.last.complete();
        await rests(tester, 200);
        expect(FxPluginStages.debugKeepsOn(base), isFalse);
        await standing.handAnew(nodes);
        await theFrameIsShown(tester);
        expect(runs, 3);
      });
    }

    for (final rested in [false, true]) {
      testWidgets('a run begun on it ${rested ? 'after' : 'before'} it rested '
          '${rested ? 'lets go of what was run' : 'has nothing run'}',
          (tester) async {
        final runs = lensRuns();
        final standing = await come(tester, _Landings(), [
          penOn([lens()]),
        ]);
        final own = runs.length;
        if (rested) {
          await rests(tester, 101);
          expect(runs, hasLength(own + 1), reason: '⛔premise: run ahead');
        }
        final before = runs.length;
        await standing.plays();
        await rests(tester, 200);
        expect(runs, hasLength(before), reason: 'none under a run');
        await standing.build();
        await standing.dab(4);
        await tester.pump();
        await theFrameIsShown(tester);
        expect(runs.skip(before).first, isNull, reason: 'nothing was kept');
      });
    }

    for (final (who, pen) in [('the same', key), ('another', over)]) {
      testWidgets('left for one of $who row whose picture is still to come, '
          'has nothing run either, though it is shown till then',
          (tester) async {
        final comes = Completer<void>();
        final runs = <String>[];
        final standing = await come(tester, _Landings(), [
          penOn([plugin(answersOnce: () async => runs.add('left'))]),
        ]);
        expect(runs, ['left'], reason: '⛔premise: for its picture');
        await standing.handAnew([
          CompositeLeaf(
            CanvasActiveLayerRow(
              opacity: 1,
              frameKey: pen,
              effects: [
                plugin(
                  by: 5,
                  answersOnce: () {
                    runs.add('come to');
                    return comes.future;
                  },
                ),
              ],
            ),
          ),
        ]);
        await tester.pump(const Duration(milliseconds: 200));
        await _turnsFor(tester, const Duration(milliseconds: 40));
        expect(runs, ['left', 'come to'], reason: 'for its picture alone');
        comes.complete();
        await theFrameIsShown(tester);
      });
    }
  });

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

  testWidgets('🔬how late the stroke is seen counts the lens: its step is told '
      'to be up in the frame drawn as the write is in, and in none before — '
      'nor where it went in nowhere', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(StrokeTimes.debugForget);
    final nodes = [
      penOn([lens()]),
    ];
    final store = _Landings();
    final standing = await standOn(tester, store, nodes);
    StrokeTimes.watch(() => null);
    StrokeTimes.pressed(by: 'stylus', size: 30, at: Duration.zero);
    Future<void> step() => _stepTimed(tester, standing);

    store.instead = (_) async => null;
    await step();
    await _turnsFor(tester, const Duration(milliseconds: 5));
    expect(store.onTheirWay, 0, reason: '⛔premise: it went in nowhere');
    expect(StrokeTimes.goesUp(), isNull);

    final took = <bool>[];
    standing.shown().addListener(
      () => took.add(StrokeTimes.goesUp() != null),
    );
    await step();
    expect(store.onTheirWay, 1, reason: '⛔premise: on its way');
    expect(StrokeTimes.goesUp(), isNull);
    await theFrameIsShown(tester);
    expect(store.landed, isNotEmpty, reason: 'LIVENESS: it went in');
    // The first step's own, asked for again, and the second's.
    expect(took, [true, true]);
    expect(StrokeTimes.goesUp(), isNull, reason: 'told once');
  });

  testWidgets('🔬its step is told to be up where its write goes into a picture '
      'of its own, another screen showing the one it was on', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(StrokeTimes.debugForget);
    final store = _Landings();
    final standing = await standOn(tester, store, [
      penOn([lens()]),
    ]);
    StrokeTimes.watch(() => null);
    StrokeTimes.pressed(by: 'stylus', size: 30, at: Duration.zero);
    final elsewhere = standing.shown().hold();
    addTearDown(elsewhere.release);

    await _stepTimed(tester, standing);
    expect(StrokeTimes.goesUp(), isNull);
    await theFrameIsShown(tester);
    expect(store.landed, isNotEmpty, reason: 'LIVENESS: it went in');
    expect(
      identical(standing.shown(), elsewhere),
      isFalse,
      reason: '⛔premise: into another',
    );
    expect(StrokeTimes.goesUp(), isNotNull);
  });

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
        _apart(standing.picture(), await wholeAt(tester, nodes, [10])),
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
    required this.pen,
    required this.thePensCel,
    required this.dabs,
    required this.stand,
  });

  final WidgetTester tester;
  final BrushFrameStore cels;
  final ActiveStrokeOverlayModel overlay;

  /// The cel the pen is on, and what it holds.
  final BrushFrameKey pen;
  final BitmapSurface Function() thePensCel;
  final List<BrushDab> dabs;
  final Widget Function(BitmapSurfacePainter? live) stand;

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

  /// What is held of its frames' chains for the pen.
  late final EngineChainHolds holds;

  /// The canvas built with the frame's rows as they are now.
  late final Future<void> Function(List<CompositeNode<CanvasStackRow>> nodes)
  handAnew;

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
    lineage: pen.cel,
  );

  /// The canvas built, the pen's row as committed.
  Future<void> build() => tester.pumpWidget(stand(painter()));

  /// The canvas built as a run draws it: no pen on it.
  Future<void> plays() => tester.pumpWidget(stand(null));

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

/// A dab of a stroke whose times are told ([StrokeTimes]), and the frame
/// after it.
Future<void> _stepTimed(WidgetTester tester, _Standing standing) async {
  StrokeTimes.sampled(Duration.zero);
  StrokeTimes.queued();
  StrokeTimes.stepped();
  await standing.dab(1);
  await tester.pump();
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
    required WriteThrough<FramePictureKey>? Function() into,
    EngineChainHolds? holds,
  }) async {
    onTheirWay += 1;
    asked += 1;
    final at = laidSoFar();
    try {
      if (instead case final instead?) {
        this.instead = null;
        return await instead(into()!.rect);
      }
      final to = await super.patchThrough(into: into, holds: holds);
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

/// Where [a] and [b] — pixels of the page — are apart: the box of it, and
/// how many pixels.
String _apart(Uint8List a, Uint8List b) {
  const across = 4 * defaultCelTileSize;
  var count = 0;
  Rect? box;
  for (var at = 0; at < a.length; at += 4) {
    if (a[at] == b[at] &&
        a[at + 1] == b[at + 1] &&
        a[at + 2] == b[at + 2] &&
        a[at + 3] == b[at + 3]) {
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
