// The roles the editor session plays for its collaborators (round 8 of
// the audit, 2026-09-06). A collaborator names the roles it needs in its
// constructor and nothing else of the session is visible to it; the
// session is the one class that implements them all.
//
// 🚨EVERY MEMBER HERE IS ONE A COLLABORATOR ALREADY READ OR CALLED when the
// session was one class in 41 files (tool/refactor/session_map.dart
// measured it). Adding a member is widening the seam; the direction of
// travel is narrower roles, and a member no collaborator uses is deleted.

import 'package:flutter/foundation.dart';
import '../../services/editing/editing_session_state.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_point.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut.dart';
import '../../models/transform_track.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/storyboard_coverage.dart' show ConteFrames;
import '../../models/timeline_frame_range.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track.dart';
import '../../models/track_frame_range.dart';
import '../../models/track_id.dart';
import '../../models/track_frame_axis.dart';
import '../../services/commands/cut_command_coordinator.dart';
import '../../services/history_manager.dart';
import '../../services/project_lookup.dart' show CelOnRow, celOnRow;
import '../../services/project_repository.dart';
import '../timeline/timeline_cell_exposure_state.dart';
import 'standing_cel_layers.dart';

abstract interface class ProjectAccess {
  int get activeCutFrameCount;
  ConteFrames? get activeCutConteFrames;
  int get activeCutDrawnFrameCount;
  Layer? commitLayerById(LayerId layerId);
  CutCommandCoordinator get cutCommandCoordinator;
  HistoryManager get historyManager;
  Layer? layerById(LayerId layerId);
  Layer? rangeLayerById(LayerId layerId);
  ProjectRepository get repository;
  Track? trackById(TrackId trackId);
  int get activeCutGlobalStartFrame;
  int get activeCutMediaStartFrame;

  /// How a frame's place on its row is WRITTEN wherever a list names one:
  /// the number the ruler writes over it ([timelineFramePlaceLabel]), which
  /// follows the seconds display.
  ///
  /// 🗣️F-284 (유저 2026-10-04): 「이런 표기는 초+코마 표기로 바꾼거에
  /// 대응하도록 법 통일 … 링크된거 보여주는 창 다 법 통일해서 적용」. ⛔One
  /// answer for the session — a list that wrote its own would be the second
  /// notation.
  String framePlaceLabel(int frameIndex);
  CutId? get activeCutId;
  Cut? get activeCutOrNull;
  Cut? cutById(CutId cutId);

  /// Which layer of each cel the hand stands on.
  StandingCelLayers get standingCelLayers;
  BrushFrameKey brushFrameKeyForCut(
    Cut cut,
    LayerId layerId,
    PictureId pictureId,
  );
  bool isTrackSeLayerId(LayerId layerId);
  int rowAxisOffset(LayerId layerId);
  bool isTrackTransitionLayerId(LayerId layerId);
  List<Layer> get layers;
  Cut get requireActiveCut;
  Track? trackOwningCut(CutId cutId);
  Layer? trackSeGlobalLayerById(LayerId layerId);
}

/// The keys of a cel's pictures, asked of the project they are filed in.
extension CelPictureKeys on ProjectAccess {
  /// The key of every picture [row]'s cel [cel] in [cut] holds
  /// ([picturesOfCelOn]).
  Iterable<BrushFrameKey> keysOfCel(Cut cut, LayerId row, FrameId cel) =>
      picturesOfCelOn(
        cut.layers.byId(row),
        cel,
      ).map((of) => brushFrameKeyForCut(cut, row, of));

  /// The cel [held] is, or is in, to be told from others ([celOnRow]).
  CelOnRow celOf(CelNodeHeld held) => celOnRow(
    repository.requireProject(),
    held.row,
    held.cel,
    standing: activeCutId,
  );
}

