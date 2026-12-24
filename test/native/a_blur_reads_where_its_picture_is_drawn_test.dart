import 'dart:typed_data';

import 'package:flutter/painting.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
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

/// 🚨A BLUR READS WHERE ITS PICTURE IS DRAWN (`subtreeCovered`): a cel
/// holds the tiles it is drawn on, and past them a blur would read what is
/// clear and put what is clear. ↩️It read the whole canvas, however little
/// of it was drawn on — 🔬2 × 2 tiles of 2340 × 1654 under a blur of 250,
/// 23.9 ms a frame where 4.3 lay the same pixels (Surface Pro 11,
/// 2026-12-23).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final side = gpuTileSide;
  // Three tiles by three, and one of pasteboard round them.
  final canvas = CanvasSize(width: 3 * side, height: 3 * side);
  const around = [-1, 0, 1, 2, 3];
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

  // Drawn to the tile's very edge, half of it clear.
  final ink = Uint8List.fromList([
    for (var i = 0; i < side * side; i += 1)
      ...(i % 7 < 4 ? [i & 255, 90, i >> 7, 255] : [0, 0, 0, 0]),
  ]);
  final clear = Uint8List(side * side * 4);

  /// A cel drawn on the tiles [at] alone — or, [stored] everywhere, with a
  /// clear one on every other.
  BitmapSurface cel(List<(int, int)> at, {bool stored = false}) =>
      BitmapSurface(
        canvasSize: canvas,
        tileSize: side,
        tiles: {
          if (stored)
            for (final y in around)
              for (final x in around)
                TileCoord(x: x, y: y): BitmapTile(size: side, pixels: clear),
          for (final (x, y) in at)
            TileCoord(x: x, y: y): BitmapTile(size: side, pixels: ink),
        },
      );

  EngineTiles row(
    BitmapSurface surface, {
    List<ResolvedLayerEffect> effects = const [],
    LayerPlacement? placement,
    List<EngineHeld> held = const [],
    EngineMark? mark,
  }) => EngineTiles(
    lineage: surface,
    surface: surface,
    effects: effects,
    placement: placement,
    held: held,
    mark: mark,
  );

  CompositeGroup<EngineRow> folder(
    List<EngineRow> rows,
    List<ResolvedLayerEffect> effects,
  ) => CompositeGroup(
    children: [for (final row in rows) CompositeLeaf(row)],
    opacity: 1,
    blendMode: LayerBlendMode.normal,
    effects: effects,
  );

  T planned<T>(
    CompositeNode<EngineRow> node,
    T Function(_Watched plan) ask,
  ) => ledger.held((hold) {
    final plan = _Watched(appGpuEngine);
    planCompositeTree(
      plan,
      [node],
      hold: hold,
      paper: canvas.canvasRect,
      shows: shownEverywhere,
      letters: letters,
    );
    final answer = ask(plan);
    plan.free();
    return answer;
  });

  /// What each Gaussian of [node]'s reads, in tiles' sides.
  List<(double, double, double, double)> readBy(
    CompositeNode<EngineRow> node,
  ) => planned(
    node,
    (plan) => [
      for (final (l, t, r, b) in plan.reads)
        (l / side, t / side, r / side, b / side),
    ],
  );

  ResolvedLayerEffect blur(double radius) =>
      fx(EffectKind.blur, {'blurriness': radius});

  group('what it reads', () {
    final one = cel(const [(1, 1)]);

    test('a row\'s: the tiles it is drawn on', () {
      expect(readBy(CompositeLeaf(row(one, effects: [blur(20)]))), [
        (1, 1, 2, 2),
      ]);
      final two = cel(const [(0, 1), (2, 1)]);
      expect(readBy(CompositeLeaf(row(two, effects: [blur(20)]))), [
        (0, 1, 3, 2),
      ]);
      final off = cel(const [(-1, 0)]);
      expect(readBy(CompositeLeaf(row(off, effects: [blur(20)]))), [
        (-1, 0, 0, 1),
      ]);
    });

    test('and what a hand holds over them, where it is held', () {
      final float = cel(const [(0, 0)]);
      expect(
        readBy(
          CompositeLeaf(
            row(
              one,
              effects: [blur(20)],
              held: [
                EngineHeld(
                  lineage: float,
                  tiles: float.tiles,
                  // Two tiles across from where it was taken.
                  toHeld: GuideTransform(1, 0, 0, 1, -2.0 * side, 0),
                ),
              ],
            ),
          ),
        ),
        [(1, 0, 3, 2)],
      );
    });

    test('a cel with nothing on it is not blurred at all', () {
      expect(
        readBy(CompositeLeaf(row(cel(const []), effects: [blur(20)]))),
        isEmpty,
      );
    });

    test('a folder\'s and an adjustment\'s: where its rows are drawn, each '
        'as it lies', () {
      final rows = [
        row(one),
        row(
          one,
          placement: GuideTransform(0.5, 0, 0, 0.5, 1.5 * side, 0),
        ),
      ];
      expect(readBy(folder(rows, [blur(20)])), [(1, 0.5, 2.5, 2)]);
      expect(
        readBy(
          CompositeAdjustment(
            children: [for (final row in rows) CompositeLeaf(row)],
            effects: [blur(20)],
            mix: 1,
          ),
        ),
        [(1, 0.5, 2.5, 2)],
      );
    });

    test('the paper under a grade is drawn where it lies', () {
      final paper = EngineSolid(
        argb: 0xFFFFFFFF,
        rect: DirtyRegion(
          left: 0,
          top: 0,
          rightExclusive: 3 * side,
          bottomExclusive: 2 * side,
        ),
      );
      expect(
        readBy(
          CompositeAdjustment(
            children: [CompositeLeaf(paper), CompositeLeaf(row(one))],
            effects: [blur(20)],
            mix: 1,
          ),
        ),
        [(0, 0, 3, 2)],
      );
    });

    test('a range marked over a row is in its folder\'s, and not in what its '
        'own chain runs on', () {
      final marked = planned(
        folder([
          row(
            one,
            effects: [blur(side / 2)],
            mark: EngineMark(
              mask: GpuMask(
                composite,
                Uint8List(side * side)..fillRange(0, side * side, 255),
                x: 0,
                y: 0,
                width: side,
                height: side,
              ),
              bounds: Rect.fromLTWH(0, 0, side + 0.0, side + 0.0),
            ),
          ),
        ], [blur(20)]),
        (plan) => plan.reads,
      );
      expect(marked, [
        (side, side, 2 * side, 2 * side),
        (0, 0, 2.5 * side, 2.5 * side),
      ]);
    });

    test('a row under a chain of its own: as far as its blur puts, and all '
        'it stands for where a step may draw anywhere', () {
      final half = blur(side / 2);
      final past = 20 / side;
      expect(
        readBy(
          folder([
            row(one, effects: [half]),
          ], [blur(20)]),
        ),
        [(1, 1, 2, 2), (0.5, 0.5, 2.5, 2.5)],
      );
      // It reads past the paper, and paints no farther than it.
      final line = fx(EffectKind.directionalBlur, {
        'blurLength': 2.0 * side - 4,
        blurEdgeSpec.id: 1,
      });
      expect(
        readBy(
          folder([
            row(one, effects: [line]),
          ], [blur(20)]),
        ),
        [(0, 0, 3, 3)],
      );
      expect(
        readBy(
          CompositeLeaf(row(one, effects: [line, blur(20)])),
        ),
        [(-past, -past, 3 + past, 3 + past)],
        reason: 'in one chain too, its picture as far as the two',
      );
      // A plug-in is handed all the row stands for, and may draw on it.
      final plugin = ResolvedLayerEffect(
        kind: EffectKind.plugin,
        plugin: shiftingFxPluginDescription,
        values: const [],
        run: fxPluginRunOf(ShiftingFxPlugin(by: 0)),
      );
      expect(
        readBy(
          CompositeLeaf(row(one, effects: [plugin, blur(20)])),
        ),
        [(-past, -past, 3 + past, 3 + past)],
      );
    });
  });

  test('a directional blur puts as far past it as its line goes, across '
      'and down', () {
    List<(int, int, int, int)> put(Map<String, double> values) => planned(
      CompositeLeaf(
        row(
          cel(const [(1, 1)]),
          effects: [fx(EffectKind.directionalBlur, values)],
        ),
      ),
      (plan) => plan.lines,
    );
    final (near, far) = (side, 2 * side);
    // One pass: half the line, and the texel a sample reads.
    expect(put(const {'blurLength': 20, 'direction': 0}), [
      (near - 1, near - 11, far + 1, far + 11),
    ]);
    expect(put(const {'blurLength': 20, 'direction': 90}), [
      (near - 11, near - 1, far + 11, far + 1),
    ]);
    // And what a blur after it reads is that, no more.
    final before = fx(
      EffectKind.directionalBlur,
      const {'blurLength': 20, 'direction': 0},
    );
    expect(
      planned(
        CompositeLeaf(row(cel(const [(1, 1)]), effects: [before, blur(20)])),
        (plan) => plan.reads,
      ),
      [(near - 1, near - 11, far + 1, far + 11)],
    );
    // Two of 10 taps a pixel apart: 49.5·sin 30° is 24.75, 49.5·cos 42.9,
    // and a texel each.
    expect(put(const {'blurLength': 100, 'direction': 30}), [
      (near - 27, near - 45, far + 27, far + 45),
    ]);
    // Past the paper its edge goes on: all the picture, cut to the paper.
    expect(put({'blurLength': 20, 'direction': 0, blurEdgeSpec.id: 1}), [
      (0, 0, 3 * side, 3 * side),
    ]);
  });

  // A tile at the paper's right, about its middle: 0.5 to 1.5 sides out.
  test('a radial blur puts as far as each corner of it goes, round or out',
      () {
    (double, double, double, double) put(Map<String, double> values) =>
        planned(
          CompositeLeaf(
            row(
              cel(const [(2, 1)]),
              effects: [
                fx(
                  EffectKind.radialBlur,
                  values,
                  points: const {'center': null},
                ),
              ],
            ),
          ),
          (plan) {
            final (l, t, r, b) = plan.lines.single;
            return (l / side, t / side, r / side, b / side);
          },
        );
    void lies(
      (double, double, double, double) at,
      (double, double, double, double) about,
    ) {
      final (l, t, r, b) = at;
      final (left, top, right, bottom) = about;
      // Its two passes each take the box the one before left, a little
      // farther than one would, and a pixel each.
      for (final past in [left - l, top - t, r - right, b - bottom]) {
        expect(
          past,
          inInclusiveRange(0, 0.06),
          reason: '$at, not about $about',
        );
      }
    }

    // Out by e^0.1, in by as much.
    lies(put(const {'amount': 20, 'type': 1}), (
      1.5 + 0.5 / 1.105,
      1.5 - 0.5 * 1.105,
      1.5 + 1.5 * 1.105,
      1.5 + 0.5 * 1.105,
    ));
    // 30° either way: its near corners to 0.5 cos − 0.5 sin, its far ones
    // to 1.5 sin + 0.5 cos and round to as far as they lie.
    lies(put(const {'amount': 60}), (1.683, 0.317, 3.081, 2.683));
  });

  test('a directional blur after a step that may draw anywhere puts all of '
      'their picture, and no farther', () {
    final node = CompositeLeaf<EngineRow>(
      row(
        cel(const [(1, 1)]),
        effects: [
          fx(EffectKind.blur, {'blurriness': 20, blurEdgeSpec.id: 1}),
          fx(EffectKind.directionalBlur, const {'blurLength': 20}),
        ],
      ),
    );
    // The blur that repeats the paper's edge paints no farther than it; the
    // line goes straight down.
    expect(planned(node, (plan) => plan.lines), [
      (-1, -11, 3 * side + 1, 3 * side + 11),
    ]);
  });

  // The tiles its chain runs over, (x0, y0, columns, rows).
  test('its chain\'s picture is as large as what it draws', () {
    final off = cel(const [(1, 1), (2, 1)]);
    final change = fx(EffectKind.changeToColor, const {});
    ResolvedLayerEffect line([int edge = 0]) => fx(
      EffectKind.directionalBlur,
      {'blurLength': 20, blurEdgeSpec.id: edge + 0.0},
    );
    final mask = fx(
      EffectKind.mask,
      const {maskWidthId: 40, maskHeightId: 40},
      points: {maskCenterId: CanvasPoint(x: 200, y: 200)},
      drawn: (shape: MaskShape.rect, path: MaskPath.none, laid: null),
    );
    CompositeAdjustment<EngineRow> graded(List<ResolvedLayerEffect> effects) =>
        CompositeAdjustment(
          children: [CompositeLeaf(row(off))],
          effects: effects,
          mix: 1,
        );
    for (final (effects, tiles) in [
      ([change], (1, 1, 2, 1)),
      ([blur(20)], (0, 0, 4, 3)),
      ([line()], (0, 0, 4, 3)),
      ([line(1)], (0, 0, 3, 3)),
    ]) {
      for (final node in [
        CompositeLeaf<EngineRow>(row(off, effects: effects)),
        folder([row(off)], effects),
        graded(effects),
        graded([mask, ...effects]),
      ]) {
        expect(planned(node, (plan) => plan.chains), [tiles]);
      }
    }
    // A colour alone is a chain where a mask says how much of it is laid.
    expect(
      planned(
        graded([
          mask,
          fx(EffectKind.brightnessContrast, {'brightness': 30}),
        ]),
        (plan) => plan.chains,
      ),
      [(1, 1, 2, 1)],
    );
  });

  test('a row with something held over it is laid from a buffer as large', () {
    final float = cel(const [(0, 0)]);
    expect(
      planned(
        CompositeLeaf(
          row(
            cel(const [(1, 1)]),
            held: [EngineHeld(lineage: float, tiles: float.tiles)],
          ),
        ),
        (plan) => plan.closed,
      ),
      [(0, 0, 2, 2)],
    );
  });

  test('a folder in the map of a posed row is laid from a buffer as large',
      () async {
    const depth = LayerId('depth');
    final blurred = folder([row(cel(const [(1, 1)]))], [blur(20)]);
    final reader = CompositeReadsRows<EngineRow>(
      node: CompositeLeaf(
        row(
          cel(const [(1, 1)]),
          placement: const GuideTransform(1, 0, 0, 1, 20, 10),
          effects: [
            fx(
              EffectKind.cameraLensBlur,
              const {'blurRadius': 5},
              layers: const {'blurMapLayer': depth},
            ),
          ],
        ),
      ),
      rows: {
        depth: [blurred],
      },
    );
    final closed = <(int, int, int, int)?>[];
    await FxPluginStages.recordedThrough<void>(
      () => ledger.held((hold) {
        final plan = _Watched(appGpuEngine);
        planCompositeTree(
          plan,
          [reader],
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
        closed.addAll(plan.closed);
        plan.free();
      }),
      discard: (_) {},
    );
    expect(closed.nonNulls.toSet(), {(0, 0, 3, 3)});
  });

  // The same drawing, its clear tiles kept or not, is the same picture.
  final placed = GuideTransform(0.8, 0.6, -0.6, 0.8, 1.2 * side, -30.5);
  for (final (said, effects) in <(String, List<ResolvedLayerEffect>)>[
    ('a blur', [blur(20)]),
    ('one past the canvas\'s end', [blur(200)]),
    ('two', [blur(30), blur(5)]),
    (
      'one between colours, half of it laid',
      [
        fx(EffectKind.brightnessContrast, {'brightness': 30}),
        ResolvedLayerEffect(
          kind: EffectKind.blur,
          values: [...blur(40).values, 50],
        ),
        fx(EffectKind.changeToColor, const {}),
      ],
    ),
    (
      'one that repeats the paper\'s edge, and one after it',
      [
        fx(EffectKind.blur, {'blurriness': 150, blurEdgeSpec.id: 1}),
        blur(10),
      ],
    ),
    (
      'a directional one, and one after it',
      [
        fx(EffectKind.directionalBlur, {'blurLength': 90, 'direction': 30}),
        blur(10),
      ],
    ),
    (
      'a long directional one after another',
      [
        fx(EffectKind.directionalBlur, {'blurLength': 33, 'direction': 77}),
        fx(EffectKind.directionalBlur, {'blurLength': 151, 'direction': 200}),
      ],
    ),
    (
      'one round the paper\'s middle, and one after it',
      [
        fx(
          EffectKind.radialBlur,
          const {'amount': 50},
          points: const {'center': null},
        ),
        blur(10),
      ],
    ),
    (
      'one out from a point near its corner',
      [
        fx(
          EffectKind.radialBlur,
          const {'amount': 40, 'type': 1},
          points: {'center': CanvasPoint(x: 40, y: 350)},
        ),
      ],
    ),
    (
      'one round a point that repeats the paper\'s edge',
      [
        fx(
          EffectKind.radialBlur,
          {'amount': 30, blurEdgeSpec.id: 1},
          points: {'center': CanvasPoint(x: 40, y: 350)},
        ),
      ],
    ),
  ]) {
    test('$said: the pixels the whole canvas read would lay', () {
      final reads = <(int, int, int, int)>[];
      Uint8List laid({required bool stored}) {
        BitmapSurface at(int x, int y) => cel([(x, y)], stored: stored);
        return Uint8List.fromList([
          for (final node in <CompositeNode<EngineRow>>[
            CompositeLeaf(row(at(1, 1), effects: effects)),
            CompositeLeaf(row(at(0, 2), effects: effects, placement: placed)),
            folder([
              row(at(0, 0)),
              row(at(1, 0), placement: placed, effects: [blur(7)]),
            ], effects),
            CompositeAdjustment(
              children: [
                CompositeLeaf(row(at(1, 1))),
                CompositeLeaf(row(at(2, 0), placement: placed)),
              ],
              effects: effects,
              mix: 0.7,
            ),
          ])
            ...planned(node, (plan) {
              final picture = composite.run(
                ledger.pool,
                plan,
                [
                  for (final y in around)
                    for (final x in around) (x, y),
                ],
                (-side, -side, 4 * side, 4 * side),
              );
              final bytes = picture.read();
              picture.free();
              if (!stored) {
                reads.addAll([...plan.reads, ...plan.lines]);
              }
              return bytes;
            }),
        ]);
      }

      final drawn = laid(stored: false);
      expect(drawn, laid(stored: true));
      expect(drawn.any((byte) => byte != 0), isTrue, reason: 'LIVENESS');
      expect(reads, isNotEmpty, reason: 'LIVENESS');
    });
  }
}

