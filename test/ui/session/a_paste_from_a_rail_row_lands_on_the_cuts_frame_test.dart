import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_words_row.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/timeline/transform_lane_editing.dart'
    show transformLaneKeyFrames;

/// 🗣️F-715 (유저 2026-12-16): 「붙여넣을때 불가능한 행이나 상황이면 무시」 —
/// the keys a band held on lanes alone go back on their own row from where
/// the paste stands (one-band-no-lane-tail-Q3), whichever row of whichever
/// panel that is: on the track's axis or the cut's, the same frame.
/// ↩️Stood on a row of the storyboard that keys the track's frames, in a
/// cut after the first, the track's frame was read as the cut's own: the
/// keys went down past the cut's end, and none was seen (12-24).
void main() {
  test('keys copied off the camera go down on the cut\'s frame the '
      'storyboard stands on, in a cut after the first', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.cutVerbs.createCut();
    final start = s.activeCutGlobalStartFrame;
    expect(start, greaterThan(0), reason: '⛔premise: the second cut');
    Set<int> keys() =>
        transformLaneKeyFrames(s.requireActiveCut.camera.track, 'position');
    LayerId rowOf(LayerKind kind) =>
        s.requireActiveCut.layers.firstWhere((row) => row.kind == kind).id;

    final camera = rowOf(LayerKind.camera);
    s.selectFrameIndex(2);
    s.standOnRow(LaneRowAddress(camera, 'position'));
    expect(s.cellInstances.createInstancesForSelection(), isTrue);
    final direction = rowOf(LayerKind.instruction);
    s.standOnRow(LayerRowAddress(direction), frameIndex: 0);
    s.updateFrameRangeSelectionDrag(
      layerId: direction,
      anchorIndex: 0,
      headIndex: 4,
      spanRows: [LayerRowAddress(camera), LayerRowAddress(direction)],
    );
    TimelineToolbarPanelContext(s).copyFrame();
    s.clearFrameRangeSelection();
    final before = keys();

    for (final row in [
      LayerRowAddress(s.activeTrack.transitionLayer.id),
      LayerRowAddress(trackConteWordsRowId(s.activeTrack.id)),
    ]) {
      s.standOnRow(
        row,
        panel: WorkingPanel.storyboard,
        globalFrameIndex: start + 6,
      );
      final pill = StoryboardToolbarPanelContext(s);
      expect(pill.canPasteIndependentFrame, isTrue, reason: '$row');
      pill.pasteIndependentFrame();
      expect(keys(), {...before, 8}, reason: '$row');
      s.historyManager.undo();
    }
  });
}
