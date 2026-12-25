import 'dart:math' as math;
import 'dart:typed_data';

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
import 'package:anicel/src/native/engine_mask_plates.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import 'package:anicel/src/native/plan_plugins.dart';
import 'package:anicel/src/services/guide_geometry.dart';
import 'package:anicel/src/services/mask_cut.dart';
import 'package:anicel/src/ui/canvas/fx_plugin_stages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/an_effect_sampled.dart';
import '../helpers/shown_everywhere.dart';

/// A MASK CUTS THE PICTURE BEFORE ITS CHAIN RUNS (fx-masks-and-mattes,
/// 🗣️유저 2026-12-18 「늘 맨 앞(AE 와 같게)」): what each of them leaves of a
/// pixel is the engine's to lay (composite_tree_plan.dart) and the
/// eyedropper's to say (`maskedShareAt`), and the two agree.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const canvas = CanvasSize(width: 2 * side, height: 2 * side);
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() => composite.free());

  /// A cel all [word] — red lowest, alpha highest —, its paper's four tiles
  /// and those round them.
  BitmapSurface flat(int word) => BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      for (var y = -1; y <= 2; y++)
        for (var x = -1; x <= 2; x++)
          TileCoord(x: x, y: y): BitmapTile.ofOneColour(size: side, word: word),
    },
  );

  const red = 0xFF2030E0;
  const blue = 0xFFE06020;

  CompositeLeaf<EngineRow> row(
    int word, {
    List<ResolvedLayerEffect> effects = const [],
    GuideTransform? placement,
  }) {
    final surface = flat(word);
    return CompositeLeaf(
      EngineTiles(
        lineage: surface,
        surface: surface,
        effects: effects,
        placement: placement,
      ),
    );
  }

  /// The straight pixels of [nodes] over the canvas, four tiles in order.
  Uint8List laid(List<CompositeNode<EngineRow>> nodes, {PlanPlugins? apart}) =>
      EngineTileLedger.instance.held((hold) {
        final plan = GpuPlan(appGpuEngine);
        addTearDown(plan.free);
        planCompositeTree(
          plan,
          nodes,
          hold: hold,
          paper: canvas.canvasRect,
          shows: shownEverywhere,
          letters: letters,
          plugins: apart,
        );
        final out = composite.run(
          EngineTileLedger.instance.pool,
          plan,
          const [(0, 0), (1, 0), (0, 1), (1, 1)],
          (0, 0, canvas.width, canvas.height),
        );
        addTearDown(out.free);
        return out.read();
      });

  int at(int x, int y) =>
      ((y ~/ side * 2 + x ~/ side) * side * side + y % side * side + x % side) *
      4;

  ResolvedLayerEffect mask(
    MaskShape shape, {
    double x = 120,
    double y = 130,
    double width = 100.5,
    double height = 61.25,
    double rotation = 0,
    MaskPath? path,
    Map<String, double> cuts = const {},
  }) => fx(
    EffectKind.mask,
    {
      maskWidthId: width,
      maskHeightId: height,
      maskRotationId: rotation,
      ...cuts,
    },
    points: {maskCenterId: CanvasPoint(x: x, y: y)},
    drawn: (shape: shape, path: path ?? MaskPath.none, laid: null),
  );

  /// How far the most the alpha [pictured] of a pixel lies from what
  /// [masks] leave there, of 255 — over every pixel.
  int offBy(
    List<ResolvedLayerEffect> masks,
    Uint8List pictured, {
    GuideTransform back = const GuideTransform.identity(),
  }) {
    final cuts = masksOf(masks, paper: canvas.canvasRect);
    var worst = 0;
    for (var y = 0; y < canvas.height; y++) {
      for (var x = 0; x < canvas.width; x++) {
        final left = maskedShareAt(
          cuts,
          back.apply(CanvasPoint(x: x + 0.5, y: y + 0.5)),
        );
        worst = math.max(
          worst,
          (pictured[at(x, y) + 3] - (left * 255).round()).abs(),
        );
      }
    }
    return worst;
  }

  final star = MaskPath([
    for (final (x, y) in const [
      (0.0, -0.5),
      (0.3, 0.5),
      (-0.5, -0.1),
      (0.5, -0.1),
      (-0.3, 0.5),
    ])
      CanvasPoint(x: x, y: y),
  ]);

  final hard = <String, List<ResolvedLayerEffect>>{
    'a rectangle': [mask(MaskShape.rect)],
    'a rectangle turned': [mask(MaskShape.rect, rotation: 30)],
    'an ellipse': [mask(MaskShape.ellipse, width: 150, height: 90)],
    'a path that crosses itself': [
      mask(MaskShape.polygon, width: 180, height: 160, path: star),
    ],
    'one inverted': [
      mask(MaskShape.ellipse, cuts: {maskInvertedId: 1}),
    ],
    'one at part opacity': [
      mask(MaskShape.rect, cuts: {maskOpacityId: 40}),
    ],
    'one inverted at part opacity': [
      mask(MaskShape.rect, cuts: {maskInvertedId: 1, maskOpacityId: 40}),
    ],
    'one moved out': [
      mask(MaskShape.rect, cuts: {maskExpansionId: 12.5}),
    ],
    'one moved in': [
      mask(MaskShape.ellipse, cuts: {maskExpansionId: -9}),
    ],
    'one taken out of the whole': [
      mask(MaskShape.rect, cuts: {maskModeId: 1}),
    ],
    'one the whole is cut to': [
      mask(MaskShape.rect, cuts: {maskModeId: 2, maskOpacityId: 70}),
    ],
    'two added': [
      mask(MaskShape.rect, cuts: {maskOpacityId: 50}),
      mask(MaskShape.ellipse, x: 160, cuts: {maskOpacityId: 60}),
    ],
    'one taken out of another': [
      mask(MaskShape.rect),
      mask(MaskShape.ellipse, x: 150, cuts: {maskModeId: 1, maskOpacityId: 80}),
    ],
    'where two meet': [
      mask(MaskShape.rect),
      mask(MaskShape.ellipse, x: 150, cuts: {maskModeId: 2}),
    ],
    'where one and the rest of another meet': [
      mask(MaskShape.rect),
      mask(
        MaskShape.ellipse,
        x: 150,
        cuts: {maskModeId: 2, maskInvertedId: 1},
      ),
    ],
    'one past the tiles it lies in': [
      mask(MaskShape.rect, width: 500, height: 130),
    ],
    'one of no size': [mask(MaskShape.rect, width: 0)],
    'one of no size, inverted': [
      mask(MaskShape.rect, width: 0, cuts: {maskInvertedId: 1}),
    ],
  };
  for (final MapEntry(key: name, value: masks) in hard.entries) {
    test('a row and a folder show through $name', () {
      for (final node in [
        row(red, effects: masks),
        CompositeGroup<EngineRow>(
          children: [row(red)],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: masks,
        ),
      ]) {
        expect(offBy(masks, laid([node])), lessThanOrEqualTo(2));
      }
    });
  }

  test('a mask past the widest pasteboard fades past it, not at its edge', () {
    final board = const PasteboardWall(canvas, PasteboardReach.whole).rect;
    expect(board.left % side, 0, reason: '⛔premise: its edge is a tile\'s');
    final column = board.left ~/ side;
    final atTheEdge = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: column, y: 0): BitmapTile.ofOneColour(
          size: side,
          word: red,
        ),
      },
    );
    final picture = laid([
      CompositeLeaf(
        EngineTiles(
          lineage: atTheEdge,
          surface: atTheEdge,
          effects: [
            mask(
              MaskShape.rect,
              width: 9000,
              height: 9000,
              cuts: {maskFeatherId: 60},
            ),
          ],
          // Its column brought onto the canvas.
          placement: GuideTransform(1, 0, 0, 1, -board.left, 0),
        ),
      ),
    ]);
    for (var x = 0; x < side; x++) {
      expect(picture[at(x, 60) + 3], 255, reason: '$x');
    }
  });

  test('a mask fades into a tile its shape does not reach', () {
    // Its left side at 133.5, five and a half pixels right of a tile's: the
    // fade goes on to 97.9.
    final faded = [
      mask(
        MaskShape.rect,
        x: 183.5,
        y: 128,
        width: 100,
        height: 600,
        cuts: {maskFeatherId: 30},
      ),
    ];
    final picture = laid([row(red, effects: faded)]);
    for (var x = 110; x < 160; x++) {
      final left = maskedShareAt(
        masksOf(faded, paper: canvas.canvasRect),
        CanvasPoint(x: x + 0.5, y: 100.5),
      );
      expect(picture[at(x, 100) + 3], closeTo(left * 255, 3), reason: '$x');
    }
    expect(picture[at(126, 100) + 3], greaterThan(10), reason: '⛔premise');
  });

  group('🎯a mask\'s edge fades as After Effects\' does', () {
    /// The alpha across the left side, at 53, of a mask faded by [feather] —
    /// as the eyedropper reads a straight side, within [read] levels: it
    /// reads the Gaussian's integral, which weights taken at whole pixels
    /// are the further from the less they reach.
    int Function(int x) fadedBy(double feather, {double read = 3}) {
      final faded = [
        mask(
          MaskShape.rect,
          x: 128,
          y: 128,
          width: 150,
          height: 600,
          cuts: {maskFeatherId: feather},
        ),
      ];
      final picture = laid([row(red, effects: faded)]);
      int alphaAt(int x) => picture[at(x, 100) + 3];
      for (var x = 0; x < 106; x++) {
        final left = maskedShareAt(
          masksOf(faded, paper: canvas.canvasRect),
          CanvasPoint(x: x + 0.5, y: 100.5),
        );
        expect(alphaAt(x), closeTo(left * 255, read), reason: '$x');
      }
      return alphaAt;
    }

    // 📏What After Effects 2027 drew, pixel by pixel from out of the side
    // into it (fx-masks-and-mattes, 관제 2026-12-20) — and how far off it
    // one Gaussian may be.
    for (final (feather, drew, off) in const [
      (1.0, [0, 0, 0, 64.3, 191.7, 255, 255, 255], 6),
      (2.0, [0, 0, 23.7, 86.1, 169.9, 232.3, 255, 255], 4.5),
      (
        5.0,
        [
          0, 0, 1.5, 6.8, 18.4, 38.8, 69.6, 107.7, //
          148.3, 186.4, 217.2, 237.6, 249.2, 254.5, 255, 255,
        ],
        4.5,
      ),
    ]) {
      test('by a feather of $feather', () {
        final alphaAt = fadedBy(feather, read: feather == 1 ? 6 : 3);
        final from = 53 - drew.length ~/ 2;
        for (final (index, level) in drew.indexed) {
          expect(
            alphaAt(from + index),
            closeTo(level, off),
            reason: '$index of $drew',
          );
        }
      });
    }

    // 📏And the width of the three boxes, one after another, that make of
    // the side what it drew, within a level.
    for (final (feather, box) in const [(20.0, 15.6), (40.0, 30.4)]) {
      test('by a feather of $feather', () {
        /// How much of the side at 0 shows at [x] under three boxes 1 wide.
        double underThreeBoxes(double x) {
          double cubed(double at) => at <= 0 ? 0 : at * at * at;
          final from = x + 1.5;
          return (cubed(from) -
                  3 * cubed(from - 1) +
                  3 * cubed(from - 2) -
                  cubed(from - 3)) /
              6;
        }

        final alphaAt = fadedBy(feather);
        for (var x = 0; x < 106; x++) {
          expect(
            alphaAt(x),
            closeTo(underThreeBoxes((x + 0.5 - 53) / box) * 255, 4),
            reason: '$x',
          );
        }
        expect(alphaAt(53 - (box * 1.5).ceil() - 2), 0, reason: 'past it');
      });
    }
  });

  test('a chain runs over what the masks leave', () {
    // A blur past the masks blurs the edge they cut; the colour after it is
    // taken of every pixel left.
    final cut = mask(MaskShape.rect, width: 100, height: 100);
    final blur = fx(EffectKind.blur, {'blurriness': 12});
    final hue = fx(EffectKind.hueSaturation, {'hue': 120});
    final blurred = laid([
      row(red, effects: [cut, blur, hue]),
    ]);
    final edge = blurred[at(70, 130) + 3];
    expect(edge, inExclusiveRange(90, 165), reason: 'the cut edge is blurred');
    expect(blurred[at(62, 130) + 3], inExclusiveRange(0, 20));
    expect(blurred[at(57, 130) + 3], 0, reason: 'past the blur\'s reach');
    expect(blurred[at(120, 130) + 3], 255);
    final coloured = laid([
      row(red, effects: [hue]),
    ]);
    expect(
      blurred.sublist(at(120, 130), at(120, 130) + 4),
      coloured.sublist(at(120, 130), at(120, 130) + 4),
    );
  });

  test('a row\'s masks lie under its pose', () {
    const quarter = GuideTransform(0, 1, -1, 0, 256, 0);
    final masks = [mask(MaskShape.rect, x: 90, y: 60)];
    expect(
      offBy(
        masks,
        laid([row(red, effects: masks, placement: quarter)]),
        back: const GuideTransform(0, -1, 1, 0, 0, 256),
      ),
      lessThanOrEqualTo(2),
    );
  });

  test('a folder shows through its masks, laid where the folder is', () {
    const moved = GuideTransform(1.5, 0, 0, 1.5, -40, -20);
    final masks = withMasksLaid([
      mask(MaskShape.ellipse),
      mask(MaskShape.rect, x: 60, cuts: {maskModeId: 1}),
    ], moved);
    final picture = laid([
      CompositeGroup(
        children: [row(red), row(blue, effects: [mask(MaskShape.rect)])],
        opacity: 1,
        blendMode: LayerBlendMode.normal,
        effects: masks,
      ),
    ]);
    expect(offBy(masks, picture), lessThanOrEqualTo(2));
    // Laid where the folder is: half as large again, about its own place.
    final corner = maskRing(masksOf(masks, paper: canvas.canvasRect).last.outline)
        .first;
    expect(corner.x, closeTo((60 - 100.5 / 2) * 1.5 - 40, 1e-9));
    expect(corner.y, closeTo((130 - 61.25 / 2) * 1.5 - 20, 1e-9));
  });

  test('a folder a posed row reads as its blur map is cut where its masks '
      'lie on the canvas', () async {
    const map = LayerId('map');
    const quarter = GuideTransform(0, 1, -1, 0, 256, 0);
    final lens = fx(
      EffectKind.cameraLensBlur,
      {'blurRadius': 12, 'blurFocalDistance': 0},
      layers: {'blurMapLayer': map},
    );
    final striped = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        for (var y = 0; y < 2; y++)
          for (var x = 0; x < 2; x++)
            TileCoord(x: x, y: y): BitmapTile(
              size: side,
              pixels: Uint8List.fromList([
                for (var at = 0; at < side * side; at++)
                  ...at ~/ 8 % 2 == 0 ? const [0, 0, 0, 255] : const [240, 240, 240, 255],
              ]),
            ),
      },
    );
    // A lens runs apart, its map's rows with it: laid again once it has.
    Future<Uint8List> through(CompositeNode<EngineRow> shown) =>
        FxPluginStages.recordedThrough(
          () => laid([
            CompositeReadsRows(
              node: CompositeLeaf(
                EngineTiles(
                  lineage: striped,
                  surface: striped,
                  effects: [lens],
                  placement: quarter,
                ),
              ),
              rows: {
                map: [shown],
              },
            ),
          ], apart: (
            steps: FxPluginStages.recording!,
            composite: composite,
            ofThePensFrame: false,
          )),
          discard: (_) {},
        );
    CompositeGroup<EngineRow> folder(List<ResolvedLayerEffect> effects) =>
        CompositeGroup(
          children: [row(0xFFFFFFFF)],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: effects,
        );
    // Off the middle both ways: where it lies on the canvas and where the
    // row's own turned space would have it are two places.
    final masks = [mask(MaskShape.rect, x: 60, y: 190)];
    final cut = await through(folder(masks));
    expect(
      cut,
      isNot(await through(folder(const []))),
      reason: '⛔premise: the map is read, and its masks cut it',
    );
    expect(cut, await through(row(0xFFFFFFFF, effects: masks)));
  });

  group('an adjustment layer grades inside its masks', () {
    final hue = fx(EffectKind.hueSaturation, {'hue': 120, 'saturation': 20});
    final blur = fx(EffectKind.blur, {'blurriness': 6});
    final masks = [mask(MaskShape.ellipse, cuts: {maskOpacityId: 80})];

    List<CompositeNode<EngineRow>> graded(
      List<ResolvedLayerEffect> effects, {
      double mix = 1,
    }) => [
      CompositeAdjustment(
        children: [row(red), row(blue, effects: [mask(MaskShape.rect, x: 60)])],
        effects: effects,
        mix: mix,
      ),
    ];

    for (final (name, chain) in [
      ('a colour', [hue]),
      ('a blur', [blur]),
      ('a blur and a colour', [blur, hue]),
    ]) {
      for (final mix in [1.0, 0.5]) {
        test('$name at $mix', () {
          final scope = laid(graded([hue], mix: 0.00001));
          final whole = laid(graded(chain));
          final picture = laid(graded([...masks, ...chain], mix: mix));
          final cuts = masksOf(masks, paper: canvas.canvasRect);
          var worst = 0.0;
          var inside = 0;
          for (var y = 0; y < canvas.height; y++) {
            for (var x = 0; x < canvas.width; x++) {
              final share =
                  mix * maskedShareAt(cuts, CanvasPoint(x: x + .5, y: y + .5));
              for (var channel = 0; channel < 3; channel++) {
                final from = scope[at(x, y) + channel];
                final to = whole[at(x, y) + channel];
                inside += from != to && share > 0 ? 1 : 0;
                worst = math.max(
                  worst,
                  (picture[at(x, y) + channel] - (from + (to - from) * share))
                      .abs(),
                );
              }
            }
          }
          expect(worst, lessThanOrEqualTo(2.5));
          expect(inside, greaterThan(1000), reason: 'the premise: it grades');
        });
      }
    }

    test('a grade of nothing leaves the scope', () {
      final none = fx(EffectKind.brightnessContrast, {});
      expect(
        laid(graded([...masks, none])),
        laid(graded([hue], mix: 0.00001)),
      );
    });
  });

  test('a mask that stands still is made once', () {
    final cut = [mask(MaskShape.ellipse, width: 111, height: 77)];
    laid([row(red, effects: cut)]);
    final made = EngineMaskPlates.debugMade;
    laid([row(blue, effects: cut)]);
    // How it cuts is no part of its picture.
    laid([
      row(red, effects: [
        mask(
          MaskShape.ellipse,
          width: 111,
          height: 77,
          cuts: {maskModeId: 1, maskOpacityId: 30, maskInvertedId: 1},
        ),
      ]),
    ]);
    expect(EngineMaskPlates.debugMade, made);
    laid([
      row(red, effects: [mask(MaskShape.ellipse, width: 112, height: 77)]),
    ]);
    expect(EngineMaskPlates.debugMade, made + 1);
  });
}
