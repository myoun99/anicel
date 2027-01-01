import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// A cut whose two rows of one name are apart, and one whose two are one
/// bank, made 겸용: every drawing either showed is shown there still
/// (2026-12-31, found by verbs in any order: the pictures of both were blank
/// in both — `partnersByOrigin`).
///
/// A row pasted linked beside its own, the cut copied, the copy's two let out
/// of their link, and the copy linked with the cut it was copied from — is
/// that.
void main() {
  /// The reds [cut]'s [rows] show, by row and frame.
  Map<(LayerId, int), int> reds(
    EditorSessionManager s,
    CutId cut,
    List<LayerId> rows,
  ) {
    s.selectCut(cut);
    return {
      for (final row in rows)
        for (final frame in shownRow(s, row).timeline.keys)
          (row, frame): redAt(s, row, frame),
    };
  }

  for (final fromTheCopy in [true, false]) {
    test('🎯a cut and its copy made one show what each drew — made linked, '
        'and undone${fromTheCopy ? '' : ', the other way round'}', () {
      late LayerId row;
      final s = sessionOf((s) => row = drawingRow(s, [2]));
      final cut = s.requireActiveCut.id;
      s.selectLayer(row);
      copyRowsWithThePill(s);
      pasteLinkedWithThePill(s);
      final rows = [row, s.activeLayer!.id];
      final name = shownRow(s, row).name;
      expect(shownRow(s, rows.last).name, name, reason: '⛔전제');

      s.cutVerbs.duplicateActiveCut();
      final copy = s.requireActiveCut.id;
      final copies = [
        for (final layer in s.layers)
          if (layer.name == name) layer.id,
      ];
      s.layerVerbs.unlinkLayers([copies.last]);
      var red = 100;
      for (final row in copies) {
        for (final frame in [0, 2]) {
          paint(s, row, shownRow(s, row).timeline[frame]!.frameId!, red += 10);
        }
      }
      final was = reds(s, cut, rows);
      final wasInTheCopy = reds(s, copy, copies);
      expect({...was.values}, hasLength(2), reason: '⛔전제: one bank');
      expect({...wasInTheCopy.values}, hasLength(4), reason: '⛔전제: two');

      void holds() {
        expect(reds(s, cut, rows), was);
        expect(reds(s, copy, copies), wasInTheCopy);
      }

      final (origin, target) = fromTheCopy ? (copy, cut) : (cut, copy);
      s.selectCut(origin);
      final before = s.historyManager.undoCount;
      s.cutVerbs.convertActiveCutToLinked(target);
      expect(s.cutVerbs.cutIsLinked(target), isTrue, reason: '⛔전제');
      holds();

      while (s.historyManager.undoCount > before) {
        s.undo();
      }
      expect(s.cutVerbs.cutIsLinked(copy), isFalse, reason: '⛔전제');
      holds();
    });
  }
}
