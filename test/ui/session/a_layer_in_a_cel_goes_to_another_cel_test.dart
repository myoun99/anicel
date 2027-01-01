import 'dart:io';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart' show CelNodeHeld;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/pill_row_clipboard.dart' show linkDuplicateActiveRow;
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/two_linked_cuts.dart';

typedef _Cel = ({LayerId row, FrameId cel});

/// 🗣️F-766 (유저 2027-01-01): a layer inside a cel is carried into another
/// cel, of the same row or of another — its picture, its name and how it is
/// laid with it, both cels back by one undo.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const laid = (
    opacity: 0.5,
    blendMode: LayerBlendMode.multiply,
    isVisible: false,
    clipsToBelow: true,
    layerColor: LayerColor(main: 0xFFFF0000),
  );

  BrushFrameKey keyOf(EditorSessionManager s, _Cel of, int number) =>
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        of.row,
        PictureId.at(of.cel, number),
      );

  Frame frameOf(EditorSessionManager s, _Cel of) =>
      s.layerById(of.row)!.frameById(of.cel)!;

  /// What [of] holds, from the lowest up: each layer's name, how it is laid
  /// and the red of its picture — its number left out, which is the cel's own
  /// affair.
  List<Object> held(EditorSessionManager s, _Cel of) {
    Object said(CelLayerNode node) => switch (node) {
      CelLayer(:final name, :final laying, :final number) =>
        '$name ${laying == laidPlain ? 'plain' : laying} '
            'red ${redOf(s, keyOf(s, of, number))}',
      CelFolder(:final name, :final laying, :final nodes) => [
        '$name ${laying == laidPlain ? 'plain' : laying}',
        for (final node in nodes) said(node),
      ],
    };
    return [for (final node in frameOf(s, of).layers.nodes) said(node)];
  }

  void paintLayer(EditorSessionManager s, _Cel of, int number, int red) =>
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        keyOf(s, of, number),
        aCelFilled(s.requireActiveCut.canvasSize, [red, 0, 0, 255]),
      );

  /// Puts in [of], over the one it was born with: a folder of a layer laid
  /// every way at once and one more, and a layer over that — [red] and on.
  void fill(EditorSessionManager s, _Cel of, int red) {
    s.celLayers
      ..add(of.row, of.cel)
      ..add(of.row, of.cel)
      ..add(of.row, of.cel);
    final numbers = [
      for (final layer in frameOf(s, of).layers.layers) layer.number,
    ];
    for (final (at, number) in numbers.indexed) {
      paintLayer(s, of, number, red + at);
    }
    List<CelNodeHeld> at(List<int> places) => [
      for (final place in places) (row: of.row, cel: of.cel, at: [place]),
    ];
    s.celLayers
      ..rename(at([0]), 'low')
      ..rename(at([1]), 'line')
      ..rename(at([2]), 'paint')
      ..rename(at([3]), 'top')
      ..lay(at([1]), (_) => laid)
      ..folder(at([1, 2]), laying: laid)
      ..rename(at([1]), 'folder');
  }

  /// Two rows, two cels each, all filled.
  ({EditorSessionManager s, List<_Cel> cels}) rows() {
    late LayerId a;
    late LayerId b;
    final s = sessionOf((s) {
      a = drawingRow(s, const [4]);
      b = drawingRow(s, const [4]);
    });
    final cels = [
      for (final row in [a, b])
        for (final shown in celsFirstShownIn(s.layerById(row)!))
          (row: row, cel: shown.cel),
    ];
    expect(cels, hasLength(4), reason: 'premise');
    for (final (at, cel) in cels.indexed) {
      fill(s, cel, 40 * (at + 1));
    }
    return (s: s, cels: cels);
  }

  Future<EditorSessionManager> reopened(EditorSessionManager s) async {
    final directory = Directory.systemTemp.createTempSync('anicel-carried');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}${Platform.pathSeparator}a.anicel';
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    final opened = await openedSession(path);
    addTearDown(opened.dispose);
    return opened;
  }

  // Of cel 0: what is taken, the cel it goes to and the gap in it.
  for (final (said, taken, into, gap) in [
    ('one, to its row\'s other cel', [[2]], 1, [0]),
    ('one, to the top of a cel of another row', [[0]], 2, [3]),
    ('several and a folder whole, into another row\'s folder',
        [[0], [1]], 3, [1, 1]),
    ('one out of a folder', [[1, 0]], 2, [1]),
    ('all there is', [[0], [1], [2]], 1, [2]),
  ]) {
    test('🎯$said: it stands there as it was, picture, name and laying, and '
        'is gone from where it was; one undo brings both cels back', () async {
      final (:s, :cels) = rows();
      final (from, to) = (cels[0], cels[into]);
      final before = [for (final cel in cels) held(s, cel)];
      List<Object> at(List<Object> of, List<int> place) =>
          place.length == 1 ? of : (of[place.first] as List<Object>);
      final moved = [
        for (final place in taken)
          // A folder says itself first.
          at(before[0], place)[place.last + (place.length == 1 ? 0 : 1)],
      ];
      final steps = s.historyManager.undoCount;

      s.celLayers.carry([
        for (final place in taken) (row: from.row, cel: from.cel, at: place),
      ], (row: to.row, cel: to.cel, at: gap), nameOf: (node) => node.name);

      final here = at(held(s, to), gap).skip(
        gap.last + (gap.length == 1 ? 0 : 1),
      );
      expect(here.take(moved.length), moved);
      List<Object> flat(List<Object> of) => [
        for (final it in of)
          if (it case final List<Object> inside) ...flat(inside) else it,
      ];
      expect(
        flat(held(s, to)).length,
        flat(before[into]).length + flat(moved).length,
        reason: 'and what was there is there still',
      );
      final left = flat(held(s, from));
      if (taken.length == 3) {
        expect(left, ['null plain red 0'], reason: 'a cel keeps a layer');
      } else {
        expect(left, [
          for (final it in flat(before[0]))
            if (!flat(moved).contains(it)) it,
        ]);
      }
      for (final (at, cel) in cels.indexed) {
        if (cel != from && cel != to) expect(held(s, cel), before[at]);
      }
      expect(s.historyManager.undoCount, steps + 1);

      final after = [for (final cel in cels) held(s, cel)];
      s.historyManager.undo();
      expect([for (final cel in cels) held(s, cel)], before);
      s.historyManager.redo();
      expect([for (final cel in cels) held(s, cel)], after);

      final opened = await reopened(s);
      standUpTheCanvasOn(opened, keyOf(opened, from, 1));
      expect([for (final cel in cels) held(opened, cel)], after);
    });
  }

  test('the hand is left on the one carried in the cel it went to, and on the '
      'one under it in the cel it left — and an undo stands it back', () {
    final (:s, :cels) = rows();
    final (from, to) = (cels[0], cels[2]);
    String? stood(_Cel of) {
      final frame = frameOf(s, of);
      final number = s.standingCelLayers.numberIn(of.row, frame);
      return frame.layers.layers
          .firstWhere((layer) => layer.number == number)
          .name;
    }

    for (final cel in [from, to]) {
      final layers = frameOf(s, cel).layers.layers;
      s.celLayers.standOn(
        cel.row,
        cel.cel,
        layers.firstWhere((layer) => layer.name == 'top').number,
      );
    }
    s.celLayers.carry(
      [(row: from.row, cel: from.cel, at: const [2])],
      (row: to.row, cel: to.cel, at: const [0]),
      nameOf: (node) => node.name,
    );
    expect(frameOf(s, to).layers.layers.first.name, 'top', reason: 'premise');
    expect(
      s.standingCelLayers.numberIn(to.row, frameOf(s, to)),
      frameOf(s, to).layers.layers.first.number,
    );
    expect(stood(from), 'paint');
    s.historyManager.undo();
    expect((stood(from), stood(to)), ('top', 'top'));
    expect(
      s.standingCelLayers.numberIn(to.row, frameOf(s, to)),
      frameOf(s, to).layers.layers.last.number,
    );
  });

  test('a linked cut shows both cels as the cut it was done in does, and back '
      'by the one undo', () {
    final cuts = TwoLinkedCuts();
    final s = cuts.s;
    s.selectCut(TwoLinkedCuts.one);
    s.selectLayer(cuts.row);
    s.selectFrameIndex(6);
    s.createDrawingAtCurrentFrame();
    s.frameVerbs.renameSelectedFrame('B');
    final other = cuts
        .rowOf(TwoLinkedCuts.one)
        .frames
        .firstWhere((frame) => frame.id != cuts.cel)
        .id;
    s.celLayers.add(cuts.row, cuts.cel);
    paintLayer(s, (row: cuts.row, cel: cuts.cel), 2, 90);

    List<List<Object>> shownIn(CutId cut, LayerId row) {
      s.selectCut(cut);
      return [
        for (final cel in [cuts.cel, other]) held(s, (row: row, cel: cel)),
      ];
    }

    void same(List<List<Object>> expected, String reason) {
      expect(shownIn(TwoLinkedCuts.one, cuts.row), expected, reason: reason);
      expect(shownIn(cuts.two, cuts.rowInTwo), expected, reason: reason);
    }

    final before = shownIn(TwoLinkedCuts.one, cuts.row);
    same(before, 'premise');
    s.celLayers.carry(
      [(row: cuts.rowInTwo, cel: cuts.cel, at: const [1])],
      (row: cuts.rowInTwo, cel: other, at: const [1]),
      nameOf: (node) => node.name,
    );
    same([
      [before[0].first],
      [...before[1], before[0].last],
    ], 'moved in the second cut');
    s.historyManager.undo();
    // The first undo only walks back to where it was done.
    while (cuts
                .rowOf(TwoLinkedCuts.one)
                .frameById(cuts.cel)!
                .layers
                .layers
                .length <
            2 &&
        s.historyManager.canUndo) {
      s.historyManager.undo();
    }
    same(before, 'undone');
  });

  test('🚨between two rows of one cut that share their cels each picture is '
      'moved once, and both rows show both cels as they are then', () {
    final (:s, :cels) = rows();
    final (from, to) = (cels[0], cels[1]);
    s.selectLayer(from.row);
    final known = {for (final it in s.requireActiveCut.layers) it.id};
    linkDuplicateActiveRow(s);
    final twin = s.requireActiveCut.layers
        .where((it) => !known.contains(it.id))
        .single
        .id;
    List<List<Object>> shown() => [
      for (final row in [from.row, twin])
        for (final of in [from, to]) held(s, (row: row, cel: of.cel)),
    ];
    final before = shown();
    expect(before.sublist(2), before.sublist(0, 2), reason: 'premise');
    final steps = s.historyManager.undoCount;

    // Held on both of them, let go in the other cel on the one of them.
    s.celLayers.carry([
      for (final row in [from.row, twin])
        (row: row, cel: from.cel, at: const [2]),
    ], (row: twin, cel: to.cel, at: const [0]), nameOf: (node) => node.name);
    final after = [
      before[0].sublist(0, 2),
      [before[0].last, ...before[1]],
    ];
    expect(shown(), [...after, ...after]);
    expect(s.historyManager.undoCount, steps + 1);
    s.historyManager.undo();
    expect(shown(), before);

    // And of another cel on each: both go.
    s.celLayers.carry([
      (row: from.row, cel: from.cel, at: const [2]),
      (row: twin, cel: to.cel, at: const [2]),
    ], (
      row: cels[2].row,
      cel: cels[2].cel,
      at: const [3],
    ), nameOf: (node) => node.name);
    expect(shown(), [
      for (var row = 0; row < 2; row += 1)
        for (final of in before.take(2)) of.sublist(0, 2),
    ]);
    expect(held(s, cels[2]).skip(3).toSet(), {before[0].last, before[1].last});
    s.historyManager.undo();
    expect(shown(), before);
  });

  test('a synced attach row\'s cel gives and takes as any does', () {
    late LayerId row;
    late LayerId mirror;
    final s = sessionOf((s) {
      row = drawingRow(s, const [4]);
      mirror = mirrorsOn(s, row, 1).single;
    });
    final base = (row: row, cel: s.layerById(row)!.timeline[0]!.frameId!);
    final hung = (
      row: mirror,
      cel: s.layerById(mirror)!.baseFrameLinks[base.cel]!,
    );
    paintLayer(s, hung, 1, 77);
    s.celLayers.add(mirror, hung.cel);
    final before = [held(s, base), held(s, hung)];

    s.celLayers.carry(
      [(row: hung.row, cel: hung.cel, at: const [0])],
      (row: base.row, cel: base.cel, at: const [1]),
      nameOf: (node) => node.name,
    );
    expect(held(s, base), [...before[0], 'null plain red 77']);
    expect(held(s, hung), ['null plain red 0']);
    s.historyManager.undo();
    expect([held(s, base), held(s, hung)], before);

    s.celLayers.carry(
      [(row: base.row, cel: base.cel, at: const [0])],
      (row: hung.row, cel: hung.cel, at: const [0]),
      nameOf: (node) => node.name,
    );
    expect(held(s, hung), [before[0].single, ...before[1]]);
    s.historyManager.undo();
    expect([held(s, base), held(s, hung)], before);
  });
}
