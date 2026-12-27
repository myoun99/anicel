import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_sections.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/conte_track_fixture.dart';

/// Card a-cut-left-by-making-another-forgets-its-row (2026-12-27): a cut
/// comes back on the row it was left on, whichever way it was left and
/// whichever it comes back. It was kept by the doors that pick a cut and by
/// the one into a gap, by none that makes one; and a step of the history
/// that came back to a cut stood on its top row.
///
/// [conteTrackProject]: cut-1 (0..12) has a conte row under its cel row, and
/// a cut come to for the first time stands on its first.
void main() {
  const cut1 = CutId('cut-1');
  const cut2 = CutId('cut-2');
  const conteId = LayerId('cut-1-conte');

  late EditorSessionManager session;

  setUp(() {
    session = EditorSessionManager(initialProject: conteTrackProject());
    session
      ..selectCut(cut1)
      ..selectLayer(conteId);
  });
  tearDown(() => session.dispose());

  final edits = <(String, VoidCallback)>[
    ('making one', () => session.cutVerbs.createCut()),
    ('copying it', () => session.cutVerbs.duplicateActiveCut()),
    ('linking one', () => session.cutVerbs.createLinkedCutFromActiveCut()),
  ];

  for (final (how, leave) in [
    ('picking another', () => session.selectCut(cut2)),
    ('standing in the gap after it', () => session.selectGlobalFrame(13)),
    ...edits,
  ]) {
    test('left by $how, and picked', () {
      leave();
      expect(session.activeCutId, isNot(cut1), reason: 'premise');

      session.selectCut(cut1);

      expect(session.activeLayerId, conteId);
    });
  }

  for (final (how, leave) in [
    ...edits,
    ('deleting it', () => session.cutVerbs.deleteActiveCut()),
  ]) {
    test('left by $how, and undone', () {
      leave();
      expect(session.activeCutId, isNot(cut1), reason: 'premise');

      session.undo();

      expect(session.activeCutId, cut1, reason: 'premise');
      expect(session.activeLayerId, conteId);
    });
  }

  test('and the cut stood in where one is deleted, and deleted again', () {
    session
      ..selectCut(cut2)
      ..selectLayer(conteSeId)
      ..selectCut(cut1);
    expect(session.activeLayerId, conteId, reason: 'premise');

    session.cutVerbs.deleteActiveCut();
    expect(session.activeCutId, cut2, reason: 'premise');
    expect(session.activeLayerId, conteSeId);

    session.undo();
    expect(session.activeLayerId, conteId);
    session.redo();
    expect(session.activeCutId, cut2, reason: 'premise');
    expect(session.activeLayerId, conteSeId);
  });

  test('a command that leaves no cut leaves the row stood on', () {
    session
      ..selectCut(cut2)
      ..selectCut(cut1)
      ..selectLayer(conteCelId);
    expect(session.activeCutControllers.rowLeftIn(cut1), conteId);

    session.cutVerbs.renameCuts({cut1: 'another'});

    expect(session.activeLayerId, conteCelId);
  });

  test('a step comes back on it though its section was hidden meanwhile, and '
      'shows that', () {
    final hidden = session.railView.hiddenSections;
    final section = timelineSectionForLayerKind(session.activeLayer!.kind);
    session.cutVerbs.createCut();
    hidden.value = {section};

    session.undo();

    expect(session.activeLayerId, conteId);
    expect(hidden.value, isEmpty);
  });

  test('while the storyboard is worked in, it is stood on as a press there '
      'stands', () {
    session
      ..selectLayer(conteCelId)
      ..standOnRow(
        LayerRowAddress(trackConteRowId(conteTrackId)),
        panel: WorkingPanel.storyboard,
        globalFrameIndex: 17,
      );
    expect(session.activeCutId, cut2, reason: 'premise');

    session.cutVerbs.deleteActiveCut();

    expect(session.activeCutId, cut1, reason: 'premise');
    expect(session.activeLayerId, conteId);
  });

  test('but one never stood in has none, and keeps the row of the track '
      'stood on', () {
    session.cutVerbs.createCut();
    expect(session.activeLayerId, session.layers.first.id);

    session
      ..selectLayer(conteSeId)
      ..cutVerbs.createCut();
    expect(session.activeLayerId, conteSeId);
  });
}
