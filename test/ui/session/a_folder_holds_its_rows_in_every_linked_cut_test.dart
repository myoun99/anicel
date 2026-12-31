import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart'
    show folderStructureProblem;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;

/// Two linked cuts may keep the rows they share in orders of their own (겸용
/// 변경 pairs the rows and moves none). A row moved in one of them stands in
/// the other by the rows it shares there — and in the folder it was put in,
/// whatever is below it.
///
/// ↩️It stood above the row below it alone: put in a folder, it was left
/// among the rows outside, the folder holding a row it did not stand over
/// ([folderStructureProblem]; a random hand of the save's found it, 01-01).
void main() {
  late EditorSessionManager s;
  late CutId here;
  late CutId there;

  Cut cutOf(CutId id) => s.activeTrack.cuts.firstWhere((cut) => cut.id == id);

  /// The drawing rows and the folders of [cut], bottom to top, each with the
  /// folder it is in.
  List<String> rowsOf(CutId cut) {
    String named(LayerId id) => cutOf(cut).layers.byId(id)!.name;
    return [
      for (final Layer(:id, :kind, :folderId) in cutOf(cut).layers)
        if (kind == LayerKind.animation || kind == LayerKind.folder)
          if (folderId == null)
            named(id)
          else
            '${named(folderId)}/${named(id)}',
    ];
  }

  setUp(() {
    s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    here = s.requireActiveCut.id;
    s.cutVerbs.createLinkedCutFromActiveCut();
    there = s.requireActiveCut.id;
    s.selectCut(here);
    // The other cut's B and C the other way round.
    final [a, b, c, ...rest] = cutOf(there).layers;
    s.repository.setCutLayers(cutId: there, layers: [a, c, b, ...rest]);
    expect(rowsOf(here), ['A', 'B', 'C'], reason: '⛔전제');
    expect(rowsOf(there), ['A', 'C', 'B'], reason: '⛔전제');
  });

  Layer rowNamed(String name) =>
      cutOf(here).layers.firstWhere((row) => row.name == name);

  void folderHolding(String name) {
    s.rowSelection.value = [LayerRowAddress(rowNamed(name).id)];
    s.layerStack.addLayerOfKind(LayerKind.folder);
  }

  test('🎯a folder made holding a row holds it in every linked cut', () {
    folderHolding('B');
    final folder = s.activeLayer!.name;

    expect(rowsOf(here), ['A', '$folder/B', folder, 'C']);
    expect(rowsOf(there), ['A', 'C', '$folder/B', folder]);
    for (final cut in [here, there]) {
      expect(folderStructureProblem(cutOf(cut).layers), isNull);
    }

    s.undo();
    expect(rowsOf(here), ['A', 'B', 'C']);
    expect(rowsOf(there), ['A', 'C', 'B']);
  });

  test('🎯…and a row dragged into it is in it in every one, and out of it '
      'as it is dragged out', () {
    folderHolding('B');
    final folder = s.activeLayer!;
    final into = '${folder.name}/A';

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed('A').id))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.id == folder.id),
        folder.id,
      )
      ..endLayerRowDrag();
    for (final cut in [here, there]) {
      expect(rowsOf(cut), contains(into));
      expect(folderStructureProblem(cutOf(cut).layers), isNull);
    }

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed('A').id))
      ..updateLayerRowDrag(s.layers, 0)
      ..endLayerRowDrag();
    for (final cut in [here, there]) {
      expect(rowsOf(cut), contains('A'));
      expect(folderStructureProblem(cutOf(cut).layers), isNull);
    }
  });
}
