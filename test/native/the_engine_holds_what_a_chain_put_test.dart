import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_chain_holds.dart';
import 'package:anicel/src/native/engine_frame_tools.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/guide_geometry.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/fx_plugin_stages.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_plugin_that_shifts.dart';
import '../helpers/a_shown_surface.dart';
import '../helpers/an_effect_sampled.dart';
import '../helpers/engine_screen_pins.dart';

/// 🚨★WHAT A CHAIN PUT IS HELD ON THE ENGINE (folder holding, 관제 11-08
/// 22:14): a blurred folder laid again as what it shows — its rows at the
/// revisions they stand at — lays what its chain put before and runs none
/// of it, as a frame whose folder holds other pixels under the same
/// revision shows; so does a blurred row, an adjustment crossfaded at part
/// mix, and a row reading a blur map, whose picture is the map's too. One
/// that shows another picture, or a row drawn live, runs it, as does one
/// on another paper; a row a posed lens reads as its map lays what its
/// chain put where it shows by itself. A canvas holds what it was laid
/// whole with last, beside what another canvas stands on; laid for none, a
/// step lets go of nothing. What is held fits the room
/// it is given, the hold used longest ago let go first, and the engine
/// counts what it keeps; a store's screens hold in the store's. Each is
/// weighed once the runs naming it are done.
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 256, height: 128);
  const side = 128;
  BrushFrameKey celOf(String layer) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    pictureId: const PictureId.first(FrameId('f')),
  );
  final inside = celOf('in');
  final outside = celOf('out');
  final blur = fx(EffectKind.blur, {'blurriness': 24});
  final edged = fx(EffectKind.blur, {'blurriness': 24, 'repeatEdgePixels': 1});

  /// A lens blur reading its map off the row of [map].
  ResolvedLayerEffect lensOn(BrushFrameKey map) => fx(
    EffectKind.cameraLensBlur,
    {'blurRadius': 6, 'blurFocalDistance': 128},
    layers: {'blurMapLayer': map.layerId},
  );
  FramePage pageOf(CanvasSize size) => (
    canvasSize: size,
    pasteboardReach: PasteboardReach.whole,
    paintPaper: true,
    paperBackground: const ProjectBackground.color(0xFF30A060),
    look: null,
  );
  final engine = EngineScreenPins('the engine holds what a chain put');

  /// A cel of [seed]'s pixels over two tiles of a page of [size], alphas of
  /// every kind.
  BitmapSurface cel(int seed, CanvasSize size) {
    BitmapTile tile(int column) {
      final pixels = Uint8List(side * side * 4);
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final worldX = x + column * side;
          final n = worldX * 7 + y * 13 + seed * 101;
          final alpha = switch ((worldX ~/ 16 + y ~/ 32 + seed) % 3) {
            0 => 0,
            1 => 255,
            _ => 96 + (n & 127),
          };
          pixels.setAll(
            (y * side + x) * 4,
            alpha == 0
                ? const [0, 0, 0, 0]
                : [(n * 37) & 255, (n * 23 + 91) & 255, (n * 11) & 255, alpha],
          );
        }
      }
      return BitmapTile(size: side, pixels: pixels);
    }

    return BitmapSurface(
      canvasSize: size,
      tileSize: side,
      tiles: {
        for (final column in [0, 1]) TileCoord(x: column, y: 0): tile(column),
      },
    );
  }

  CompositeLeaf<CanvasStackRow> rowOf(
    BrushFrameKey key, {
    double opacity = 1,
    GuideTransform? placement,
    List<ResolvedLayerEffect> effects = const [],
  }) => CompositeLeaf(
    CanvasLayerImageRequest(
      frameKey: key,
      opacity: opacity,
      placement: placement,
      effects: effects,
    ),
  );

  /// A blurred folder of [folded] under a row of the cel outside it at
  /// half its strength.
  List<CompositeNode<CanvasStackRow>> nodes(CanvasStackRow folded) => [
    CompositeGroup(
      children: [CompositeLeaf(folded)],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
      effects: [blur],
    ),
    rowOf(outside, opacity: 0.5),
  ];

  /// Each node whose chain is held, over a row of the cel outside it where
  /// that cel is not the one it reads by — what it shows the cel inside.
  final trees = <String, List<CompositeNode<CanvasStackRow>>>{
    'a blurred folder': nodes(
      CanvasLayerImageRequest(frameKey: inside, opacity: 1),
    ),
    'a blurred row': [
      rowOf(inside, effects: [blur]),
      rowOf(outside, opacity: 0.5),
    ],
    'an adjustment blurring at part mix': [
      CompositeAdjustment(
        children: [rowOf(inside)],
        effects: [blur],
        mix: 0.4,
      ),
      rowOf(outside, opacity: 0.5),
    ],
    // What it shows is the map's too: the row's own signature is not.
    'a row through a lens reading its map off the cel': [
      CompositeReadsRows(
        node: rowOf(outside, effects: [lensOn(inside)]),
        rows: {
          inside.layerId: [rowOf(inside)],
        },
      ),
    ],
  };

  /// The frame of [tree] on a page of [size] — of [trees]' folder where
  /// none —, the cel inside of [seed]'s pixels at [revision] — whatever
  /// pixels the revision stands for: the frame's key says what it shows, as
  /// a frame's picture is signed —, and every other cel's its own.
  StackedFrame frameOf(
    int seed, {
    int revision = 1,
    List<CompositeNode<CanvasStackRow>>? tree,
    CanvasSize size = canvas,
  }) => stackedFrameOf(
    tree ?? trees['a blurred folder']!,
    page: pageOf(size),
    surfaceOf: (key) => cel(key == inside ? seed : 3, size),
    revisionOf: (key) => key == inside ? revision : 1,
  );

  /// The frame of the folder holding the row a pen draws on — of [tree],
  /// where given —, drawn live from [seed]'s pixels: no key says what it
  /// shows.
  StackedFrame liveFrameOf(
    int seed, [
    List<CompositeNode<CanvasStackRow>>? tree,
  ]) => stackedFrameOf(
    tree ?? nodes(const CanvasActiveLayerRow(opacity: 1)),
    page: pageOf(canvas),
    surfaceOf: (_) => cel(3, canvas),
    live: (
      rows: (
        activeSurfacePainter: BitmapSurfacePainter(surface: cel(seed, canvas)),
        floatOverlay: null,
        liftedRows: const {},
      ),
      painters: LiftedRowPainters(),
    ),
    revisionOf: (_) => 1,
  );

  /// Holds fitting what [room] answers as they are fit, let go of at the
  /// test's end.
  EngineChainHolds holdsWithin(int Function() room) {
    final holds = EngineChainHolds(room: room, ofThePensFrame: true);
    addTearDown(holds.free);
    return holds;
  }

  /// [holdsWithin] one [room].
  EngineChainHolds holdsIn(int room) => holdsWithin(() => room);

  /// Those of the frame a canvas stands on, beside what [ahead] keeps, let
  /// go of at the test's end.
  EngineChainHolds holdsBeside(EngineChainHolds ahead) {
    final holds = EngineChainHolds(
      room: () => 1 << 30,
      ofThePensFrame: true,
      besides: ahead,
    );
    addTearDown(holds.free);
    return holds;
  }

  /// How many chains [holds] keeps on the engine, each under its own
  /// number ([EngineChainHolds.idOf], from nothing).
  int chainsHeldIn(EngineChainHolds holds) {
    final held = holds.heldOf(appGpuEngine);
    return [
      for (var id = 0; id < 16; id++) held.bytesOf(id),
    ].where((bytes) => bytes > 0).length;
  }

  /// A store of pictures laid on the engine, let go of at the test's end.
  EngineFramePictureStore<String> aStore() {
    final store = EngineFramePictureStore<String>(
      tools: () async => EngineFrameTools(
        composite: engine.composite,
        letters: engine.letters,
      ),
    );
    addTearDown(store.dispose);
    return store;
  }

  /// What [shown] shows at rest on a page of [size], one texel a canvas
  /// pixel.
  int shownBy(void Function(GpuSurface target) shown, CanvasSize size) {
    final target = shownSurfaceOf(size.width, size.height);
    addTearDown(target.free);
    shown(target);
    return target.fingerprint();
  }

  /// What a screen holding its chains' puts in [holds] — none where it is
  /// none — shows of [frame], on a page of [size], laid as a frame's
  /// picture is: each step run apart it meets run first
  /// ([FxPluginStages.recordedThrough]) — once the GPU has laid it, and
  /// what it kept is weighed ([EngineChainHolds.settleOnce]); laid whole
  /// for the canvas [standing] stands for, if any. Where it [waits] not,
  /// as a route that cannot wait lays it: each such step as if off.
  Future<int> laidWith(
    EngineChainHolds? holds,
    StackedFrame frame, {
    CanvasSize size = canvas,
    Object? standing,
    bool waits = true,
  }) async {
    final screen = EngineStackScreen(engine.composite, engine.letters);
    addTearDown(screen.free);
    Future<void> composed() =>
        screen.compose(frame, holds: holds, standing: standing);
    await (waits
        ? await FxPluginStages.recordedThrough<Future<void>>(
            composed,
            discard: (round) => round.ignore(),
          )
        : composed());
    return shownBy(
      (target) => screen.show(
        target,
        (size.width, size.height),
        viewport: CanvasViewport(),
        devicePixelRatio: 1,
        landing: PictureLanding.fitted,
      ),
      size,
    );
  }

  /// What a screen that holds nothing shows of [frame], on a page of
  /// [size].
  Future<int> laid(StackedFrame frame, {CanvasSize size = canvas}) =>
      laidWith(null, frame, size: size);

  for (final MapEntry(key: name, value: tree) in trees.entries) {
    test('🚨$name laid again as what it shows lays what its chain '
        'put', () async {
      final holds = holdsIn(1 << 30);
      final first = await laidWith(holds, frameOf(5, tree: tree));
      expect(
        first,
        await laid(frameOf(5, tree: tree)),
        reason: 'a miss runs it',
      );

      expect(
        await laidWith(holds, frameOf(9, tree: tree)),
        first,
        reason: 'what it put laid',
      );
      expect(
        await laid(frameOf(9, tree: tree)),
        isNot(first),
        reason: 'it differs',
      );
    });

    test('$name that shows another picture runs its chain again', () async {
      final holds = holdsIn(1 << 30);
      await laidWith(holds, frameOf(5, tree: tree));

      expect(
        await laidWith(holds, frameOf(9, revision: 2, tree: tree)),
        await laid(frameOf(9, tree: tree)),
      );
    });
  }

  test('🚨a folder a row is drawn live in runs its chain each time', () async {
    final holds = holdsIn(1 << 30);
    expect(await laidWith(holds, liveFrameOf(5)), await laid(liveFrameOf(5)));

    expect(await laidWith(holds, liveFrameOf(9)), await laid(liveFrameOf(9)));
    expect(holds.heldBytes, 0);
  });

  test('🚨a mask\'s faded edge is held round a row drawn live: the pen\'s '
      'steps run it once, and another feather or another outline is its '
      'own', () async {
    List<CompositeNode<CanvasStackRow>> masked(double feather, double x) => [
      CompositeLeaf(
        CanvasActiveLayerRow(
          opacity: 1,
          effects: [
            fx(
              EffectKind.mask,
              {maskWidthId: 120, maskHeightId: 80, maskFeatherId: feather},
              points: {maskCenterId: CanvasPoint(x: x, y: 64)},
              drawn: (
                shape: MaskShape.ellipse,
                path: MaskPath.none,
                laid: null,
              ),
            ),
          ],
        ),
      ),
    ];
    final holds = holdsIn(1 << 30);
    Future<void> agrees(int seed, double feather, double x) async {
      final frame = liveFrameOf(seed, masked(feather, x));
      expect(
        await laidWith(holds, frame),
        await laid(frame),
        reason: 'feather $feather at $x',
      );
    }

    await agrees(5, 0, 100);
    expect(holds.heldBytes, 0, reason: 'a hard edge runs no chain');
    await agrees(5, 40, 100);
    final one = holds.heldBytes;
    expect(one, greaterThan(0));
    await agrees(9, 40, 100);
    expect(holds.heldBytes, one, reason: 'the same mask round other pixels');
    await agrees(9, 24, 100);
    await agrees(9, 40, 140);
    expect(holds.heldBytes, greaterThan(one));
  });

  test('🚨a folder on another paper runs its chain there', () async {
    const narrow = CanvasSize(width: 192, height: 128);
    final tree = [
      CompositeGroup<CanvasStackRow>(
        children: [rowOf(inside)],
        opacity: 1,
        blendMode: LayerBlendMode.normal,
        effects: [edged],
      ),
    ];
    final holds = holdsIn(1 << 30);
    await laidWith(holds, frameOf(5, tree: tree));

    expect(
      await laidWith(holds, frameOf(5, tree: tree, size: narrow), size: narrow),
      await laid(frameOf(5, tree: tree, size: narrow), size: narrow),
    );
  });

  test('🚨a row a posed lens reads as its map lays what its chain '
      'put', () async {
    // Its chain puts its own pixels, wherever it is laid: one hold, one run.
    final read = CompositeReadsRows<CanvasStackRow>(
      node: rowOf(
        outside,
        placement: const GuideTransform(1, 0, 0, 1, 64, 0),
        effects: [lensOn(inside)],
      ),
      rows: {
        inside.layerId: [
          rowOf(inside, effects: [edged]),
        ],
      },
    );
    final tree = [
      rowOf(inside, effects: [edged]),
      read,
    ];
    final weighed = holdsIn(1 << 30);
    await laidWith(weighed, frameOf(5, tree: [read]));
    final holds = holdsIn(1 << 30);

    expect(
      await laidWith(holds, frameOf(5, tree: tree)),
      await laid(frameOf(5, tree: tree)),
    );
    expect(
      chainsHeldIn(weighed),
      2,
      reason: '⛔premise: the map and the row that reads it',
    );
    // Counted by the chains held, not their bytes: a hold weighs the
    // buffer it keeps, which a spare larger than its tiles may be
    // (rust/src/kernels/composite/spares.rs) — 🔬one a lens blur run
    // apart made, held as it made it, twice the tiles' bytes (-Q2 a of
    // lens-blur-sends-every-band-in-one-submit).
    expect(
      chainsHeldIn(holds),
      chainsHeldIn(weighed),
      reason: 'its map held as it',
    );
  });

  /// A plug-in's step — [runner]'s, telling [tells] how it went.
  ResolvedLayerEffect aStepOf(ShiftingFxPlugin runner, {List<bool>? tells}) =>
      ResolvedLayerEffect(
        kind: EffectKind.plugin,
        plugin: shiftingFxPluginDescription,
        values: const [],
        run: fxPluginRunOf(
          runner,
          told: ({required failed}) => tells?.add(failed),
        ),
      );

  /// A folder of the cel inside, its chain [runner]'s step ([aStepOf]).
  List<CompositeNode<CanvasStackRow>> aFolderRunning(
    ShiftingFxPlugin runner, {
    List<bool>? tells,
  }) => [
    CompositeGroup(
      children: [rowOf(inside)],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
      effects: [aStepOf(runner, tells: tells)],
    ),
  ];

  // 🚨★A HELD PICTURE MEETS NONE OF ITS STEPS (lens-blur-sends-every-band-
  // in-one-submit, 캔버스 베이스 2026-12-18): a folder's step, its source no
  // row's, ran again at every recording under the hold that laid what its
  // chain put.
  test('🚨a folder laid again as what it shows runs none of its steps, '
      'each told it drew', () async {
    final runner = ShiftingFxPlugin(by: 1);
    final tells = <bool>[];
    final tree = aFolderRunning(runner, tells: tells);
    final holds = holdsIn(1 << 30);
    final first = await laidWith(holds, frameOf(5, tree: tree));
    expect(runner.renders, 1, reason: '⛔premise: a miss runs it');
    expect(holds.heldBytes, greaterThan(0), reason: '⛔premise: held');
    tells.clear();

    expect(await laidWith(holds, frameOf(5, tree: tree)), first);
    expect(runner.renders, 1, reason: 'laid from its hold');
    expect(tells, [false]);
  });

  // Card two-equal-effects-show-the-first-ones-picture: the first's steps
  // drawn, it is held, and the round after meets none of them — the
  // second's are the first it meets. ↩️Each then took what the first's made,
  // and showed the first's picture for its own.
  group('🚨two under one equal step each show their own picture, the first '
      'held before the second\'s is run —', () {
    final lens = lensOn(inside);
    CompositeNode<CanvasStackRow> under(
      ResolvedLayerEffect step,
      CompositeNode<CanvasStackRow> node,
    ) => CompositeGroup(
      children: [node],
      opacity: 0.5,
      blendMode: LayerBlendMode.normal,
      effects: [step],
    );
    CompositeNode<CanvasStackRow> mapped(BrushFrameKey row) =>
        CompositeReadsRows(
          node: rowOf(row, opacity: 0.5, effects: [lens]),
          rows: {
            inside.layerId: [rowOf(inside)],
          },
        );
    final shift = aStepOf(ShiftingFxPlugin(by: 1));
    for (final MapEntry(key: what, value: tree) in {
      'folders under a plug-in': [
        under(shift, rowOf(inside)),
        under(shift, rowOf(outside)),
      ],
      'folders under a lens blur': [
        under(lens, rowOf(inside)),
        under(lens, rowOf(outside)),
      ],
      'rows under a lens that reads one map': [
        mapped(inside),
        mapped(outside),
      ],
      'folders in one folder': [
        CompositeGroup(
          children: [
            under(lens, rowOf(inside)),
            under(lens, rowOf(outside)),
          ],
          opacity: 0.5,
          blendMode: LayerBlendMode.normal,
        ),
      ],
    }.entries) {
      test(what, () async {
        final holds = holdsIn(1 << 30);
        expect(
          await laidWith(holds, frameOf(5, tree: tree)),
          await laid(frameOf(5, tree: tree)),
        );
        expect(
          chainsHeldIn(holds),
          2,
          reason: '⛔premise: each is held, so the first was met once alone',
        );
      });
    }

    test('⛔premise: the two show apart', () async {
      final (one, other) = (
        under(lens, rowOf(inside)),
        under(lens, rowOf(outside)),
      );
      expect(
        await laid(frameOf(5, tree: [one, one])),
        isNot(await laid(frameOf(5, tree: [one, other]))),
      );
    });

    // In what a row drawn live is in, nothing is held: each step is the
    // nth again.
    test('and so does each of the folders a row drawn live stands in, after '
        'one that is held', () async {
      final tree = [
        under(shift, rowOf(inside)),
        under(
          shift,
          CompositeGroup(
            children: [
              under(
                shift,
                const CompositeLeaf(CanvasActiveLayerRow(opacity: 1)),
              ),
              rowOf(outside, opacity: 0.5),
            ],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
          ),
        ),
      ];
      final holds = holdsIn(1 << 30);
      expect(
        await laidWith(holds, liveFrameOf(5, tree)),
        await laid(liveFrameOf(5, tree)),
      );
      expect(chainsHeldIn(holds), 1, reason: '⛔premise: the first alone');
    });
  });

  // 🗣️landing-a-folder-drops-the-v-rows-same-plugin-from-the-canvas
  // (검증/서피스 2026-12-19): a folder and the V row over it wearing one
  // plug-in at one set of values — the folder's picture held as the V row's
  // step ran, the round after met the V row's first and took what the
  // folder's made for it, and the V row's hold kept that. ⚠️Its plug-in
  // answers once the GPU has run what came before, as a device's does: one
  // that answers at once is asked again before any hold is weighed.
  for (final (what, under)
      in <(
        String,
        CompositeNode<CanvasStackRow> Function(ResolvedLayerEffect step),
      )>[
        (
          'a folder under one wearing the same step',
          (step) => CompositeGroup(
            children: [rowOf(inside)],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
            effects: [step],
          ),
        ),
        // Held, what reads the map runs none of its steps.
        (
          'a row reading its map off one that wears the step of the folder '
              'over it',
          (step) => CompositeReadsRows(
            node: rowOf(outside, effects: [lensOn(inside)]),
            rows: {
              inside.layerId: [
                rowOf(inside, effects: [step]),
              ],
            },
          ),
        ),
      ]) {
    test('🚨$what lays what each made, each step run once', () async {
      Future<(int, int)> laidIn(EngineChainHolds? holds) async {
        final runner = ShiftingFxPlugin(
          by: 0,
          answersOnce: appGpuEngine.done,
        );
        final step = aStepOf(runner);
        final tree = [
          CompositeGroup(
            children: [under(step), rowOf(outside, opacity: 0.5)],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
            effects: [step],
          ),
        ];
        final shown = await laidWith(holds, frameOf(5, tree: tree));
        return (shown, runner.renders);
      }

      final holds = holdsIn(1 << 30);
      final asHeld = await laidIn(holds);
      expect(asHeld, await laidIn(null), reason: 'as with nothing held');
      expect(asHeld.$2, 2, reason: 'the one under it, and its own');
      expect(
        chainsHeldIn(holds),
        greaterThan(1),
        reason: '⛔premise: the one under it is held beside its own',
      );
    });
  }

  // What a step that failed drew as if off is no picture to hold: the
  // next laying asks it again.
  test('a folder whose step failed holds nothing', () async {
    final holds = holdsIn(1 << 30);
    await laidWith(
      holds,
      frameOf(5, tree: aFolderRunning(ShiftingFxPlugin(by: 1, fails: true))),
    );

    expect(holds.heldBytes, 0);
  });

  // Nor does one laid by a route that cannot wait, its step drawn as if
  // off: what a route that waits lays next would be laid from it.
  test('a folder laid with its step as if off holds nothing', () async {
    final runner = ShiftingFxPlugin(by: 1);
    final holds = holdsIn(1 << 30);
    await laidWith(
      holds,
      frameOf(
        5,
        tree: [
          // A chain to hold, the blur's, past the step drawn off.
          CompositeGroup(
            children: [rowOf(inside)],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
            effects: [blur, aStepOf(runner)],
          ),
        ],
      ),
      waits: false,
    );
    expect(runner.renders, 0, reason: '⛔premise: drawn as if off');

    expect(holds.heldBytes, 0);
  });

  // What a node holds is made of what its map's rows drew too: a lens over
  // a map whose row's step failed ran over that row drawn as if off.
  test('a row whose lens reads a map with a step that failed holds '
      'nothing', () async {
    final failing = ShiftingFxPlugin(by: 1, fails: true);
    final holds = holdsIn(1 << 30);
    await laidWith(
      holds,
      frameOf(
        5,
        tree: [
          CompositeReadsRows(
            node: rowOf(outside, effects: [lensOn(inside)]),
            rows: {
              inside.layerId: [
                rowOf(inside, effects: [aStepOf(failing)]),
              ],
            },
          ),
        ],
      ),
    );

    expect(failing.renders, greaterThan(0), reason: '⛔premise: it ran');
    expect(holds.heldBytes, 0);
  });

  test('🚨the engine counts what the holds keep, and gives it back', () async {
    final before = GpuHeldChains.liveBytes;
    final holds = holdsIn(1 << 30);
    await laidWith(holds, frameOf(5));

    expect(holds.heldBytes, greaterThan(0));
    expect(GpuHeldChains.liveBytes - before, holds.heldBytes);
    holds.clear();
    // Let go of on the engine's thread in turn, no one waiting
    // ([GpuHeldChains.letGo]): counted off once it has come to it.
    await appGpuEngine.done();
    expect(GpuHeldChains.liveBytes - before, 0);
  });

  // What the frames made ahead keep, for the frame a canvas stands on
  // (card the-first-stroke-on-a-stepped-frame-runs-its-folders-again).
  test('🚨what other holds keep is laid from them, as it shows with nothing '
      'held, and held by these only once they run it', () async {
    final ahead = holdsIn(1 << 30);
    final canvas = holdsBeside(ahead);
    await laidWith(ahead, frameOf(5));
    final once = ahead.heldBytes;
    expect(once, greaterThan(0), reason: '⛔premise: held');

    expect(await laidWith(canvas, frameOf(5)), await laid(frameOf(5)));
    expect(canvas.heldBytes, 0, reason: 'laid from theirs');
    expect(ahead.heldBytes, once);

    final other = frameOf(9, revision: 2);
    expect(await laidWith(canvas, other), await laid(other));
    final others = canvas.heldBytes;
    expect(others, greaterThan(0), reason: 'none of theirs');
    expect(ahead.heldBytes, once);

    ahead.clear();
    expect(await laidWith(canvas, frameOf(5)), await laid(frameOf(5)));
    expect(ahead.heldBytes, 0, reason: 'let go of: these run it');
    final own = canvas.heldBytes;
    expect(own, greaterThan(others));

    // Kept by both, a hold is these' own: a stroke's steps go on naming the
    // one they began with, whatever is made ahead meanwhile.
    await laidWith(ahead, frameOf(5));
    expect(ahead.heldBytes, greaterThan(0), reason: '⛔premise: by both');
    await laidWith(canvas, frameOf(5), standing: 'the canvas');
    expect(canvas.heldBytes, lessThan(own), reason: '⛔premise: laid whole');
    expect(canvas.heldBytes, greaterThan(0));
  });

  test('a step in a folder other holds keep is not run again', () async {
    final runner = ShiftingFxPlugin(by: 1);
    final tree = aFolderRunning(runner);
    final ahead = holdsIn(1 << 30);
    final first = await laidWith(ahead, frameOf(5, tree: tree));
    expect(runner.renders, 1, reason: '⛔premise: a miss runs it');
    expect(ahead.heldBytes, greaterThan(0), reason: '⛔premise: held');

    expect(await laidWith(holdsBeside(ahead), frameOf(5, tree: tree)), first);
    expect(runner.renders, 1);
  });

  test('what was laid from other holds is the newest of theirs, and in '
      'their room', () async {
    var room = 1 << 30;
    final ahead = holdsWithin(() => room);
    await laidWith(ahead, frameOf(5));
    await laidWith(ahead, frameOf(9, revision: 2));
    expect(chainsHeldIn(ahead), 2, reason: '⛔premise: both held');
    final found = holdsBeside(ahead);
    await laidWith(found, frameOf(5));

    room = 0;
    ahead.fit();
    await appGpuEngine.done();
    expect(chainsHeldIn(ahead), 1);
    await laidWith(found, frameOf(5));
    expect(found.heldBytes, 0, reason: 'the one laid from stays');
  });

  test('what does not fit the room is not held', () async {
    final before = GpuHeldChains.liveBytes;
    final holds = holdsIn(0);

    expect(await laidWith(holds, frameOf(5)), await laid(frameOf(5)));
    expect(holds.heldBytes, 0);
    expect(GpuHeldChains.liveBytes - before, 0);
    expect(await laidWith(holds, frameOf(9)), await laid(frameOf(9)));
  });

  // The room is made a byte less than what two weigh once they are held,
  // never out of what one weighed before: a hold weighs the buffer it keeps,
  // and one made of a spare is larger than its tiles (rust/src/kernels/
  // composite/spares.rs) — which are there, the tests before this one say.
  test('past the room the hold used longest ago is let go of', () async {
    final before = GpuHeldChains.liveBytes;
    var room = 1 << 30;
    final holds = holdsWithin(() => room);
    await laidWith(holds, frameOf(5));
    await laidWith(holds, frameOf(7, revision: 2));
    room = holds.heldBytes - 1;
    await laidWith(holds, frameOf(7, revision: 2));

    expect(chainsHeldIn(holds), 1);
    expect(
      GpuHeldChains.liveBytes - before,
      holds.heldBytes,
      reason: 'the engine let go of it too',
    );
    expect(
      await laidWith(holds, frameOf(11, revision: 2)),
      await laid(frameOf(7)),
      reason: 'the newest kept',
    );
    expect(
      await laidWith(holds, frameOf(9)),
      await laid(frameOf(9)),
      reason: 'let go',
    );
  });

  test('a hold laid again is the one used last', () async {
    var room = 1 << 30;
    final holds = holdsWithin(() => room);
    final first = await laidWith(holds, frameOf(5));
    await laidWith(holds, frameOf(7, revision: 2));
    await laidWith(holds, frameOf(9));
    room = holds.heldBytes - 1;
    holds.fit();

    expect(
      await laidWith(holds, frameOf(13)),
      first,
      reason: 'used last, kept',
    );
    expect(
      await laidWith(holds, frameOf(15, revision: 2)),
      await laid(frameOf(15)),
      reason: 'used longest ago, let go',
    );
  });

  test('a store\'s screens hold their chains\' puts in the store\'s', () async {
    final holds = holdsIn(1 << 30);
    final store = aStore();
    int shownOf(EngineFramePicture picture) => shownBy(
      (target) => picture.screen.show(
        target,
        (canvas.width, canvas.height),
        viewport: CanvasViewport(),
        devicePixelRatio: 1,
        landing: PictureLanding.fitted,
      ),
      canvas,
    );

    final first = shownOf((await store.lay('a', frameOf(5), holds: holds))!);
    final next = shownOf((await store.lay('b', frameOf(9), holds: holds))!);

    expect(first, await laid(frameOf(5)));
    expect(next, first);
  });

  // 🗣️유저 2026-10-27, Q3 = c: 「편집 중인 프레임의 위 폴더만 들고 다른
  // 프레임으로 가면 놓는다」 — a blur value dragged held every value passed
  // over (card a-blur-value-drag-grows-memory-by-gigabytes, 2026-11-20).
  group('🚨a canvas holds what it was laid whole with last', () {
    const theCanvas = 'the canvas';
    const conte = 'a conte picture';
    const somewhere = Rect.fromLTWH(0, 0, 16, 16);

    test('laid whole as another picture, it lets go of the one before, on '
        'the engine too', () async {
      final weighed = holdsIn(1 << 30);
      await laidWith(weighed, frameOf(5));
      final before = GpuHeldChains.liveBytes;
      final holds = holdsIn(1 << 30);
      await laidWith(holds, frameOf(5), standing: theCanvas);
      await laidWith(holds, frameOf(7, revision: 2), standing: theCanvas);

      expect(holds.heldBytes, weighed.heldBytes);
      expect(GpuHeldChains.liveBytes - before, holds.heldBytes);
      expect(
        await laidWith(holds, frameOf(9), standing: theCanvas),
        await laid(frameOf(9)),
        reason: 'let go',
      );
    });

    test('laid by a store over its film, as a whole', () async {
      final holds = holdsIn(1 << 30);
      final store = aStore();
      await store.lay('a', frameOf(5), holds: holds, standing: theCanvas);
      await pumpEventQueue();
      final once = holds.heldBytes;
      expect(once, greaterThan(0), reason: '⛔premise: held');

      await store.lay(
        'b',
        frameOf(7, revision: 2),
        over: (film: 'a', fresh: somewhere),
        holds: holds,
        standing: theCanvas,
      );
      await pumpEventQueue();
      expect(holds.heldBytes, once);
    });

    test('laid for no canvas — a step patched in, a fill — it lets go of '
        'none', () async {
      final weighed = holdsIn(1 << 30);
      await laidWith(weighed, frameOf(5));
      final holds = holdsIn(1 << 30);
      final screen = EngineStackScreen(engine.composite, engine.letters);
      addTearDown(screen.free);
      await screen.compose(frameOf(5), holds: holds);
      await screen.compose(
        frameOf(7, revision: 2),
        changed: somewhere,
        holds: holds,
      );

      expect(holds.heldBytes, 2 * weighed.heldBytes);
    });

    test('🚨two canvases on frames of their own, each laid whole again, let '
        'go of nothing the other stands on', () async {
      final holds = holdsIn(1 << 30);
      final first = await laidWith(holds, frameOf(5), standing: theCanvas);
      final other = await laidWith(
        holds,
        frameOf(7, revision: 2),
        standing: conte,
      );

      expect(
        await laidWith(holds, frameOf(9), standing: theCanvas),
        first,
        reason: 'the canvas\'s, run none of again',
      );
      expect(
        await laidWith(holds, frameOf(11, revision: 2), standing: conte),
        other,
        reason: 'the conte\'s, run none of again',
      );
    });

    test('a canvas gone lets go of what it alone stood on', () async {
      final before = GpuHeldChains.liveBytes;
      final holds = holdsIn(1 << 30);
      await laidWith(holds, frameOf(5), standing: theCanvas);
      final once = holds.heldBytes;
      await laidWith(holds, frameOf(7, revision: 2), standing: conte);
      expect(holds.heldBytes, 2 * once, reason: '⛔premise: both held');

      holds.standDown((stander) => identical(stander, conte));
      expect(holds.heldBytes, once, reason: 'the canvas\'s stays');
      holds.standDown((stander) => identical(stander, theCanvas));
      expect(holds.heldBytes, 0);
      await appGpuEngine.done();
      expect(GpuHeldChains.liveBytes - before, 0, reason: 'the engine\'s');
    });

    test('a canvas gone while its laying was still to run stands on none of '
        'it: the next laid whole lets go of it', () async {
      final holds = holdsIn(1 << 30);
      final its = holds.idOf('its');
      final run = Completer<void>();
      holds.settleOnce(run.future, standing: conte);
      holds.standDown((stander) => identical(stander, conte));
      run.complete();
      await pumpEventQueue();

      holds.idOf('the canvas\'s');
      holds.settleOnce(null, standing: theCanvas);
      expect(holds.idOf('its'), isNot(its));
      holds.settleOnce(null);
    });

    test('one named by a step, which no canvas stands on, stays as a canvas '
        'goes', () async {
      final holds = holdsIn(1 << 30);
      await laidWith(holds, frameOf(5));
      final step = holds.heldBytes;
      expect(step, greaterThan(0), reason: '⛔premise: held');
      holds.standDown((stander) => identical(stander, conte));
      expect(holds.heldBytes, step);
    });

    test('one whose run is still to come is let go of once it is done; '
        'what is named after, and what another canvas stands on, '
        'stay', () async {
      final holds = holdsIn(1 << 30);
      final others = holds.idOf('others');
      holds.settleOnce(null, standing: conte);
      final before = holds.idOf('before');
      final run = Completer<void>();
      holds.settleOnce(run.future);
      final now = holds.idOf('now');
      holds.settleOnce(null, standing: theCanvas);
      final next = holds.idOf('next');
      holds.settleOnce(null, standing: theCanvas);

      run.complete();
      await pumpEventQueue();
      expect(holds.idOf('next'), next, reason: 'the last laid whole');
      expect(holds.idOf('now'), isNot(now), reason: 'the one before it');
      expect(holds.idOf('before'), isNot(before), reason: 'once done');
      expect(holds.idOf('others'), others, reason: 'the conte\'s');
      holds.settleOnce(null);
    });

    // 🔬The runs of a value dragged never all end: let go of only then, a
    // blur dragged on S5_BA cut 352 still held 2.7 GB (2026-11-20).
    test('🚨one stood on before is let go of once the laying\'s own run is '
        'weighed, the next laying\'s still to come', () async {
      final holds = holdsIn(1 << 30);
      final before = holds.idOf('before');
      holds.settleOnce(null, standing: theCanvas);
      holds.idOf('now');
      final now = Completer<void>();
      holds.settleOnce(now.future, standing: theCanvas);
      holds.idOf('next');
      final next = Completer<void>();
      holds.settleOnce(next.future, standing: theCanvas);

      now.complete();
      await pumpEventQueue();
      expect(holds.idOf('before'), isNot(before));
      holds.settleOnce(null);
      next.complete();
      await pumpEventQueue();
    });
  });

  // The engine tells a kept picture's tile by the number of a chain laid on
  // it, long after the hold was let go of (F-610, 2026-11-19 — held.rs).
  test('🚨a number is given once: none again after a hold is let go of, '
      'nor after the engine\'s is freed', () {
    final holds = holdsIn(1 << 30);
    final first = holds.idOf('a');
    holds.settleOnce(null);

    holds.clear();
    final other = holds.idOf('b');
    final again = holds.idOf('a');
    holds.settleOnce(null);
    expect({first, other, again}, hasLength(3), reason: 'let go of');

    holds.free();
    final after = holds.idOf('a');
    holds.settleOnce(null);
    expect({first, other, again, after}, hasLength(4), reason: 'freed');
  });

  // A screen's compose is handed to the engine unwaited
  // (`GpuScreen.compose`): what its chains kept is there once it is done
  // (the-ui-thread-never-enters-the-driver B1-a, 2026-11-15).
  group('🚨weighed once their runs are done', () {
    test('a hold named by runs still to come is weighed once the last is '
        'done, and what waits for it runs then, once', () async {
      final holds = holdsIn(1 << 30);
      final id = holds.idOf('a');
      final run = Completer<void>();
      holds.settleOnce(run.future);
      var weighed = 0;
      void count() => weighed += 1;
      holds
        ..onceWeighed(count)
        ..onceWeighed(count);

      expect(holds.idOf('a'), id, reason: 'one number while it is to come');
      holds.settleOnce(null);
      expect(weighed, 0, reason: 'a run still to come');
      run.complete();
      await pumpEventQueue();

      expect(weighed, 1);
      expect(holds.idOf('a'), id, reason: 'kept');
      holds.settleOnce(null);
    });

    test('a run that failed is weighed too', () async {
      final holds = holdsIn(1 << 30);
      holds.idOf('a');
      final run = Completer<void>();
      holds.settleOnce(run.future);
      var weighed = false;
      holds.onceWeighed(() => weighed = true);

      run.completeError(StateError('refused'));
      await pumpEventQueue();

      expect(weighed, isTrue);
    });

    test('a hold let go of while its run is to come is not kept once it is '
        'done', () async {
      final holds = holdsIn(1 << 30);
      final id = holds.idOf('a');
      final run = Completer<void>();
      holds.settleOnce(run.future);

      holds.clear();
      run.complete();
      await pumpEventQueue();

      expect(holds.idOf('a'), isNot(id));
      holds.settleOnce(null);
    });

    // 🗣️유저 2026-10-27, Q3 = c: 「위 폴더는 하나씩, 재생 메모리 몫 안에서
    // 전부」 — the frames' pictures made ahead give way on the playback line
    // to what a stroke's steps kept (`FramePictures.giveWayToSteps`).
    test('🚨the frames\' pictures give way on the line to what a step kept '
        'once its run is done, not before, nor again for no more', () async {
      final line = _LineGivenWayOn();
      final images = LayerFrameImageCache(frameStore: BrushFrameStore());
      addTearDown(images.dispose);
      final store = aStoreOfPictures();
      addTearDown(store.dispose);
      final pictures = runOver(
        images,
        store,
        canvasSize: canvas,
        stackOf: (_) => const [],
        line: line,
      ).pictures;
      addTearDown(pictures.dispose);
      final screen = EngineStackScreen(engine.composite, engine.letters);
      addTearDown(screen.free);

      final run = screen.compose(frameOf(5), holds: pictures.heldNodes);
      pictures.giveWayToSteps();
      expect(line.givenWay, 0, reason: 'what the step kept is still to weigh');
      await run;
      await pumpEventQueue();

      expect(
        pictures.heldNodes.heldBytes,
        greaterThan(0),
        reason: '⛔premise: the folder\'s chain kept what it put',
      );
      expect(line.givenWay, 1);
      pictures.giveWayToSteps();
      expect(line.givenWay, 1, reason: 'nothing more kept');
    });
  });
}

/// A playback line with room for all, counting each time the frames'
/// pictures gave way on it.
final class _LineGivenWayOn implements HeldNodesLine {
  int givenWay = 0;

  @override
  int get bytesForNodes => 1 << 30;

  @override
  int get bytesLeftFree => 1 << 30;

  @override
  void giveWayToNodes() => givenWay += 1;
}
