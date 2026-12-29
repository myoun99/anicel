import 'dart:collection' show SplayTreeMap;

import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/layer.dart';
import '../../models/timeline_coverage.dart' show drawingBlocks;
import '../../models/timeline_exposure.dart';
import '../../models/timeline_repeat.dart' show ghostFreeTimeline;
import '../storyboard_layer_policy.dart' show storyboardLayerForCut;
import 'active_cut_controllers.dart';
import 'auto_frame_for_stroke.dart';
import 'drags/exposure_edge_drag.dart' show commitSpliceKeepingTheCutOnItsRow;
import 'project_settings.dart';
import 'session_roles.dart';

/// THE CONTE'S PANELS as its paper makes them: one more at a cut's END.
///
/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
/// 「패널추가는 기본적으로 뒤에 기본값(1+0)인 패널을 덧붙이는쪽. 우리 앱
/// 타임라인에선 그게아니라 나누는거라 좀 불편하기도했고」 — the row's ＋
/// divides the panel under the playhead and the cut keeps its length; this
/// divides nothing, and the cut is that much longer.
class ContePanels {
  ContePanels({
    required ProjectAccess project,
    required ChangeSink changes,
    required FrameIds frameIds,
    required ActiveCutControllers controllers,
    required ProjectSettings projectSettings,
    required AutoFrameForStroke autoFrame,
  }) : _project = project,
       _changes = changes,
       _frameIds = frameIds,
       _controllers = controllers,
       _projectSettings = projectSettings,
       _autoFrame = autoFrame;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final ActiveCutControllers _controllers;
  final ProjectSettings _projectSettings;
  final AutoFrameForStroke _autoFrame;

  /// The length a panel is born with: 「1+0」, a second of the work at its
  /// own rate.
  int get bornLength => _projectSettings.projectFrameRate.countingBase;

  /// Puts a blank panel of [bornLength] after [cutId]'s last one, the cut's
  /// end moved out with its row's as every splice moves it
  /// ([commitSpliceKeepingTheCutOnItsRow]) — one undo. Answers the frame of
  /// the cut's own it starts on, or null where no such cut is.
  ///
  /// A cut whose conte has no block shows ONE panel all the same, the whole
  /// cut: its row and that block are made first, as a stroke on it makes
  /// them ([AutoFrameForStroke.addConteCel]), in the same undo.
  ///
  /// ⛔It moves no focus: where to stand is the press's to say.
  int? append(CutId cutId) {
    int? start;
    _project.historyManager.runAsOneStep('Add conte panel', () {
      final bare = _project.cutById(cutId);
      if (bare == null) {
        return;
      }
      _autoFrame.addConteCel(bare);
      final row = storyboardLayerForCut(_project.cutById(cutId)!)!;
      final after = _oneMore(row);
      start = after.timeline.keys.last;
      commitSpliceKeepingTheCutOnItsRow(
        project: _project,
        controller: _controllers.timelineController,
        edits: [(before: row, after: after)],
        description: 'Add conte panel',
      );
    });
    if (start != null) {
      _changes.refreshAfterCutCommand();
      _changes.notifyChanged();
    }
    return start;
  }

  /// [row] with a blank panel after its last block.
  Layer _oneMore(Layer row) {
    final standing = ghostFreeTimeline(row);
    final cel = _frameIds.mintFrameId(row.id);
    return row.copyWith(
      frames: [...row.frames, Frame(id: cel, duration: 1)],
      timeline: SplayTreeMap<int, TimelineExposure>.of(standing)
        ..[drawingBlocks(standing).last.endIndexExclusive] =
            TimelineExposure.drawing(cel, length: bornLength),
    );
  }
}
