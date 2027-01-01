import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/attached_run.dart';

/// Every row of a cut let go on every other one and deleted, and every
/// folder taken away, in every cut of the open timeline: taken back, the
/// project is the one before it, and done again the one after it — whose
/// cuts' rows stand whole ([rowsStandWhole]).
///
/// Such a step is never its own cut's alone: a cut linked with it takes it along,
/// one made one with it in another timeline is it, and a row on the conte
/// moves in every cut of the track — what the conte's structure gives a cut,
/// or lets go of in one, no command of the step wrote.
///
/// ↩️A row carried out of a folder the structure had given the cut could not
/// be taken back: the undo threw (상담 2027-01-01). And where a cut had been
/// copied with the folder it was given, that folder taken away in one came
/// back in the other as another beside it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Every press [asked] makes of a session [build] laid: the project is
  /// taken back as it was, done again, and its rows stand whole.
  void takesBackEvery(
    String name,
    void Function(EditorSessionManager s) build,
    void Function(
      EditorSessionManager Function() session,
      void Function(String said, void Function() act) press,
    )
    asked,
  ) {
    test('🎯$name', () {
      var s = sessionOf(build);
      final wrong = <String>[];
      var done = 0;
      void press(String said, void Function() act) {
        final was = _projectOf(s);
        final steps = s.historyManager.undoCount;
        String? left;
        try {
          act();
          if (s.historyManager.undoCount == steps) {
            return;
          }
          done += 1;
          final then = _projectOf(s);
          for (final (at, cut) in s.activeTrack.cuts.indexed) {
            if (!rowsStandWhole(cut.layers)) {
              wrong.add('$said leaves the rows of cut $at apart');
            }
          }
          s.undo();
          if (_projectOf(s) != was) {
            left = 'is not taken back';
          }
          s.redo();
          if (left == null && _projectOf(s) != then) {
            left = 'is not done again';
          }
          s.undo();
        } on Object catch (error) {
          left = 'threw: $error';
        }
        if (left != null) {
          wrong.add('$said $left');
          s = sessionOf(build);
        }
      }

      asked(() => s, press);
      expect(done, greaterThan(10), reason: '⛔전제');
      expect(wrong, isEmpty);
    });
  }

  for (final MapEntry(key: name, value: build) in _cuts.entries) {
    takesBackEvery(name, build, (session, press) {
      for (var cut = 0; cut < session().activeTrack.cuts.length; cut += 1) {
        for (var held = 0; held < _rowsOf(session(), cut).length; held += 1) {
          final row = _rowsOf(session(), cut)[held];
          for (var onto = 0; onto < _rowsOf(session(), cut).length; onto += 1) {
            press(
              'in cut $cut, ${row.name} let go on '
              '${_rowsOf(session(), cut)[onto].name}',
              () => _letGo(session(), cut: cut, held: held, onto: onto),
            );
          }
          press('in cut $cut, ${row.name} deleted', () {
            final s = session()
              ..selectCut(session().activeTrack.cuts[cut].id);
            s.selectLayer(s.layers[held].id);
            if (s.layerVerbs.canDeleteActiveLayer) {
              s.layerVerbs.deleteActiveLayer();
            }
          });
          if (row.kind.groupsLayers) {
            press('in cut $cut, ${row.name} taken away', () {
              final s = session()
                ..selectCut(session().activeTrack.cuts[cut].id);
              s.folders.dissolveFolder(s.layers[held].id);
            });
          }
        }
      }
    });
  }

  takesBackEvery('two rows of a cut merged, a folder among those on a base', (
    s,
  ) {
    drawingRow(s, const [4]);
    _aFolderAmongThoseOnABase(s);
  }, (session, press) {
    final rows = _rowsOf(session(), 0);
    for (final (at, one) in rows.indexed) {
      for (final other in rows.skip(at + 1)) {
        // ⚠️None up into the direction row: its riders come apart from it
        // there (card a-row-rides-a-base-of-another-section).
        if (other.kind != LayerKind.instruction) {
          press('${one.name} merged with ${other.name}', () {
            final s = session();
            s.rowSelection.value = [
              for (final row in [one, other]) LayerRowAddress(row.id),
            ];
            if (s.layerMerging.planOfSelection() case final plan?) {
              expect(s.layerMerging.land(plan), isTrue);
            }
          });
        }
      }
    }
  });

  // Of rows chosen together the ones between go too, each with what it
  // carries alone: a base with its group, a folder with what it holds. And
  // where one of them stays in the group it rides, what stands between it
  // and the group rides there too.
  takesBackEvery('two rows of a cut chosen, in two linked cuts', (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    final under = drawingRow(s, const [4]);
    final base = drawingRow(s, const [4]);
    mirrorsOn(s, base, 2);
    int at(LayerId id) => s.layers.indexWhere((row) => row.id == id);
    _letGo(s, cut: 0, held: at(under), onto: at(base));
    _rowInAFolder(s);
    s.cutVerbs.createLinkedCutFromActiveCut();
  }, (session, press) {
    final rows = [for (final row in _rowsOf(session(), 0)) row.name];
    for (var held = 0; held < rows.length; held += 1) {
      for (var beside = 0; beside < rows.length; beside += 1) {
        if (beside < held) {
          press('${rows[beside]} deleted with ${rows[held]}', () {
            final s = session()..selectCut(session().activeTrack.cuts.first.id);
            s.rowSelection.value = [
              for (final at in [held, beside]) LayerRowAddress(s.layers[at].id),
            ];
            s.layerVerbs.deleteSelectedLayers();
          });
        }
        for (var onto = 0; onto < rows.length; onto += 1) {
          if (beside != held) {
            press(
              '${rows[held]} let go with ${rows[beside]} on ${rows[onto]}',
              () => _letGo(
                session(),
                cut: 0,
                held: held,
                beside: beside,
                onto: onto,
              ),
            );
          }
        }
      }
    }
  });
}

