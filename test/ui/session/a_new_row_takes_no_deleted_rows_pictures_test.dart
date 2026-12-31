import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// A row deleted keeps its pictures for the undo, and a new one takes none
/// of them ([LayerId.minted]). A synced attach row's go by its own id and
/// its base's cel, so a new row that took the id a deleted one gave up stood
/// with the deleted one's drawings on it (2026-12-31, found by verbs in any
/// order).
void main() {
  /// A project of a row and a synced row on it, as another run left it: the
  /// session born for it has made neither.
  ({Project project, LayerId base, LayerId mirror}) leftByAnotherRun() {
    final made = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(made.dispose);
    final base = drawingRow(made, [2]);
    final mirror = mirrorsOn(made, base, 1).single;
    return (
      project: made.repository.requireProject(),
      base: base,
      mirror: mirror,
    );
  }

  test('🚨a synced row attached where one was deleted stands blank, and the '
      'undo gives the deleted one its drawings back', () {
    final (:project, :base, :mirror) = leftByAnotherRun();
    final s = EditorSessionManager(initialProject: project);
    addTearDown(s.dispose);
    final cut = s.requireActiveCut;
    standUpTheCanvasOn(
      s,
      s.brushFrameKeyForCut(
        cut,
        base,
        PictureId.first(shownRow(s, base).frames.first.id),
      ),
    );
    paint(s, mirror, shownRow(s, mirror).timeline[0]!.frameId!, 70);
    paint(s, mirror, shownRow(s, mirror).timeline[2]!.frameId!, 80);

    final standing = s.historyManager.undoCount;
    s.selectLayer(mirror);
    s.layerVerbs.deleteActiveLayer();
    expect(s.layers.map((row) => row.id), isNot(contains(mirror)));
    s.selectLayer(base);
    s.folders.addAttachedLayer(AttachedPlacement.above);

    final born = s.activeLayer!.id;
    expect(born, isNot(mirror));
    expect([redAt(s, born, 0), redAt(s, born, 2)], [0, 0]);

    paint(s, born, shownRow(s, born).timeline[0]!.frameId!, 90);
    while (s.historyManager.undoCount > standing) {
      s.undo();
    }
    expect([redAt(s, mirror, 0), redAt(s, mirror, 2)], [70, 80]);
  });
}
