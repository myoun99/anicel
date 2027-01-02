import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_mount.dart'
    show LayerAttachment;
import 'package:anicel/src/models/attached_layer_resolve.dart'
    show attachedRowAsShown;
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/editing/rows_left_by_a_delete.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;

import '../../helpers/attached_run.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Two linked cuts may keep their rows in folders and attach groups of their
/// own (겸용 변경 pairs the rows and moves none). Whatever is done in one of
/// them, each cut's rows stand whole ([rowsStandWhole]): a folder right above
/// what it holds, an attach group in one run with no other row in it.
///
/// ↩️What was done in one was laid in the other by the row below it alone: a
/// row pasted past a group stood in the middle of the other cut's, which had
/// a row more; an empty folder let go on a row took the other cut's rows of
/// it into the group as they were (01-01, the save's random hands).
void main() {
  late EditorSessionManager s;
  late CutId here;
  late CutId there;

  Cut cutOf(CutId id) => s.activeTrack.cuts.firstWhere((cut) => cut.id == id);

  /// The drawing rows and folders of [cut], bottom to top: `folder/row>base`.
  List<String> rowsOf(CutId cut) {
    final layers = cutOf(cut).layers;
    return [
      for (final row in layers)
        if (row.kind == LayerKind.animation || row.kind == LayerKind.folder)
          [
            if (layers.byId(row.folderId ?? row.id) case final folder?
                when folder.id != row.id)
              '${folder.name}/',
            row.name,
            if (row.attachedToLayerId case final base?)
              '>${layers.byId(base)?.name}',
          ].join(),
    ];
  }

  Layer rowNamed(String name, {CutId? of}) =>
      cutOf(of ?? here).layers.firstWhere((row) => row.name == name);

  /// [cut] with its rows as [said], bottom to top, each as [rowsOf] says it —
  /// a rider on the side of its base it stands on.
  void stand(CutId cut, List<String> said) {
    final layers = cutOf(cut).layers;
    LayerId? id(String? name) =>
        layers.where((row) => row.name == name).firstOrNull?.id;
    final rows = [
      for (final row in said)
        RegExp(r'^(?:(.+)/)?([^>]+)(?:>(.+))?$').firstMatch(row)!,
    ];
    final names = [for (final row in rows) row[2]!];
    s.repository.setCutLayers(
      cutId: cut,
      layers: [
        for (final (at, row) in rows.indexed)
          layers
              .byId(id(row[2])!)!
              .copyWith(
                folderId: id(row[1]),
                attachedToLayerId: id(row[3]),
                attachedPlacement:
                    row[3] != null && at < names.indexOf(row[3]!)
                    ? AttachedPlacement.below
                    : AttachedPlacement.above,
              ),
        for (final row in layers)
          if (!names.contains(row.name)) row,
      ],
    );
    expect(rowsOf(cut).take(said.length), said, reason: '⛔전제');
    expect(rowsStandWhole(cutOf(cut).layers), isTrue, reason: '⛔전제');
  }

  void letGoOn(String held, String onto, {List<String> beside = const []}) {
    s.rowSelection.value = [
      for (final name in [held, ...beside]) LayerRowAddress(rowNamed(name).id),
    ];
    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed(held).id))
      ..updateLayerRowDropOnRow(
        s.layers,
        s.layers.indexWhere((row) => row.name == onto),
        rowNamed(onto).id,
      )
      ..endLayerRowDrag();
  }

  /// The rows both cuts are left with, each whole, and an undo that has them
  /// as they were.
  void expectLeft(
    void Function() act, {
    required List<String> inThisCut,
    required List<String> inTheOther,
  }) {
    final was = [for (final cut in [here, there]) rowsOf(cut)];
    act();
    expect(rowsOf(here), inThisCut);
    expect(rowsOf(there), inTheOther);
    for (final cut in [here, there]) {
      expect(rowsStandWhole(cutOf(cut).layers), isTrue);
    }
    s.undo();
    expect([for (final cut in [here, there]) rowsOf(cut)], was);
  }

  setUp(() {
    s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    for (final kind in [
      LayerKind.animation,
      LayerKind.animation,
      LayerKind.animation,
      LayerKind.folder,
      LayerKind.folder,
    ]) {
      s.rowSelection.value = const [];
      s.selectLayer(s.layers.lastWhere((row) => row.folderId == null).id);
      s.layerStack.addLayerOfKind(kind);
    }
    here = s.requireActiveCut.id;
    stand(here, ['A', 'B', 'C', 'D', 'Folder 1', 'Folder 2']);
    s.cutVerbs.createLinkedCutFromActiveCut();
    there = s.requireActiveCut.id;
    s.selectCut(here);
    expect(rowsOf(there), rowsOf(here), reason: '⛔전제');
  });

  group('a row put past a group here goes past it there, where one row more '
      'rides', () {
    const more = ['A', 'B>A', 'C>A'];
    setUp(() {
      stand(here, ['A', 'B>A', 'C', 'D']);
      stand(there, ['A', 'B>A', 'C>A', 'D']);
      s.selectLayer(rowNamed('B').id);
    });

    test('🎯added', () {
      expectLeft(
        () => s.layerStack.addLayerOfKind(LayerKind.animation),
        inThisCut: ['A', 'B>A', 'E', 'C', 'D', 'Folder 1', 'Folder 2'],
        inTheOther: [...more, 'E', 'D', 'Folder 1', 'Folder 2'],
      );
    });

    test('🎯pasted linked', () {
      copyRowsWithThePill(s, [rowNamed('D').id]);
      expectLeft(
        () => pasteLinkedWithThePill(s),
        inThisCut: ['A', 'B>A', 'D', 'C', 'D', 'Folder 1', 'Folder 2'],
        inTheOther: [...more, 'D', 'D', 'Folder 1', 'Folder 2'],
      );
    });

    test('🎯dragged', () {
      expectLeft(
        () => s.layerRowDragVerbs
          ..beginLayerRowDrag(LayerRowSubject(rowNamed('D').id))
          ..updateLayerRowDrag(s.layers, 2)
          ..endLayerRowDrag(),
        inThisCut: ['A', 'B>A', 'D', 'C', 'Folder 1', 'Folder 2'],
        inTheOther: [...more, 'D', 'Folder 1', 'Folder 2'],
      );
    });
  });

  test('🎯a row pasted linked on a base goes past what rides it, here too', () {
    stand(here, ['A', 'B>A', 'C', 'D']);
    stand(there, ['A', 'B>A', 'C>A', 'D']);
    copyRowsWithThePill(s, [rowNamed('D').id]);
    s.selectLayer(rowNamed('A').id);

    expectLeft(
      () => pasteLinkedWithThePill(s),
      inThisCut: ['A', 'B>A', 'D', 'C', 'D', 'Folder 1', 'Folder 2'],
      inTheOther: ['A', 'B>A', 'C>A', 'D', 'D', 'Folder 1', 'Folder 2'],
    );
  });

  test('🎯a base dragged here takes the rows that ride it there', () {
    stand(here, ['A', 'B>A', 'C', 'D']);
    stand(there, ['A', 'C>A', 'B>A', 'D']);

    expectLeft(
      () => s.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(rowNamed('A').id))
        ..updateLayerRowDrag(s.layers, 4)
        ..endLayerRowDrag(),
      inThisCut: ['C', 'D', 'A', 'B>A', 'Folder 1', 'Folder 2'],
      inTheOther: ['D', 'A', 'C>A', 'B>A', 'Folder 1', 'Folder 2'],
    );
  });

  test('🎯a base put in a folder takes the rows that ride it there into it, '
      'and the folder that files some of them as it is', () {
    stand(here, ['A', 'B>A', 'Folder 1/C', 'Folder 1', 'D']);
    stand(there, [
      'A',
      'D>A',
      'Folder 2/B>A',
      'Folder 2',
      'Folder 1/C',
      'Folder 1',
    ]);

    expectLeft(
      () => letGoOn('A', 'Folder 1'),
      inThisCut: [
        'Folder 1/C',
        'Folder 1/A',
        'Folder 1/B>A',
        'Folder 1',
        'D',
        'Folder 2',
      ],
      inTheOther: [
        'Folder 1/C',
        'Folder 1/A',
        'Folder 1/D>A',
        'Folder 2/B>A',
        'Folder 1/Folder 2',
        'Folder 1',
      ],
    );
  });

  test('🎯an empty folder let go on a row rides it, and one that holds rows '
      'there stands past the group with them', () {
    stand(here, ['A', 'B>A', 'C', 'D', 'Folder 1']);
    stand(there, ['A', 'B>A', 'D', 'Folder 1/C', 'Folder 1']);

    expectLeft(
      () => letGoOn('Folder 1', 'A'),
      inThisCut: ['A', 'Folder 1>A', 'B>A', 'C', 'D', 'Folder 2'],
      inTheOther: ['A', 'B>A', 'Folder 1/C', 'Folder 1', 'D', 'Folder 2'],
    );
  });

  test('🎯a row put in a folder stands past the group whose rows that folder '
      'files there', () {
    stand(here, ['A', 'B', 'Folder 1/C', 'Folder 1']);
    stand(there, ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2']);

    expectLeft(
      () => letGoOn('D', 'Folder 1'),
      inThisCut: ['A', 'B', 'Folder 1/C', 'Folder 1/D', 'Folder 1', 'Folder 2'],
      inTheOther: ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2'],
    );
  });

  test('🎯a rider put in the folder that files its base\'s rows stands at the '
      'group\'s end where the folder holds others there', () {
    stand(here, ['A', 'B>A', 'Folder 1/C>A', 'Folder 1', 'D']);
    stand(there, ['A', 'C>A', 'B>A', 'Folder 1/D', 'Folder 1']);

    expectLeft(
      () => letGoOn('B', 'Folder 1'),
      inThisCut: [
        'A',
        'Folder 1/C>A',
        'Folder 1/B>A',
        'Folder 1',
        'D',
        'Folder 2',
      ],
      inTheOther: ['A', 'C>A', 'B>A', 'Folder 1/D', 'Folder 1', 'Folder 2'],
    );
  });

  test('🎯a row let go of its base from the menu leaves the group there, '
      'where that goes on past it', () {
    stand(here, ['A', 'B>A', 'C', 'D']);
    stand(there, ['A', 'B>A', 'C>A', 'D']);
    s.selectLayer(rowNamed('B').id);

    expectLeft(
      s.folders.detachRows,
      inThisCut: ['A', 'B', 'C', 'D', 'Folder 1', 'Folder 2'],
      inTheOther: ['A', 'C>A', 'B', 'D', 'Folder 1', 'Folder 2'],
    );
  });

  test('🎯a row let go in a group\'s folder that is in no other cut rides the '
      'base there too, in no folder', () {
    const rows = ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2'];
    stand(here, rows);
    stand(there, rows);
    final folder = rowNamed('Folder 1').id;
    s.repository.updateProject(
      (project) => project.copyWith(
        linkRegistry: LayerLinkRegistry(
          groups: [
            for (final link in project.linkRegistry.groups)
              if (!link.members.any((row) => row.layerId == folder)) link,
          ],
        ),
      ),
    );

    expectLeft(
      () => letGoOn('D', 'B'),
      inThisCut: [
        'A',
        'Folder 1/B>A',
        'Folder 1/D>A',
        'Folder 1',
        'C',
        'Folder 2',
      ],
      inTheOther: [
        'A',
        'Folder 1/B>A',
        'Folder 1',
        'D>A',
        'C',
        'Folder 2',
      ],
    );
  });

  test('🎯a folder let go in a group takes its rows along here; there, where '
      'it holds another too, its row goes to the base without it', () {
    stand(here, ['Folder 1/D', 'Folder 1', 'B', 'Folder 2/A', 'Folder 2', 'C']);
    stand(there, [
      'Folder 1/C',
      'Folder 1/D',
      'Folder 1',
      'B',
      'Folder 2/A',
      'Folder 2',
    ]);

    expectLeft(
      () => letGoOn('Folder 1', 'A'),
      inThisCut: [
        'B',
        'Folder 1/D>A',
        'Folder 2/Folder 1',
        'Folder 2/A',
        'Folder 2',
        'C',
      ],
      inTheOther: [
        'B',
        'Folder 1/C',
        'Folder 2/Folder 1',
        'Folder 2/D>A',
        'Folder 2/A',
        'Folder 2',
      ],
    );
  });

  test('🎯a base put in a folder that files what rides it there stays as it '
      'is there', () {
    stand(here, ['A', 'B>A', 'Folder 1/C', 'Folder 1']);
    stand(there, ['A', 'Folder 1/B>A', 'Folder 1', 'C']);

    expectLeft(
      () => letGoOn('A', 'Folder 1'),
      inThisCut: [
        'Folder 1/C',
        'Folder 1/A',
        'Folder 1/B>A',
        'Folder 1',
        'D',
        'Folder 2',
      ],
      inTheOther: ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2'],
    );
  });

  test('🎯a row let go on a base lets go of the empty folder that rides it '
      'there: no row rides one that rides', () {
    stand(here, ['A', 'B', 'C', 'Folder 1', 'D', 'Folder 2']);
    stand(there, ['A', 'B', 'C', 'Folder 1>C', 'D', 'Folder 2']);

    expectLeft(
      () => letGoOn('C', 'A'),
      inThisCut: ['A', 'C>A', 'B', 'Folder 1', 'D', 'Folder 2'],
      inTheOther: ['A', 'C>A', 'B', 'Folder 1', 'D', 'Folder 2'],
    );
  });

  test('🎯a folder let go on a base the other cut has none of stays on its '
      'side of the one its row rides there', () {
    const rows = ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2'];
    stand(here, rows);
    stand(there, rows);
    final base = rowNamed('C').id;
    s.repository.updateProject(
      (project) => project.copyWith(
        linkRegistry: LayerLinkRegistry(
          groups: [
            for (final link in project.linkRegistry.groups)
              if (!link.members.any((row) => row.layerId == base)) link,
          ],
        ),
      ),
    );

    expectLeft(
      () => letGoOn('Folder 1', 'C'),
      inThisCut: ['A', 'Folder 1/B>C', 'Folder 1', 'C', 'D', 'Folder 2'],
      inTheOther: rows,
    );
  });

  test('🎯a row let go on a base in a folder goes to its side of it there, '
      'where it is in none and stood on the other', () {
    stand(here, ['B', 'Folder 1/A', 'Folder 1', 'C', 'D', 'Folder 2']);
    stand(there, ['A', 'B', 'C', 'Folder 1>C', 'D', 'Folder 2']);

    expectLeft(
      () => letGoOn('Folder 1', 'B'),
      inThisCut: ['B', 'Folder 1/A>B', 'Folder 1', 'C', 'D', 'Folder 2'],
      inTheOther: ['B', 'A>B', 'C', 'Folder 1>C', 'D', 'Folder 2'],
    );
  });

  test('🎯a folder of a base\'s rows let go on it goes under it there too, '
      'with the rows it holds', () {
    const rows = ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2'];
    const under = ['Folder 1/B>A', 'Folder 1', 'A', 'C', 'D', 'Folder 2'];
    stand(here, rows);
    stand(there, rows);

    expectLeft(
      () => letGoOn('Folder 1', 'A'),
      inThisCut: under,
      inTheOther: under,
    );
  });

  test('🎯and says it is under it, where it rides the base by itself there',
      () {
    stand(here, ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D', 'Folder 2']);
    stand(there, ['A', 'Folder 1/B>A', 'Folder 1>A', 'C', 'D', 'Folder 2']);

    expectLeft(
      () => letGoOn('Folder 1', 'A'),
      inThisCut: ['Folder 1/B>A', 'Folder 1', 'A', 'C', 'D', 'Folder 2'],
      inTheOther: ['Folder 1/B>A', 'Folder 1>A', 'A', 'C', 'D', 'Folder 2'],
    );
  });

  test('a folder let go on another base with the rows it files says the side '
      'it stands on of the one it rode, for when it holds none', () {
    for (final cut in [here, there]) {
      stand(cut, ['A', 'B', 'Folder 1/C>B', 'Folder 1>B', 'D', 'Folder 2']);
    }
    const left = ['A', 'Folder 1/C>A', 'Folder 1>B', 'B', 'D', 'Folder 2'];

    letGoOn('Folder 1', 'A');

    for (final cut in [here, there]) {
      expect(rowsOf(cut), left);
      expect(
        rowNamed('Folder 1', of: cut).attachedPlacement,
        AttachedPlacement.below,
      );
    }
  });

  test('🎯a row moved takes along none there that stands apart from its base '
      'of its own', () {
    for (final cut in [here, there]) {
      stand(cut, ['A', 'B', 'C', 'D']);
    }
    s.repository.updateLayer(
      layerId: rowNamed('D', of: there).id,
      update: (row) =>
          row.copyWith(attachedToLayerId: rowNamed('A', of: there).id),
    );

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed('B').id))
      ..updateLayerRowDrag(s.layers, 3)
      ..endLayerRowDrag();

    expect(rowsOf(here).take(4), ['A', 'C', 'B', 'D']);
    expect(rowsOf(there).take(4), ['A', 'C', 'B', 'D>A']);
  });

  test('a row moves there too where the base it rode there is gone', () {
    stand(here, ['A', 'B', 'C', 'D']);
    stand(there, ['A', 'B', 'C', 'D']);
    s.repository.updateLayer(
      layerId: rowNamed('A', of: there).id,
      update: (row) => row.copyWith(attachedToLayerId: const LayerId('gone')),
    );

    s.layerRowDragVerbs
      ..beginLayerRowDrag(LayerRowSubject(rowNamed('A').id))
      ..updateLayerRowDrag(s.layers, 3)
      ..endLayerRowDrag();

    for (final cut in [here, there]) {
      expect(
        [for (final name in rowsOf(cut).take(3)) name.split('>').first],
        ['B', 'C', 'A'],
      );
    }
  });

  group('a row stays on its side of the base there:', () {
    test('🎯carried onto one that rides above here and below there', () {
      stand(here, ['A', 'B>A', 'C', 'D']);
      stand(there, ['B>A', 'A', 'C', 'D']);

      expectLeft(
        () => letGoOn('C', 'B'),
        inThisCut: ['A', 'B>A', 'C>A', 'D', 'Folder 1', 'Folder 2'],
        inTheOther: ['B>A', 'A', 'C>A', 'D', 'Folder 1', 'Folder 2'],
      );
    });

    test('🎯dragged among those below it', () {
      stand(here, ['B>A', 'C>A', 'D>A', 'A']);
      stand(there, ['C>A', 'B>A', 'D>A', 'A']);

      expectLeft(
        () => s.layerRowDragVerbs
          ..beginLayerRowDrag(LayerRowSubject(rowNamed('C').id))
          ..updateLayerRowDrag(s.layers, 3)
          ..endLayerRowDrag(),
        inThisCut: ['B>A', 'D>A', 'C>A', 'A', 'Folder 1', 'Folder 2'],
        inTheOther: ['B>A', 'D>A', 'C>A', 'A', 'Folder 1', 'Folder 2'],
      );
    });
  });

  group('a base deleted here', () {
    test('🎯leaves the folder that files its rows here, where that holds '
        'another row there', () {
      stand(here, ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D']);
      stand(there, ['A', 'B>A', 'Folder 1/C', 'Folder 1', 'D']);
      s.selectLayer(rowNamed('A').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['Folder 1', 'C', 'D', 'Folder 2'],
        inTheOther: ['Folder 1/C', 'Folder 1', 'D', 'Folder 2'],
      );
    });

    test('🎯lets go of a row that rides it there and none here', () {
      stand(here, ['A', 'B>A', 'C', 'D']);
      stand(there, ['A', 'B>A', 'C>A', 'D']);
      s.selectLayer(rowNamed('A').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['C', 'D', 'Folder 1', 'Folder 2'],
        inTheOther: ['C', 'D', 'Folder 1', 'Folder 2'],
      );
    });

    test('🎯leaves the folder that files its rows there and none here', () {
      stand(here, ['A', 'B>A', 'C', 'D', 'Folder 1']);
      stand(there, ['A', 'Folder 1/B>A', 'Folder 1', 'C', 'D']);
      s.selectLayer(rowNamed('A').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['C', 'D', 'Folder 1', 'Folder 2'],
        inTheOther: ['Folder 1', 'C', 'D', 'Folder 2'],
      );
    });

    test('🎯lets go of a row that rides, there alone, a row that goes with '
        'it', () {
      stand(here, ['A', 'B>A', 'C', 'D']);
      stand(there, ['A', 'B', 'C>B', 'D']);
      s.selectLayer(rowNamed('A').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['C', 'D', 'Folder 1', 'Folder 2'],
        inTheOther: ['C', 'D', 'Folder 1', 'Folder 2'],
      );
    });

    test('🎯leaves a row that rides it there the drawings it is seen with', () {
      stand(here, ['A', 'B', 'C', 'D']);
      s.repository.setCutLayers(
        cutId: there,
        layers: [
          for (final row in cutOf(there).layers)
            row.copyWith(timeline: rowNamed(row.name).timeline),
        ],
      );
      final (b, c) = (rowNamed('B', of: there), rowNamed('C', of: there));
      final cel = c.frames.single.id;
      s.repository.setLayerAttachment(
        layerId: c.id,
        attachment: LayerAttachment(
          attachedToLayerId: b.id,
          placement: AttachedPlacement.above,
          mode: AttachedMode.synced,
          timeline: const {},
          baseFrameLinks: {b.frames.single.id: cel},
        ),
      );
      Iterable<FrameId?> shown() => attachedRowAsShown(
        rowNamed('C', of: there),
        cutOf(there).layers,
      ).timeline.values.map((block) => block.frameId);
      expect(shown(), [cel], reason: '⛔전제');

      s.selectLayer(rowNamed('B').id);
      s.layerVerbs.deleteActiveLayer();

      expect(shown(), [cel]);
    });
  });

  test('🎯a rider deleted here lets go of what rides it there', () {
    stand(here, ['A', 'B>A', 'C', 'D']);
    stand(there, ['A', 'B', 'C>B', 'D']);
    s.selectLayer(rowNamed('B').id);

    expectLeft(
      s.layerVerbs.deleteActiveLayer,
      inThisCut: ['A', 'C', 'D', 'Folder 1', 'Folder 2'],
      inTheOther: ['A', 'C', 'D', 'Folder 1', 'Folder 2'],
    );
  });

  test('🎯a folder deleted here with what it holds lets out what it holds '
      'there alone', () {
    stand(here, ['A', 'Folder 1/B', 'Folder 1', 'C', 'D']);
    stand(there, ['A', 'B', 'Folder 1/C', 'Folder 1', 'D']);
    s.selectLayer(rowNamed('Folder 1').id);

    expectLeft(
      s.layerVerbs.deleteActiveLayer,
      inThisCut: ['A', 'C', 'D', 'Folder 2'],
      inTheOther: ['A', 'C', 'D', 'Folder 2'],
    );
  });

  group('the last row of a folder in a group deleted here', () {
    test('🎯takes the folder with it, where that is empty there too', () {
      const rows = ['A', 'Folder 1/B>A', 'Folder 1', 'C>A', 'D'];
      stand(here, rows);
      stand(there, rows);
      s.selectLayer(rowNamed('B').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['A', 'C>A', 'D', 'Folder 2'],
        inTheOther: ['A', 'C>A', 'D', 'Folder 2'],
      );
    });

    test('🎯leaves it in the group, where it holds another there', () {
      stand(here, ['A', 'Folder 1/B>A', 'Folder 1', 'C>A', 'D']);
      stand(there, ['A', 'B>A', 'C>A', 'Folder 1/D', 'Folder 1']);
      s.selectLayer(rowNamed('B').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['A', 'Folder 1>A', 'C>A', 'D', 'Folder 2'],
        inTheOther: ['A', 'C>A', 'Folder 1/D', 'Folder 1', 'Folder 2'],
      );
    });
  });

  group('a row deleted here leaves as it was', () {
    test('🎯the folder that still files another of its base', () {
      stand(here, ['A', 'Folder 1/B>A', 'Folder 1/C>A', 'Folder 1', 'D']);
      stand(there, ['A', 'B>A', 'C', 'D']);
      s.selectLayer(rowNamed('B').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['A', 'Folder 1/C>A', 'Folder 1', 'D', 'Folder 2'],
        inTheOther: ['A', 'C', 'D', 'Folder 1', 'Folder 2'],
      );
    });

    test('🎯an empty folder that rides beside it', () {
      stand(here, ['A', 'Folder 1>A', 'B>A', 'C', 'D']);
      stand(there, ['A', 'B>A', 'Folder 1', 'C', 'D']);
      s.selectLayer(rowNamed('B').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['A', 'Folder 1>A', 'C', 'D', 'Folder 2'],
        inTheOther: ['A', 'Folder 1', 'C', 'D', 'Folder 2'],
      );
    });

    test('🎯an empty folder that rides beside it in every cut', () {
      const rows = ['A', 'Folder 1>A', 'B>A', 'C', 'D'];
      stand(here, rows);
      stand(there, rows);
      s.selectLayer(rowNamed('B').id);

      expectLeft(
        s.layerVerbs.deleteActiveLayer,
        inThisCut: ['A', 'Folder 1>A', 'C', 'D', 'Folder 2'],
        inTheOther: ['A', 'Folder 1>A', 'C', 'D', 'Folder 2'],
      );
    });
  });

  test('🎯of two folders left empty, one in the other, the outer one rides '
      'the base and the inner one is in it', () {
    stand(here, [
      'A',
      'Folder 1/B>A',
      'Folder 2/Folder 1',
      'Folder 2',
      'C',
      'D',
    ]);
    stand(there, [
      'A',
      'B>A',
      'Folder 1/C>A',
      'Folder 2/Folder 1',
      'Folder 2',
      'D',
    ]);
    s.selectLayer(rowNamed('B').id);

    expectLeft(
      s.layerVerbs.deleteActiveLayer,
      inThisCut: ['A', 'Folder 2/Folder 1', 'Folder 2>A', 'C', 'D'],
      inTheOther: [
        'A',
        'Folder 1/C>A',
        'Folder 2/Folder 1',
        'Folder 2',
        'D',
      ],
    );
  });

  group('a folder dissolved here lets an empty one out of it', () {
    void dissolve() => s.folders.dissolveFolder(rowNamed('Folder 1').id);

    test('🎯to ride the base whose rows it filed', () {
      stand(here, [
        'A',
        'Folder 1/Folder 2',
        'Folder 1/B>A',
        'Folder 1',
        'C',
        'D',
      ]);
      stand(there, [
        'A',
        'B>A',
        'Folder 1/Folder 2',
        'Folder 1',
        'C',
        'D',
      ]);

      expectLeft(
        dissolve,
        inThisCut: ['A', 'Folder 2>A', 'B>A', 'C', 'D'],
        inTheOther: ['A', 'B>A', 'Folder 2', 'C', 'D'],
      );
    });

    test('🎯to ride the base it filed rows of there', () {
      stand(here, ['A', 'B>A', 'Folder 1/Folder 2', 'Folder 1', 'C', 'D']);
      stand(there, [
        'Folder 1/Folder 2',
        'Folder 1/B>A',
        'Folder 1',
        'A',
        'C',
        'D',
      ]);

      expectLeft(
        dissolve,
        inThisCut: ['A', 'B>A', 'Folder 2', 'C', 'D'],
        inTheOther: ['Folder 2>A', 'B>A', 'A', 'C', 'D'],
      );
      expect(
        rowNamed('Folder 2', of: there).attachedToLayerId,
        isNull,
        reason: 'the undo lets it go again',
      );
    });

    test('🎯to ride the base it rode itself', () {
      const rows = ['A', 'Folder 1/Folder 2', 'Folder 1>A', 'B>A', 'C', 'D'];
      stand(here, rows);
      stand(there, rows);

      expectLeft(
        dissolve,
        inThisCut: ['A', 'Folder 2>A', 'B>A', 'C', 'D'],
        inTheOther: ['A', 'Folder 2>A', 'B>A', 'C', 'D'],
      );
    });
  });

  group('a folder a drag leaves empty among a base\'s rows rides it', () {
    test('🎯where the last it held is carried off', () {
      const rows = ['A', 'Folder 1/B>A', 'Folder 1', 'C>A', 'D', 'Folder 2'];
      stand(here, rows);
      stand(there, rows);

      const left = ['A', 'Folder 1>A', 'C>A', 'B>D', 'D', 'Folder 2'];
      expectLeft(
        () {
          letGoOn('B', 'D');
          expect(
            rowNamed('Folder 1').attachedPlacement,
            AttachedPlacement.above,
          );
        },
        inThisCut: left,
        inTheOther: left,
      );
    });

    test('🎯where the folder it held is carried off with the last', () {
      const rows = [
        'C>A',
        'Folder 2/B>A',
        'Folder 1/Folder 2',
        'Folder 1',
        'A',
        'D',
      ];
      stand(here, rows);
      stand(there, rows);

      const left = ['C>A', 'Folder 1>A', 'A', 'Folder 2/B>D', 'Folder 2', 'D'];
      expectLeft(
        () {
          letGoOn('Folder 2', 'D');
          expect(
            rowNamed('Folder 1').attachedPlacement,
            AttachedPlacement.below,
          );
        },
        inThisCut: left,
        inTheOther: left,
      );
      expect(rowNamed('Folder 1').attachedToLayerId, isNull);
    });

    test('🎯where rows from both sides of it are let go on a base', () {
      const rows = ['A', 'Folder 1', 'B', 'C', 'D', 'Folder 2'];
      stand(here, rows);
      stand(there, rows);

      expectLeft(
        () => letGoOn('A', 'D', beside: ['B']),
        inThisCut: ['C', 'A>D', 'Folder 1>D', 'B>D', 'D', 'Folder 2'],
        inTheOther: ['C', 'Folder 1', 'A>D', 'B>D', 'D', 'Folder 2'],
      );
    });

    test('and one that holds a row is none of them', () {
      // No hand leaves a group so; the rows are written where they stand.
      void write(List<String> names, {required bool filed}) {
        stand(here, ['Folder 1/C', 'Folder 1', 'A>D', 'D', 'B', 'Folder 2']);
        s.repository.setCutLayers(
          cutId: here,
          layers: [
            for (final name in names)
              if (name == 'C' && !filed)
                rowNamed(name).copyWith(folderId: null)
              else
                rowNamed(name),
          ],
        );
      }

      List<FolderLeftEmpty> among() => emptyFoldersAmongAGroup(
        s.repository.requireProject(),
        cuts: [here],
      );

      write(['A', 'C', 'Folder 1', 'D', 'B', 'Folder 2'], filed: true);
      expect(among(), isEmpty);

      write(['C', 'A', 'Folder 1', 'D', 'B', 'Folder 2'], filed: false);
      expect(among(), [
        (
          cutId: here,
          layerId: rowNamed('Folder 1').id,
          base: rowNamed('D').id,
          side: AttachedPlacement.below,
        ),
      ]);
    });

    test('and one left at the end of them stays as it was', () {
      const rows = ['A', 'C>A', 'Folder 1/B>A', 'Folder 1', 'D', 'Folder 2'];
      stand(here, rows);
      stand(there, rows);

      const left = ['A', 'C>A', 'Folder 1', 'B>D', 'D', 'Folder 2'];
      expectLeft(
        () => letGoOn('B', 'D'),
        inThisCut: left,
        inTheOther: left,
      );
    });
  });

  test('🎯a base deleted goes with a folder inside the one that files its '
      'rows', () {
    const rows = [
      'A',
      'Folder 1/B>A',
      'Folder 1/Folder 2',
      'Folder 1',
      'C',
      'D',
    ];
    stand(here, rows);
    stand(there, rows);
    s.selectLayer(rowNamed('A').id);

    expectLeft(
      s.layerVerbs.deleteActiveLayer,
      inThisCut: ['C', 'D'],
      inTheOther: ['C', 'D'],
    );
  });

  test('🎯a row carried from one base to another stands right above that one '
      'there too, under what rides it there alone', () {
    stand(here, ['A', 'B', 'C>B', 'D']);
    stand(there, ['A', 'D>A', 'B', 'C>B']);

    expectLeft(
      () => letGoOn('C', 'A'),
      inThisCut: ['A', 'C>A', 'B', 'D', 'Folder 1', 'Folder 2'],
      inTheOther: ['A', 'C>A', 'D>A', 'B', 'Folder 1', 'Folder 2'],
    );
  });
}
