import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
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
import 'package:anicel/src/native/plan_plugins.dart' show PlanPlugins;
import 'package:anicel/src/services/guide_geometry.dart' show GuideTransform;
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPlacement;

import 'package:anicel/src/ui/canvas/fx_plugin_stages.dart';

import '../helpers/a_plugin_that_shifts.dart';
import '../helpers/an_effect_sampled.dart';
import '../helpers/shown_everywhere.dart';

/// 🚨★A CHAIN MAKES WHAT MAY BE SEEN OF WHAT IT WOULD, AND NO PIXEL OF THAT
/// OTHERWISE (a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas,
/// 1.0.2): a wave 14000 high ran over 51,983 tiles, past what a page of the
/// engine holds — the frame refused, no canvas, no film.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final side = gpuTileSide;
  const canvas = CanvasSize(width: 200, height: 150);
  final paper = canvas.canvasRect;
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

  // Blots of every opacity, on the paper and round it.
  final drawn = BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      for (var x = -1; x < 3; x += 1)
        for (var y = -1; y < 2; y += 1)
          TileCoord(x: x, y: y): _blots(side, x * side, y * side),
    },
  );
  final aDab = BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {TileCoord(x: 0, y: 0): _blots(side, 0, 0)},
  );
  CompositeLeaf<EngineRow> row(
    List<ResolvedLayerEffect> effects, {
    LayerPlacement? at,
    BitmapSurface? of,
  }) => CompositeLeaf(
    EngineTiles(
      lineage: of ?? drawn,
      surface: of ?? drawn,
      placement: at,
      effects: effects,
    ),
  );
  CompositeGroup<EngineRow> folder(
    List<CompositeNode<EngineRow>> children,
    List<ResolvedLayerEffect> effects,
  ) => CompositeGroup(
    children: children,
    opacity: 1,
    blendMode: LayerBlendMode.normal,
    effects: effects,
  );
  CompositeAdjustment<EngineRow> graded(
    List<CompositeNode<EngineRow>> children,
    List<ResolvedLayerEffect> effects,
  ) => CompositeAdjustment(children: children, effects: effects, mix: 0.6);

  /// [node]'s pixels on the paper, and the tiles each of its chains runs
  /// over, of which [shows] may be seen.
  (Uint8List, List<_Tiles>) run(
    CompositeNode<EngineRow> node,
    Rect shows, {
    ChainHolding? holding,
    PlanPlugins? plugins,
  }) => ledger.held((hold) {
        final plan = _Counted(appGpuEngine);
        planCompositeTree(
          plan,
          [node],
          hold: hold,
          paper: paper,
          shows: shows,
          letters: letters,
          holding: holding,
          plugins: plugins,
        );
        final out = composite.run(
          ledger.pool,
          plan,
          const [(0, 0), (1, 0), (0, 1), (1, 1)],
          (0, 0, canvas.width, canvas.height),
        );
        final pixels = _onThePaper(out.read(), side, canvas);
        out.free();
        plan.free();
        return (pixels, plan.chains);
      });

  /// Those of a [node] with a lens on it, its steps run apart round after
  /// round: the pixels of the last, and every round's chains.
  Future<(Uint8List, List<_Tiles>)> through(
    CompositeNode<EngineRow> node,
    Rect shows,
  ) async {
    late Uint8List pixels;
    final chains = <_Tiles>[];
    await FxPluginStages.recordedThrough<void>(
      () {
        final (laid, over) = run(
          node,
          shows,
          plugins: (
            steps: FxPluginStages.recording!,
            composite: composite,
            ofThePensFrame: true,
          ),
        );
        pixels = laid;
        chains.addAll(over);
      },
      discard: (_) {},
    );
    return (pixels, chains);
  }

  /// Those, the tiles counted.
  (Uint8List, int) laid(CompositeNode<EngineRow> node, Rect shows) {
    final (pixels, chains) = run(node, shows);
    return (
      pixels,
      chains.fold(0, (all, each) => all + each.columns * each.rows),
    );
  }

  final wave = fx(EffectKind.waveWarp, const {
    'waveHeight': 840,
    'waveWidth': 140,
    'waveDirection': 30,
  });
  final blur = fx(EffectKind.blur, const {'blurriness': 45});
  final clearShown = fx(EffectKind.invert, const {'invertChannel': 14});
  final shadow = fx(EffectKind.dropShadow, const {
    'shadowDirection': 200,
    'shadowDistance': 330,
    'shadowSoftness': 20,
  });
  final centre = CanvasPoint(x: 40, y: 90);
  // Round from the upper left.
  ResolvedLayerEffect pinned(
    (double, double) upperLeft,
    (double, double) upperRight,
    (double, double) lowerRight,
    (double, double) lowerLeft,
  ) => fx(
    EffectKind.cornerPin,
    const {},
    points: {
      for (final MapEntry(:key, value: (x, y)) in {
        'pinUpperLeft': upperLeft,
        'pinUpperRight': upperRight,
        'pinLowerRight': lowerRight,
        'pinLowerLeft': lowerLeft,
      }.entries)
        key: CanvasPoint(x: x, y: y),
    },
  );
  final chains = <String, List<ResolvedLayerEffect>>{
    'a wave': [wave],
    'two': [wave, wave],
    'a wave blurred': [wave, blur],
    'a blur waved': [blur, wave],
    'a wave at half its strength': [
      fx(EffectKind.waveWarp, const {
        'waveHeight': 420,
        'waveDirection': 30,
        'effectOpacity': 50,
      }),
    ],
    'a wave that shows what is clear': [clearShown, wave],
    'what is clear of a wave': [wave, clearShown],
    'a blur': [fx(EffectKind.blur, const {'blurriness': 200})],
    'one of the paper\'s edge again': [
      fx(EffectKind.blur, const {'blurriness': 120, 'repeatEdgePixels': 1}),
    ],
    'that of a wave, waved': [
      wave,
      fx(EffectKind.blur, const {'blurriness': 60, 'repeatEdgePixels': 1}),
      wave,
    ],
    'boxes': [
      fx(EffectKind.fastBoxBlur, const {'blurRadius': 70}),
    ],
    'the most of a square': [
      fx(EffectKind.minimax, const {'minimaxRadius': 90}),
    ],
    'a blur along a line': [
      fx(EffectKind.directionalBlur, const {
        'direction': 60,
        'blurLength': 300,
      }),
    ],
    'a wave blurred along one, the edge read again': [
      wave,
      fx(EffectKind.directionalBlur, const {
        'direction': 60,
        'blurLength': 120,
        'repeatEdgePixels': 1,
      }),
    ],
    'a spin': [
      fx(
        EffectKind.radialBlur,
        const {'amount': 40},
        points: {'center': centre},
      ),
    ],
    'a zoom of a wave': [
      wave,
      fx(
        EffectKind.radialBlur,
        const {'amount': 60, 'type': 1},
        points: {'center': centre},
      ),
    ],
    'a shadow': [shadow],
    'a shadow of a shadow': [shadow, shadow],
    'the shadow of a wave, alone': [
      wave,
      fx(EffectKind.dropShadow, const {
        'shadowDirection': 20,
        'shadowDistance': 260,
        'shadowOnly': 1,
      }),
    ],
    'a glow': [
      fx(EffectKind.glow, const {'glowRadius': 90, 'glowThreshold': 20}),
    ],
    'a mosaic of a wave': [
      wave,
      fx(EffectKind.mosaic, const {'horizontalBlocks': 3, 'verticalBlocks': 2}),
    ],
    'a median of a wave': [
      wave,
      fx(EffectKind.median, const {'medianRadius': 40}),
    ],
    'a median of a wave, its alpha too': [
      wave,
      fx(EffectKind.median, const {'medianRadius': 5, 'operateOnAlpha': 1}),
    ],
    'an emboss of a wave': [
      wave,
      fx(EffectKind.emboss, const {'relief': 9}),
    ],
    'a choked wave': [
      wave,
      fx(EffectKind.simpleChoker, const {'chokeMatte': -8}),
    ],
    'a wave choked and rounded': [
      wave,
      fx(EffectKind.matteChoker, const {
        'geometricSoftness1': 5,
        'choke1': -8,
        'greyLevelSoftness1': 90,
        'choke2': 3,
      }),
    ],
    'a wave\'s shadow thrown a third of its way': [
      wave,
      fx(EffectKind.radialShadow, const {
        'projectionDistance': 33,
        'shadowSoftness': 40,
      }),
    ],
    'the same of it alone, from off the paper': [
      wave,
      fx(
        EffectKind.radialShadow,
        const {'projectionDistance': 25, 'shadowOnly': 1},
        points: {'lightSource': CanvasPoint(x: -300, y: 500)},
      ),
    ],
    'a wave lit at its ends': [
      wave,
      fx(EffectKind.bevelAlpha, const {'edgeThickness': 40}),
    ],
    'a bulge of a wave': [
      wave,
      fx(
        EffectKind.bulge,
        const {'bulgeWidth': 260, 'bulgeDown': 180, 'bulgeHeight': -3},
        points: {'bulgeCenter': centre},
      ),
    ],
    'clouds twirled': [
      fx(
        EffectKind.fractalNoise,
        const {'noiseScale': 30, 'patternBlend': 0},
      ),
      fx(
        EffectKind.twirl,
        const {'twirlAngle': 90},
        points: {'twirlCenter': centre},
      ),
    ],
    'a stir of a wave, held at its paper\'s sides': [
      wave,
      fx(
        EffectKind.turbulentDisplace,
        const {'displaceSize': 60, 'complexity': 2.5, 'evolution': 70},
        points: {'turbulenceOffset': centre},
      ),
    ],
    'a stir round and round, past its paper': [
      fx(
        EffectKind.turbulentDisplace,
        const {
          'displacement': 2,
          'displaceAmount': 80,
          'displacePinning': 0,
        },
        points: {'turbulenceOffset': centre},
      ),
      wave,
    ],
    'a wave eaten into from its edges': [
      wave,
      fx(
        EffectKind.roughenEdges,
        const {'edgeBorder': 5, 'complexity': 3.5, 'edgeSharpness': 0.4},
        points: {'turbulenceOffset': centre},
      ),
    ],
    'what is eaten of a wave, coloured': [
      wave,
      fx(
        EffectKind.roughenEdges,
        const {
          'edgeType': 7,
          'edgeColor': 0xFFE0A020 + 0.0,
          'edgeScale': 60,
          'edgeStretch': -40,
        },
        points: {'turbulenceOffset': centre},
      ),
    ],
    'a warp of a wave, bent and drawn smaller at an end': [
      wave,
      fx(
        EffectKind.warp,
        const {'warpBend': 60, 'horizontalDistortion': -70},
      ),
    ],
    'a warp twisted, and one on its side after it': [
      fx(EffectKind.warp, const {'warpStyle': 13, 'warpBend': 80}),
      fx(
        EffectKind.warp,
        const {'warpStyle': 7, 'warpAxis': 1, 'warpBend': -40},
      ),
    ],
    'a transform of a wave, fainter': [
      wave,
      fx(
        EffectKind.transform,
        const {
          'scaleHeight': 45,
          'transformRotation': 35,
          'skew': 20,
          'transformOpacity': 70,
        },
        points: {
          'transformAnchor': centre,
          'transformPosition': CanvasPoint(x: 60, y: 95),
        },
      ),
    ],
    'a twirl of a wave': [
      wave,
      fx(
        EffectKind.twirl,
        const {'twirlAngle': 200, 'twirlRadius': 300},
        points: {'twirlCenter': centre},
      ),
    ],
    'a feathered line wiped over a wave': [
      wave,
      fx(EffectKind.linearWipe, const {
        'wipeCompletion': 40,
        'wipeAngle': 60,
        'wipeFeather': 90,
      }),
    ],
    'a wave of a feathered sector': [
      fx(
        EffectKind.radialWipe,
        const {'wipeCompletion': 30, 'wipeFeather': 50},
        points: {'wipeCenter': centre},
      ),
      wave,
    ],
    'a wave keyed by its light, thickened and feathered': [
      wave,
      fx(EffectKind.lumaKey, const {
        'lumaThreshold': 110,
        'lumaThin': -4,
        'lumaFeather': 30,
      }),
    ],
    'a wave in three colours, some of its own kept': [
      wave,
      fx(EffectKind.tritone, const {'toneBlend': 40}),
    ],
    'a beam over it': [
      fx(EffectKind.beam, const {
        'beamLength': 1,
        'beamStartThickness': 80,
        'overOriginal': 1,
      }),
    ],
    'an ellipse by itself': [
      fx(EffectKind.ellipse, const {
        'ellipseWidth': 160,
        'ellipseHeight': 60,
        'ellipseThickness': 30,
      }),
    ],
    'a colour under it': [
      fx(EffectKind.solidComposite, const {'solidOpacity': 70}),
    ],
    'an offset of a wave': [
      wave,
      fx(EffectKind.offset, const {}, points: {'shiftCenterTo': centre}),
    ],
    'a mirror of a wave': [
      wave,
      fx(
        EffectKind.mirror,
        const {'mirrorAngle': 25},
        points: {'mirrorCenter': centre},
      ),
    ],
    'a wave between corners': [
      wave,
      pinned((-60, -30), (260, 20), (170, 210), (-10, 120)),
    ],
    'a wave between corners that cross': [
      wave,
      pinned((-60, -30), (260, 20), (-10, 120), (170, 210)),
    ],
    'a wave between corners, small': [
      wave,
      pinned((30, 20), (145, 35), (130, 105), (25, 115)),
    ],
    'a wave under a magnifier': [
      wave,
      fx(
        EffectKind.magnify,
        const {'magnification': 240, 'magnifySize': 60, 'magnifyFeather': 12},
        points: {'magnifyCenter': centre},
      ),
    ],
    'a wall of a wave': [
      wave,
      fx(
        EffectKind.motionTile,
        const {
          'tileWidth': 35,
          'tileHeight': 60,
          'tileOutputWidth': 220,
          'tileOutputHeight': 150,
          'tilePhase': 80,
          'tileMirrors': 1,
        },
        points: {'tileCenter': centre},
      ),
    ],
    'a wave bent round, half the way': [
      wave,
      fx(EffectKind.polarCoordinates, const {'polarInterpolation': 50}),
    ],
  };
  const onItsSide = GuideTransform(0.3, 0.4, -0.4, 0.3, 90, 20);
  ResolvedLayerEffect mask(
    double feather, {
    MaskMode mode = MaskMode.add,
    double side = 700,
    double x = 90,
  }) => fx(
    EffectKind.mask,
    {
      maskWidthId: side,
      maskHeightId: side * 5 / 7,
      maskFeatherId: feather,
      maskModeId: mode.index.toDouble(),
    },
    points: {maskCenterId: CanvasPoint(x: x, y: 70)},
    drawn: (shape: MaskShape.rect, path: MaskPath.none, laid: null),
  );
  final nodes = <String, CompositeNode<EngineRow> Function(
    List<ResolvedLayerEffect> effects,
  )>{
    'a row\'s': row,
    'a posed row\'s': (effects) => row(effects, at: onItsSide),
    'a folder\'s': (effects) => folder([row(const [])], effects),
    'a folder\'s in a folder\'s': (effects) =>
        folder([folder([row(effects)], effects)], [blur, shadow]),
    'a posed row\'s in a folder\'s': (effects) =>
        folder([row(effects, at: onItsSide)], [shadow]),
    'an adjustment\'s': (effects) => graded([row([wave])], effects),
    'an adjustment\'s inside a mask': (effects) => graded(
      [row([wave])],
      [mask(30), ...effects],
    ),
    'a masked row\'s': (effects) => row([mask(400), ...effects]),
    'a posed and masked row\'s': (effects) => row([
      mask(300),
      mask(500, mode: MaskMode.subtract),
      ...effects,
    ], at: onItsSide),
    'a masked folder\'s': (effects) =>
        folder([row([mask(200), wave])], [mask(400), ...effects]),
  };

  for (final MapEntry(key: whose, value: node) in nodes.entries) {
    test('$whose chain makes what shows as it would with all of it', () {
      for (final MapEntry(key: said, value: effects) in chains.entries) {
        final (whole, over) = laid(node(effects), shownEverywhere);
        final (cut, least) = laid(node(effects), paper);
        expect(whole.any((byte) => byte != 0), isTrue, reason: said);
        expect(_apart(whole, cut), 0, reason: '$whose $said');
        expect(least, lessThanOrEqualTo(over), reason: '$whose $said');
        if (effects.last == wave) {
          expect(least, lessThan(over), reason: '$whose $said');
        }
      }
    });
  }

  test('a posed row\'s is made as far as it is laid of, and no square more', () {
    // Half its size, the paper's left edge on a whole square of it, by a law
    // that reads no pixel but its own, and past more of a pasteboard than is
    // made whatever shows.
    final node = row(
      [clearShown],
      at: const GuideTransform(0.5, 0, 0, 0.5, 0, 0),
      of: BitmapSurface(
        canvasSize: canvas,
        tileSize: side,
        tiles: {
          for (var x = -2; x < 4; x += 1)
            TileCoord(x: x, y: 0): _blots(side, x * side, 0),
        },
      ),
    );
    final (whole, all) = run(node, shownEverywhere);
    final (cut, chains) = run(node, paper);
    expect(
      [
        for (var y = 0; y < canvas.height; y += 1)
          whole[y * canvas.width * 4 + 3],
      ].any((alpha) => alpha != 0),
      isTrue,
      reason: '⛔premise: drawn at the edge',
    );
    expect(_apart(whole, cut), 0);
    expect(all.single.x, -2);
    expect(chains.single.x, 0);
  });

  test('a mask\'s faded picture is one wherever it shows, and none where it '
      'does not', () {
    const corner = Rect.fromLTRB(0, 0, 20, 10);
    final small = row([mask(30, side: 80)]);
    final all = run(small, shownEverywhere).$2;
    expect(all, hasLength(1));
    expect(run(small, corner).$2, all);
    // Off the paper to its left, and past the pasteboard.
    final off = row([mask(20, x: -500)]);
    expect(run(off, shownEverywhere).$2, hasLength(1), reason: '⛔premise');
    expect(run(off, paper).$2, isEmpty);
  });

  test('a colour an adjustment lays inside a mask runs over what shows', () {
    final node = graded([row(const [])], [
      mask(0),
      fx(EffectKind.brightnessContrast, const {'brightness': 60}),
    ]);
    expect(run(node, shownEverywhere).$2.single.columns, 4, reason: 'all of it');
    expect(run(node, const Rect.fromLTRB(0, 0, 60, 40)).$2, [
      (x: 0, y: 0, columns: 1, rows: 1),
    ]);
  });

  test('a chain of a row that stays where it is makes what shows alone', () {
    final everywhere = run(row([blur]), shownEverywhere).$2.single;
    final shown = run(row([blur]), paper).$2.single;
    expect(
      shown.columns * shown.rows,
      lessThan(everywhere.columns * everywhere.rows),
    );
  });

  test('what a folder\'s chain reads is asked of nothing laid after it', () {
    final alone = run(row([wave]), paper).$2.single;
    final (_, after) = run(
      folder([
        folder([row(const [])], [shadow]),
        row([wave]),
      ], const []),
      paper,
    );
    expect(after, hasLength(2));
    expect(after.last, alone);
  });

  test('a wave of any height runs over what shows, no more', () {
    for (final height in [14000.0, 32000.0, -32000.0]) {
      final tall = fx(EffectKind.waveWarp, {'waveHeight': height});
      for (final node in [
        row([tall]),
        row([tall], at: const GuideTransform(1, 0, 0, 1, 60, -40)),
        folder([row(const [])], [tall]),
        folder([row([tall])], [blur]),
        graded([row([tall])], [blur]),
      ]) {
        final (_, tiles) = laid(node, paper);
        expect(tiles, lessThan(200));
      }
    }
  });

  test('waves that go along an axis spread across it alone', () {
    const board = Rect.fromLTRB(-200, -150, 400, 300);
    for (final (direction, columns, rows) in [
      (0.0, 6, 3),
      (90.0, 3, 5),
      (180.0, 6, 3),
      (270.0, 3, 5),
      (45.0, 6, 5),
    ]) {
      final spread = fx(EffectKind.waveWarp, {
        'waveHeight': 32000,
        'waveDirection': direction,
      });
      final over = run(row([spread], of: aDab), board).$2.single;
      expect((over.columns, over.rows), (columns, rows), reason: '$direction');
    }
  });

  test('a mask fades over what shows, no more', () {
    for (final node in [
      row([mask(1000)]),
      row([mask(1000)], at: const GuideTransform(1, 0, 0, 1, 60, -40)),
      folder([row(const [])], [mask(1000)]),
      graded([row(const [])], [mask(1000), clearShown]),
    ]) {
      final (whole, over) = laid(node, shownEverywhere);
      final (cut, least) = laid(node, paper);
      expect(_apart(whole, cut), 0);
      expect(over, greaterThan(300));
      expect(least, lessThan(150));
    }
  });

  /// A row at each of these on the canvas.
  final places = [
    null,
    for (final (x, y) in [(3.0, 0.0), (90.0, 60.0), (150.0, -80.0)])
      GuideTransform(1, 0, 0, 1, x, y),
  ];

  test('a chain that makes no more than the widest pasteboard holds makes one '
      'picture, wherever its row is posed', () {
    final posed = {
      for (final at in places.skip(1))
        run(row([blur], at: at, of: aDab), paper).$2.single,
    };
    expect(posed, {run(row([blur], of: aDab), shownEverywhere).$2.single});
  });

  test('so does one with a step run apart, posed or not', () {
    final plugin = ResolvedLayerEffect(
      kind: EffectKind.plugin,
      plugin: shiftingFxPluginDescription,
      values: const [],
      run: fxPluginRunOf(ShiftingFxPlugin(by: 0)),
    );
    for (final effects in [
      [plugin, blur],
      [blur, plugin, blur],
    ]) {
      expect({
        for (final at in places)
          run(row(effects, at: at, of: aDab), paper).$2.single,
        run(folder([row(const [], of: aDab)], effects), paper).$2.single,
      }, {run(row(effects, of: aDab), shownEverywhere).$2.single});
    }
    // A tall wave before it hands it all that pasteboard, and little more.
    final tall = fx(EffectKind.waveWarp, const {
      'waveHeight': 32000,
      'waveDirection': 45,
    });
    for (final at in places) {
      final (:columns, :rows, x: _, y: _) = run(
        row([tall, plugin, blur], at: at, of: aDab),
        paper,
      ).$2.single;
      expect(columns * rows, lessThan(200));
      expect(
        columns * rows * side * side,
        greaterThanOrEqualTo(600 * 450),
        reason: '$at',
      );
    }
  });

  test('a chain cut to what shows makes no more of the pasteboard than that, '
      'posed or not', () {
    final tall = fx(EffectKind.waveWarp, const {'waveHeight': 14000});
    const board = Rect.fromLTRB(-200, -150, 400, 300);
    for (final at in [null, const GuideTransform(1, 0, 0, 1, 60, -40)]) {
      final (_, shown) = laid(row([tall], at: at), paper);
      final (_, all) = laid(row([tall], at: at), board);
      expect(shown, lessThan(all), reason: '$at');
    }
    // The posed one on squares of four tiles, from the one the paper's top
    // lies in, and all the ink it is made of: not from the pasteboard's.
    final (_, chains) = run(
      row([tall], at: const GuideTransform(1, 0, 0, 1, 60, -40)),
      paper,
    );
    expect(chains.single.y, -1);
  });

  test('a lens reads its map as wide as it runs: all of its rows\' chains, '
      'laid as the map lies', () async {
    const map = LayerId('map');
    final lens = fx(
      EffectKind.cameraLensBlur,
      const {'blurRadius': 30},
      layers: {'blurMapLayer': map},
    );
    for (final (whose, reader, drawn) in [
      ('a row', row([lens]), row([wave])),
      ('a posed row', row([lens], at: onItsSide), row([wave], at: onItsSide)),
      (
        'a posed row, of a folder',
        row([lens], at: onItsSide),
        folder([row(const [])], [wave]),
      ),
    ]) {
      final node = CompositeReadsRows<EngineRow>(
        node: reader,
        rows: {
          map: [drawn],
        },
      );
      final (whole, all) = await through(node, shownEverywhere);
      final (cut, chains) = await through(node, paper);
      expect(whole.any((byte) => byte != 0), isTrue, reason: whose);
      expect(_apart(whole, cut), 0, reason: whose);
      expect(all, hasLength(4), reason: '⛔premise: two rounds, the map\'s too');
      expect(chains, all, reason: whose);
    }
    // A folder lies on the canvas: under a reader twice its size, its chain
    // runs over what that one reads there, twice as far from the corner.
    final (_, chains) = await through(
      CompositeReadsRows<EngineRow>(
        node: row([lens], at: const GuideTransform(2, 0, 0, 2, 0, 0)),
        rows: {
          map: [
            folder([row(const [])], [wave]),
          ],
        },
      ),
      paper,
    );
    final [its, own, ...] = chains;
    expect(own, (await through(row([lens]), paper)).$2.first);
    expect(its.x, lessThan(own.x));
    expect(its.y, lessThan(own.y));
    expect(its.x + its.columns, greaterThan(own.x + own.columns));
  });

  test('what another row tells reads it as wide as it runs, and shows the '
      'same cut to what shows', () async {
    const map = LayerId('map');
    final displaced = fx(
      EffectKind.displacementMap,
      const {'mostAcross': 60, 'mostDown': 45, 'displacedAcrossBy': 3},
      layers: {'displacementLayer': map},
    );
    final wiped = fx(
      EffectKind.gradientWipe,
      const {'wipeCompletion': 50, 'wipeSoftness': 60},
      layers: {'gradientLayer': map},
    );
    final standing = fx(
      EffectKind.setMatte,
      const {'mattedBy': 4, 'matteCutsTheOriginal': 0},
      layers: {'takenMatte': map},
    );
    final lit = fx(
      EffectKind.texturize,
      const {'lightDirection': 30},
      layers: {'textureLayer': map},
    );
    final blurred = fx(
      EffectKind.compoundBlur,
      const {'maximumBlur': 30},
      layers: {'blurLayer': map},
    );

    for (final chain in [
      [blurred],
      [wave, blurred, lit, blur],
      [lit],
      [wave, lit, blur],
      [displaced],
      [wave, displaced, blur],
      [displaced, wiped],
      [standing],
      [displaced, standing, wave],
    ]) {
      for (final (node, drawn) in [
        (row(chain), row([wave])),
        (row(chain, at: onItsSide), row([wave], at: onItsSide)),
        (folder([row([wave])], chain), folder([row(const [])], [blur])),
      ]) {
        final reader = CompositeReadsRows<EngineRow>(
          node: node,
          rows: {
            map: [drawn],
          },
        );
        final (whole, _) = await through(reader, shownEverywhere);
        final (cut, _) = await through(reader, paper);
        expect(whole.any((byte) => byte != 0), isTrue, reason: '$chain');
        expect(_apart(whole, cut), 0, reason: '$chain');
        final (without, _) = await through(node, shownEverywhere);
        expect(whole, isNot(without), reason: 'it is read');
      }
    }
  });

  // 🗣️I-132-Q21 a: read where it lies on the canvas, wherever its reader's
  // pose takes that.
  test('a posed row is told by what lies under where it shows', () async {
    const map = LayerId('map');
    // No half wave of the blots, which would lay each on a gap.
    const moved = GuideTransform(1, 0, 0, 1, 15, -10);
    final matte = fx(
      EffectKind.setMatte,
      const {},
      layers: {'takenMatte': map},
    );
    Future<Uint8List> laid(CompositeNode<EngineRow> node) async =>
        (await through(node, paper)).$1;
    final matted = await laid(
      CompositeReadsRows<EngineRow>(
        node: row([matte], at: moved),
        rows: {
          map: [row(const [], of: aDab)],
        },
      ),
    );
    final whole = await laid(row(const [], at: moved));
    final tells = await laid(row(const [], of: aDab));
    var shown = 0;

    for (var at = 3; at < matted.length; at += 4) {
      final want = whole[at] * tells[at] / 255;
      expect(matted[at], closeTo(want, 1), reason: 'byte $at');
      if (want > 9) {
        shown += 1;
      }
    }
    expect(shown, greaterThan(1000), reason: '⛔premise');
  });

  test('a row that draws nothing tells as one that is clear: a matte of it '
      'cuts all there is', () async {
    const map = LayerId('map');
    final matte = fx(
      EffectKind.setMatte,
      const {},
      layers: {'takenMatte': map},
    );
    final (laid, _) = await through(
      CompositeReadsRows<EngineRow>(
        node: row([matte]),
        rows: {map: const []},
      ),
      paper,
    );
    expect(laid.every((byte) => byte == 0), isTrue);
    final (bare, _) = await through(row([matte]), paper);
    final (plain, _) = await through(row(const []), paper);
    expect(bare, plain, reason: 'a row that is none of the cut\'s tells none');
  });

  test('what is clear is shown where none of the ink of its chain lies', () {
    const from = 180;
    for (final effects in [
      [clearShown],
      [
        fx(EffectKind.blur, const {'blurriness': 6}),
        clearShown,
      ],
    ]) {
      final node = row(effects, of: aDab);
      final (whole, _) = laid(node, shownEverywhere);
      final (cut, _) = laid(node, Rect.fromLTRB(from.toDouble(), 0, 200, 150));
      for (var y = 0; y < canvas.height; y += 1) {
        final row = (y * canvas.width + from) * 4;
        final end = (y + 1) * canvas.width * 4;
        expect(whole[row + 3], isNot(0), reason: '⛔premise: shown');
        expect(cut.sublist(row, end), whole.sublist(row, end));
      }
    }
  });

  test('what a chain is held as says what of it was made', () {
    final held = GpuHeldChains(appGpuEngine);
    addTearDown(held.free);
    final names = <Object>[];
    int idOf(Object shown) {
      final at = names.indexOf(shown);
      if (at >= 0) {
        return at;
      }
      names.add(shown);
      return names.length - 1;
    }

    final holding = (
      shownBy: (CompositeNode<EngineRow> node) => 'the cel' as Object?,
      under: (Object shown) => (held: held, id: idOf(shown)),
      keeps: (Object shown) => false,
    );
    for (final at in places) {
      run(row([blur], at: at, of: aDab), shownEverywhere, holding: holding);
    }
    expect(names, ['the cel']);
    for (final at in places.skip(1)) {
      run(row([blur], at: at, of: aDab), paper, holding: holding);
    }
    expect(names, ['the cel']);
    // Cut to what shows, it is no picture of what shows elsewhere — of the
    // very same tiles, made in part.
    for (final node in [
      row([wave]),
      row([blur]),
      row([mask(90)]),
    ]) {
      for (final shows in [
        const Rect.fromLTRB(0, 0, 30, 30),
        const Rect.fromLTRB(0, 0, 80, 80),
        paper,
      ]) {
        final (alone, _) = run(node, shows);
        final (kept, _) = run(node, shows, holding: holding);
        expect(_apart(alone, kept), 0, reason: '$shows');
      }
    }
    // One wave, cut to where its row lies each time: each its own picture.
    for (final at in [
      ...places,
      const GuideTransform(1, 0, 0, 1, 700, 0),
      const GuideTransform(1, 0, 0, 1, -900, 500),
    ]) {
      final node = row([wave], at: at);
      final (alone, _) = run(node, paper);
      final (kept, _) = run(node, paper, holding: holding);
      expect(_apart(alone, kept), 0, reason: '$at');
    }
    // A pixel on, it is the same one.
    final many = names.length;
    expect(many, greaterThan(3));
    run(
      row([wave], at: const GuideTransform(1, 0, 0, 1, 4, 1)),
      paper,
      holding: holding,
    );
    expect(names, hasLength(many));
  });
}

