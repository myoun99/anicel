import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart'
    show attachedRowAsShown;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/panel_block_markers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart' show mirrorsOn;

/// 🗣️I-186 (유저 2026-12-06): 「싱크행에 개별로 하나하나 붙일수있음. 싱크든
/// 프리던 뭐던」 · I-186-Q4 (12-08): 「베이스의 블록에, 싱크행마다 따로」 — a
/// synced row's block markers are its own, block by block (the two A's of
/// A-B-A each their own), and ride the base's block.
typedef _Rows = ({
  EditorSessionManager s,
  LayerId base,
  LayerId one,
  LayerId two,
});

/// A row drawing A on 0, B on 2 and A again on 4 — the same drawing, a
/// block of its own — with two rows synced on it.
_Rows _aBaThenTwoSynced() {
  final s = EditorSessionManager(initialProject: createDefaultProject());
  addTearDown(s.dispose);
  s.createDrawingAtCurrentFrame();
  s.selectFrameIndex(2);
  s.createDrawingAtCurrentFrame();
  s.selectFrameIndex(0);
  s.copyFrameAtCurrentFrame();
  s.selectFrameIndex(4);
  s.pasteLinkedFrameAtCurrentFrame();
  final base = s.activeLayer!.id;
  final timeline = s.activeLayer!.timeline;
  expect(timeline[4]?.frameId, timeline[0]?.frameId, reason: '⛔premise: A');
  final [one, two] = mirrorsOn(s, base, 2);
  return (s: s, base: base, one: one, two: two);
}

/// A marker pressed on [row]'s cell at [frame].
void _press(EditorSessionManager s, LayerId row, int frame) {
  s.selectLayer(row);
  s.selectFrameIndex(frame);
  s.layerMarks.toggleMarkerAtCurrentFrame(RulerMarkerColor.yellow);
}

PanelBlockMarkers _panel(EditorSessionManager s) =>
    s.layerMarks.timelinePanel;

void main() {
  test('a synced row takes a marker of its own: on that block of it alone — '
      'not its base, not the row beside it, not the other A — and an undo '
      'takes it back', () {
    final (:s, :base, :one, :two) = _aBaThenTwoSynced();
    s.selectLayer(one);
    expect(s.layerMarks.canToggleMarkerAtCurrentFrame, isTrue);

    _press(s, one, 0);
    expect(_panel(s).markerAt(one, 0), isNotNull);
    expect(_panel(s).markerAt(two, 0), isNull, reason: 'the row beside');
    expect(_panel(s).markerAt(base, 0), isNull, reason: 'its base');
    expect(_panel(s).markerAt(one, 4), isNull, reason: 'the other A');

    _press(s, two, 4);
    expect(_panel(s).markerAt(two, 4), isNotNull);
    expect(_panel(s).markerAt(one, 4), isNull);

    s.undo();
    expect(_panel(s).markerAt(two, 4), isNull);
    expect(_panel(s).markerAt(one, 0), isNotNull, reason: 'one step');
  });

  test("a synced row's marker rides its base's block — the block moved, it "
      'stands on it where it went', () {
    final (:s, :base, :one, two: _) = _aBaThenTwoSynced();
    _press(s, one, 4);
    s.selectLayer(base);
    s.selectFrameIndex(2);
    s.edgeDrag.setCommaForTimelineCursor(4);
    final second = s.activeLayer!.timeline.keys.last;
    expect(second, isNot(4), reason: '⛔premise: the second A moved');

    expect(_panel(s).markerAt(one, second), isNotNull);
    expect(_panel(s).markerAt(one, 4), isNull);
  });

  test("a synced row's marker drags to another of its blocks, the row beside "
      'it untouched', () {
    final (:s, base: _, :one, :two) = _aBaThenTwoSynced();
    _press(s, one, 0);
    expect(_panel(s).beginDrag(one, 0), isTrue);
    _panel(s).updateDrag(2);
    _panel(s).endDrag();

    expect(_panel(s).markerAt(one, 2), isNotNull);
    expect(_panel(s).markerAt(one, 0), isNull);
    expect(_panel(s).markerAt(two, 2), isNull);
  });

  test('a cut duplicated keeps each synced row its markers', () {
    final (:s, base: _, :one, two: _) = _aBaThenTwoSynced();
    _press(s, one, 4);
    final original = s.requireActiveCut.id;
    s.cutVerbs.duplicateActiveCut();
    final copy = s.activeTrack.cuts.firstWhere((cut) => cut.id != original);
    final syncedCopies = [
      for (final row in copy.layers)
        if (row.attachedToLayerId != null) attachedRowAsShown(row, copy.layers),
    ];
    expect(syncedCopies, hasLength(2), reason: '⛔premise');

    expect(
      [for (final row in syncedCopies) row.timeline[4]?.markers.isNotEmpty],
      unorderedEquals([true, false]),
      reason: 'the copy of the row it was on holds it, and only that one',
    );
  });
}
