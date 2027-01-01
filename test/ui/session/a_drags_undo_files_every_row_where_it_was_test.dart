import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/track_conte_laying.dart' show isConteFill;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// A row dragged is one step, and its undo files every row of the cut where
/// it was — one that no one dragged, and the landing moved, with the rest.
///
/// ↩️The undo put back the folders of the rows the drag had moved, and no
/// others (01-01, the save's random hands).
void main() {
  test('🎯a folder let go on the conte lets an empty one out of it, and the '
      'undo has that one back in it', () {
    late LayerId conte;
    late EditorSessionManager s;
    s = sessionOf((s) {
      conte = conteRow(s, const [2]);
      s.selectLayer(drawingRow(s, const [4]));
      s.layerStack.addLayerOfKind(LayerKind.folder);
      s.layerStack.addLayerOfKind(LayerKind.folder);
    });
    final drawn = s.layers.lastWhere((row) => row.kind == LayerKind.animation);
    final [empty, outer] = s.layers.folderLayers.toList();
    s.repository.setCutLayers(
      cutId: s.requireActiveCut.id,
      layers: [
        for (final row in s.layers)
          if (row.id == drawn.id) ...[
            row.copyWith(folderId: outer.id),
            empty.copyWith(folderId: outer.id),
            outer,
          ] else if (row.kind != LayerKind.folder)
            row,
      ],
    );
    final before = s.layers;

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(outer.id))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.id == conte),
        conte,
      )
      ..endLayerRowDrag();

    Layer now(LayerId row) => s.layers.byId(row)!;
    expect(now(drawn.id).attachedToLayerId, conte);
    expect(now(drawn.id).folderId, outer.id);
    expect(now(empty.id).folderId, isNull);

    s.undo();
    expect(s.layers, before);
  });

  // ↩️The folder kept the name it had been given in the track's structure
  // while it filed the row (`Layer.conteKey`), and the structure had let go
  // of it (01-01, the save's random hands).
  test('🎯an empty folder riding the conte is as it was once the row let go '
      'in it is taken back', () {
    late LayerId conte;
    final s = sessionOf((s) {
      conte = conteRow(s, const [2]);
      drawingRow(s, const [4]);
      s.layerStack.addLayerOfKind(LayerKind.folder);
    });
    final drawn = s.layers.lastWhere((row) => row.kind == LayerKind.animation);
    final folder = s.layers.folderLayers.single;
    void letGoOn(LayerId held, LayerId onto) => s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(held))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.id == onto),
        onto,
      )
      ..endLayerRowDrag();

    letGoOn(folder.id, conte);
    final before = s.layers;
    expect(before.byId(folder.id)!.attachedToLayerId, conte, reason: '⛔전제');

    letGoOn(drawn.id, folder.id);
    expect(s.layers.byId(drawn.id)!.folderId, folder.id, reason: '⛔전제');
    expect(s.layers.byId(folder.id)!.conteKey, isNotNull, reason: '⛔전제');

    s.undo();
    expect(s.layers, before);
  });

  // ↩️The conte's structure, which had given the cut the folder, took it away
  // as it was let go on the conte, and the undo threw (01-01).
  test('🎯a folder the conte of another cut gave is the cut\'s own once it is '
      'let go on the conte by itself', () {
    final s = sessionOf((s) {
      mirrorsOn(s, conteRow(s, const [2]), 2);
      groupTheActiveAttachIntoAFolder(s);
      s.cutVerbs.createCut();
      conteRow(s, const [2]);
    });
    final conte = s.layers.singleWhere(
      (row) =>
          row.kind == LayerKind.storyboard && row.attachedToLayerId == null,
    );
    final given = s.layers.folderLayers.single;
    final row = s.layers.singleWhere((row) => row.folderId == given.id);
    expect(isConteFill(given), isTrue, reason: '⛔전제');
    void letGoOn(LayerId held, LayerId onto) => s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(held))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.id == onto),
        onto,
      )
      ..endLayerRowDrag();

    letGoOn(row.id, conte.id);
    final before = s.layers;
    expect(
      before.byId(given.id)?.attachedToLayerId,
      isNull,
      reason: 'the carry leaves it out of the conte\'s rows, as the conte is '
          'laid, and hangs it on none',
    );

    letGoOn(given.id, conte.id);
    final after = s.layers;
    expect(after.byId(given.id)?.attachedToLayerId, conte.id);

    s.undo();
    expect(s.layers, before);
    s.redo();
    expect(s.layers, after);
  });

  for (final there in ['in no folder', 'in the other folder']) {
    test('🎯a folder let go on the conte is taken back, and done again, where '
        'a linked cut files its row $there', () {
      late LayerId conte;
      final s = sessionOf((s) {
        conte = conteRow(s, const [2]);
        for (final row in [drawingRow(s, const [4]), drawingRow(s, const [6])]) {
          s.selectLayer(row);
          groupTheActiveRowIntoAFolder(s);
        }
        s.cutVerbs.createLinkedCutFromActiveCut();
      });
      final second = s.requireActiveCut;
      final [other, own] = second.layers.folderLayers.toList();
      final drawn = second.layers.lastWhere((row) => row.folderId == own.id);
      s.repository.setCutLayers(
        cutId: second.id,
        layers: [
          for (final row in second.layers)
            if (row.id == other.id) ...[
              if (there != 'in no folder') drawn.copyWith(folderId: other.id),
              other,
              if (there == 'in no folder') drawn.copyWith(folderId: null),
            ] else if (row.id != drawn.id)
              row,
        ],
      );
      final first = s.activeTrack.cuts.first.id;
      s.selectCut(first);
      List<List<Layer>> rows() => [
        for (final cut in s.activeTrack.cuts) cut.layers,
      ];
      final before = rows();
      final folders = [for (final folder in s.layers.folderLayers) folder.id];
      void letGoOnTheConte(LayerId folder) => s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(folder))
        ..updateLayerRowDropOnRow(
          s.layers,
          s.layers.indexWhere((row) => row.id == conte),
          conte,
        )
        ..endLayerRowDrag();

      letGoOnTheConte(folders.last);
      final after = rows();
      expect(
        after.last.where(isConteFill),
        isNotEmpty,
        reason: '⛔전제: the structure gives the other cut the folder',
      );

      s.undo();
      expect(rows(), before);

      s.redo();
      expect(rows(), after);

      // One more, where the cut has the row it was given already.
      letGoOnTheConte(folders.first);
      expect(rows(), isNot(after));
      s.undo();
      expect(rows(), after);
    });
  }
}