final _cuts = <String, void Function(EditorSessionManager s)>{
  'two cuts, a conte in each, and a folder alone on the one': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    groupTheActiveAttachIntoAFolder(s);
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
  },
  'two cuts, a conte in each': (s) {
    _rowsOnAConte(s);
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
  },
  'two cuts, a folder of its own alone on the conte of each': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    _folderAlone(s, 'one');
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
    _folderAlone(s, 'other');
  },
  'three cuts, the conte\'s folder made in the second': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    for (var more = 0; more < 2; more += 1) {
      s.cutVerbs.createCut();
      conteRow(s, const [2]);
    }
    s.selectCut(s.activeTrack.cuts[1].id);
    s.selectLayer(
      s.layers.firstWhere((row) => row.attachedToLayerId != null).id,
    );
    groupTheActiveAttachIntoAFolder(s);
  },
  'three cuts, the third a copy of one given the conte\'s folder': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    groupTheActiveAttachIntoAFolder(s);
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
    s.cutVerbs.duplicateActiveCut();
  },
  'three cuts, the third linked with one given the conte\'s folder': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    groupTheActiveAttachIntoAFolder(s);
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
    s.cutVerbs.createLinkedCutFromActiveCut();
  },
  'three cuts, two linked, then given the conte\'s folder': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
    s.cutVerbs.createLinkedCutFromActiveCut();
    s.selectCut(s.activeTrack.cuts.first.id);
    s.selectLayer(
      s.layers.firstWhere((row) => row.attachedToLayerId != null).id,
    );
    groupTheActiveAttachIntoAFolder(s);
  },
  'two cuts made linked, their rows in folders of their own': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    groupTheActiveAttachIntoAFolder(s);
    _rowInAFolder(s);
    s.cutVerbs.createCut();
    conteRow(s, const [2]);
    groupTheActiveRowIntoAFolder(s);
    _rowInAFolder(s);
    s.cutVerbs.convertActiveCutToLinked(s.activeTrack.cuts.first.id);
  },
  'two linked cuts': (s) {
    _rowsOnAConte(s);
    s.cutVerbs.createLinkedCutFromActiveCut();
  },
  'two linked cuts, a folder among those on a base': (s) {
    _aFolderAmongThoseOnABase(s);
    s.cutVerbs.createLinkedCutFromActiveCut();
  },
  'a cut in two timelines': (s) {
    _rowsOnAConte(s);
    s.cutClipboard.copy();
    s.timelineVerbs.addTimeline();
    s.cutClipboard.pasteLinked();
  },
  // What the structure gives the next cut is none of this one's turn.
  'a cut in two timelines, a row on its conte let go free since': (s) {
    mirrorsOn(s, conteRow(s, const [2]), 1);
    drawingRow(s, const [4]);
    s.cutClipboard.copy();
    s.timelineVerbs.addTimeline();
    s.cutClipboard.pasteLinked();
    SessionRowButtonPresses(s).toggleAttachSynced(
      s.layers.firstWhere((row) => row.attachedToLayerId != null).id,
    );
  },
};

