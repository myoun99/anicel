import 'dart:collection' show SplayTreeMap;

import '../../models/conte/conte_lines_ride.dart';
import '../../models/cut_id.dart';
import '../../models/cut_position.dart' show cutPositionOnCurrentTimeline;
import '../../models/frame.dart';
import '../../models/layer.dart';
import '../../models/storyboard_timeline_layout.dart'
    show buildStoryboardTimelineLayout;
import '../../models/timeline_coverage.dart' show drawingBlocks;
import '../../models/timeline_exposure.dart';
import '../../models/timeline_repeat.dart' show ghostFreeTimeline;
import '../../models/track_id.dart';
import '../../services/editing/default_cut_helpers.dart' show bornLengthIn;
import '../../services/project_lookup.dart' show firstTrackRead;
import '../storyboard_layer_policy.dart' show storyboardLayerForCut;
import 'active_cut_controllers.dart';
import 'auto_frame_for_stroke.dart';
import 'drags/exposure_edge_drag.dart' show commitSpliceKeepingTheCutOnItsRow;
import 'session_roles.dart';

/// THE CONTE'S PANELS AND CUTS as its paper makes them: a panel more at a
/// cut's END ([append]), a cut more between two ([addCut]) — and what every
/// edit of the paper takes along ([ridingLines]).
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
    required AutoFrameForStroke autoFrame,
  }) : _project = project,
       _changes = changes,
       _frameIds = frameIds,
       _controllers = controllers,
       _autoFrame = autoFrame;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final ActiveCutControllers _controllers;
  final AutoFrameForStroke _autoFrame;

  /// Runs an [edit] the paper makes with the lines of dialogue riding it
  /// ([conteLinesRidden]) — one undo, named [description].
  void ridingLines(String description, void Function() edit) {
    final before = _project.repository.requireProject();
    _project.historyManager.runAsOneStep(description, () {
      edit();
      final ridden = conteLinesRidden(
        before,
        _project.repository.requireProject(),
      );
      if (ridden.isNotEmpty) {
        _controllers.timelineController.commitLayerTimelineDrags(
          ridden,
          description: description,
        );
        _changes.notifyChanged();
      }
    });
  }

  /// Puts a blank panel as long as one is born ([bornLengthIn]) after
  /// [cutId]'s last one, the cut's end moved out with its row's as every
  /// splice moves it ([commitSpliceKeepingTheCutOnItsRow]) — one undo.
  /// Answers the frame of the cut's own it starts on, or null where no such
  /// cut is.
  ///
  /// A cut whose conte has no block shows ONE panel all the same, the whole
  /// cut: its row and that block are made first, as a stroke on it makes
  /// them ([AutoFrameForStroke.addConteCel]), in the same undo.
  ///
  /// ⛔It moves no focus: where to stand is the press's to say.
  int? append(CutId cutId) {
    int? start;
    ridingLines('Add conte panel', () {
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

  /// Puts a cut after [after] — before the sheet's first where it is null —
  /// with no gap before it, and stands in it, as every new cut is stood in.
  /// Its name, its length and what it pushes are a new cut's own.
  ///
  /// 🗣️유저 2026-12-29: 「컷 추가를 그 왼쪽 여백쪽의 컷 사이에 + 두자. 이러면
  /// 언제든지 어떤상황에서든지 사이에 컷 추가나 뒤에 컷 추가같은거 되니까」.
  /// ⚖️Mine: where the sheet goes on into another track, the cut joins the
  /// track above the line.
  void addCut({required CutId? after}) {
    final seat = _seatAfter(after);
    if (seat == null) {
      return;
    }
    ridingLines(
      'Create Cut',
      () => _project.cutCommandCoordinator.createCut(
        trackId: seat.trackId,
        placement: (index: seat.index, leadingGapFrames: 0, duration: null),
      ),
    );
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  ({TrackId trackId, int index})? _seatAfter(CutId? after) {
    final project = _project.repository.requireProject();
    if (after != null) {
      final above = cutPositionOnCurrentTimeline(project, after);
      return above == null
          ? null
          : (trackId: above.trackId, index: above.cutIndex + 1);
    }
    final track =
        buildStoryboardTimelineLayout(project).firstOrNull?.trackId ??
        firstTrackRead(project)?.id;
    return track == null ? null : (trackId: track, index: 0);
  }

  /// [row] with a blank panel after its last block.
  Layer _oneMore(Layer row) {
    final standing = ghostFreeTimeline(row);
    final cel = _frameIds.mintFrameId(row.id);
    return row.copyWith(
      frames: [...row.frames, Frame(id: cel, duration: 1)],
      timeline: SplayTreeMap<int, TimelineExposure>.of(standing)
        ..[drawingBlocks(standing).last.endIndexExclusive] =
            TimelineExposure.drawing(
              cel,
              length: bornLengthIn(_project.repository.requireProject()),
            ),
    );
  }
}
