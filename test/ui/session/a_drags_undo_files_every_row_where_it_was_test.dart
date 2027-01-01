import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;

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
}
