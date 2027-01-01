import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Two rows of a cut that are one layer, and a 겸용 made of the cut: each of
/// them has its own there, with the rows riding it on it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Cut cutOf(EditorSessionManager s, CutId id) => s.repository
      .requireProject()
      .tracksOfEveryTimeline
      .expand((track) => track.cuts)
      .firstWhere((cut) => cut.id == id);

  /// How many rows ride each row called [name] in the cut [id], from the
  /// bottom up.
  List<int> ridersOf(EditorSessionManager s, CutId id, String name) {
    final layers = cutOf(s, id).layers;
    return [
      for (final row in layers)
        if (row.name == name)
          layers.where((each) => each.attachedToLayerId == row.id).length,
    ];
  }

  /// A cut and a copy of it, and in the first a row with one riding it and
  /// the two pasted linked, over or [under] them.
  ({EditorSessionManager s, CutId cut, CutId copy, LayerId row, String name})
  twins({required bool under}) {
    late LayerId low;
    late LayerId row;
    final s = sessionOf((s) {
      low = drawingRow(s, [3]);
      row = drawingRow(s, [2]);
      mirrorsOn(s, row, 1);
    });
    final cut = s.requireActiveCut.id;
    s.cutVerbs.duplicateActiveCut();
    final copy = s.requireActiveCut.id;
    s
      ..selectCut(cut)
      ..selectLayer(row);
    copyRowsWithThePill(s);
    if (under) {
      s.selectLayer(low);
    }
    pasteLinkedWithThePill(s);
    final name = shownRow(s, row).name;
    final stack = [
      for (final layer in s.layers)
        if (layer.name == name) layer.id,
    ];
    expect(stack, hasLength(2), reason: '⛔전제');
    expect(stack.first == row, !under, reason: '⛔전제: where it stands');
    return (s: s, cut: cut, copy: copy, row: row, name: name);
  }

  // ↩️A folder was told by the row it rides itself, and one the conte's
  // structure gives a cut rides none: each cut gained one more of it, and
  // the undo left them (2027-01-01; 1.0.1 did not).
  for (final made in [0, 1]) {
    test('🎯the folder on the conte of two cuts is one as cut ${made + 1} is '
        'made linked', () {
      final s = sessionOf((s) {
        mirrorsOn(s, conteRow(s, const [2]), 2);
        groupTheActiveAttachIntoAFolder(s);
        s.cutVerbs.createCut();
        conteRow(s, const [2]);
      });
      final cuts = s.activeTrack.cuts;
      Iterable<Layer> foldersOf(CutId id) => cutOf(s, id).layers.folderLayers;
      expect([
        for (final cut in cuts) foldersOf(cut.id).single.attachedToLayerId,
      ], [isNotNull, isNull], reason: '⛔전제');
      final was = jsonEncode(s.repository.requireProject().toJson());

      s.selectCut(cuts[made].id);
      s.cutVerbs.convertActiveCutToLinked(cuts[1 - made].id);

      expect(
        s.repository.requireProject().linkRegistry.counterpartIn(
          cutId: cuts.first.id,
          layerId: foldersOf(cuts.first.id).single.id,
          targetCutId: cuts.last.id,
        ),
        foldersOf(cuts.last.id).single.id,
      );
      s.undo();
      expect(jsonEncode(s.repository.requireProject().toJson()), was);
    });
  }

  for (final under in [true, false]) {
    final how = under ? 'under its own' : 'over its own';
    // ↩️The copy's row was taken for the partner of the one that stands
    // first, and the cut's two are told from each other by the order their
    // link holds them (`counterpartIn`): the attach row that came with the
    // other was seated on the partner (01-01, 1.0.1 too).
    test('🎯a cut with a row pasted linked $how, made a linked one: every use '
        'has its attach row there, and goes with it', () {
      final (:s, :cut, :copy, :row, :name) = twins(under: under);

      s.cutVerbs.convertActiveCutToLinked(copy);

      expect(ridersOf(s, cut, name), [1, 1]);
      expect(ridersOf(s, copy, name), [1, 1]);

      s.selectLayer(row);
      s.layerVerbs.deleteActiveLayer();
      expect(ridersOf(s, cut, name), [1]);
      expect(ridersOf(s, copy, name), [1]);
      for (final id in [cut, copy]) {
        final layers = cutOf(s, id).layers;
        expect(
          [
            for (final each in layers)
              if (each.attachedToLayerId case final base?) layers.byId(base),
          ],
          everyElement(isNotNull),
          reason: 'none is left on a row that is gone',
        );
      }
    });

    // ↩️By their names alone the one attach row here was taken for the one
    // there, which rides the other of the two (01-01, 1.0.1 too).
    test('🎯a cut whose row is pasted linked $how, the attach row on the paste '
        'alone, made a linked one: none is left on a row that goes', () {
      final (:s, :cut, :copy, :row, :name) = twins(under: under);
      s.selectLayer(
        s.layers.firstWhere((each) => each.attachedToLayerId == row).id,
      );
      s.layerVerbs.deleteActiveLayer();
      expect(ridersOf(s, cut, name)..sort(), [0, 1], reason: '⛔전제');

      s.cutVerbs.convertActiveCutToLinked(copy);

      final here = ridersOf(s, cut, name);
      expect(ridersOf(s, copy, name)..sort(), here..sort());
      s.selectLayer(row);
      s.layerVerbs.deleteActiveLayer();
      for (final id in [cut, copy]) {
        final layers = cutOf(s, id).layers;
        expect(
          [
            for (final each in layers)
              if (each.attachedToLayerId case final base?) layers.byId(base),
          ],
          everyElement(isNotNull),
        );
      }
    });

    // ↩️The one of the two that stands first was the other cut's first, and
    // a row is found there by its place in the link (`counterpartIn`): under
    // its own, the one deleted here was the other one there (01-01, 1.0.1
    // too).
    for (final (made, another) in [
      ('a linked cut', (EditorSessionManager s) {
        s.cutVerbs.createLinkedCutFromActiveCut();
      }),
      ('the cut in another timeline', (EditorSessionManager s) {
        s.cutClipboard.copy();
        s.timelineVerbs.addTimeline();
        s.cutClipboard.pasteLinked();
      }),
    ]) {
      test('🎯…and in $made, the one of the two deleted is the one that goes '
          'from both', () {
        final (:s, :cut, copy: _, row: _, :name) = twins(under: under);
        another(s);
        final there = s.requireActiveCut.id;
        List<LayerId> usesIn(CutId id) => [
          for (final row in cutOf(s, id).layers)
            if (row.name == name) row.id,
        ];
        final [lowest, highest] = usesIn(there);
        final left = usesIn(cut).first;
        s.selectLayer(highest);

        s.layerVerbs.deleteActiveLayer();

        expect(usesIn(there), [lowest]);
        expect(usesIn(cut), [left]);
      });
    }

    // ↩️The copy's two were apart, and two rows a cut holds apart stay apart
    // in a 겸용: each cut was given the other's once more (01-01).
    test('🎯…and pasted linked as a cut, both cuts have the two, and no '
        'other', () {
      final (:s, :cut, copy: _, row: _, :name) = twins(under: under);
      s.cutClipboard
        ..copy()
        ..pasteLinked();

      final pasted = s.requireActiveCut.id;
      expect(pasted, isNot(cut), reason: '⛔전제');
      expect(ridersOf(s, cut, name), [1, 1]);
      expect(ridersOf(s, pasted, name), [1, 1]);
      s.undo();
      expect(ridersOf(s, cut, name), [1, 1]);
    });

    // The cut it is made one with is as it is by now.
    test('🎯…and so where one of three was let out of their link since it '
        'was copied', () {
      final (:s, :cut, copy: _, :row, :name) = twins(under: under);
      copyRowsWithThePill(s);
      pasteLinkedWithThePill(s);
      Set<LayerId> linkedIn(CutId id) => s.repository
          .requireProject()
          .linkRegistry
          .rowsLinkedWithin(id)
          .firstWhere(
            (rows) => cutOf(s, id).layers.byId(rows.first)!.name == name,
          );
      expect(linkedIn(cut), hasLength(3), reason: '⛔전제');
      s.cutClipboard.copy();
      s.layerVerbs.unlinkLayers([row]);
      expect(linkedIn(cut), hasLength(2), reason: '⛔전제');

      s.cutClipboard.pasteLinked();

      final pasted = s.requireActiveCut.id;
      expect(pasted, isNot(cut), reason: '⛔전제');
      for (final id in [cut, pasted]) {
        expect(ridersOf(s, id, name), [1, 1, 1]);
        expect(linkedIn(id), hasLength(2), reason: 'the one is apart still');
      }
    });
  }
}
