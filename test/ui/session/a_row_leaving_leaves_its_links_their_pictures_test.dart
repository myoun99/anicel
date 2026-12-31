import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_folder_made_by_hand.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// A row leaves its links and the rows linked with it, in its cut or any
/// other, show what they showed — whichever door it leaves by, and
/// whichever of them the pictures were kept under.
///
/// 🚨↩️A row pasted linked, and the one it was copied from deleted: the row
/// left stood with every cel empty (1.0.1, found 2027-01-01 by verbs in any
/// order). Until 🗣️Q1 2026-11-23 「그 줄만 지운다」 a delete took every use of
/// the row, and there was none to hand the pictures on to.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The reds of every cel of every row but [but]'s, by cut and row.
  Map<(CutId, LayerId), List<int>> shown(
    EditorSessionManager s, {
    Set<LayerId> but = const {},
  }) => {
    for (final cut in s.repository.requireProject().tracks.first.cuts)
      for (final row in cut.layers)
        if (row.frames.isNotEmpty && !but.contains(row.id))
          (cut.id, row.id): [
            for (final cel in row.frames)
              redOf(
                s,
                s.brushFrameKeyForCut(cut, row.id, PictureId.first(cel.id)),
              ),
          ],
  };

  /// B and the row riding it, with a linked copy of the two — in a cut with
  /// a 겸용 one, where [inALinkedCut].
  ({EditorSessionManager s, LayerId b, LayerId riding}) rows({
    required bool inALinkedCut,
  }) {
    late LayerId b;
    late LayerId riding;
    final s = sessionOf((s) {
      b = drawingRow(s, [2]);
      riding = mirrorsOn(s, b, 1).single;
    });
    if (inALinkedCut) {
      final first = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      s.selectCut(first);
    }
    s.selectLayer(b);
    copyRowsWithThePill(s);
    pasteLinkedWithThePill(s);
    return (s: s, b: b, riding: riding);
  }

  final doors = <String, void Function(EditorSessionManager s, LayerId row)>{
    'deleted': (s, row) {
      s.selectLayer(row);
      s.layerVerbs.deleteActiveLayer();
    },
    'cut to the board': (s, row) {
      s.rowSelection.value = [LayerRowAddress(row)];
      s.layerClipboard.cutSelectedRows();
      s.rowSelection.value = const [];
    },
    'deleted with the folder it is in': (s, row) {
      s.selectLayer(row);
      final folder = groupTheActiveRowIntoAFolder(s);
      s.selectLayer(folder);
      s.layerVerbs.deleteActiveLayer();
    },
  };

  for (final inALinkedCut in [false, true]) {
    final where = inALinkedCut ? ', in a linked cut' : '';
    for (final MapEntry(key: door, value: leave) in doors.entries) {
      test('the row the pictures are kept under, $door$where', () {
        final (:s, :b, riding: _) = rows(inALinkedCut: inALinkedCut);
        final was = shown(s);
        expect(was.values.every((reds) => !reds.contains(0)), isTrue);
        final steps = s.historyManager.undoCount;

        leave(s, b);

        final now = shown(s);
        expect(now.keys.map((at) => at.$2), isNot(contains(b)));
        expect(now, hasLength(was.length ~/ 2));
        expect(now, {for (final at in now.keys) at: was[at]});

        while (s.historyManager.undoCount > steps) {
          s.undo();
        }
        expect(shown(s), was, reason: '되돌린 뒤');
        while (s.canRedo) {
          s.redo();
        }
        expect(shown(s), now, reason: '다시 한 뒤');
      });
    }

    test('the row riding it alone, deleted$where', () {
      final (:s, b: _, :riding) = rows(inALinkedCut: inALinkedCut);
      final was = shown(s);

      doors['deleted']!(s, riding);

      final now = shown(s);
      expect(now, hasLength(was.length - (inALinkedCut ? 2 : 1)));
      expect(now, {for (final at in now.keys) at: was[at]});
      s.undo();
      expect(shown(s), was);
    });
  }
}
