import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// The cut the pictures of linked rows are kept under leaves — deleted, or
/// let go of its links — or joins another's links with the cuts linked to
/// it, and every picture the others show stays: all of the rows' cels, not
/// those one cut's row names (2026-12-31, the random hand's seeds 9018 and
/// 9170).
///
/// ↩️Each handed on the cels ONE row of the bank listed. A row riding the
/// conte lists the panels of its own cut — each linked cut is born with a
/// panel of its own — so what was drawn on a panel of the next cut went when
/// the first was deleted. 1.0.1 does so.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Layer ridingOf(Cut cut) =>
      cut.layers.firstWhere((row) => row.attachedToLayerId != null);

  /// The cel [cut]'s riding row shows on its first frame.
  FrameId celOf(Cut cut) {
    final riding = ridingOf(cut);
    final conte = cut.layers.firstWhere(
      (row) => row.id == riding.attachedToLayerId,
    );
    return riding.baseFrameLinks[conte.timeline[0]!.frameId]!;
  }

  /// Three linked cuts, the conte's riding row painted in the two linked to
  /// the first on the panel each was born with; and the red each shows.
  ({EditorSessionManager s, CutId first, Map<CutId, int> reds}) cuts() {
    final s = sessionOf((s) => mirrorsOn(s, conteRow(s, [12]), 1));
    final first = s.requireActiveCut.id;
    for (var n = 0; n < 2; n += 1) {
      s.selectCut(first);
      s.cutVerbs.createLinkedCutFromActiveCut();
    }
    final reds = <CutId, int>{};
    for (final cut in s.repository.requireProject().tracks.first.cuts) {
      if (cut.id == first) {
        continue;
      }
      s.selectCut(cut.id);
      reds[cut.id] = 100 + 50 * reds.length;
      paint(s, ridingOf(cut).id, celOf(cut), reds[cut.id]!);
    }
    return (s: s, first: first, reds: reds);
  }

  Map<CutId, int> shown(EditorSessionManager s, Iterable<CutId> of) => {
    for (final cut in s.repository.requireProject().tracks.first.cuts)
      if (of.contains(cut.id))
        cut.id: redOf(
          s,
          s.brushFrameKeyForCut(
            cut,
            ridingOf(cut).id,
            PictureId.first(celOf(cut)),
          ),
        ),
  };

  for (final (does, leave) in [
    (
      'deleted',
      (EditorSessionManager s, CutId cut) {
        s.selectCut(cut);
        s.cutVerbs.deleteActiveCut();
      },
    ),
    (
      'let go of its links',
      (EditorSessionManager s, CutId cut) => s.cutVerbs.unlinkCuts([cut]),
    ),
    (
      'made another\'s linked one',
      (EditorSessionManager s, CutId cut) {
        // A cut's conte takes every seat the track's contes have (F-343).
        s.cutVerbs.createCut();
        conteRow(s, const []);
        s.cutVerbs.convertActiveCutToLinked(cut);
      },
    ),
  ]) {
    test('the first of linked cuts $does leaves the others every picture', () {
      final (:s, :first, :reds) = cuts();
      expect(shown(s, reds.keys), reds, reason: '전제');

      leave(s, first);
      expect(shown(s, reds.keys), reds);

      s.undo();
      expect(shown(s, reds.keys), reds, reason: '되돌린 뒤에도');
      s.redo();
      expect(shown(s, reds.keys), reds, reason: '다시 한 뒤에도');
    });
  }
}
