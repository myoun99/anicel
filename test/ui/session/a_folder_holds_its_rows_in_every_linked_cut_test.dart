import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart'
    show attachedGroupMembers;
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

import '../../helpers/a_session_of_painted_rows.dart' show mirrorsOn;
import '../../helpers/attached_run.dart';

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

  test('🎯a folder dragged into another keeps what it holds in every one', () {
    folderHolding('B');
    final inner = s.activeLayer!;
    folderHolding('C');
    final outer = s.activeLayer!;

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(inner.id))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.id == outer.id),
        outer.id,
      )
      ..endLayerRowDrag();

    for (final cut in [here, there]) {
      expect(
        rowsOf(cut),
        containsAll([
          '${inner.name}/B',
          '${outer.name}/${inner.name}',
          '${outer.name}/C',
        ]),
      );
      expect(folderStructureProblem(cutOf(cut).layers), isNull);
    }
  });

  group('of two cuts whose folders hold other rows', () {
    late Layer inner;
    late Layer outer;

    /// The rows of [cut] as named, bottom to top, each in the folder said.
    void stand(CutId cut, List<(String, Layer?)> rows) {
      final layers = cutOf(cut).layers;
      Layer row(String name) => layers.firstWhere((row) => row.name == name);
      s.repository.setCutLayers(
        cutId: cut,
        layers: [
          for (final (name, folder) in rows)
            row(name).copyWith(
              folderId: folder == null ? null : row(folder.name).id,
            ),
          for (final each in layers)
            if (!rows.any((row) => row.$1 == each.name)) each,
        ],
      );
      expect(folderStructureProblem(cutOf(cut).layers), isNull);
    }

    void putInnerIntoOuter() {
      s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(inner.id))
        ..updateLayerRowDropOnRow(
          s.layers,
          s.layers.indexWhere((row) => row.id == outer.id),
          outer.id,
        )
        ..endLayerRowDrag();
      expect(rowsOf(here), contains('${outer.name}/${inner.name}'));
    }

    setUp(() {
      folderHolding('B');
      inner = s.activeLayer!;
      folderHolding('C');
      outer = s.activeLayer!;
    });

    test('🎯a folder goes into another in every one, each with what it holds '
        'there', () {
      stand(there, [
        ('B', null),
        ('A', inner),
        (inner.name, null),
        ('C', outer),
        (outer.name, null),
      ]);

      putInnerIntoOuter();

      expect(rowsOf(there), [
        'B',
        '${outer.name}/C',
        '${inner.name}/A',
        '${outer.name}/${inner.name}',
        outer.name,
      ]);
    });

    test('🎯and stays where it is in the one that has the other inside it', () {
      final was = [
        ('A', null),
        ('B', inner),
        ('C', outer),
        (outer.name, inner),
        (inner.name, null),
      ];
      stand(there, was);
      final before = rowsOf(there);

      putInnerIntoOuter();

      expect(rowsOf(there), before);
    });

    test('🎯and a row it holds there goes out as it is put elsewhere with '
        'it', () {
      // Side by side here, one in the other there.
      stand(here, [
        ('A', null),
        ('B', null),
        (inner.name, null),
        ('C', outer),
        (outer.name, null),
      ]);
      s.rowSelection.value = [
        LayerRowAddress(rowNamed('B').id),
        LayerRowAddress(inner.id),
      ];

      putInnerIntoOuter();

      for (final cut in [here, there]) {
        expect(rowsOf(cut), [
          'A',
          for (final row in ['C', 'B', inner.name]) '${outer.name}/$row',
          outer.name,
        ]);
      }
    });

    test('🎯and stays in it as the two are moved among the rows they stand '
        'by', () {
      stand(here, [
        ('A', null),
        ('B', null),
        (inner.name, null),
        ('C', outer),
        (outer.name, null),
      ]);
      s.rowSelection.value = [
        LayerRowAddress(rowNamed('B').id),
        LayerRowAddress(inner.id),
      ];

      s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(inner.id))
        ..updateLayerRowDrag(s.layers, s.layers.length - 1)
        ..endLayerRowDrag();

      final below = ['A', '${outer.name}/C', outer.name];
      expect(rowsOf(here), [...below, 'B', inner.name]);
      expect(rowsOf(there), [...below, '${inner.name}/B', inner.name]);
    });

    test('🎯rows put in a folder one of them is in already are in it in '
        'every one', () {
      stand(here, [
        ('A', outer),
        ('B', inner),
        ('C', inner),
        (inner.name, outer),
        (outer.name, null),
      ]);
      stand(there, [
        ('A', null),
        ('C', inner),
        ('B', inner),
        (inner.name, outer),
        (outer.name, null),
      ]);
      s.rowSelection.value = [
        LayerRowAddress(rowNamed('A').id),
        LayerRowAddress(rowNamed('B').id),
      ];

      s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(rowNamed('B').id))
        ..updateLayerRowDropOnRow(
          s.layers,
          s.layers.indexWhere((row) => row.id == outer.id),
          outer.id,
        )
        ..endLayerRowDrag();

      for (final cut in [here, there]) {
        expect(rowsOf(cut), [
          '${inner.name}/C',
          for (final row in [inner.name, 'A', 'B']) '${outer.name}/$row',
          outer.name,
        ]);
      }
    });

    test('🎯a row moved within its folder stays in it in every one', () {
      for (final cut in [here, there]) {
        stand(cut, [
          ('A', outer),
          ('B', outer),
          ('C', outer),
          (outer.name, null),
          (inner.name, null),
        ]);
      }

      s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(rowNamed('A').id))
        ..updateLayerRowDrag(s.layers, 2)
        ..endLayerRowDrag();

      for (final cut in [here, there]) {
        expect(rowsOf(cut), [
          for (final row in ['B', 'A', 'C']) '${outer.name}/$row',
          outer.name,
          inner.name,
        ]);
      }
    });
  });

  test('🎯two rows moved together stand together in a cut that has one of '
      'them in a folder of its own', () {
    folderHolding('B');
    final folder = s.activeLayer!.name;
    // Here B is in none again.
    final rows = cutOf(here).layers;
    s.repository.setCutLayers(
      cutId: here,
      layers: [for (final row in rows) row.copyWith(folderId: null)],
    );
    expect(rowsOf(there), contains('$folder/B'), reason: '⛔전제');

    s.rowSelection.value = [
      LayerRowAddress(rowNamed('A').id),
      LayerRowAddress(rowNamed('B').id),
    ];
    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed('B').id))
      ..updateLayerRowDrag(s.layers, s.layers.length - 1)
      ..endLayerRowDrag();

    expect(rowsOf(here), [folder, 'C', 'A', 'B']);
    expect(rowsOf(there), ['C', 'A', 'B', folder]);
    expect(folderStructureProblem(cutOf(there).layers), isNull);
  });

  test('🎯rows dragged together move together in every one', () {
    folderHolding('C');
    final folder = s.activeLayer!;
    s.rowSelection.value = [
      LayerRowAddress(rowNamed('A').id),
      LayerRowAddress(rowNamed('B').id),
    ];

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed('B').id))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.id == folder.id),
        folder.id,
      )
      ..endLayerRowDrag();

    for (final cut in [here, there]) {
      expect(rowsOf(cut), [
        for (final row in ['C', 'A', 'B']) '${folder.name}/$row',
        folder.name,
      ]);
    }
  });

  test('🎯a row let go of its base stands out of the group in every one', () {
    mirrorsOn(s, rowNamed('B').id, 2);
    // The one with the other between it and the way out.
    final [_, inner, _] = attachedRun(rowNamed('B').id, cutOf(here).layers);
    s
      ..selectLayer(inner.id)
      ..folders.detachRows();

    for (final cut in [here, there]) {
      final rows = cutOf(cut).layers;
      final base = rows.firstWhere((row) => row.name == 'B').id;
      final group = attachedGroupMembers(base, rows);
      expect(group, hasLength(2), reason: '⛔전제: one still rides');
      expect(attachedRun(base, rows), hasLength(group.length));
    }
  });
}