/// A conte with a synced row on it and one in a folder there, a drawing row
/// with one of its own in a folder, and an empty folder.
void _rowsOnAConte(EditorSessionManager s) {
  final conte = conteRow(s, const [2]);
  mirrorsOn(s, conte, 2);
  groupTheActiveAttachIntoAFolder(s);
  final row = drawingRow(s, const [4]);
  mirrorsOn(s, row, 2);
  groupTheActiveAttachIntoAFolder(s);
  s.selectLayer(row);
  s.layerStack.addLayerOfKind(LayerKind.folder);
}

/// A drawing row with two on it, and a folder let go among those with the
/// row it holds: the row rides, and the folder nothing itself.
void _aFolderAmongThoseOnABase(EditorSessionManager s) {
  final base = drawingRow(s, const [4]);
  mirrorsOn(s, base, 2);
  _rowInAFolder(s);
  _letGo(
    s,
    cut: 0,
    held: s.layers.indexWhere((row) => row.kind.groupsLayers),
    onto: s.layers.indexWhere((row) => row.id == base),
  );
  expect(
    s.layers.firstWhere((row) => row.kind.groupsLayers).attachedToLayerId,
    isNull,
    reason: '⛔전제',
  );
}

/// A drawing row in a folder.
void _rowInAFolder(EditorSessionManager s) {
  s.selectLayer(drawingRow(s, const [4]));
  groupTheActiveRowIntoAFolder(s);
}

/// An empty folder by [name], let go on the conte of the cut stood in.
void _folderAlone(EditorSessionManager s, String name) {
  s.selectLayer(s.layers.first.id);
  s.layerStack.addLayerOfKind(LayerKind.folder);
  final folder = s.activeLayerId!;
  s.layerVerbs.renameLayer(folder, name);
  _letGo(
    s,
    cut: s.activeTrack.cuts.indexOf(s.requireActiveCut),
    held: s.layers.indexWhere((row) => row.id == folder),
    onto: s.layers.indexWhere(
      (row) =>
          row.kind == LayerKind.storyboard && row.attachedToLayerId == null,
    ),
  );
}

List<Layer> _rowsOf(EditorSessionManager s, int cut) =>
    s.activeTrack.cuts[cut].layers;

String _projectOf(EditorSessionManager s) =>
    jsonEncode(s.repository.requireProject().toJson());

void _letGo(
  EditorSessionManager s, {
  required int cut,
  required int held,
  required int onto,
  int? beside,
}) {
  s.selectCut(s.activeTrack.cuts[cut].id);
  s.rowSelection.value = [
    if (beside != null)
      for (final at in [held, beside]) LayerRowAddress(s.layers[at].id),
  ];
  s.layerRowDragVerbs
    ..beginLayerRowDrag(LayerRowSubject(s.layers[held].id))
    ..updateLayerRowDropOnRow(s.layers, onto, s.layers[onto].id)
    ..endLayerRowDrag();
}
