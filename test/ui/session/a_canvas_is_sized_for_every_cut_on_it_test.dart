import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// A canvas is sized for every cut whose pictures lie on it, whether or not
/// the cuts hold the same rows: a cel is kept once, on one paper.
///
/// ↩️The cut alone, and those that hold every linked row of it. Here one of
/// the three holds a row fewer — its timeline's conte has nothing riding it —
/// and is the one the drawings are kept under: it went on at its old size,
/// and the drawings showed empty in the two that were sized (found
/// 2027-01-01 by verbs in any order; 1.0.1 too).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A cut shown in two timelines, and one linked with it in the second,
  /// whose conte has a row riding it.
  EditorSessionManager threeCuts() {
    final s = sessionOf((s) {
      drawingRow(s, [2]);
      conteRow(s, [12]);
    });
    s.cutClipboard.copy();
    s.timelineVerbs.addTimeline();
    mirrorsOn(s, conteRow(s, const [4]), 1);
    final beside = s.requireActiveCut.id;
    s.cutClipboard.pasteLinked();
    final shown = s.requireActiveCut.id;
    s.selectCut(beside);
    s.cutVerbs.convertActiveCutToLinked(shown);
    return s;
  }

  /// The size of each cut, and of each picture drawn as it is read there.
  Map<(CutId, LayerId?, FrameId?), CanvasSize> papers(
    EditorSessionManager s,
  ) => {
    for (final track in s.repository.requireProject().tracksOfEveryTimeline)
      for (final cut in track.cuts) ...{
        (cut.id, null, null): cut.canvasSize,
        for (final row in cut.layers)
          for (final cel in row.frames)
            if (s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
              s.brushFrameKeyForCut(cut, row.id, PictureId.first(cel.id)),
            ) case final drawn?)
              (cut.id, row.id, cel.id): drawn.canvasSize,
      },
  };

  for (final at in [0, 1, 2]) {
    test('🎯cuts that share drawings and not every row are sized as one, by '
        'the ${at + 1}. of them', () {
      final s = threeCuts();
      final was = papers(s);
      expect(
        was,
        hasLength(3 * (1 + 4)),
        reason: '⛔전제: two drawings and two panels in each of three cuts',
      );
      if (at == 2) {
        s.timelineVerbs.openTimeline(s.timelineVerbs.timelines.first.id);
      } else {
        s.selectCut(s.repository.requireProject().tracks.first.cuts[at].id);
      }

      const paper = CanvasSize(width: 640, height: 480);
      s.cutVerbs.resizeActiveCutCanvas(paper);

      expect(papers(s), {for (final each in was.keys) each: paper});
      s.undo();
      expect(papers(s), was);
    });
  }
}