/// The tiles a chain runs over: from the first's column and row on.
typedef _Tiles = ({int x, int y, int columns, int rows});

/// How many bytes of [one] are not [other]'s.
int _apart(Uint8List one, Uint8List other) {
  var count = 0;
  for (var at = 0; at < one.length; at += 1) {
    count += one[at] == other[at] ? 0 : 1;
  }
  return count;
}

/// The pixels of [canvas] in four tiles of [side], two by two.
Uint8List _onThePaper(Uint8List tiles, int side, CanvasSize canvas) {
  final out = Uint8List(canvas.width * canvas.height * 4);
  for (var y = 0; y < canvas.height; y += 1) {
    for (var x = 0; x < canvas.width; x += 1) {
      final tile = y ~/ side * 2 + x ~/ side;
      final from = ((tile * side + y % side) * side + x % side) * 4;
      final to = (y * canvas.width + x) * 4;
      out.setRange(to, to + 4, tiles, from);
    }
  }
  return out;
}

/// A tile whose first pixel is the canvas' ([left], [top]).
BitmapTile _blots(int side, int left, int top) {
  final pixels = Uint8List(side * side * 4);
  for (var y = 0; y < side; y += 1) {
    for (var x = 0; x < side; x += 1) {
      final (across, down) = (left + x, top + y);
      final way = math.sin(across / 11) + math.cos(down / 7);
      final alpha = (way * 200).clamp(0, 255).round();
      final at = (y * side + x) * 4;
      pixels[at] = (across * 3 & 255) * alpha ~/ 255;
      pixels[at + 1] = (down * 5 & 255) * alpha ~/ 255;
      pixels[at + 2] = ((across + down) & 255) * alpha ~/ 255;
      pixels[at + 3] = alpha;
    }
  }
  return BitmapTile(size: side, pixels: pixels);
}

/// A plan that keeps what it is told of its chains.
class _Counted extends GpuPlan {
  _Counted(super.engine);

  final chains = <_Tiles>[];

  @override
  int chain(int x0, int y0, int columns, int rows) {
    chains.add((x: x0, y: y0, columns: columns, rows: rows));
    return super.chain(x0, y0, columns, rows);
  }
}