/// A plan that keeps what its chains, their blurs and the buffers its rows
/// are laid from run over.
class _Watched extends GpuPlan {
  _Watched(super.engine);

  final reads = <(int, int, int, int)>[];
  final lines = <(int, int, int, int)>[];
  final chains = <(int, int, int, int)>[];
  final closed = <(int, int, int, int)?>[];

  @override
  int chain(int x0, int y0, int columns, int rows) {
    chains.add((x0, y0, columns, rows));
    return super.chain(x0, y0, columns, rows);
  }

  @override
  bool closeRow({
    int? chain,
    (int, int, int, int)? tiles,
    required List<double> inverse,
    required GpuSampling sampling,
    required int columns,
    required int rows,
    required int mode,
    int? matrix,
    double radiusFloor = 1,
    int opacity = 65535,
  }) {
    closed.add(tiles);
    return super.closeRow(
      chain: chain,
      tiles: tiles,
      inverse: inverse,
      sampling: sampling,
      columns: columns,
      rows: rows,
      mode: mode,
      matrix: matrix,
      radiusFloor: radiusFloor,
      opacity: opacity,
    );
  }

  @override
  void chainLine(
    int chain,
    (int, int, int, int) plate,
    List<GpuLinePass> passes, {
    GpuEdge edge = GpuEdge.black,
  }) {
    lines.add(plate);
    super.chainLine(chain, plate, passes, edge: edge);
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
    reads.add(picture);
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