abstract interface class SelectionAccess {
  Map<LayerId, T> bandRowsForSelection<T>(
    bool Function(Layer layer) accepts,
    Map<LayerId, T> Function(
      List<Layer> rows,
      ({int start, int endExclusive}) span,
    )
    inBand,
  );
  Layer? get activeLayer;
  LayerId? get activeLayerId;
  Track get activeTrack;
  bool get bandNamesRowsThisPressWouldMiss;
  bool bandOrActiveRow(
    bool bandAnswers,
    bool Function(Layer layer) accepts,
    bool Function(Layer layer) atPlayhead,
  );
  void clearFrameRangeSelection();
  void clearRowSelection();
  void clearStoryboardCutSelection();

  /// What the media pool has picked, let go (F-702-Q2).
  void clearMediaPoolPicks();
  void clearTimelineSelections();
  int get currentFrameIndex;
  int get editingGlobalFrame;
  ValueNotifier<TimelineFrameRangeSelection?> get frameRangeSelection;
  ValueNotifier<TimelineLaneSelection?> get laneRangeSelection;
  ValueNotifier<List<SelectableRowAddress>> get rowSelection;
  void selectFrameIndex(int frameIndex);

  /// [frame] of [cutId], open or not: the cut, its row and the frame land
  /// together, once a canvas that stands has the frame's picture
  /// (`StandsWithItsPicture`) — standing on [onRow], where [stand] seats
  /// one; [stand] stands on it once the cut is open — [selectFrameIndex]'s
  /// landing where none is given.
  void goToCut(
    CutId cutId,
    int frame, {
    VoidCallback? stand,
    LayerId? onRow,
  });

  /// [row] of the cut stood in, [seat] seating it: once a canvas that stands
  /// has the picture it shows there, with any move of the playhead that
  /// waits (`StandsWithItsPicture.moveToRow`, H98).
  void goToRow(LayerId row, VoidCallback seat);

  /// [then] once it lands — the cut it may go into open, its frame stood
  /// on (`StandsWithItsPicture`).
  void selectGlobalFrame(
    int globalFrame, {
    TrackFrameAxis? onAxis,
    VoidCallback? then,
  });
  Frame? get selectedFrame;
  TimelineRowAddress get storyboardStandingRow;
  TimelineRowAddress get timelineStandingRow;
  TrackId get selectedTrackId;
  ValueNotifier<TrackFrameRangeSelection?> get trackFrameRangeSelection;
}

abstract interface class ChangeSink {
  void notifyChanged();

  /// [notifyChanged] for a stand that moved nothing but the stand
  /// ([EditorSessionManager.newsRevision]).
  void notifyStood();

  /// [notifyChanged] for a crossing: the cut stood in moved, with what
  /// moving it moves ([EditorSessionManager.newsBesideTheCutRevision]).
  void notifyCrossed();
  void refreshAfterCutCommand({
    LayerId? preferredActiveLayerId,
    int? preferredFrameIndex,
    bool reveal = false,
    bool filterSparesStanding = true,
  });
  void warmActiveCut();
}

/// THE RETIME LAW — whether a row's timing is its own to move, asked two
/// ways: [standsDownFromRetime] by the RESHAPING verbs, [blockMoveEligible]
/// by a block MOVE. One law's two halves, so one role (the audit's
/// nineteenth family, 2026-09-28): the first had been sorted into
/// `ChangeSink` by the role generator, the second sat among the session's
/// internals, and the session's own comments already read one through the
/// other.
abstract interface class RetimeLaw {
  bool blockMoveEligible(LayerId layerId);
  bool standsDownFromRetime(LayerId layerId);
}

abstract interface class FrameIds {
  FrameId mintFrameId(LayerId layerId);
}

abstract interface class TimelineAccess {
  EditingSessionState get editingSession;
  TimelineCellExposureState exposureStateForLayer(Layer layer, int frameIndex);
  CanvasPoint layerAnchorPointAtFrame(Layer layer, int frameIndex);
  TransformPose layerPoseAtFrame(Layer layer, int frameIndex);
  TrackFrameAxis trackFrameAxis();
}
