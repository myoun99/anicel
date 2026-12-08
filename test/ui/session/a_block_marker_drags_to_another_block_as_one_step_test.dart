import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-186-Q3 (유저 2026-12-04): 「다른 블록으로도」 — a block marker's drag,
/// from the press the panel hands the session to the one undo step it
/// lands, through the preview the rows show mid-drag.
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
    expect(s.layerMarks.markerAt(id, 0), isNotNull, reason: '⛔premise');
    expect(s.layerMarks.markerAt(id, 3), isNull, reason: '⛔premise');

    expect(s.layerMarks.beginMarkerDrag(id, 3), isFalse, reason: 'no marker');
    expect(s.layerMarks.beginMarkerDrag(id, 0), isTrue);
    s.layerMarks.updateMarkerDrag(3);
    final preview = s.dragPreview.value;
    expect(preview, isA<ExposureEdgeDragPreview>());
    expect(
      (preview! as ExposureEdgeDragPreview).previewLayer.timeline[3]?.markers,
      isNotEmpty,
      reason: 'the row shows it on the other block',
    );
    expect(s.layerMarks.markerAt(id, 0), isNotNull, reason: 'nothing landed');

    s.layerMarks.endMarkerDrag();
    expect(s.dragPreview.value, isNull);
    expect(s.layerMarks.markerAt(id, 3), isNotNull);
    expect(s.layerMarks.markerAt(id, 0), isNull);

    s.undo();
    expect(s.layerMarks.markerAt(id, 0), isNotNull);
    expect(s.layerMarks.markerAt(id, 3), isNull);
  });
}
