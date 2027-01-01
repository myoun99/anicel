import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): every layer of a
/// cel that shows is on the canvas, laid as the cel lays it, wherever the
/// cel is — and what a hand is told of the cel is of what shows.
void main() {
  CelLayer layer(int number, {double opacity = 1, bool shown = true}) =>
      CelLayer(
        number: number,
        laying: (
          opacity: opacity,
          blendMode: LayerBlendMode.normal,
          isVisible: shown,
          clipsToBelow: false,
          layerColor: null,
        ),
      );

  /// A cel row with cels at 0 and 2 and a synced row on it, its cel at 0
  /// holding [nodes].
  ({EditorSessionManager s, LayerId row, LayerId mirror, FrameId cel}) stood(
    List<CelLayerNode> nodes,
  ) {
    late LayerId row;
    late LayerId mirror;
    final s = sessionOf((s) {
      row = drawingRow(s, [2]);
      mirror = mirrorsOn(s, row, 1).single;
    });
    final shown = s.requireActiveCut.layers.byId(row)!;
    final cel = shown.timeline[0]!.frameId!;
    s.repository.replaceLayer(
      layer: rowWithLayersHung(shown, {cel: CelLayers(nodes: nodes)}),
    );
    s.selectLayer(row);
    s.selectFrameIndex(0);
    return (s: s, row: row, mirror: mirror, cel: cel);
  }

  /// What the canvas stacks of [row], its brush on [drawn]: each picture's
  /// row, cel, layer and strength — `live` for the one drawn on.
  List<String> stacked(
    EditorSessionManager s,
    LayerId row, {
    required LayerId drawn,
  }) {
    final cut = s.requireActiveCut;
    final preview = s.dragPreview.value;
    return [
      for (final node in preorderNodes(
        s.editingCanvas
            .stackAt(
              cut: cut,
              stackCut: cutShowingDragPreview(cut, preview),
              dragPreview: preview,
              frameIndex: 0,
              drawingLayerId: drawn,
            )
            .nodes,
      ))
        if (node case CompositeLeaf(
          payload: CanvasLayerImageRequest(:final frameKey, :final opacity),
        ) when frameKey.layerId == row)
          '${frameKey.pictureId.number} at $opacity'
        else if (node case CompositeLeaf(
          payload: CanvasActiveLayerRow(:final frameKey?, :final opacity),
        ) when frameKey.layerId == row)
          '${frameKey.pictureId.number} at $opacity, live',
    ];
  }

  test('🎯each stands in the row\'s place, the one stood on live', () {
    final (:s, :row, mirror: _, :cel) = stood([
      layer(2, shown: false),
      layer(1),
      layer(3, opacity: 0.5),
    ]);
    // Stood on the one not shown: none of them is live.
    s.standingCelLayers.pick(row, cel, 2);
    expect(stacked(s, row, drawn: row), ['1 at 1.0', '3 at 0.5']);
    s.standingCelLayers.pick(row, cel, 1);
    expect(stacked(s, row, drawn: row), ['1 at 1.0, live', '3 at 0.5']);
  });

  // What a stroke's next step is made of stays hot under the pen, and a
  // full pool leaves it its slots (`EditingCanvas.celsAtThePlayhead`): one
  // left out is read again in the middle of a stroke. A hidden one is in no
  // picture, and no pen comes down on it.
  test('🎯the canvas stands on every layer that shows, and on no hidden '
      'one', () {
    final (:s, :row, mirror: _, cel: _) = stood([
      layer(2, shown: false),
      layer(1),
      layer(3, opacity: 0.5),
    ]);
    expect([
      for (final key in s.editingCanvas.celsAtThePlayhead())
        if (key.layerId == row) key.pictureId.number,
    ], [1, 3]);
  });

  test('🎯a picture a trade brings from another cel comes with its layers, '
      'before the hand lets go', () {
    final (:s, :row, :mirror, cel: _) = stood([
      layer(1),
      layer(3, opacity: 0.5),
    ]);
    expect(stacked(s, row, drawn: row), hasLength(2), reason: '전제');
    sweep(s, row, from: 0, to: 0);
    drag(s, row, onto: mirror);

    final cut = s.requireActiveCut;
    final shown = cutShowingDragPreview(cut, s.dragPreview.value);
    final ofTheMirror = cut.layers
        .byId(mirror)!
        .baseFrameLinks
        .values
        .map((cel) => shown.layers.byId(mirror)!.frameById(cel)!.layers)
        .where((layers) => !layers.isPlain);
    expect(ofTheMirror.single.nodes, [layer(1), layer(3, opacity: 0.5)]);
    // Read where they still are: the row's own keys, laid by the mirror —
    // and the row shows the mirror's one, read there.
    expect(stacked(s, row, drawn: row), ['1 at 1.0', '3 at 0.5']);
    expect(stacked(s, mirror, drawn: row), ['1 at 1.0']);
  });

  test('🎯the ink the box frames is every layer\'s that shows', () {
    final (:s, :row, mirror: _, :cel) = stood([
      layer(1),
      layer(2, shown: false),
      layer(3),
    ]);
    final cut = s.requireActiveCut;
    void paintAt(int number, int x, int y) =>
        s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
          s.brushFrameKeyForCut(cut, row, PictureId.at(cel, number)),
          BitmapSurface(
            canvasSize: cut.canvasSize,
            tiles: {
              TileCoord(x: x, y: y): aTileOfTheAppsSide((bytes) {
                for (var at = 0; at < bytes.length; at += 4) {
                  bytes.setRange(at, at + 4, const [9, 9, 9, 255]);
                }
              }),
            },
          ),
        );
    paintAt(1, 1, 0);
    paintAt(2, 5, 5);
    paintAt(3, 2, 3);
    const side = 128;
    expect(
      s.renderCaches.layerContentBoundsAt(
        s.requireActiveCut.layers.byId(row)!,
        0,
      ),
      (
        left: side,
        top: 0,
        rightExclusive: 3 * side,
        bottomExclusive: 4 * side,
      ),
    );
  });

  test('🎯a transform over a range lifts the layers that show', () {
    final (:s, :row, mirror: _, :cel) = stood([
      layer(1),
      layer(2, shown: false),
      layer(3),
    ]);
    final cut = s.requireActiveCut;
    for (final number in [2, 3]) {
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, PictureId.at(cel, number)),
        aCelFilled(cut.canvasSize, [9, 9, 9, 255]),
      );
    }
    sweep(s, row, from: 0, to: 0);
    expect(
      [
        for (final (:key, :live)
            in s.pixelVerbs.transformCelsUnderfoot()!)
          (key.pictureId.number, live),
      ],
      [(1, true), (3, false)],
    );
  });

  test('🎯a cel by itself is each of its layers by its own key', () {
    final (:s, :row, mirror: _, :cel) = stood([
      layer(1),
      layer(2, shown: false),
      layer(3, opacity: 0.5),
    ]);
    final cut = s.requireActiveCut;
    expect(
      [
        for (final node in celAsItself(
          s.brushFrameKeyForCut(cut, row, PictureId.first(cel)),
          layers: celLayersOf(cut, row, cel),
        ))
          if (node case CompositeLeaf(
            payload: CanvasLayerImageRequest(:final frameKey, :final opacity),
          ))
            (frameKey, opacity),
      ],
      [
        for (final (number, opacity) in [(1, 1.0), (3, 0.5)])
          (
            s.brushFrameKeyForCut(cut, row, PictureId.at(cel, number)),
            opacity,
          ),
      ],
    );
  });
}
