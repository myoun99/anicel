import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/canvas_color_sampler.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/editing_canvas.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): 「다른셀로가는건
/// 클튜기준으로 … 마지막에 선택했던 레이어려나?」, 「없으면 고른(서있는)
/// 레이어만 맞음」 — one layer of a cel is stood on, the one last picked in
/// that cel, and it is what the hand draws into and reads.
void main() {
  CelLayer layer(int number, {bool shown = true, double opacity = 1}) =>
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

  /// A cel row whose cels at 0 and 2 each hold [nodes], stood on at 0.
  ({EditorSessionManager s, LayerId row}) stood(List<CelLayerNode> nodes) {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, [2]));
    final held = s.requireActiveCut.layers.byId(row)!;
    s.repository.replaceLayer(
      layer: rowWithLayersHung(held, {
        for (final cel in held.frames)
          cel.id: CelLayers(nodes: nodes, made: 9),
      }),
    );
    s.selectLayer(row);
    s.selectFrameIndex(0);
    return (s: s, row: row);
  }

  Frame celAt(EditorSessionManager s, LayerId row, int frame) {
    final held = s.requireActiveCut.layers.byId(row)!;
    return held.frameById(held.timeline[frame]!.frameId!)!;
  }

  PictureId? drawnInto(EditorSessionManager s) =>
      s.editingCanvas.activeBrushEditorSelection?.pictureId;

  test('🎯each cel is stood on where it was last picked, and the lowest '
      'where nothing was', () {
    final (:s, :row) = stood([layer(2), layer(1), layer(3)]);
    final (first, second) = (celAt(s, row, 0), celAt(s, row, 2));
    expect(drawnInto(s), PictureId.at(first.id, 2));

    s.standingCelLayers.pick(first.id, 3);
    expect(drawnInto(s), PictureId.at(first.id, 3));
    s.selectFrameIndex(2);
    expect(drawnInto(s), PictureId.at(second.id, 2));
    s.standingCelLayers.pick(second.id, 1);
    s.selectFrameIndex(0);
    expect(drawnInto(s), PictureId.at(first.id, 3));
    s.selectFrameIndex(2);
    expect(drawnInto(s), PictureId.at(second.id, 1));
  });

  test('one picked and no longer there is stood on no more', () {
    final (:s, :row) = stood([layer(1), layer(3)]);
    final cel = celAt(s, row, 0);
    s.standingCelLayers.pick(cel.id, 3);
    s.repository.replaceLayer(
      layer: rowWithLayersHung(s.requireActiveCut.layers.byId(row)!, {
        cel.id: CelLayers(nodes: [layer(1)], made: 9),
      }),
    );
    expect(drawnInto(s), PictureId.first(cel.id));
  });

  test('🎯the one stood on is the live one of the canvas\'s stack, and the '
      'one a pixel verb takes', () {
    final (:s, :row) = stood([layer(1), layer(3)]);
    final cel = celAt(s, row, 0);
    s.standingCelLayers.pick(cel.id, 3);
    expect(
      [
        for (final node in preorderNodes(s.editingCanvas.stack.nodes))
          if (node case CompositeLeaf(
            payload: CanvasActiveLayerRow(:final frameKey?),
          ))
            frameKey.pictureId,
      ],
      [PictureId.at(cel.id, 3)],
    );
    // A pixel verb takes what holds a drawing: each of them does.
    final cut = s.requireActiveCut;
    for (final picture in picturesOf(cel)) {
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, picture),
        aCelFilled(cut.canvasSize, [255, 0, 0, 255]),
      );
    }
    expect(
      [for (final key in s.pixelVerbs.pixelVerbCellKeys()) key.pictureId],
      [PictureId.at(cel.id, 3)],
    );
  });

  test('🎯one whose eye is shut takes no stroke, and says it is hidden', () {
    final (:s, :row) = stood([layer(1), layer(3, shown: false)]);
    final cel = celAt(s, row, 0);
    expect(s.editingCanvas.activeRowStrokeRefusal, isNull);
    s.standingCelLayers.pick(cel.id, 3);
    expect(s.editingCanvas.activeRowStrokeRefusal, StrokeRefusal.hidden);
    expect(drawnInto(s), isNull);
  });

  test('🎯a tool that reads the current layer reads the one stood on', () {
    final (:s, :row) = stood([layer(1), layer(3)]);
    final cut = s.requireActiveCut;
    final cel = celAt(s, row, 0);
    s.pixelEditing.coordinator!
      ..restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, PictureId.at(cel.id, 1)),
        aCelFilled(cut.canvasSize, [255, 0, 0, 255]),
      )
      ..restoreSurfaceSnapshot(
        s.brushFrameKeyForCut(cut, row, PictureId.at(cel.id, 3)),
        aCelFilled(cut.canvasSize, [0, 0, 255, 255]),
      );
    int? read(CanvasReadSource source) => sampleCompositeColor(
      cut: s.standingCelLayers.readBy(
        source,
        s.requireActiveCut,
        row: row,
        frameIndex: 0,
      ),
      frameIndex: 0,
      surfaceResolver: s.renderCaches.brushSurfaceOf,
      point: CanvasPoint(x: 3, y: 3),
      source: source,
      activeLayerId: row,
    );
    expect(read(CanvasReadSource.display), 0xFF0000FF);
    expect(read(CanvasReadSource.layer), 0xFFFF0000);
    s.standingCelLayers.pick(cel.id, 3);
    expect(read(CanvasReadSource.layer), 0xFF0000FF);
  });
}
