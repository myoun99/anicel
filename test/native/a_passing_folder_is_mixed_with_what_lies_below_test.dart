import 'dart:math' as math;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/composite_tree_plan.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/shown_everywhere.dart';

/// A FOLDER THAT PASSES ITS ROWS THROUGH AT LESS THAN ITS WHOLE STRENGTH is
/// what its rows make of what lies below them, mixed at that strength with
/// what lay there (card
/// a-passing-folder-under-full-strength-loses-the-blends-inside) — a folder
/// of rows and one in a cel alike, whatever they hold and lie over.
///
/// ↩️It was one picture first, laid in normal: a blend inside met nothing,
/// and at 99 of 100 the colour jumped.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const paper = CanvasSize(width: side, height: side);
  const passThrough = LayerBlendMode.passThrough;
  const multiply = LayerBlendMode.multiply;
  const normal = LayerBlendMode.normal;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() => composite.free());

  /// A picture all of one [colour], straight 0xAARRGGBB.
  BitmapSurface flat(int colour) => BitmapSurface(
    canvasSize: paper,
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile.ofOneColour(
        size: side,
        // As a pixel lies: red lowest, alpha highest.
        word:
            (colour & 0xFF00FF00) |
            (colour >> 16 & 0xFF) |
            (colour & 0xFF) << 16,
      ),
    },
  );

  /// What each row's cel is painted with, by the row and the cel's layer.
  final painted = <(String, int), BitmapSurface>{};
  setUp(painted.clear);

  Layer rowOf(
    String id,
    Map<int, int> colours, {
    CelLayers? layers,
    LayerBlendMode blend = normal,
    double opacity = 1,
    String? folder,
  }) {
    colours.forEach((number, colour) {
      painted[(id, number)] = flat(colour);
    });
    return Layer(
      id: LayerId(id),
      name: id,
      frames: [Frame(id: FrameId('$id-f'), duration: 1, layers: layers)],
      timeline: {0: TimelineExposure.drawing(FrameId('$id-f'), length: 1)},
      blendMode: blend,
      opacity: opacity,
      folderId: folder == null ? null : LayerId(folder),
    );
  }

  Layer row(
    String id,
    int colour, {
    LayerBlendMode blend = normal,
    double opacity = 1,
    String? folder,
  }) => rowOf(
    id,
    {1: colour},
    blend: blend,
    opacity: opacity,
    folder: folder,
  );

  Layer folderRow(
    String id, {
    double opacity = 1,
    String? parent,
    bool shown = true,
  }) =>
      createFolderLayer(
        id: LayerId(id),
        name: id,
        parentId: parent == null ? null : LayerId(parent),
      ).copyWith(blendMode: passThrough, opacity: opacity, isVisible: shown);

  final hue = LayerEffect(
    id: const EffectId('hue'),
    kind: EffectKind.hueSaturation,
    parameters: {'hue': EffectParameter(value: 120)},
  );
  // The pixel read lies on the paper's corner, where a blur thins it out.
  final blur = LayerEffect(
    id: const EffectId('blur'),
    kind: EffectKind.blur,
    parameters: {'blurriness': EffectParameter(value: 9)},
  );

  /// A row that lays [effect] on all below it.
  Layer turned(String id, {String? folder, LayerEffect? effect}) =>
      createAdjustmentLayer(id: LayerId(id), name: id).copyWith(
        folderId: folder == null ? null : LayerId(folder),
        effects: [effect ?? hue],
      );

  /// The one pixel [rows] show on the engine over [ground] — on nothing
  /// where it is null —, straight.
  List<int> shown(List<Layer> rows, {int? ground}) {
    final laid = mapCompositeLeaves<CutFrameCompositeRow, EngineRow>(
      resolveCutFrameCompositeTree(
        cut: Cut(
          id: const CutId('cut'),
          name: 'Cut',
          layers: rows,
          duration: 1,
          canvasSize: paper,
        ),
        frameIndex: 0,
      ),
      (row) {
        final entry = row as CutFrameCompositeEntry;
        final surface = painted[(entry.layer.id.value, entry.celLayer)]!;
        return EngineTiles(
          lineage: surface,
          surface: surface,
          opacity: entry.opacity,
          blendMode: entry.blendMode,
          effects: entry.effects,
        );
      },
    );
    final tree = ground == null
        ? laid
        : onUnderlay<EngineRow>(
            laid,
            EngineSolid(
              argb: ground,
              rect: DirtyRegion(
                left: 0,
                top: 0,
                rightExclusive: side,
                bottomExclusive: side,
              ),
            ),
          );
    return EngineTileLedger.instance.held((hold) {
      final plan = GpuPlan(appGpuEngine);
      addTearDown(plan.free);
      planCompositeTree(
        plan,
        tree,
        hold: hold,
        paper: paper.canvasRect,
        shows: shownEverywhere,
        letters: letters,
      );
      final out = composite.run(
        EngineTileLedger.instance.pool,
        plan,
        const [(0, 0)],
        (0, 0, side, side),
      );
      addTearDown(out.free);
      final pixels = out.read();
      return pixels.sublist(0, 4);
    });
  }

  /// [pixel] with its colour by its alpha, 0…255.
  List<double> premultiplied(List<int> pixel) => [
    for (final channel in pixel.take(3)) channel * pixel[3] / 255,
    pixel[3].toDouble(),
  ];

  /// That [mixed] is [without] and [whole] mixed at [strength], to the
  /// roundings on the way.
  void expectMixed(
    List<int> mixed, {
    required List<int> without,
    required List<int> whole,
    required double strength,
    required String reason,
  }) {
    final (from, to, is_) = (
      premultiplied(without),
      premultiplied(whole),
      premultiplied(mixed),
    );
    var apart = 0.0;
    for (var c = 0; c < 4; c++) {
      final law = from[c] * (1 - strength) + to[c] * strength;
      apart = math.max(apart, (is_[c] - law).abs());
    }
    expect(
      apart,
      lessThanOrEqualTo(1.6),
      reason: '$reason: $mixed of $without and $whole',
    );
  }

  const grey = 0xFFB4B4B4;
  const blue = 0xFF3C3CFF;

  // 🔬Clip Studio's own picture of these: 42, 62 and 111.
  const byStrength = [
    (1.0, [42, 42, 180, 255]),
    (0.85, [63, 63, 180, 255]),
    (0.5, [111, 111, 180, 255]),
  ];

  CelLaying laying(double opacity, LayerBlendMode blend) => (
    opacity: opacity,
    blendMode: blend,
    isVisible: true,
    clipsToBelow: false,
    layerColor: null,
  );

  group('🎯a blue in multiply over a grey, in what passes it through at 100, '
      '85 and 50 of 100, is the blue multiplied, mixed with the grey', () {
    test('a folder of rows', () {
      for (final (strength, pixel) in byStrength) {
        expect(
          shown([
            row('grey', grey),
            row('blue', blue, blend: multiply, folder: 'f'),
            folderRow('f', opacity: strength),
          ]),
          pixel,
          reason: '$strength',
        );
      }
    });

    test('a folder in a cel', () {
      for (final (strength, pixel) in byStrength) {
        expect(
          shown([
            rowOf(
              'cel',
              {1: grey, 2: blue},
              layers: CelLayers(
                nodes: [
                  CelLayer.first,
                  CelFolder(
                    nodes: [CelLayer(number: 2, laying: laying(1, multiply))],
                    laying: laying(strength, passThrough),
                  ),
                ],
              ),
            ),
          ]),
          pixel,
          reason: '$strength',
        );
      }
    });

    test('a cel of two layers, by its own strength and by its row\'s', () {
      // The lower of the two paints nothing: a cel of one has no folder.
      List<int> cel({double itself = 1, double itsRow = 1}) => shown([
        row('grey', grey),
        rowOf(
          'cel',
          {1: 0, 2: blue},
          layers: CelLayers(
            nodes: [
              CelLayer.first,
              CelLayer(number: 2, laying: laying(1, multiply)),
            ],
            laying: laying(itself, normal),
          ),
          opacity: itsRow,
        ),
      ]);
      for (final (strength, pixel) in byStrength) {
        expect(cel(itself: strength), pixel, reason: 'the cel at $strength');
        expect(cel(itsRow: strength), pixel, reason: 'the row at $strength');
      }
    });

    test('on the canvas\'s paper, where nothing lies below it but that', () {
      for (final (strength, pixel) in byStrength) {
        expect(
          shown([
            row('blue', blue, blend: multiply, folder: 'f'),
            folderRow('f', opacity: strength),
          ], ground: grey),
          pixel,
          reason: '$strength',
        );
      }
    });
  });

  test('🎯whatever it holds and lies over, it is what shows without it and '
      'with it whole, mixed at its strength', () {
    final below = [row('a', 0xFFC06040), row('b', 0x8030A0E0)];
    final held = <String, List<Layer>>{
      'a multiply': [row('m', 0xC0E0D020, blend: multiply, folder: 'f')],
      'a row over a screen': [
        row('m', 0xA0405060, blend: LayerBlendMode.screen, folder: 'f'),
        row('n', 0x70F01080, folder: 'f'),
      ],
      'an adjustment, which reaches past it': [
        row('m', 0x90E0D020, folder: 'f'),
        turned('fx', folder: 'f'),
        row('n', 0x70F01080, blend: multiply, folder: 'f'),
      ],
      'an adjustment on what lies below it alone': [turned('fx', folder: 'f')],
      'one that blurs, and a row that does': [
        row('m', 0x90E0D020, folder: 'f'),
        turned('fx', folder: 'f', effect: blur),
        row(
          'n',
          0x70F01080,
          blend: multiply,
          folder: 'f',
        ).copyWith(effects: [blur]),
      ],
      'two of them': [
        turned('fx', folder: 'f'),
        row('n', 0x70F01080, blend: multiply, folder: 'f'),
        turned('fx2', folder: 'f'),
      ],
      'an adjustment in a folder of its own at its whole strength': [
        row('m', 0x90E0D020, folder: 'f'),
        row('n', 0x70F01080, blend: multiply, folder: 'g'),
        turned('fx', folder: 'g'),
        folderRow('g', parent: 'f'),
      ],
      'one in a folder that is mixed too': [
        row('m', 0x90E0D020, folder: 'f'),
        row('n', 0x70F01080, blend: multiply, folder: 'g'),
        turned('fx', folder: 'g'),
        folderRow('g', parent: 'f', opacity: 0.6),
        row('o', 0x50208040, blend: multiply, folder: 'f'),
      ],
    };
    held.forEach((what, rows) {
      for (final (under, ground) in [
        (below, null),
        (below, 0xFFF0E8D8),
        (<Layer>[], null),
        (<Layer>[], 0xFFF0E8D8),
      ]) {
        List<int> at(double strength, {bool eye = true}) => shown([
          ...under,
          ...rows,
          folderRow('f', opacity: strength, shown: eye),
          row('over', 0x40106030, blend: multiply),
        ], ground: ground);
        // What lies over the folder is laid over the mix: left out of both
        // sides, by the law, it is a mix of the two again.
        final (without, whole) = (at(1, eye: false), at(1));
        for (final strength in [0.99, 0.7, 0.25]) {
          expectMixed(
            at(strength),
            without: without,
            whole: whole,
            strength: strength,
            reason:
                '$what at $strength over ${under.length} rows on '
                '${ground?.toRadixString(16)}',
          );
        }
      }
    });
  });

  test('and so for the inner of two', () {
    List<int> at(double strength, {bool eye = true}) => shown([
      row('a', 0xFFC06040),
      row('m', 0x90E0D020, folder: 'f'),
      row('n', 0x70F01080, blend: multiply, folder: 'g'),
      turned('fx', folder: 'g'),
      folderRow('g', parent: 'f', opacity: strength, shown: eye),
      row('o', 0xB0C08040, blend: multiply, folder: 'f'),
      folderRow('f', opacity: 0.5),
    ]);
    expectMixed(
      at(0.6),
      without: at(1, eye: false),
      whole: at(1),
      strength: 0.6,
      reason: 'the inner folder',
    );
  });
}
