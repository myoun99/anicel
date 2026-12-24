import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/composite_tree_plan.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/guide_geometry.dart' show GuideTransform;
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPlacement;
import 'package:anicel/src/ui/canvas/fx_plugin_stages.dart';

import '../helpers/a_plugin_that_shifts.dart';
import '../helpers/an_effect_sampled.dart';
import '../helpers/shown_everywhere.dart';

/// 🚨A CHAIN RUNS OVER ITS PICTURE, WHICH HAS ITS REACH IN IT ONCE
/// (`extentWithItsReach`), and each Gaussian of it over the ink there is:
/// it reads what is drawn so far and puts as far past that as it reaches.
/// ↩️Each read from the picture's end and put as far again past it, over
/// what is clear, twice as far as the chain paints — 🔬a paper of 1920 ×
/// 1080 under a blur of 250, 19.3 ms a frame where 12.5 lay the same pixels
/// (Surface Pro 11, 2026-12-23).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final side = gpuTileSide;
  final canvas = CanvasSize(width: side, height: side);
  late GpuComposite composite;
  late EngineLetters letters;
  late EngineTileLedger ledger;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
    ledger = EngineTileLedger(appGpuEngine);
  });
  tearDownAll(() {
    ledger.pool.free();
    composite.free();
  });

  EngineTiles row(
    List<ResolvedLayerEffect> effects, {
    LayerPlacement? placement,
  }) {
    final surface = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: side,
          pixels: Uint8List(side * side * 4),
        ),
      },
    );
    return EngineTiles(
      lineage: surface,
      surface: surface,
      placement: placement,
      effects: effects,
    );
  }

  /// The plan of [node] alone: the tiles each chain runs over, and the
  /// pixels each of its Gaussians reads and puts.
  _Watched planOf(CompositeNode<EngineRow> node) => ledger.held((hold) {
    final plan = _Watched(appGpuEngine);
    addTearDown(plan.free);
    planCompositeTree(
      plan,
      [node],
      hold: hold,
      paper: canvas.canvasRect,
      shows: shownEverywhere,
      letters: letters,
    );
    return plan;
  });

  ResolvedLayerEffect blur(double radius) =>
      fx(EffectKind.blur, {'blurriness': radius});
  ResolvedLayerEffect brighter(double by) =>
      fx(EffectKind.brightnessContrast, {'brightness': by});

  CompositeGroup<EngineRow> folder(
    List<CompositeNode<EngineRow>> children,
    List<ResolvedLayerEffect> effects,
  ) => CompositeGroup(
    children: children,
    opacity: 1,
    blendMode: LayerBlendMode.normal,
    effects: effects,
  );

  CompositeAdjustment<EngineRow> adjusted(
    List<CompositeNode<EngineRow>> children,
    List<ResolvedLayerEffect> effects,
  ) => CompositeAdjustment(children: children, effects: effects, mix: 1);

  final mask = fx(
    EffectKind.mask,
    const {maskWidthId: 40, maskHeightId: 40},
    points: {maskCenterId: CanvasPoint(x: 64, y: 64)},
    drawn: (shape: MaskShape.rect, path: MaskPath.none, laid: null),
  );

  // The paper is one tile. How many the chain runs over each way past it,
  // and how far past it, in pixels, each Gaussian reads and puts.
  for (final (said, effects, tiles, gaussians)
      in <(String, List<ResolvedLayerEffect>, int, List<(int, int)>)>[
        ('a blur', [blur(100)], 1, [(0, 100)]),
        (
          'one that reaches the tile\'s end',
          [blur(side + 0.0)],
          1,
          [(0, side)],
        ),
        ('one a pixel farther', [blur(side + 1.0)], 2, [(0, side + 1)]),
        (
          'two of half a pixel: whole ones each',
          [blur(2.5), blur(2.5)],
          1,
          [(0, 3), (3, 6)],
        ),
        (
          'two, the second on what the first made',
          [blur(100), blur(28)],
          1,
          [(0, 100), (100, 128)],
        ),
        (
          'one between two colours',
          [brighter(20), blur(100), brighter(10)],
          1,
          [(0, 100)],
        ),
        (
          'one after a key, which takes away alone',
          [
            fx(EffectKind.colorKey, {'keyColor': 0xFFFF0000 + 0.0}),
            blur(100),
          ],
          1,
          [(0, 100)],
        ),
        (
          // Held to the paper's edge, the step itself paints no farther.
          'one after a step that may draw anywhere in the picture',
          [
            fx(EffectKind.directionalBlur, {
              'blurLength': 20,
              blurEdgeSpec.id: 1,
            }),
            blur(100),
          ],
          1,
          [(100, 100)],
        ),
      ]) {
    test('$said — a row\'s, a folder\'s and an adjustment\'s', () {
      final plain = CompositeLeaf<EngineRow>(row(const []));
      for (final node in [
        CompositeLeaf<EngineRow>(row(effects)),
        folder([plain], effects),
        adjusted([plain], effects),
        // A mask cuts what the grade lays, not what it is laid on.
        adjusted([plain], [mask, ...effects]),
      ]) {
        final plan = planOf(node);
        final whole = 2 * tiles + 1;
        expect(plan.chains, [(-tiles, -tiles, whole, whole)]);
        (int, int, int, int) past(int by) => (-by, -by, side + by, side + by);
        expect(plan.gaussians, [
          for (final (reads, puts) in gaussians)
            (reads: past(reads), puts: past(puts)),
        ]);
      }
    });
  }

  // ↩️A chain that begins with a step was handed a picture of no tile, and
  // the engine refused the frame.
  test('a folder whose rows are all scaled to nothing is run through no '
      'chain', () {
    final collapsed = CompositeLeaf<EngineRow>(
      row(const [], placement: const GuideTransform(0, 0, 0, 0, 10, 10)),
    );
    for (final effects in [
      [blur(100)],
      [fx(EffectKind.directionalBlur, {'blurLength': 20})],
      [fx(EffectKind.changeToColor, const {}), brighter(20)],
      [brighter(20)],
    ]) {
      for (final node in [
        folder([collapsed], effects),
        adjusted([collapsed], effects),
        adjusted([collapsed], [mask, ...effects]),
      ]) {
        ledger.held((hold) {
          final plan = _Watched(appGpuEngine);
          planCompositeTree(
            plan,
            [node],
            hold: hold,
            paper: canvas.canvasRect,
            shows: shownEverywhere,
            letters: letters,
          );
          final laid = composite.run(
            ledger.pool,
            plan,
            const [(0, 0)],
            (0, 0, side, side),
          );
          expect(laid.read().every((byte) => byte == 0), isTrue);
          expect(plan.chains, isEmpty);
          laid.free();
          plan.free();
        });
      }
    }
  });

  test('nor is a plug-in run over it', () async {
    final collapsed = CompositeLeaf<EngineRow>(
      row(const [], placement: const GuideTransform(0, 0, 0, 0, 10, 10)),
    );
    final standing = CompositeLeaf<EngineRow>(row(const []));
    for (final (child, renders) in [(collapsed, 0), (standing, 1)]) {
      final runner = ShiftingFxPlugin(by: 0);
      final through = ResolvedLayerEffect(
        kind: EffectKind.plugin,
        plugin: shiftingFxPluginDescription,
        values: const [],
        run: fxPluginRunOf(runner),
      );
      await FxPluginStages.recordedThrough<void>(
        () => ledger.held((hold) {
          final plan = GpuPlan(appGpuEngine);
          planCompositeTree(
            plan,
            [folder([child], [through])],
            hold: hold,
            paper: canvas.canvasRect,
            shows: shownEverywhere,
            letters: letters,
            plugins: (
              steps: FxPluginStages.recording!,
              composite: composite,
              ofThePensFrame: true,
            ),
          );
          composite
              .run(ledger.pool, plan, const [(0, 0)], (0, 0, side, side))
              .free();
          plan.free();
        }),
        discard: (_) {},
      );
      expect(runner.renders, renders);
    }
  });

  test('a blurred folder in a blurred folder is run over its own blur once, '
      'and the outer over both', () {
    final plan = planOf(
      folder([
        folder([CompositeLeaf(row(const []))], [blur(28)]),
      ], [blur(100)]),
    );
    expect(plan.chains, [(-1, -1, 3, 3), (-1, -1, 3, 3)]);
    expect(plan.gaussians, [
      (reads: (0, 0, side, side), puts: (-28, -28, side + 28, side + 28)),
      (
        reads: (-28, -28, side + 28, side + 28),
        puts: (-128, -128, side + 128, side + 128),
      ),
    ]);
  });
}

/// A plan that keeps what it is told of its chains.
class _Watched extends GpuPlan {
  _Watched(super.engine);

  final chains = <(int, int, int, int)>[];
  final gaussians =
      <({(int, int, int, int) reads, (int, int, int, int) puts})>[];

  @override
  int chain(int x0, int y0, int columns, int rows) {
    chains.add((x0, y0, columns, rows));
    return super.chain(x0, y0, columns, rows);
  }

  @override
  void chainGaussian(
    int chain, {
    required GpuGaussianWay across,
    required GpuGaussianWay down,
    double less = 0,
    required (int, int, int, int) picture,
    GpuEdge edge = GpuEdge.black,
    required (int, int, int, int) puts,
  }) {
    gaussians.add((reads: picture, puts: puts));
    super.chainGaussian(
      chain,
      across: across,
      down: down,
      less: less,
      picture: picture,
      edge: edge,
      puts: puts,
    );
  }
}
