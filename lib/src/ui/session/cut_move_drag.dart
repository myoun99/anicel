import 'package:flutter/foundation.dart' show ValueNotifier;
import '../timeline/timeline_drag_preview.dart' show TimelineDragPreview;
import 'drags/cut_move_drag.dart';
import '../../models/cut_id.dart';
import 'session_roles.dart';
import 'storyboard_rows.dart';

/// A CUT BEING DRAGGED ALONG ITS TRACK — begun, moved by a cumulative
/// delta, and ended or cancelled — as its own object, like every other
/// drag the session hosts.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP
/// cut, Round 6, 2026-09-03). Measured before cutting: one field of its
/// own and the four verbs that are its only readers. It names the roles
/// it needs in its constructor.
class CutMoveDragVerbs {
  CutMoveDragVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
    required StoryboardRows storyboardRows,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _dragPreview = dragPreview,
       _storyboardRows = storyboardRows;

  final StoryboardRows _storyboardRows;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;

  /// The in-flight whole-block move ([CutMoveDrag]), or null. The move's
  /// own doc — re-time vs reorder, the contiguous-run rule — lives on the
  /// drag class.
  CutMoveDrag? _cutMoveDrag;

  /// [grabFrame] is the frame of the track the hand went down on: where a
  /// trade of places is counted from. Null from a caller that says how far
  /// the cut goes itself — the conte's paper, whose hand is on no frame.
  bool beginCutMoveDrag(CutId cutId, [int? grabFrame]) {
    final drag = CutMoveDrag.begin(
      cutId: cutId,
      grabFrame: grabFrame,
      repository: _project.repository,
      selectedCutIds: _storyboardRows.storyboardSelectedCutIds,
      preview: _dragPreview,
      selection: _selection.trackFrameRangeSelection.value,
      publishSelection: (selection) =>
          _selection.trackFrameRangeSelection.value = selection,
      commitOrder:
          ({
            required trackId,
            required order,
            required beforeGaps,
            required afterGaps,
          }) {
            _project.cutCommandCoordinator.commitCutMoveReorder(
              trackId: trackId,
              order: order,
              beforeGaps: beforeGaps,
              afterGaps: afterGaps,
            );
            _changes.refreshAfterCutCommand();
            _changes.notifyChanged();
          },
      commitGaps: ({required beforeGaps, required afterGaps}) {
        _project.cutCommandCoordinator.commitCutDurationDrag(
          beforeDurations: const {},
          afterDurations: const {},
          beforeGaps: beforeGaps,
          afterGaps: afterGaps,
        );
        _changes.refreshAfterCutCommand();
        _changes.notifyChanged();
      },
    );
    if (drag == null) {
      // A refused grip leaves an in-flight drag exactly as it was.
      return false;
    }
    _cutMoveDrag = drag;
    return true;
  }

  void updateCutMoveDrag(int cumulativeDelta) =>
      _cutMoveDrag?.update(cumulativeDelta);

  void endCutMoveDrag() {
    _cutMoveDrag?.commit();
    _cutMoveDrag = null;
  }

  /// Drops an in-flight move preview without touching history.
  void cancelCutMoveDrag() {
    _cutMoveDrag?.cancel();
    _cutMoveDrag = null;
  }
}
