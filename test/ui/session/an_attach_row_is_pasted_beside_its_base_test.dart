import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/attached_run.dart';
import '../../helpers/pill_row_clipboard.dart';

/// A pasted attach row stands in the run of the base it was pasted with,
/// whatever rows were copied with the two (2026-12-31, the random hand's
/// seeds 9085 and 9121).
///
/// ↩️It went right under the row it stood under in the copy. A direction row
/// stands in the section over the drawings, so a drawing row copied with its
/// attach row and the direction row above them came down with that attach
/// row under the direction row, over every drawing row of the cut — and
/// 컷 링크 해제 took the rows of each run, and left the one apart linked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The names of the rows of the group of [base]: wherever they stand, and
  /// those in its run.
  Iterable<String> group(Cut cut, LayerId base) => [
    for (final row in attachedGroupMembers(base, cut.layers)) row.name,
  ];
  Iterable<String> run(Cut cut, LayerId base) => [
    for (final row in attachedRun(base, cut.layers)) row.name,
  ];

  /// B with two rows over it and one under it, C over them all, and the
  /// cut's direction row over both.
  ({EditorSessionManager s, LayerId b, List<LayerId> riding}) rows() {
    late LayerId b;
    late List<LayerId> riding;
    final s = sessionOf((s) {
      b = drawingRow(s, [2]);
      riding = [
        ...mirrorsOn(s, b, 2),
        ...mirrorsOn(s, b, 1, placement: AttachedPlacement.below),
      ];
      s.selectLayer(riding[1]);
      drawingRow(s, [3]);
    });
    return (s: s, b: b, riding: riding);
  }

  LayerId directionOf(EditorSessionManager s) => s.requireActiveCut.layers
      .firstWhere((row) => row.kind == LayerKind.instruction)
      .id;

  for (final linked in [false, true]) {
    test('it stands with its base, copied with a direction row'
        '${linked ? ', in every cut of a linked one' : ''}', () {
      final (:s, :b, :riding) = rows();
      final first = s.requireActiveCut.id;
      if (linked) {
        s.cutVerbs.createLinkedCutFromActiveCut();
        s.selectCut(first);
      }
      final copied = group(s.requireActiveCut, b);
      expect(copied, hasLength(4), reason: '전제: 기준과 위 둘 · 아래 하나');
      final had = {
        for (final track in s.repository.requireProject().tracks)
          for (final cut in track.cuts)
            for (final row in cut.layers) row.id,
      };

      copyRowsWithThePill(s, [b, ...riding, directionOf(s)]);
      s.selectLayer(b);
      pasteWithThePill(s);

      var bases = 0;
      for (final cut in s.repository.requireProject().tracks.first.cuts) {
        for (final row in cut.layers) {
          if (had.contains(row.id) ||
              row.attachedToLayerId != null ||
              !cut.layers.any((rider) => rider.attachedToLayerId == row.id)) {
            continue;
          }
          bases += 1;
          expect(run(cut, row.id), group(cut, row.id));
          expect(run(cut, row.id), copied, reason: '복사한 순서 그대로');
        }
      }
      expect(bases, linked ? 2 : 1);
    });
  }

  // The folder a cut is given with another's conte files its rows and rides
  // nothing itself, so it lands before them, with none in it.
  test('🎯a conte cut and pasted keeps each picture on the row it was on, '
      'where a folder it was given files some', () {
    final s = sessionOf((s) {
      mirrorsOn(s, conteRow(s, const [2]), 2);
      groupTheActiveAttachIntoAFolder(s);
      s.cutVerbs.createCut();
      conteRow(s, const [2]);
    });
    List<String> rows() => [
      for (final row in s.requireActiveCut.layers)
        if (row.kind == LayerKind.storyboard || row.kind == LayerKind.folder)
          '${row.name} ${[
            for (final cel in row.frames) redOfCel(s, row.id, cel.id),
          ]}',
    ];
    final was = rows();
    expect(was, hasLength(4), reason: '⛔전제: 콘티 · 어태치 둘 · 폴더');
    expect(
      {for (final row in s.requireActiveCut.layers) row.attachedToLayerId},
      hasLength(2),
      reason: '⛔전제: 폴더는 스스로 붙어 있지 않다',
    );
    final conte = s.layers.firstWhere((row) => row.attachedToLayerId == null);
    s.rowSelection.value = [LayerRowAddress(conte.id)];

    s.layerClipboard.cutSelectedRows();
    s.rowSelection.value = const [];
    pasteWithThePill(s);

    expect(rows(), was);
  });

  // ↩️It rides nothing itself, so it came down with the rows that ride none,
  // before the folder it is in: beside the group and out of that folder
  // (2027-01-02, 1.0.1 too).
  for (final (how, press) in <(String, void Function(EditorSessionManager))>[
    ('pasted', pasteWithThePill),
    ('pasted linked', pasteLinkedWithThePill),
  ]) {
    test('🎯an empty folder in a folder that rides a row is in it still, $how',
        () {
      late LayerId base;
      late LayerId organizer;
      final s = sessionOf((s) {
        base = drawingRow(s, const [0]);
        final [rider] = mirrorsOn(s, base, 1);
        s.layerStack.addLayerOfKind(LayerKind.folder);
        organizer = s.activeLayer!.id;
        s.layerStack.addLayerOfKind(LayerKind.folder);
        final inner = s.activeLayer!.id;
        dropRowOn(s, organizer, rider);
        s.selectLayer(inner);
      });
      expect(s.layerById(organizer)!.attachedToLayerId, base, reason: '⛔전제');
      final inner = s.activeLayer!;
      expect(inner.kind, LayerKind.folder, reason: '⛔전제');
      expect(inner.folderId, organizer, reason: '⛔전제');
      expect(inner.attachedToLayerId, isNull, reason: '⛔전제');
      final had = {for (final row in s.requireActiveCut.layers) row.id};
      final group = [
        for (final row in s.requireActiveCut.layers)
          if (attachGroupBaseOf(row, s.requireActiveCut.layers) == base ||
              row.id == base)
            row.id,
      ];
      s.selectLayer(base);
      copyRowsWithThePill(s, group);

      press(s);

      final layers = s.requireActiveCut.layers;
      final copy = layers
          .where((row) => !had.contains(row.id) && row.name == inner.name)
          .single;
      expect(copy.folderId, isNotNull, reason: 'in a folder');
      final holding = layers.byId(copy.folderId!)!;
      expect(holding.name, s.layerById(organizer)!.name);
      expect(had, isNot(contains(holding.id)));
      expect(
        attachGroupBaseOf(copy, layers),
        attachGroupBaseOf(holding, layers),
      );
      expect(
        layers.indexOf(copy),
        lessThan(layers.indexOf(holding)),
        reason: 'a folder stands over what it holds',
      );
    });
  }
}
