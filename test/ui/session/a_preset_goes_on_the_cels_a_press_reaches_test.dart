import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layer_preset.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/reference_to.dart';

/// 🗣️유저 2026-12-30 (card a-cel-holds-layers-of-its-own-Q9): 「여러 프레임
/// 선택해서 생성하는등 선택범위 동작도 최대한 지원하고」 · 12-31: 「없는
/// 이름만 더한다」, 「셀까지 만든다」.
void main() {
  final preset = CelLayerPreset(
    id: 'p',
    name: 'P',
    layers: CelLayers(
      nodes: const [
        CelLayer(number: 1, name: 'paint'),
        CelLayer(number: 2, name: 'lines'),
      ],
    ),
  );

  String words(CelLayerNode node) => switch (node) {
    CelLayer(:final name, :final number) => name ?? '#$number',
    CelFolder(:final name) => name ?? 'folder',
  };

  void putOn(EditorSessionManager s) =>
      s.celLayerPresetVerbs.putOn(preset, nameOf: words);

  Frame? celAt(EditorSessionManager s, LayerId row, int frame) =>
      switch (s.activeCutControllers.timelineController.blockForLayerAt(
        layer: s.layerById(row)!,
        frameIndex: frame,
      )) {
        final block? => s.layerById(row)!.frameById(block.frameId),
        null => null,
      };

  /// What the cel [row] shows at [frame] holds, the lowest first — null for
  /// no cel.
  List<String>? held(EditorSessionManager s, LayerId row, int frame) =>
      switch (celAt(s, row, frame)) {
        final cel? => [for (final layer in cel.layers.layers) words(layer)],
        null => null,
      };

  const drawn = ['#1', 'paint', 'lines'];
  const born = ['paint', 'lines'];

  test('🎯where nothing is selected, the cel stood on takes them — over what '
      'is drawn there, in one undo step', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, [2]));
    s.selectLayer(row);
    s.selectFrameIndex(0);
    final steps = s.historyManager.undoCount;
    putOn(s);
    expect(held(s, row, 0), drawn);
    expect(held(s, row, 2), ['#1'], reason: 'not stood on');
    expect(s.historyManager.undoCount, steps + 1);

    putOn(s);
    expect(s.historyManager.undoCount, steps + 1, reason: 'nothing to add');
    s.historyManager.undo();
    expect(held(s, row, 0), ['#1']);
  });

  test('🎯a cell with no cel gets one first, a frame long, its layers the '
      'preset\'s own — and one undo takes both', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, []));
    s.selectLayer(row);
    s.selectFrameIndex(5);
    expect(held(s, row, 5), isNull, reason: '⛔premise');
    expect(s.celLayerPresetVerbs.canPutOn, isTrue);
    putOn(s);
    expect(held(s, row, 5), born);
    expect(held(s, row, 6), isNull);
    // Come to as a cel for the first time: its topmost.
    expect(s.standingCelLayers.numberIn(row, celAt(s, row, 5)!), 2);
    s.historyManager.undo();
    expect(held(s, row, 5), isNull);
  });

  test('🎯and so is a cel made and not drawn on: another cel\'s layers now, '
      'it is stood on at its topmost and not where it was', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, []));
    s.selectLayer(row);
    s.selectFrameIndex(5);
    s.createDrawingAtCurrentFrame();
    expect(held(s, row, 5), ['#1'], reason: '⛔premise');
    expect(s.standingCelLayers.numberIn(row, celAt(s, row, 5)!), 1);
    putOn(s);
    expect(held(s, row, 5), born);
    expect(s.standingCelLayers.numberIn(row, celAt(s, row, 5)!), 2);
  });

  test('🎯one undo stands the hand where it stood in the cel before, and a '
      'redo at the topmost of them again', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, []));
    s.selectLayer(row);
    s.selectFrameIndex(5);
    s.createDrawingAtCurrentFrame();
    int stood() => s.standingCelLayers.numberIn(row, celAt(s, row, 5)!);
    putOn(s);
    s.celLayers.standOn(row, celAt(s, row, 5)!.id, 1);
    s.undo();
    expect((held(s, row, 5), stood()).toString(), '([#1], 1)');
    s.redo();
    expect(held(s, row, 5), born);
    expect(stood(), 2);

    final drawnRow = drawingRow(s, [2]);
    s.selectLayer(drawnRow);
    s.selectFrameIndex(0);
    final cel = celAt(s, drawnRow, 0)!.id;
    paint(s, drawnRow, cel, 90);
    putOn(s);
    expect(held(s, drawnRow, 0), drawn, reason: '⛔premise');
    s.celLayers.standOn(drawnRow, cel, 3);
    s.undo();
    s.redo();
    expect(
      s.standingCelLayers.numberIn(drawnRow, celAt(s, drawnRow, 0)!),
      1,
      reason: 'drawn on already, it was left on its own',
    );
  });

  test('🎯a cel drawn on is left on the layer stood on in it, though a new '
      'one wears the name of the layer stood on last', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, [2]));
    s.selectLayer(row);
    s.selectFrameIndex(2);
    s.selectFrameIndex(0);
    putOn(s);
    s.celLayers.standOn(row, celAt(s, row, 0)!.id, 3);
    sweep(s, row, from: 2, to: 2);
    putOn(s);
    expect(held(s, row, 2), drawn, reason: '⛔premise');
    expect(s.standingCelLayers.numberIn(row, celAt(s, row, 2)!), 1);
  });

  test('a cel that had them all already is no part of the step: its undo '
      'leaves the hand where it is there', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, [2]));
    s.selectLayer(row);
    s.selectFrameIndex(0);
    putOn(s);
    final full = celAt(s, row, 0)!;
    s.celLayers.standOn(row, full.id, 1);
    sweep(s, row, from: 0, to: 2);
    putOn(s);
    expect(held(s, row, 2), drawn, reason: '⛔premise: the other took them');
    s.celLayers.standOn(row, full.id, 3);
    s.undo();
    expect(held(s, row, 2), ['#1'], reason: '⛔premise: undone');
    expect(s.standingCelLayers.numberIn(row, celAt(s, row, 0)!), 3);
  });

  test('a redo stands the hand on the layer of the name it came by, as the '
      'press did', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, [2]));
    s.selectLayer(row);
    for (final blank in [false, true]) {
      s.selectFrameIndex(0);
      final other = celAt(s, row, 0)!;
      if (other.layers.isPlain) {
        s.celLayers.rename([
          (row: row, cel: other.id, at: const [0]),
        ], 'paint');
      }
      s.celLayers.standOn(row, other.id, 1);
      final at = blank ? 6 : 9;
      if (blank) {
        s.selectFrameIndex(at);
        s.createDrawingAtCurrentFrame();
      }
      s.selectFrameIndex(at);
      putOn(s);
      final stood = s.standingCelLayers.numberIn(row, celAt(s, row, at)!);
      s.undo();
      s.redo();
      expect(
        s.standingCelLayers.numberIn(row, celAt(s, row, at)!),
        stood,
        reason: 'on a cel made before: $blank',
      );
    }
  });

  test('🎯over a band every cel of every row it covers takes them, and every '
      'gap in it a cel of them — one undo step of it all', () {
    late LayerId low;
    late LayerId high;
    final s = sessionOf((s) {
      low = drawingRow(s, [4]);
      high = drawingRow(s, []);
    });
    final steps = s.historyManager.undoCount;
    sweep(s, high, from: 0, to: 5, over: low);
    putOn(s);
    for (final (row, frame, holds) in [
      (low, 0, drawn),
      (low, 1, born),
      (low, 3, born),
      (low, 4, drawn),
      (low, 5, born),
      (high, 0, drawn),
      (high, 1, born),
      (high, 5, born),
      (low, 6, null),
      (high, 6, null),
    ]) {
      expect(held(s, row, frame), holds, reason: '$row at $frame');
    }
    // A gap is one cel over the whole of it, as the ＋'s is.
    expect(celAt(s, low, 1)!.id, celAt(s, low, 3)!.id);
    expect(s.historyManager.undoCount, steps + 1);
    s.historyManager.undo();
    expect(held(s, low, 0), ['#1']);
    expect(held(s, low, 1), isNull);
    expect(held(s, high, 5), isNull);
  });

  test('a band over rows no brush draws on is not reached past: the row '
      'stood on keeps its cel as it was', () {
    late LayerId row;
    late LayerId se;
    final s = sessionOf((s) {
      row = drawingRow(s, []);
      s.layerStack.addLayerOfKind(LayerKind.se);
      se = s.activeLayer!.id;
    });
    s.selectLayer(row);
    s.selectFrameIndex(0);
    expect(s.celLayerPresetVerbs.canPutOn, isTrue, reason: 'premise');
    s.updateFrameRangeSelectionDrag(
      layerId: se,
      anchorIndex: 0,
      headIndex: 3,
    );
    expect(s.activeLayer!.id, row, reason: 'premise');
    expect(s.bandNamesRowsThisPressWouldMiss, isTrue, reason: 'premise');
    expect(s.celLayerPresetVerbs.canPutOn, isFalse);
    putOn(s);
    expect(held(s, row, 0), ['#1']);
  });

  test('nor is one over the conte where no cut is, though it holds no row '
      'at all', () {
    late LayerId row;
    final s = sessionOf((s) {
      conteRow(s, []);
      row = drawingRow(s, []);
    });
    s.selectLayer(row);
    s.selectFrameIndex(0);
    final track = s.activeTrack.id;
    final conte = LayerRowAddress(trackConteRowId(track));
    final past = s.projectSettings.axisForTrack(track).entries.last.endFrame;
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: conte,
      rows: [conte],
      startFrame: past + 1,
      endFrameExclusive: past + 4,
    );
    expect(s.rangeSelections.cellBandRows(), isEmpty, reason: '⛔premise');
    expect(s.activeLayer!.id, row, reason: '⛔premise');
    expect(s.celLayerPresetVerbs.canPutOn, isFalse);
    putOn(s);
    expect(held(s, row, 0), ['#1']);
  });

  test('🎯a synced attach row takes them in its own cel, its base\'s left as '
      'it was — and a band over both puts them in each', () {
    late LayerId row;
    late LayerId mirror;
    final s = sessionOf((s) {
      row = drawingRow(s, []);
      mirror = mirrorsOn(s, row, 1).single;
    });
    s.selectLayer(mirror);
    s.selectFrameIndex(0);
    expect(held(s, mirror, 0), ['#1'], reason: '⛔premise');
    expect(s.celLayerPresetVerbs.canPutOn, isTrue);
    putOn(s);
    expect(held(s, mirror, 0), drawn);
    expect(held(s, row, 0), ['#1']);
    s.historyManager.undo();
    expect(held(s, mirror, 0), ['#1']);

    sweep(s, mirror, from: 0, to: 0, over: row);
    putOn(s);
    expect(held(s, mirror, 0), drawn);
    expect(held(s, row, 0), drawn);
  });

  test('🚨a row that shows a file takes none till it is rasterized: a band '
      'passes over it, and stood on alone it is the one to ask of', () {
    late LayerId low;
    late LayerId high;
    final s = sessionOf((s) {
      low = drawingRow(s, []);
      high = drawingRow(s, []);
    });
    s.repository.updateLayer(
      layerId: high,
      update: (row) => row.copyWith(mediaReference: referenceTo('a.png')),
    );
    s.selectLayer(low);
    s.selectFrameIndex(0);
    expect(s.celLayerPresetVerbs.fileRowStoodOn, isNull);
    s.selectLayer(high);
    expect(s.celLayerPresetVerbs.fileRowStoodOn?.id, high);
    expect(s.celLayerPresetVerbs.canPutOn, isFalse);

    sweep(s, high, from: 0, to: 0, over: low);
    expect(s.celLayerPresetVerbs.fileRowStoodOn, isNull);
    putOn(s);
    expect(held(s, low, 0), drawn);
    expect(held(s, high, 0), ['#1']);
  });

  test('🚨a layer added, undone, and a preset put on: no layer is given the '
      'number whose picture the redo would bring back', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, []));
    s.selectLayer(row);
    s.selectFrameIndex(0);
    s.celLayers.add(row, celAt(s, row, 0)!.id);
    s.historyManager.undo();
    putOn(s);
    expect(
      [for (final layer in celAt(s, row, 0)!.layers.layers) layer.number],
      [1, 3, 4],
    );
  });
}
