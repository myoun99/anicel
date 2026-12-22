import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/canvas_color_sampler.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';

/// 🗣️a-row-shows-in-one-colour: the colour a row shows in is how the row is
/// LAID — after its whole chain, on every route that lays it — while what
/// is drawn stays as it was drawn.
void main() {
  const paper = CanvasSize(width: 8, height: 8);
  const red = LayerColor(main: 0xFFFF0000);
  const blue = LayerColor(main: 0xFF0000FF, sub: 0xFFFFFF00);

  LayerEffect blur(String id) => LayerEffect(
    id: EffectId(id),
    kind: EffectKind.blur,
    parameters: {'blurriness': EffectParameter(value: 3)},
  );

  Layer row(
    String id, {
    LayerColor? color,
    List<LayerEffect> effects = const [],
    LayerKind kind = LayerKind.animation,
    String? folder,
    String? rides,
  }) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: [Frame(id: FrameId('$id-1'), duration: 4)],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-1'), length: 4)},
    effects: effects,
    layerColor: color,
    folderId: folder == null ? null : LayerId(folder),
    attachedToLayerId: rides == null ? null : LayerId(rides),
    attachedMode: rides == null ? AttachedMode.synced : AttachedMode.free,
  );

  Cut cutOf(List<Layer> layers) => Cut(
    id: const CutId('cut'),
    name: 'Cut',
    layers: layers,
    duration: 24,
    canvasSize: paper,
  );

  List<CompositeNode<CutFrameCompositeRow>> treeOf(List<Layer> layers) =>
      resolveCutFrameCompositeTree(cut: cutOf(layers), frameIndex: 0);

  List<ResolvedLayerEffect> effectsOf(
    CompositeNode<CutFrameCompositeRow> node,
  ) => switch (node) {
    CompositeLeaf(payload: final CutFrameCompositeEntry entry) => entry.effects,
    CompositeGroup(:final effects) => effects,
    _ => fail('no row and no group: $node'),
  };

  final step = layerColorStep(red);

  test('🎯a row on is laid in its colour, after its whole chain; off, and '
      'with none, as drawn', () {
    expect(
      effectsOf(treeOf([row('a', color: red, effects: [blur('b')])]).single),
      [
        isA<ResolvedLayerEffect>().having(
          (effect) => effect.kind,
          'kind',
          EffectKind.blur,
        ),
        step,
      ],
    );
    expect(effectsOf(treeOf([row('a', color: red)]).single), [step]);
    expect(
      effectsOf(treeOf([row('a', color: red.copyWith(isOn: false))]).single),
      isEmpty,
    );
    expect(effectsOf(treeOf([row('a')]).single), isEmpty);
  });

  test('🎯an attach row shows in a colour of its OWN, over the fx of its '
      'base — and its base\'s colour is not on it', () {
    final base = row('a', color: blue, effects: [blur('b')]);
    final cut = cutOf([base, row('r', color: red, rides: 'a')]);
    final [a, r] = resolveCutFrameCompositeTree(cut: cut, frameIndex: 0);
    expect([for (final e in effectsOf(a)) e.kind], [
      EffectKind.blur,
      EffectKind.layerColor,
    ]);
    expect(effectsOf(a).last, layerColorStep(blue));
    expect([for (final e in effectsOf(r)) e.kind], [
      EffectKind.blur,
      EffectKind.layerColor,
    ]);
    expect(effectsOf(r).last, step);

    final plain = cutOf([base, row('r', rides: 'a')]);
    expect(
      [
        for (final e in effectsOf(
          resolveCutFrameCompositeTree(cut: plain, frameIndex: 0).last,
        ))
          e.kind,
      ],
      [EffectKind.blur],
    );
  });

  test('every route that lays a row apart lays it in its colour: a file '
      'that keeps the rows, a ghost, a cel — and an output\'s fx choice '
      'leaves it', () {
    final layer = row('a', color: red, effects: [blur('b')]);
    final cut = cutOf([layer]);
    expect(
      layerDrawingAt(
        cut: cut,
        layer: layer,
        frameIndex: 0,
      )!.render.effects.last,
      step,
    );
    expect(rowEffectsAt(cut, layer, 0), hasLength(2));
    expect(rowEffectsAt(cut, layer, 0).last, step);
    expect(rowEffectsAt(cut, layer, 0, kept: (_) => const []), [step]);
  });

  test('🎯a folder shows what it holds in its colour, as one picture — a '
      'folder with none, off, lays its rows straight', () {
    final folder = createFolderLayer(id: const LayerId('f'), name: 'F');
    final held = row('a', color: blue, folder: 'f');
    final [node as CompositeGroup<CutFrameCompositeRow>] = treeOf([
      held,
      folder.copyWith(layerColor: red),
    ]);
    expect(node.effects, [step]);
    expect(effectsOf(node.children.single), [layerColorStep(blue)]);

    expect(
      treeOf([
        held,
        folder.copyWith(layerColor: red.copyWith(isOn: false)),
      ]).single,
      isA<CompositeLeaf<CutFrameCompositeRow>>(),
    );
  });

  test('a colour on a row that takes none lays nothing', () {
    expect(layerColorShownBy(row('s', color: red, kind: LayerKind.se)), isNull);
    expect(
      layerColorShownBy(row('g', color: red, kind: LayerKind.adjustment)),
      isNull,
    );
    expect(layerColorShownBy(row('a', color: red)), red);
  });

  test('two colours are two pictures to every cache', () {
    CutFrameCompositeSignature signed(LayerColor? color) =>
        computeCutFrameCompositeSignature(
          cut: cutOf([row('a', color: color)]),
          frameIndex: 0,
          revisionOf: (_, _) => 1,
        );
    expect(signed(red), signed(red));
    expect(signed(red), isNot(signed(blue)));
    expect(signed(red), isNot(signed(null)));
  });

  group('the eyedropper picks the colour shown', () {
    BitmapSurface inked(List<int> rgba) {
      const side = defaultCelTileSize;
      final pixels = Uint8List(side * side * 4)..setAll(0, rgba);
      return BitmapSurface(
        canvasSize: paper,
        tileSize: side,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels),
        },
      );
    }

    test('🎯black picks as the layer colour, white as the sub', () {
      int? picked(
        List<int> rgba,
        CanvasReadSource source,
      ) => sampleCompositeColor(
        cut: cutOf([row('a', color: blue)]),
        frameIndex: 0,
        point: CanvasPoint(x: 0, y: 0),
        surfaceResolver: (_, _) => inked(rgba),
        source: source,
        activeLayerId: const LayerId('a'),
      );
      for (final source in CanvasReadSource.values) {
        expect(picked([0, 0, 0, 255], source), 0xFF0000FF, reason: '$source');
        expect(
          picked([255, 255, 255, 255], source),
          0xFFFFFF00,
          reason: '$source',
        );
      }
    });
  });
}
