import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/panel_block_markers.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-186-Q3 (유저 2026-12-04): 「다른 블록으로도」 — a block marker's drag,
/// from the press the panel hands the session to the one undo step it
/// lands, through the preview the rows show mid-drag.
PanelBlockMarkers _panel(EditorSessionManager s) =>
    s.layerMarks.timelinePanel;

void main() {
  test('a marker dragged onto another block shows there mid-drag, lands as '
      'one step, and an undo takes it back', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame();
    s.selectFrameIndex(3);
    s.createDrawingAtCurrentFrame();
    final id = s.activeLayer!.id;
    s.selectFrameIndex(0);
    s.layerMarks.toggleMarkerAtCurrentFrame(RulerMarkerColor.yellow);
    expect(_panel(s).markerAt(id, 0), isNotNull, reason: '⛔premise');
    expect(_panel(s).markerAt(id, 3), isNull, reason: '⛔premise');

    expect(_panel(s).beginDrag(id, 3), isFalse, reason: 'no marker');
    expect(_panel(s).beginDrag(id, 0), isTrue);
    _panel(s).updateDrag(3);
    final preview = s.dragPreview.value;
    expect(preview, isA<BlockMoveDragPreview>());
    expect(
      (preview! as BlockMoveDragPreview)
          .previewLayers[id]!
          .timeline[3]
          ?.markers,
      isNotEmpty,
      reason: 'the row shows it on the other block',
    );
    expect(_panel(s).markerAt(id, 0), isNotNull, reason: 'nothing landed');

    _panel(s).endDrag();
    expect(s.dragPreview.value, isNull);
    expect(_panel(s).markerAt(id, 3), isNotNull);
    expect(_panel(s).markerAt(id, 0), isNull);

    s.undo();
    expect(_panel(s).markerAt(id, 0), isNotNull);
    expect(_panel(s).markerAt(id, 3), isNull);
  });
}
