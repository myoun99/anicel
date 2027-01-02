import 'package:flutter/foundation.dart'
    show ChangeNotifier, ValueListenable, ValueNotifier, VoidCallback;

import '../../services/editing/active_cut_helpers.dart';
import '../../services/editing/layer_standing_after_change.dart'
    show conteRowAfterChange, conteRowHandedOff;
import '../../models/attached_layer_resolve.dart' show attachGroupSideOf;
import '../../models/attached_placement.dart';
import '../../models/cut.dart' show Cut;
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/project.dart' show Project;
import '../../models/standing_place.dart';
import '../../models/layer_folder.dart'
    show LayerFolderIndex, LayerFolderQueries, attachGroupBaseOf;
import '../../models/timeline_row_address.dart';
import '../../models/track.dart' show Track;
import '../../models/track_camera_row.dart';
import '../../models/track_conte_row.dart';
import '../../models/track_conte_words_row.dart';
import '../../models/track_id.dart';
import '../../models/track_projection_row.dart';
import '../../models/track_row_twirls.dart' show trackRowTwirlsOf;
import '../../models/track_transform_lane_carrier.dart'
    show trackIdOfTransformLaneCarrier;
import '../../models/working_panel.dart';
import '../timeline/layer_timeline_display_adapter.dart'
    show horizontalLayerDisplayOrder;
import '../timeline/property_lane_model.dart'
    show LayerRowHiddenBy, layerRowHiddenBy;
import '../timeline/timeline_current_row.dart' show currentRowIsInsideGroup;
import '../timeline/timeline_section_policy.dart'
    show SectionPlaces, timelineSectionForLayerKind;
import '../../services/commands/link_mirror.dart'
    show headMirrorTargets;
import '../../services/commands/update_layer_attach_folds_command.dart';
import '../../services/commands/update_layer_collapsed_command.dart';
import '../../models/cut_position.dart' show cutPositionOf;
import '../../services/project_lookup.dart'
    show cutIdOfLayer, layerAnywhereOrNull;
import '../timeline/number_lane.dart' show expressionLaneOf;
import 'playback_rig.dart';
import 'rail_view.dart';
import 'active_cut_controllers.dart';
import 'session_roles.dart';
import 'visibility_solo.dart';
import 'row_selection.dart';
import 'track_se_display.dart';
import 'range_selections.dart';

/// WHERE THE USER STANDS — the cut, the row and the layer the next verb
/// is about: selecting a cut, standing on a row, selecting a layer, and
/// the row that a folded rail hands its standing to.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP
/// cut, Round 6, 2026-09-03). Measured before cutting: three fields of
/// its own (the verb row, the timeline row, the last layer per cut) and
/// ten methods that are the only writers of them; the cut-switch rebuild
/// reads them five times from the session. It names the roles it needs
/// in its constructor.
///
/// ⛔The STORYBOARD RAIL's row is the fourth field, and it lives here for
/// the same reason as the other three: it is a panel's remembered row.
/// Parked on `StoryboardRows` it made that object and this one need each
/// other to be BUILT, which is a construction cycle, not a design (G0-2,
/// 2026-09-06).
class Standing {
  Standing({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required TimelineAccess timeline,
    required ActiveCutControllers controllers,
    required void Function(TrackId trackId) selectTrackCutAtPlayhead,
    required ValueListenable<bool> brushInputActive,
    required bool Function() sessionDisposed,
    required PlaybackRig playbackRig,
    required RowSelection rowSelectionVerbs,
    required VisibilitySolo solo,
    required TrackSeDisplay trackSe,
    required RangeSelections rangeSelections,
    required RailView railView,
    required bool Function(LayerId layerId) fxEnabledOf,
    required bool Function(Cut cut, LayerId? layerId) cutHasLayer,
    required bool Function(LayerId layerId, String laneId) hasLane,
    required List<String> Function(LayerId layerId, String laneId) lanesNow,
    required VoidCallback comeToTheCel,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _timeline = timeline,
       _controllers = controllers,
       _selectTrackCutAtPlayhead = selectTrackCutAtPlayhead,
       _brushInputActive = brushInputActive,
       _sessionDisposed = sessionDisposed,
       _playbackRig = playbackRig,
       _rowSelectionVerbs = rowSelectionVerbs,
       _solo = solo,
       _trackSe = trackSe,
       _rangeSelections = rangeSelections,
       _railView = railView,
       _fxEnabledOf = fxEnabledOf,
       _cutHasLayer = cutHasLayer,
       _rowHasLane = hasLane,
       _lanesNow = lanesNow,
       _comeToTheCel = comeToTheCel;

  final RangeSelections _rangeSelections;

  /// What the rail leaves off the screen, and the fx answer its filter asks —
  /// the standing law's two inputs besides the stack ([keepStandingShown]).
  final RailView _railView;
  final bool Function(LayerId layerId) _fxEnabledOf;

  /// Whether a cut SHOWS a row (`ActiveCutSpan.cutHasLayer`) — a cut of the
  /// selected track — asked through the session for the construction cycle
  /// that note names.
  final bool Function(Cut cut, LayerId? layerId) _cutHasLayer;

  /// Whether a row still has a lane ([LaneVerbs.hasLane]), asked through the
  /// session, which builds the lane verbs on this object.
  final bool Function(LayerId layerId, String laneId) _rowHasLane;

  /// The lanes a row has in a lane's place now ([LaneVerbs.lanesNow]), asked
  /// through the session as [_rowHasLane] is.
  final List<String> Function(LayerId layerId, String laneId) _lanesNow;

  /// Tells the hand the cel it stands on, once a stand is done
  /// ([StandingCelLayers.comeTo]).
  final VoidCallback _comeToTheCel;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final TimelineAccess _timeline;
  final ActiveCutControllers _controllers;

  /// Standing on a V row: its track's cut under the playhead becomes the
  /// active cut (`selectTrackCutAtPlayhead`). The session's own verb — it
  /// selects cuts and parks the playhead, which are the session's — so it
  /// comes as the question, the ninth family's cure for a cycle edge.
  final void Function(TrackId trackId) _selectTrackCutAtPlayhead;

  /// Whether a stroke is in flight — the session's `brushInputActive`.
  final ValueListenable<bool> _brushInputActive;

  /// Whether the session has been disposed — a plain flag, so it comes as
  /// the question.
  final bool Function() _sessionDisposed;
  final PlaybackRig _playbackRig;
  final RowSelection _rowSelectionVerbs;
  final VisibilitySolo _solo;
  final TrackSeDisplay _trackSe;

  /// 🚨F-20 (유저 2026-08-24): 「새 레이어를 만들어도 내부 액티브 레이어가 안
  /// 바뀐다 — 그 상태에서 아래 화살표를 누르면 바로 밑이 아니라 밑의 밑이
  /// 선택된다. 🚨UI만 바꾸고 내부를 안 바꾸는 자리가 더 있는지 전수 점검」.
  ///
  /// [selectLayer] keeps the timeline's row in step with the active layer,
  /// and it is not the only way the active layer moves: Add Layer seats one
  /// straight on the controller, and a controller REBUILD seats one through
  /// `initialActiveLayerId`. After either, the row was still the old layer's
  /// — so ↓ counted from there and landed a row further than it looked, and
  /// the flip counted the old row's blocks.
  ///
  /// ⛔It CANNOT be enforced at the read (the shape tried first). A row whose
  /// layer is not the active layer is legitimate: the storyboard's rails stand
  /// on a row WITHOUT taking the cut's drawing target (유저 2026-07-27), so an
  /// S row and the active cel layer disagree on purpose there — and
  /// overriding the read put the ring on the wrong row. The two writers say
  /// it instead, each where it moved the layer.
  ///
  /// ↩️F-187 (09-26): a stand made in the storyboard seats the timeline too
  /// now ([_seatTimelineOnStoryboardStand]) — the two still differ wherever
  /// the cut does not show the rail's row, and the reason above holds there.
  ///
  /// ↩️F-183 ③ (09-26): two writers were not all of them — the attach door,
  /// the duplicate, the paste and a cross-row drag's landing moved the layer
  /// too and said nothing. [followActiveLayer] now says it for every writer,
  /// at the session's one announcement, still only when the layer MOVED.
  ///
  /// The row you just made is the subject OF THE PANEL YOU MADE IT IN: made
  /// while working in the storyboard (whose layer pill makes S rows), it is
  /// that rail's row as well — the rail shows it, so that is where you stand.
  ///
  /// ↩️「The rail shows it」 meant a track's own row while this rail showed
  /// no row of a cut. A cut's conte group and its camera are shown on the
  /// track's projection rows now (I-73), so a row of them made there is
  /// stood on there (F-322, 유저 2026-10-09: 「콘티행 섰을때 레이어
  /// 종류버튼으로 어태치레이어 추가안되니 가능하도록」).
  void seatVerbRowOnActiveLayer() {
    final seated = _controllers.layerController.activeLayerId;
    if (seated == null) {
      return;
    }
    final row = LayerRowAddress(seated);
    final railRow = _working.value == WorkingPanel.storyboard
        ? _railRowShowing(seated)
        : null;
    if (_timelineRow == row &&
        (railRow == null || _storyboardRow == railRow)) {
      return;
    }
    _timelineRow = row;
    if (railRow != null) {
      _storyboardRow = railRow;
    }
    _railFollowsTheTimeline();
    publishCurrentRow();
  }

  /// The storyboard rail's row that shows [layerId]: its own for a track's
  /// row, the projection row for a row of a cut's conte group or its camera
  /// ([_projectionRowShowing]); null for a row the rail does not show.
  LayerRowAddress? _railRowShowing(LayerId layerId) {
    if (_trackSe.isTrackOwnedRailLayerId(layerId)) {
      return LayerRowAddress(layerId);
    }
    final projection = _projectionRowShowing(layerId);
    return projection == null ? null : LayerRowAddress(projection);
  }

  /// 🗣️I-126 (유저 2026-10-23): 「기본적으로 서로 서있는거 동기화되도록 …
  /// 글로벌에도 있는 행이면 같은곳에 서있고, 아니면 비디오행에 서있도록」 —
  /// where the TIMELINE stands, the rail stands: on the rail's row that shows
  /// the timeline's ([_railRowShowing]), or on that row's lane where the
  /// timeline stands on one ([_storyboardRowShowing]), and on the V row
  /// where the rail shows none. Returns whether the rail's lit row
  /// ([selectedRow]) moved.
  ///
  /// The other half is F-187's ([_seatTimelineOnStoryboardStand]). A stand
  /// is the panel's it is made in ([_working]): one made in the storyboard
  /// seats the timeline, and where the timeline has no such row it keeps
  /// its own (「…그냥 그대로둠. 아무것도 안하고」) — that keeping is no stand
  /// of the timeline's, so it moves nothing here.
  ///
  /// ↩️The rail kept its own row whatever the timeline stood on (2026-07-27):
  /// an S row or a conte stood on in the timeline found the storyboard on
  /// the V row, or wherever it had been left.
  bool _railFollowsTheTimeline() {
    if (_working.value != WorkingPanel.timeline) {
      return false;
    }
    final before = selectedRow;
    _storyboardRow =
        switch (_timelineRow) {
          LaneRowAddress(:final layerId, :final laneId) => switch (
            _storyboardRowShowing(layerId)
          ) {
            final shown? => LaneRowAddress(shown, laneId),
            null => null,
          },
          LayerRowAddress(:final layerId) => _railRowShowing(layerId),
          _ => null,
        } ??
        TrackRowAddress(_selection.selectedTrackId);
    return selectedRow != before;
  }

  /// Whether [panel] is on the screen ([panelInSight]). A panel is built
  /// only while it shows (유저 2026-10-14), so one off it hears nothing — it
  /// reads where it stands when it opens.
  bool _inSight(WorkingPanel panel) => _surfacesInSight[panel]!.isNotEmpty;

  /// 🗣️F-322: the rail's stand on a conte row follows its rows to the seat
  /// an edit moved them to — a drag, a delete, an undo — and goes where the
  /// timeline's delete hands off once the edit took them all
  /// ([conteRowAfterChange], [conteRowHandedOff]). The session asks it with
  /// every change it announces.
  ///
  /// Counted from the project the stand was written in ([_railStand]), not
  /// the last one announced: a door that stands before it announces — the
  /// row an edit seats ([seatVerbRowOnActiveLayer]) — wrote that seat in
  /// the project its edit made, and is never carried off by it.
  void followConteSeats() {
    final stand = _railStand;
    final before = stand?.stoodIn;
    final after = _project.repository.currentProject;
    if (stand == null ||
        before == null ||
        after == null ||
        identical(before, after)) {
      return;
    }
    final row =
        conteRowAfterChange(stand.row, before: before, after: after) ??
        conteRowHandedOff(stand.row, before: before, after: after);
    _storyboardRow = row;
    if (row != stand.row) {
      publishCurrentRow();
    }
  }

  /// The verbs' row FOLLOWS the active layer wherever the program moves it
  /// — a duplicate, a paste, an import, a block landing on another row, a
  /// hand-off after a delete, an undo that brings a row back. The session
  /// calls this with every change it announces, so no door can move the
  /// layer without moving the row.
  ///
  /// 🚨F-183 ③ (유저 2026-09-26): 「어태치 프리 레이어 만들고 난 직후 … 기존의
  /// 어태치 레이어 그 블록을 따라 플립됨 … 아래버튼 누르니 … 아래의 아래
  /// 레이어로 이동함. 즉 서있는 레이어 기준이 과거인거같음. 근본/구조적으로
  /// 해결」. F-20 put the seat in each door that moved the layer, and the
  /// list of doors was exactly the thing nobody could keep complete: the
  /// attach door, the duplicate, the paste and the landings of a cross-row
  /// drag all left the verbs on the row they started from.
  ///
  /// ⛔Not a read-side override (F-20 measured that one breaking the
  /// storyboard): it acts only when the active layer MOVED, and leaves a row
  /// that is already one of the active layer's own — its lanes — where it
  /// is. The storyboard rail stands without moving the active layer, so it
  /// never reaches here. ↩️F-187: its doors do move it now, through
  /// [_seatLayer], which seats the timeline's row in the same step — so this
  /// finds the row already there.
  ///
  /// 🚨THE SOLO FOLLOWS IT HERE TOO (R4 #7: switching the active layer
  /// re-solos), for the row's own reason. F-327 (유저 2026-10-09): 「솔로
  /// 레이어 on인상태로 레이어만들면 새 레이어에 서는데, 이전 레이어의 그림이
  /// on인채로 있음 … 거기서 레이어 다른곳에서면 정상적으로 돌아옴」 — it
  /// followed from [_seatLayer] alone, and Add Layer seats its new row
  /// straight on the controller. Only when the layer MOVED: re-applying it
  /// on every announcement would fight an eye clicked by hand.
  void followActiveLayer() {
    if (!_activeLayerNews.follow()) {
      return;
    }
    final active = _selection.activeLayerId;
    _solo.syncVisibilitySolo();
    final row = _timelineRow;
    if (active == null || row == null || row.owningLayerId == active) {
      return;
    }
    seatVerbRowOnActiveLayer();
  }

  /// A position told apart into its X and its Y, or put together again, is
  /// no lane of its row any more: where each panel stands and what is
  /// selected FOLLOW it onto the lanes that take its place — what disappears
  /// never keeps them (THE FOLD LAW, R5 #11). The session asks it with every
  /// change it announces, so its switch, an undo, a redo and a cut whose
  /// camera is the other way are one answer.
  void followPositions() {
    _rangeSelections.followRows(_rowsNow);
    final timeline = _timelineRow;
    final rail = _storyboardRow;
    _timelineRow = timeline == null ? null : _rowsNow(timeline).first;
    _storyboardRow = rail == null ? null : _rowsNow(rail).first;
    if (_timelineRow != timeline || _storyboardRow != rail) {
      publishCurrentRow();
    }
  }

  /// What stands in [row]'s place now — of the row in hand, for a conte or a
  /// camera row of the storyboard's rail.
  List<TimelineRowAddress> _rowsNow(TimelineRowAddress row) => switch (row) {
    LaneRowAddress(:final layerId, :final laneId) => [
      for (final lane in _lanesNow(
        _rowSelectionVerbs.layerActedOn(layerId),
        laneId,
      ))
        LaneRowAddress(layerId, lane),
    ],
    _ => [row],
  };

  /// F-20, the DELETE half: a row whose layer no longer exists is not a
  /// deliberate stand anywhere — it is a dangling id. A row that still
  /// resolves is left alone.
  ///
  /// Only the TIMELINE's row is judged here, and dropping it is enough: an
  /// empty timeline row reads as the active layer's ([timelineStandingRow]).
  /// The rail's row is judged where it is read ([selectedRow] and
  /// [storyboardStandingRow] fall back to the track row when the rail no
  /// longer shows what was stored) — ↩️judging it here too un-seated a V
  /// track's lane, whose carrier is no cut layer, onto the timeline on every
  /// rebuild.
  void unseatStrandedVerbRow() {
    final strandedOwner = _timelineRow?.owningLayerId;
    if (strandedOwner != null &&
        _project.rangeLayerById(strandedOwner) == null) {
      _timelineRow = null;
      publishCurrentRow();
    }
  }

  /// WHICH PANEL the frame-axis verbs, the arrows and the bound keys answer
  /// to: the one last touched (유저 2026-08-05 「마지막으로 무언가 액션이 있었던
  /// 패널을 기준으로」; 2026-09-24 「마지막으로 만진 패널 … 위아래 이동이
  /// 타임라인 내부로 샌다거나 그런거 싹 다 해결」).
  ///
  /// ↩️There used to be a THIRD row here — the verb's own, beside the two
  /// panels' rows — and every writer copied one of the two into it. A copy is
  /// a second answer, and it drifted: one lane arm served both panels, so a
  /// timeline lane stand wrote the storyboard's row; a V track's lane was
  /// un-seated onto the timeline on every rebuild; and a program re-seat of
  /// the drawing target (a hidden row's stand-in) took the flip off the
  /// storyboard in the middle of a walk. The verb's row is READ off the panel
  /// being worked in now ([currentRow]), so it cannot name a row that panel
  /// is not standing on.
  final ValueNotifier<WorkingPanel> _working = ValueNotifier(
    WorkingPanel.timeline,
  );

  WorkingPanel get workingPanel => _working.value;

  /// Rides beside [currentRowListenable]: a claim moves the panel
  /// without a session notify, and the flip's axis has to hear it — the
  /// X-sheet runs its frames down the page, the storyboard never does.
  ValueListenable<WorkingPanel> get workingPanelListenable => _working;

  /// [currentRow] as a LISTENABLE — R10 #19's other half. The row you are
  /// standing on is DRAWN now (the active layer's row, an fx header, a
  /// property lane), and the rails have to learn it moved WITHOUT a
  /// session notify: the claim that moves it fires on pointer-down, inside
  /// gestures whose whole contract is silence until release.
  ///
  /// A [ValueNotifier] only notifies on a real change, so pressing again
  /// in the row you are already standing on costs nothing — which is the
  /// common case, and the reason this can be published eagerly.
  ///
  /// Held HERE, beside its one writer ([publishCurrentRow]) — the session
  /// used to declare it for this object to reach (ARCH-session-state).
  final ValueNotifier<TimelineRowAddress?> currentRowListenable =
      ValueNotifier<TimelineRowAddress?>(null);

  /// The active layer as news, for what shows it without hearing the whole
  /// session — told at the announcement every door passes
  /// ([followActiveLayer]). ⚠️Not [currentRowListenable]: that is the row of
  /// the panel being worked in, the rail's while it is the storyboard.
  ValueListenable<LayerId?> get activeLayerListenable => _activeLayerNews;
  late final _StandNews<LayerId?> _activeLayerNews = _StandNews(
    () => _selection.activeLayerId,
  );

  /// The cut stood in as news, as [activeLayerListenable] is the active
  /// layer: for what shows it without hearing the whole session — told at
  /// the announcement every door passes ([followStoodCut]).
  ///
  /// 🗣️F-657 (유저 12-10: 「컷 경계 넘어가는건 여전히 조금 무겁긴」): a crossing
  /// is news to the conte's few pieces that show the cut stood in, not to
  /// its host ([EditorSessionManager.newsBesideTheCutRevision]).
  ValueListenable<CutId?> get stoodCutListenable => _stoodCutNews;
  late final _StandNews<CutId?> _stoodCutNews = _StandNews(
    () => _timeline.editingSession.activeCutId,
  );

  /// Tells [stoodCutListenable] the cut stood in, where it moved since it
  /// last told.
  void followStoodCut() => _stoodCutNews.follow();

  /// The storyboard rail's row ([selectedRow]) as news, as
  /// [stoodCutListenable] is the cut: for what shows which row that rail
  /// stands on without hearing the whole session — told at the announcement
  /// every door passes ([followRailRow]). Null where no track is there to
  /// stand on. ⚠️Not [currentRowListenable], the row of whichever panel is
  /// being worked in.
  ///
  /// 🔬A row picked on the conte's rail built the conte's whole host, 323 of
  /// the pick's 600 builds, for a colour on two rows (card
  /// a-conte-rail-pick-builds-the-host-and-the-canvas, 12-19).
  ValueListenable<TimelineRowAddress?> get railRowListenable => _railRowNews;
  late final _StandNews<TimelineRowAddress?> _railRowNews = _StandNews(
    () => (_project.repository.currentProject?.tracks.isEmpty ?? true)
        ? null
        : selectedRow,
  );

  /// Tells [railRowListenable] the rail's row, where it moved since it last
  /// told.
  void followRailRow() => _railRowNews.follow();

  /// The rail's row while the legend's filter spares it — the one thing a
  /// stand changes of WHICH rows the storyboard shows — and null while no
  /// filter is on.
  TimelineRowAddress? get railRowTheFilterSpares =>
      _railView.rowFilter.value.isActive ? selectedRow : null;

  void dispose() {
    _working.dispose();
    currentRowListenable.dispose();
    _activeLayerNews.dispose();
    _stoodCutNews.dispose();
    _railRowNews.dispose();
  }

  /// The TIMELINE's own row, the way [_storyboardRow] is the rail's: the
  /// layer or property lane last engaged there. Kept so that returning to
  /// the timeline restores the row you were on rather than resetting to
  /// whatever the active layer happens to be. Null = the active layer's row.
  TimelineRowAddress? _timelineRow;

  /// The storyboard rail's own selected row, as picked. Null = never
  /// picked, which reads as the selected track's V row.
  TimelineRowAddress? get _storyboardRow => _railStand?.row;

  set _storyboardRow(TimelineRowAddress? row) => _railStand = row == null
      ? null
      : (row: row, stoodIn: _project.repository.currentProject);

  /// [_storyboardRow] and the project it was written in — the one whose
  /// seats a conte row's address counts ([followConteSeats]). ONE field, so
  /// no write can leave the seat counted in another project.
  ({TimelineRowAddress row, Project? stoodIn})? _railStand;

  /// THE selected row of the STORYBOARD's rail — exactly ONE, whichever row
  /// was picked, the way the timeline has exactly one selected layer row.
  ///
  /// State of its OWN, not a projection of [SelectionAccess.activeLayerId].
  /// The two row
  /// selections are separate things (user decision 2026-07-27): a CUT's
  /// selected row is the active layer — the drawing target, remembered per
  /// cut — while this one says which row of THIS RAIL the user is on.
  /// Deriving it is what forced the previous "only a track-SE layer names a
  /// row here" rule, which made the rail's two row kinds unequal for no
  /// reason the rail itself has.
  ///
  /// Picking a row here therefore never moves the drawing target — not for
  /// a V row (a track has no layer to select) and not for an S row.
  /// ↩️F-187 (09-26): the storyboard's stands seat the timeline once they
  /// land ([_seatTimelineOnStoryboardStand]); this row is still its own
  /// store, and picking it ([selectRow]) is still not seating anything.
  /// ↩️I-126 (10-23): the timeline's stands write it in their turn
  /// ([_railFollowsTheTimeline]) — the two panels stand alike.
  ///
  /// A stored row that the rail no longer shows (its track's SE slot went
  /// away) falls back to the track row rather than lighting nothing.
  ///
  /// The track's CONTE rows and its CAMERA row are rows of this rail too
  /// (I-73, 유저 2026-10-08: 「콘티행에 서야 콘티행에 서도록」 · 「카메라는
  /// 로컬이랑 똑같이 최상단행」) — the selected track's own: they are there in
  /// every cut and in a gap, so each is stood on under the row's own address
  /// ([trackIdOfProjectionRow]) and never under a cut's layer.
  TimelineRowAddress get selectedRow => _railRowLitBy(_storyboardRow);

  TimelineRowAddress _railRowLitBy(TimelineRowAddress? row) {
    // A row the rail mints for the selected track lights as itself: a
    // projection row (I-73), and the words row (I-219).
    if (row is LayerRowAddress &&
        (_trackSe.isTrackOwnedRailLayerId(row.layerId) ||
            (trackIdOfProjectionRow(row.layerId) ??
                    trackIdOfConteWordsRow(row.layerId)) ==
                _selection.selectedTrackId)) {
      return row;
    }
    return TrackRowAddress(_selection.selectedTrackId);
  }

  /// The row the STORYBOARD's verbs act on: [selectedRow], or a lane of a
  /// row this rail shows.
  ///
  /// 🚨★★★IT READS THE STORE. ⛔Its claim used to read [selectedRow], and
  /// that getter answers a DIFFERENT question: 「which RAIL row is lit」. A
  /// lane is a subject (R10 #19) but never a rail row, so the getter
  /// collapses it to the track — and the claim, which fires on the host's
  /// OUTERMOST pointer-down, therefore ran last on every press and un-stood
  /// you from the lane the press had just stood on. One getter answering two
  /// questions, which is the shape CLAUDE.md names: 「한 플래그가 두 질문에
  /// 답하는 것도 발명이다」.
  ///
  /// 🚨It looked fine for a year because of an accident of timing: a finger
  /// stood on the RELEASE, after the claim, so the lane survived. A mouse
  /// never did — pressing a storyboard lane band with a mouse had been
  /// leaving the ring on the track row all along, and only lifting the
  /// finger's carve-out (터치 묘화 ON) made a test say so.
  ///
  /// ↩️The storyboard's VERBS kept making the same substitution after the
  /// claim stopped: its cursor block, its ＋ and its Edit asked [selectedRow],
  /// so their lane arms — 「A lane row holds keys, not blocks」, 「Standing on
  /// one of the row's LANES answers with the row」 — could never run, and a
  /// comma pressed while standing on an S row's lane re-timed the CUT.
  ///
  /// ⛔Only a lane THIS RAIL SHOWS ([_trackSe.trackOwnedRailOwner], the
  /// question already asked of a lane's carrier elsewhere).
  TimelineRowAddress get storyboardStandingRow =>
      _railRowAnswering(_storyboardRow);

  /// [storyboardStandingRow] with [stored] for the rail's row.
  TimelineRowAddress _railRowAnswering(TimelineRowAddress? stored) =>
      stored is LaneRowAddress &&
          _trackSe.trackOwnedRailOwner(stored.layerId) != null
      ? stored
      : _railRowLitBy(stored);

  /// The row the TIMELINE's verbs act on: the row it last stood on, else the
  /// active layer's — with nothing picked yet the row you are on is the one
  /// you draw on. Only a cut with no layers at all falls through to the
  /// track row.
  TimelineRowAddress get timelineStandingRow {
    final stored = _timelineRow;
    if (stored != null) {
      return stored;
    }
    final layerId = _selection.activeLayerId;
    return layerId == null
        ? TrackRowAddress(_selection.selectedTrackId)
        : LayerRowAddress(layerId);
  }

  /// Stores the rail's row. Returns whether the ANSWER moved — the store
  /// and the answer differ, since a row the rail no longer shows resolves
  /// back to the track row.
  bool storeStoryboardRow(TimelineRowAddress row) {
    final before = selectedRow;
    _storyboardRow = row;
    // Picking a rail row is also engaging it, so the verb follows (R10
    // #13): the storyboard is the panel being worked in.
    _engage(WorkingPanel.storyboard);
    return selectedRow != before;
  }

  /// The panel being worked in owns the frame-axis verbs (user, 2026-08-05:
  /// "마지막으로 무언가 액션이 있었던 패널을 기준으로"). Picking a row is
  /// no longer the only way to move the flip's subject — touching the
  /// panel at all is, because that is what "I am working here" looks like.
  ///
  /// Each panel stands on the row IT remembers rather than a fresh one, so
  /// coming back to the timeline lands on the lane you left open instead
  /// of dropping to the layer row.
  ///
  /// A claim never NOTIFIES the session. It fires on pointer-DOWN, and a
  /// ruler drag's whole contract is that it stays silent per move and
  /// commits once on release. What the rails DRAW rides
  /// [currentRowListenable] instead, so the row that moved repaints its
  /// own small cells and nothing else.
  void claimTimelineRow() => _engage(WorkingPanel.timeline);

  /// The storyboard's half of the same law: touching it hands the flip, the
  /// arrows and the bound keys its rail's row.
  void claimStoryboardRow() => _engage(WorkingPanel.storyboard);

  void _engage(WorkingPanel panel) {
    _working.value = panel;
    publishCurrentRow();
  }

  /// The surfaces showing each panel on the screen right now
  /// ([panelInSight]). A panel is on the screen while any of them is — and
  /// there are two while it moves between docks, because the new one mounts
  /// before the old one is gone. A panel that never said is not on it.
  final Map<WorkingPanel, Set<Object>> _surfacesInSight = {
    for (final panel in WorkingPanel.values) panel: <Object>{},
  };

  /// 🗣️유저 2026-09-25 (the-touched-panel-out-of-sight-Q1): 「화면에 남은
  /// 쪽이 받는다」. The panel being worked in leaving the screen — its tab put
  /// behind another, its rail group shut, the panel closed — hands the work
  /// to the other panel while THAT one is on the screen. With both off it,
  /// nothing moves. Coming back is no touch: its tab, or a press inside it,
  /// claims it again.
  ///
  /// ↩️The 09-24 doors all brought a panel forward; putting it away touched
  /// nothing, so the arrows, the flip and the keys went on walking a panel
  /// nobody could see.
  void panelInSight(
    WorkingPanel panel, {
    required Object surface,
    required bool inSight,
  }) {
    final surfaces = _surfacesInSight[panel]!;
    if (inSight) {
      surfaces.add(surface);
      return;
    }
    surfaces.remove(surface);
    if (surfaces.isNotEmpty || _working.value != panel) {
      return;
    }
    final other = switch (panel) {
      WorkingPanel.timeline => WorkingPanel.storyboard,
      WorkingPanel.storyboard => WorkingPanel.timeline,
    };
    if (_inSight(other)) {
      _engage(other);
    }
  }

  /// The row a frame-axis VERB acts on (R10 #13): the standing row of the
  /// panel being worked in.
  ///
  /// NOT the same thing as [selectedRow], and deliberately so. The user's
  /// correction when #13 was settled: a V row and a layer row are not
  /// siblings competing for one slot, they are a HIERARCHY — a V row is a
  /// cut, a layer row is a layer INSIDE a cut. So [selectedRow] keeps
  /// saying which row of the FILM is lit (and picking a layer still leaves
  /// it alone, the 2026-07-27 rule), while this says whose blocks the flip
  /// counts. Folding the two into one slot is what made picking a layer
  /// drop the rail's S-row highlight, which is not what either question
  /// was asking.
  TimelineRowAddress get currentRow => switch (_working.value) {
    WorkingPanel.timeline => timelineStandingRow,
    WorkingPanel.storyboard => storyboardStandingRow,
  };

  /// 🚨T4 — STANDING ON A ROW, as one verb.
  ///
  /// 유저 2026-08-13: 「선택된게 풀리는거, **어떤 행이든 액티브 바꾸면
  /// 풀리도록.** 지금 레이어 액티브 바꾸면 풀리는데 **트랜스폼 멤버 행
  /// 액티브로하면 안풀림**」.
  ///
  /// ★The law was right and its ADDRESS was wrong. 「클릭하면 선택이
  /// 사라진다」 was hung on the timeline host's `onSelectLayer` callback — a
  /// wrapper — so it covered the doors that happened to go through that
  /// wrapper and missed the ones that call the session directly. Standing on
  /// a property lane was one of those, and it will not be the last: a wrapper
  /// is a place, and every new door has to be told about it.
  ///
  /// A verb cannot be walked around. Every surface that means 「여기 서라」
  /// says it here, and what standing DOES is decided once.
  ///
  /// [row] is the address stood on; [frameIndex] seeks as well, for the
  /// surfaces where standing and seeking are one gesture (a lane band's
  /// cells). A label press leaves it null — a label names a ROW, and the
  /// frame stays where it was.
  /// [globalFrameIndex] is the same seek stated on the TRACK's global axis
  /// — the storyboard's rows press in global frames (C6 2026-08-17: their
  /// lane bands stand through THIS verb now instead of a hand-rolled
  /// clear-and-seek that restated the law without the T10 guard). At most
  /// one of the two frames is passed.
  /// [panel] is the panel the row is stood on IN. On the STORYBOARD's rails
  /// the row you stand on and the layer you draw on are separate states (유저
  /// 2026-07-27) — ↩️as STATE; once the stand and its frame have landed,
  /// this verb seats the timeline there too (F-187,
  /// [_seatTimelineOnStoryboardStand]). It is a parameter rather than a
  /// second verb because the clearing law is the same on both panels — only
  /// whose row it is differs, and stating that difference once here beats
  /// restating the law at each call site, which is the mistake T4 was.
  /// ↩️It was a flag, `takesLayerActive`, and a flag could say only half of
  /// it: a LANE stood on in either panel went through one shared lane arm,
  /// which wrote both panels' rows at once. The panel says the whole of it.
  ///
  /// [pressed] is what the press landed on where that is no row to stand on —
  /// a line of the layer panel, which stands on its layer's row: the
  /// selection it may be inside is of lines (F-759).
  void standOnRow(
    SelectableRowAddress row, {
    WorkingPanel panel = WorkingPanel.timeline,
    int? frameIndex,
    int? globalFrameIndex,
  }) {
    final before = _selection.activeLayerId;
    // A line of the layer panel stands on the row its cel is of.
    final stood = switch (row) {
      final TimelineRowAddress row => row,
      CelNodeRowAddress(:final held) => LayerRowAddress(held.row),
    };
    // 🚨T10. T4's law is untouched by this: the clearing still lives INSIDE
    // the verb rather than at its call sites — scattering it was T4's whole
    // bug. What changed is that the verb now asks a question first.
    //
    // A press that lands inside the current selection stands WITHOUT
    // clearing, because that press is most likely the start of a move.
    // Measured, not assumed: with this unconditional, turning the press-pick
    // on made an SE row move stop committing — the pick wiped the very rows
    // the move was about to carry.
    //
    // ⚠️A caller that names no frame is standing on the row AT THE
    // PLAYHEAD, so that is the cell the question is about. Falling back to
    // it rather than to "no cell" is what lets the guard see a cell range
    // at all: the surfaces reach this verb through a `ValueChanged<LayerId>`
    // that carries no frame, and a null there would make the guard blind to
    // exactly the selection it exists to protect.
    if (globalFrameIndex != null
        ? !_rangeSelections.standingInsideSelection(
            row,
            globalFrameIndex,
            true,
          )
        : !_rangeSelections.standingInsideSelection(
            row,
            frameIndex ?? _selection.currentFrameIndex,
          )) {
      // ⚠️The TIMELINE's four, not the marquee (F-86, 유저 「뭘 하든
      // 안사라지도록」): standing is a press about to work on THIS row, not a
      // 선택 해제 — and the artwork's selection is a tool still in hand.
      _selection.clearTimelineSelections();
    }
    final seeks = frameIndex != null || globalFrameIndex != null;
    // The cel under the playhead is on the way where a frame is named.
    final onTheStoryboard = seeks
        ? _project.standingCelLayers.passing(() => _standOnTheRow(stood, panel))
        : _standOnTheRow(stood, panel);
    _standOnTheFrame(
      frameIndex: frameIndex,
      globalFrameIndex: globalFrameIndex,
      then: () {
        if (onTheStoryboard) {
          _seatTimelineOnStoryboardStand(before: before);
        }
      },
    );
    // A row stood on already says nothing as it is stood on again, and the
    // way here may have gone over the cel it shows.
    _comeToTheCel();
  }

  /// [standOnRow]'s row, the frame left to it — whether it is one of the
  /// storyboard's.
  bool _standOnTheRow(TimelineRowAddress row, WorkingPanel panel) {
    switch (row) {
      case LayerRowAddress(:final layerId) when panel == WorkingPanel.timeline:
        selectLayer(layerId);
        return false;
      case LaneRowAddress() when panel == WorkingPanel.timeline:
        _standOnTimelineLane(row);
        return false;
      case LayerRowAddress() || LaneRowAddress():
        // The storyboard's rails: the rail's row — and the timeline's seat,
        // once the frame has landed.
        selectRow(row);
        return true;
      case TrackRowAddress():
        // A track row has no layer to make active, and it is the storyboard's
        // row whichever surface names it. ↩️Standing on it is standing on
        // the CUT, which seats one (F-187).
        selectRow(row);
        return true;
    }
  }

  /// Standing reached by a WALK — the layer keys and the flip's rows
  /// (`EditorActionIds.layerUp` · `layerDown`), on either panel: it lets the
  /// timeline's selections go wherever it lands, inside them too, as the
  /// frame flip and the one-frame step do at their own entrances
  /// (`FrameVerbs`), and stands there.
  ///
  /// 🗣️F-664 (유저 2026-12-07): 「프레임 선택범위하고 플립하면 풀리게하는거
  /// 레이어에도 똑같이 적용하라하지않았나? … 레이어 선택범위 내에서 이동해도
  /// 풀리게 하라하지않았나?」. ↩️The walk stood through [standOnRow] alone
  /// (60db8ef2e, 08-27), and so took on T10's guard — a PRESS inside the
  /// selection keeps it, being the start of a move (79b5b6fe8) — though a
  /// walk starts none: a step inside a layer range kept the range.
  void walkToRow(
    TimelineRowAddress row, {
    WorkingPanel panel = WorkingPanel.timeline,
  }) {
    _selection.clearTimelineSelections();
    standOnRow(row, panel: panel);
  }

  /// The frame a stand names, and [then] once it lands: a press on another
  /// cut's frame waits with its cut (the-standing-canvas-composes-a-frame-
  /// twice-before-its-picture-Q3 = stand), and what follows it is done in
  /// the cut it lands in — the timeline seated after the seat the cut
  /// switch makes, as it always came.
  void _standOnTheFrame({
    required int? frameIndex,
    required int? globalFrameIndex,
    required VoidCallback then,
  }) {
    if (frameIndex != null) {
      _selection.selectFrameIndex(frameIndex);
    }
    if (globalFrameIndex != null) {
      _selection.selectGlobalFrame(globalFrameIndex, then: then);
    } else {
      then();
    }
  }

  /// Re-publishes [currentRow]. Idempotent and cheap: call it after
  /// anything that could move the answer rather than reasoning about which
  /// writer was the one that did.
  ///
  /// Stands down while the answer would need a TRACK it cannot have (no
  /// row engaged, no active layer, and a project that may hold no tracks
  /// yet) — there is nothing to light in that state, and asking would
  /// throw.
  void publishCurrentRow() {
    // ⚠️Mutating the DISPOSED half of this guard away leaves every suite
    // green (measured 2026-09-28, the audit's seventeenth family): no route
    // in them reaches it after teardown with a row that moved, and the
    // notifier ignores an equal value. Kept for the route that would — a
    // write to a disposed notifier throws.
    if (_sessionDisposed() || !_currentRowAnswers) {
      return;
    }
    currentRowListenable.value = currentRow;
  }

  /// Whether [currentRow] can answer without a TRACK the film may not have
  /// yet — the timeline with no row engaged and no active layer, or the
  /// storyboard of an empty film.
  bool get _currentRowAnswers => switch (_working.value) {
    WorkingPanel.timeline =>
      _timelineRow != null || _selection.activeLayerId != null,
    WorkingPanel.storyboard =>
      _project.repository.requireProject().tracks.isNotEmpty,
  };

  /// THE FOLD LAW (R5 #11): what disappears never keeps the selection.
  /// Folding something you are standing INSIDE hands the standing row to
  /// whatever swallowed it.
  ///
  /// Two folds already obeyed this, each in its own place and its own
  /// words — a folder taking the selection off a member
  /// ([FoldersAndAttachments.toggleLayerCollapsed], R27 #24) and an attach base taking it off an
  /// attach row (the workspace's group fold, UI-R24 #4). The fx twirl and
  /// the lane-GROUP twirl did not, so closing a Transform group left you
  /// standing on a row that was no longer on screen, and the canvas went on
  /// refusing strokes for a lane nobody could see. Four folds, one rule,
  /// one place.
  ///
  /// [laneId] null means the whole twirl-down is closing (every lane of the
  /// layer goes), so the LAYER's own row is what swallows it — or, for a V
  /// track's lanes, whose carrier is no layer, the TRACK's row. A non-null
  /// [laneId] is a GROUP header closing, and it swallows its members alone
  /// — the header itself stays on screen and is where you land.
  ///
  /// A twirl is its row's (F-360), whichever rail pressed it: the fold hands
  /// on where the timeline stands, and where the storyboard stands in the
  /// row that shows the same lanes ([_storyboardRowShowing]).
  /// ↩️It took the panel whose rail folded and handed on there alone, while
  /// the storyboard's rail kept twirls of its own.
  void handOffCurrentRowOnFold(LayerId layerId, {String? laneId}) {
    if (laneId == null) {
      handOffOnFold(
        swallower: _rowSwallowingLanesOf(layerId),
        vanished: (address) =>
            address is LaneRowAddress && address.layerId == layerId,
      );
      // The storyboard row that shows this row's lanes twirls with it (I-73
      // ④ⓔ — the camera row's head is the timeline's camera row): its lanes
      // go too, and the row swallows them.
      final shown = _storyboardRowShowing(layerId);
      if (shown != null) {
        handOffOnFold(
          swallower: _rowSwallowingLanesOf(shown),
          vanished: (address) =>
              address is LaneRowAddress && address.layerId == shown,
          panel: WorkingPanel.storyboard,
        );
      }
      return;
    }
    final effects =
        layerAnywhereOrNull(
          _project.repository.requireProject(),
          layerId,
        )?.effects ??
        const [];
    // A lane's text is a row of its own under it, and heads none.
    final texted = expressionLaneOf(laneId);
    final header = texted ?? laneId;
    bool isInside(TimelineRowAddress address, LayerId row) => texted == null
        ? currentRowIsInsideGroup(address, row, laneId, effects: effects)
        : address == LaneRowAddress(row, laneId);
    handOffOnFold(
      swallower: LaneRowAddress(layerId, header),
      vanished: (address) => isInside(address, layerId),
    );
    // …and a group the storyboard's row draws shuts there too (I-73 ④ⓔ):
    // its header swallows the members you stood in.
    final shown = _storyboardRowShowing(layerId);
    if (shown != null) {
      handOffOnFold(
        swallower: LaneRowAddress(shown, header),
        vanished: (address) => isInside(address, shown),
        panel: WorkingPanel.storyboard,
      );
    }
  }

  /// The row that swallows [rowId]'s lanes as they fold: the row itself —
  /// or, for a V row's lanes, whose carrier is no layer, the TRACK's row.
  TimelineRowAddress _rowSwallowingLanesOf(LayerId rowId) =>
      switch (trackIdOfTransformLaneCarrier(rowId)) {
        final track? => TrackRowAddress(track),
        null => LayerRowAddress(rowId),
      };

  /// The storyboard's row that shows [layerId]'s lanes — a track's own row
  /// (an S row, the V row's carrier) as itself, for the rails draw it as
  /// one row; the camera row of its cut's track for its camera, a conte row
  /// for a row of its conte group ([projectionRowIdOf]) — or null for
  /// every other layer.
  LayerId? _storyboardRowShowing(LayerId layerId) {
    final project = _project.repository.requireProject();
    if (trackRowTwirlsOf(project, layerId) != null) {
      return layerId;
    }
    return _projectionRowShowing(layerId);
  }

  /// The storyboard's projection row that shows [layerId] — the camera row
  /// of its cut's track for its camera, a conte row for a row of its conte
  /// group ([projectionRowIdOf]) — or null for every other layer.
  LayerId? _projectionRowShowing(LayerId layerId) {
    final home = _homeOf(layerId);
    return home == null ? null : projectionRowIdOf(home.$1, home.$2, layerId);
  }

  /// The track and the cut [layerId] stands in, or null — the project's
  /// one find of where a layer lives ([cutIdOfLayer], [cutPositionOf]).
  /// ↩️It walked the tracks for it by hand
  /// (near-miss-copies-in-the-timeline-and-conte ③, 2026-12-04).
  (TrackId, Cut)? _homeOf(LayerId layerId) {
    final model = _project.repository.requireProject();
    final cutId = cutIdOfLayer(
      model,
      layerId,
      standing: _timeline.editingSession.activeCutId,
    );
    final home = cutId == null ? null : cutPositionOf(model, cutId);
    return home == null ? null : (home.track.id, home.cut);
  }

  /// An ATTACH GROUP folding shut: every row the group holds — the rows
  /// [attachGroupBaseOf] names its base for — leaves, and the BASE swallows
  /// them (UI-R24 #4).
  ///
  /// 🚨F-81 (유저 2026-09-11): 「어태치폴더에 서있는 채로 기준레이어의 접기버튼
  /// 누르면 폴더에 서있는채임. 어태치레이어에 서있을때 접으면 제대로 기준 레이어에
  /// 서있도록 바뀌는데. 이런 규칙 다른거 법 하나로 싹 통일」. The rail asked only
  /// whether the ACTIVE row was an attach row of the base, so the organizer
  /// folder — and a nested one — stayed standing after the fold took them off
  /// the screen.
  ///
  /// 🔎The group shuts on the storyboard's rail too — the fold state is one
  /// for both panels — so the conte rows it holds hand the storyboard on to
  /// the base's conte row (board
  /// `conte-attach-fold-leaves-the-conte-panel-standing-inside`). ↩️Only the
  /// timeline was handed on, and the conte panel went on standing in a row
  /// the fold had taken off its rail.
  ///
  /// Only the rows on the [sides] shutting leave (I-175): the other half
  /// stays on the screen, and a row on it goes on standing.
  void handOffCurrentRowOnAttachFold(
    LayerId baseId,
    Set<AttachedPlacement> sides,
  ) => _handOffOnGroupFold(
    baseId,
    (cut) => {
      for (final layer in cut.layers)
        if (attachGroupBaseOf(layer, cut.layers) == baseId &&
            sides.contains(attachGroupSideOf(layer, cut.layers)))
          layer.id,
    },
  );

  /// A FOLDER folding shut: every row filed in it leaves, and the FOLDER
  /// swallows them (R27 #24) — on the storyboard's rail too, where it is a
  /// 공정 folder of a track's conte (I-99).
  ///
  /// ↩️The folder's fold handed the timeline on alone, from the cut stood
  /// in, and the conte panel went on standing in a row the fold had taken
  /// off its rail — the attach fold's lesson above, learned again.
  void handOffCurrentRowOnFolderFold(LayerId folderId) => _handOffOnGroupFold(
    folderId,
    (cut) => {
      for (final layer in cut.layers.subtreeMembersOf(folderId)) layer.id,
    },
  );

  /// THE GROUP FOLD's hand-off: the rows of [head]'s group — [membersIn]
  /// its cut — leave, and [head] swallows them, on the timeline and on the
  /// storyboard, where the same rows are rows of a track's conte
  /// ([projectionRowIdOf]).
  void _handOffOnGroupFold(
    LayerId head,
    Set<LayerId> Function(Cut cut) membersIn,
  ) {
    final home = _homeOf(head);
    if (home == null) {
      return;
    }
    final (trackId, cut) = home;
    final group = membersIn(cut);
    bool holds(TimelineRowAddress address, Set<LayerId> rows) =>
        switch (address) {
          LayerRowAddress(:final layerId) => rows.contains(layerId),
          LaneRowAddress(:final layerId) => rows.contains(layerId),
          _ => false,
        };

    handOffOnFold(
      swallower: LayerRowAddress(head),
      vanished: (address) => holds(address, group),
    );
    final shownHead = projectionRowIdOf(trackId, cut, head);
    if (shownHead == null) {
      return;
    }
    final shown = group
        .map((layerId) => projectionRowIdOf(trackId, cut, layerId))
        .whereType<LayerId>()
        .toSet();
    handOffOnFold(
      swallower: LayerRowAddress(shownHead),
      vanished: (address) => holds(address, shown),
      panel: WorkingPanel.storyboard,
    );
  }

  /// THE FOLD LAW's one body: the row selection gives what [vanished] names up
  /// to [swallower] ([RowSelection.foldRowSelection]), and when the fold took
  /// the row you stand on — or the active layer — that goes to [swallower]
  /// too.
  ///
  /// ↩️「Four folds, one rule, one place」 above was the aim more than the
  /// code: the folder fold and the attach group fold kept bodies of their own
  /// until F-81, and the attach one asked a narrower question than the fold it
  /// answered for.
  ///
  /// [panel] is the panel whose rail folded, and what the fold hands on is
  /// where THAT panel stands — not which panel you are working in. ↩️Only
  /// the timeline's twirls reached this law, so folding a storyboard row's
  /// lanes left the storyboard standing on a lane nobody could see: the
  /// window drew the row while the flip walked the lane a frame at a time,
  /// and Delete aimed at its keys.
  ///
  /// A row of the timeline's goes with what the layer panel lists under it —
  /// its cels and the layers inside them: one rail's folds are the other's.
  void handOffOnFold({
    required TimelineRowAddress swallower,
    required bool Function(TimelineRowAddress address) vanished,
    WorkingPanel panel = WorkingPanel.timeline,
  }) {
    _rowSelectionVerbs.foldRowSelection(
      vanished: (row) => switch (row) {
        final TimelineRowAddress row => vanished(row),
        CelNodeRowAddress(:final held) =>
          panel == WorkingPanel.timeline &&
              vanished(LayerRowAddress(held.row)),
      },
      swallower: swallower,
    );
    if (panel == WorkingPanel.storyboard) {
      // The rail's own row; the drawing target is not its business
      // (유저 2026-07-27).
      if (vanished(storyboardStandingRow)) {
        _storyboardRow = swallower;
        publishCurrentRow();
      }
      return;
    }
    final activeLayerId = _selection.activeLayerId;
    final standsInside =
        vanished(timelineStandingRow) ||
        activeLayerId != null && vanished(LayerRowAddress(activeLayerId));
    if (!standsInside) {
      return;
    }
    switch (swallower) {
      case LayerRowAddress(:final layerId):
        _seatLayer(layerId);
      case LaneRowAddress():
        // The swallower stood on: the bands that do not hold it go, as a
        // seat's do ([RangeSelections.letTheBandGoOff]). ↩️The cut's band
        // went whatever it held — the rule before F-263, 「moving to
        // another row drops it」.
        _timelineRow = swallower;
        _bandLetGoOff();
        publishCurrentRow();
      case TrackRowAddress():
        break;
    }
  }

  /// The one door that stands on the storyboard WITHOUT [standOnRow] — the
  /// cells' press, which picks with [selectRow] and seeks the playback-aware
  /// way — runs its [stand] through here, so the timeline is seated after it
  /// the way the verb seats it ([_seatTimelineOnStoryboardStand]) — and
  /// waits for the pen as the verb does: the [stand] refused, the seat after
  /// it would still go to the row the storyboard stood on.
  void standInStoryboard(void Function() stand) {
    if (_brushInputActive.value) {
      return;
    }
    final before = _selection.activeLayerId;
    // What the timeline's row shows at the frame gone to is on the way: the
    // seat may be on another.
    _project.standingCelLayers.passing(stand);
    _seatTimelineOnStoryboardStand(before: before);
    _comeToTheCel();
  }

  /// 🗣️F-187 (유저 2026-09-26): 「se행에 선다던가 컷에 선다던가. 다 로컬인
  /// 타임라인패널에 반영? 통일되도록. 컷에서면 콘티레이어가 있다면 콘티레이어에
  /// 서도록」 · 「컷에설때 콘티레이어가 없다면 마지막에 선 레이어 그냥
  /// 그대로둠. 아무것도 안하고」 — a stand made in the storyboard is the
  /// timeline's too: a label's, a lane's, the ↑/↓ walk ([standOnRow]) and a
  /// cell's press ([standInStoryboard]).
  ///
  /// ↩️For those it reverses 2026-07-27's 「the row you stand on and the
  /// layer you draw on are separate states here」. What stays separate is
  /// the STORE: [selectedRow] is still which rail row is lit — ↩️and a
  /// timeline pick moves it now too (I-126, [_railFollowsTheTimeline]), the
  /// same answer from the other side. The seat is the program's
  /// ([_seatLayer]) — the drawing target and the timeline's row move, and
  /// the panel being worked in stays the storyboard.
  ///
  /// Asked ONCE, after the stand and its frame have landed, against
  /// [before] — the layer the stand found: an S row (or one of its lanes)
  /// the cut shows seats its layer; the track's conte row seats the conte
  /// layer of the cut it stands in ([layerAConteStandSeats]). A row the cut
  /// does not show — a gap has no cut, a V lane's carrier is no layer —
  /// seats nothing.
  ///
  /// ↩️THE V ROW SEATS NO ROW OF ITS CUT (I-73, 유저 2026-10-08): 「컷에
  /// 설때는 예전처럼 마지막에 섯던 행에 서있는채로 그대로. 콘티행에 서야
  /// 콘티행에 서도록」. 09-26's 「컷에서면 콘티레이어가 있다면 콘티레이어에
  /// 서도록」 was said while the cut block WAS its conte blocks; they are a
  /// row of their own now, and that sentence is that row's. Standing on a
  /// cut keeps [before] where the cut shows it, else the cut comes back on
  /// the row it was left on ([layerACutSwitchSeats]).
  ///
  /// A flip, a ruler seek and playback that cross a cut give the same answer
  /// ([layerACutSwitchSeats]).
  void _seatTimelineOnStoryboardStand({required LayerId? before}) {
    final cut = _project.activeCutOrNull;
    final seat = cut == null
        ? null
        : _layerTheStoryboardStandSeats(cut, before: before);
    if (seat != null) {
      _seatLayer(seat);
    }
  }

  LayerId? _layerTheStoryboardStandSeats(
    Cut cut, {
    required LayerId? before,
  }) => switch (storyboardStandingRow) {
    // A projection row's lane seats the row's layer, as an S row's lane
    // seats the S row's (I-73 ④ⓔ).
    final row when projectionRowUnder(row) != null =>
      layerAProjectionStandSeats(
        before: before,
        row: projectionRowUnder(row)!,
        cut: cut,
      ),
    LayerRowAddress(:final layerId) || LaneRowAddress(:final layerId)
        when _cutHasLayer(cut, layerId) =>
      layerId,
    TrackRowAddress() => _cutHasLayer(cut, before) ? before : null,
    _ => null,
  };

  /// 🚨The layer a CUT SWITCH lands the timeline on — every door that
  /// switches the cut asks this: [selectCut] (a flip, a ruler seek, a
  /// scrub's landing), playback's follow, and a command or a step of the
  /// history that stands in another cut
  /// (`EditorSessionManager.refreshAfterCutCommand`).
  ///
  /// 🗣️유저 (storyboard-flip-crosses-cut, 2026-09-27 답): 「따라간다 — 컷을
  /// 넘는 이동도 누를 때와 같은 답」. Working in the storyboard, a cut
  /// crossed is stood on the way a press stands on it (F-187,
  /// [_layerTheStoryboardStandSeats]). Anywhere else — or when that has no
  /// answer — the cut comes back on the row it was left on.
  ///
  /// Both halves ask what [cutId] shows — so a cut not stood on yet is
  /// asked as the one switched to is: the warm that thaws the cel a step
  /// lands on ahead asks it of the cuts beside the active one
  /// (stepping-into-another-cut-stalls-the-ui-a-third-of-a-second-Q1).
  /// ↩️It was asked only after the new cut was active, and asked that.
  LayerId? layerACutSwitchSeats(CutId cutId, {required LayerId? before}) {
    final cut = _project.cutById(cutId);
    final storyboard =
        cut != null && _working.value == WorkingPanel.storyboard
        ? _layerTheStoryboardStandSeats(cut, before: before)
        : null;
    return storyboard ?? _controllers.rowLeftIn(cutId);
  }

  /// The layer standing on a CONTE CELL of the active cut seats (F-187):
  /// the cut's conte when it has one; else [before] — the layer you stood
  /// on — when the cut shows it (a track's S row does, in every cut); else
  /// null, and nothing is done: the cut's own landing ([selectCut]'s
  /// memory) stands (「컷에설때 콘티레이어가 없다면 마지막에 선 레이어 그냥
  /// 그대로둠. 아무것도 안하고」).
  ///
  /// ★One answer for every door that stands on a conte cell — the conte
  /// preview's cells here, the storyboard's conte rows at their seats
  /// ([layerAProjectionStandSeats], one body). ↩️The storyboard's V row was
  /// one of them until I-73 (10-08): it stands on the CUT, which seats no
  /// row ([_seatTimelineOnStoryboardStand]). ↩️It took a SEAT while the
  /// storyboard's conte rows came through here (I-73); they ask
  /// [layerAProjectionStandSeats] now, and the preview's cells are the
  /// conte's own.
  LayerId? layerAConteStandSeats({required LayerId? before}) =>
      layerAProjectionStandSeats(
        before: before,
        row: LayerRowAddress(trackConteRowId(_selection.selectedTrackId)),
      );

  /// The layer standing on a cell of the PROJECTION ROW [row] in the active
  /// cut seats: the cut's layer that row shows ([projectedRowOf]) — a seat of
  /// its conte group, or its camera layer (I-73 ④: 「타임라인의 자리 = 카메라
  /// 행」); else [before] when the cut shows it; else null, and the cut's own
  /// landing stands ([layerAConteStandSeats]'s rule, one body for both).
  /// Of [cut] where one is named — a cut a switch is asked of
  /// ([layerACutSwitchSeats]) — and of the active cut where none is.
  LayerId? layerAProjectionStandSeats({
    required LayerId? before,
    required TimelineRowAddress row,
    Cut? cut,
  }) {
    final shown = cut ?? _project.activeCutOrNull;
    if (shown == null) {
      return null;
    }
    final seated = projectedRowOf(shown, row);
    if (seated != null) {
      return seated.id;
    }
    return _cutHasLayer(shown, before) ? before : null;
  }

  /// Selects a row of the storyboard's rail by ADDRESS — the rail taps and
  /// the cells press come through here. A track row additionally promotes
  /// that track's cut under the playhead (UI-R18 #6); a layer row has no
  /// landing verb of its own, because the drawing target is not this
  /// selection's business. Under the pen it stays where it is, as every
  /// stand does (`EditorSessionManager.standOnRow`).
  void selectRow(TimelineRowAddress row) {
    if (_brushInputActive.value) {
      return;
    }
    switch (row) {
      case LayerRowAddress(:final layerId):
        // The row lives on a track, so picking it picks that track too —
        // the rail's row selection and the track selection must not
        // disagree (the range drag that follows a press resolves its rows
        // against the SELECTED track's rail).
        final owner = _trackSe.trackOwnedRailOwner(layerId);
        var trackMoved = false;
        if (owner != null && _selection.selectedTrackId != owner.id) {
          _timeline.editingSession.setSelectedTrackId(owner.id);
          trackMoved = true;
        }
        announceStand(moved: storeStoryboardRow(row), more: trackMoved);
      case LaneRowAddress():
        // R10 #19: a property row is a row you can be ON. The rail's own
        // highlight resolves it to the containing V row, like any other
        // in-cut row; what moves is the verb's subject.
        //
        // ↩️This arm served the TIMELINE's lanes as well, and wrote the
        // timeline's row here beside the rail's — so a lane stood on in one
        // panel became the row the OTHER panel came back to. The timeline's
        // lanes stand through [_standOnTimelineLane] now; this is the rail's.
        //
        // R5 #12: the CELL range goes — the CUT's band; the rail's own is
        // the track's, which holds its lanes (H20) and is not touched here.
        // ⚠️The timeline's lanes stopped dropping it once a band could hold
        // them ([_standOnTimelineLane]). The rail's still drop it: the
        // camera row's press stands through here without [standOnRow]'s T10
        // guard (the host's `_pressCameraCut`), so this is its one drop.
        _selection.clearFrameRangeSelection();
        announceStand(moved: storeStoryboardRow(row), more: false);
      case TrackRowAddress(:final trackId):
        _selectTrackCutAtPlayhead(trackId);
    }
    // Every arm can move the drawn row, and the track arm does it through
    // a path of its own — publishing once here beats three call sites that
    // must each remember.
    publishCurrentRow();
  }

  /// Standing on a LANE in the timeline. A lane becomes the verb's subject,
  /// so Add keys that property instead of adding a cel (R10 #19) — while
  /// its LAYER stays the drawing target, taken in the same step
  /// ([_seatLayer]): standing on a property must never cost you the layer.
  ///
  /// A lane lives in the TIMELINE here, so it is the timeline's row to
  /// remember: coming back to that panel restores the lane rather than
  /// dropping to the layer it hangs under.
  ///
  /// R5 #12 — a press outside the cell range drops it — is [standOnRow]'s
  /// guard (T10), as on every row. ↩️This arm dropped the range as well,
  /// whatever the press: a range was drawn on LAYER rows alone then, so a
  /// lane was always outside it. A sweep reaches into the lanes now (R27
  /// #14), and that clear took the band a press inside it was about to
  /// move (H20, 🧪2026-10-25).
  void _standOnTimelineLane(LaneRowAddress lane) {
    _working.value = WorkingPanel.timeline;
    _seatLayer(lane.layerId, row: lane);
  }

  void selectCut(CutId cutId) {
    if (cutId == _timeline.editingSession.activeCutId) {
      return;
    }
    // R15-⑤: never switch cuts under a live stroke.
    if (_brushInputActive.value) {
      return;
    }
    final before = _selection.activeLayerId;
    final fromGap =
        _timeline.editingSession.gapGlobalFrame != null ||
        _timeline.editingSession.activeCutId == null;
    _timeline.editingSession.setActiveCutId(cutId);
    // Keep the pair reconciled at the seam instead of only at read time:
    // selecting a cut selects its track, so the stored selection is right
    // the moment the cut is dropped (a gap park) rather than falling back.
    _timeline.editingSession.setSelectedTrackId(
      trackIdOfCut(_project.repository.requireProject(), cutId) ??
          _timeline.editingSession.selectedTrackId,
    );
    _selection.clearFrameRangeSelection();
    // The cut comes back on the row it was left on — or, working in the
    // storyboard, where a press would stand ([layerACutSwitchSeats]); never
    // visited (or the layer is gone — the rebuild's own guard) falls back
    // to the top row.
    _controllers.rebuild(
      preferredActiveLayerId: layerACutSwitchSeats(cutId, before: before),
    );
    // The solo's eyes are the cut's: the cut left gets them back and the
    // one come to is soloed on the row it stands on (F-635). Asked here, not
    // only as the row moves ([followActiveLayer]) — a track's S row stands
    // in every cut, and a switch that keeps it moves no row.
    // ↩️The eyes went back BEFORE the cut was left (UI-R4, 07-16), while
    // they were written through the active cut's controllers; they are
    // written by row anywhere now, so the order says nothing.
    _solo.syncVisibilitySolo();
    // F-169: the row is the program's pick, not yours — and the rail's view
    // may have changed since you left it.
    keepStandingShown(filterSparesStanding: false);
    if (fromGap) {
      // Activating a cut FROM the gap lands on ITS first frame (UI-R10
      // #14): the stale gap-global cursor never leaks into the new cut
      // (selectFrameIndex also clears the parking).
      _selection.selectFrameIndex(0);
    }
    _warmTheCutComeTo();
    _changes.notifyCrossed();
  }

  /// What a cut switched to by hand warms: the warm window yielded first,
  /// exactly as a frame seek does. A cut switch used to warm immediately,
  /// which was fine while switching was a click — but the V row's flip
  /// switches cuts once per press, so a run of them queued a full-canvas
  /// warm per step and the run stuttered on work it was about to
  /// invalidate anyway.
  ///
  /// ⛔Nothing while a run plays: the cut is the run's, landed where it
  /// crossed (`followPlaybackCut`), and its walk already follows what it
  /// plays — the cut crossed into among it. A crossing is no edit to stand
  /// the walk down for, nor a change of the pictures it walked over to walk
  /// again from the start (`PlaybackPrerenderScheduler.wake`).
  /// 🔬F-657 (12-12): the walk started over in the crossing's own frame —
  /// 13 of its 28 ms on the test VM, two cuts of twelve rows. Not what the
  /// user felt: on the main PC a run's crossing was no heavier than its
  /// other frames (검증/메인PC 17:01) — a wrong signal and its work, not a
  /// slow frame.
  void _warmTheCutComeTo() {
    if (_playbackRig.playback.isActive) {
      return;
    }
    _playbackRig.prerenderScheduler.notifyEditActivity();
    _changes.warmActiveCut();
  }

  /// Selects the CUT's row — the active layer, which is the drawing target
  /// and what the timeline's rail highlights — and the storyboard rail's own
  /// [selectedRow] follows it there (I-126, [_railFollowsTheTimeline]).
  /// ↩️It left the rail alone: the two row selections were separate (user
  /// decision 2026-07-27).
  ///
  /// Picking a layer is working in the timeline, so it engages it — R10 #13:
  /// the flip counts this layer's blocks from here.
  void selectLayer(LayerId layerId) {
    _working.value = WorkingPanel.timeline;
    _seatLayer(layerId);
  }

  /// [selectLayer] minus the engaging: the drawing target and the timeline's
  /// row move to [layerId], and the panel being worked in stays where it is.
  ///
  /// The PROGRAM's re-seats come here — a fold's swallower, an undo's walk, a
  /// hidden row's stand-in. ↩️They went through [selectLayer], so a cut
  /// switch whose remembered row happened to be hidden took the flip off the
  /// storyboard in the middle of a V-row walk: the storyboard's grammar
  /// leaking into the timeline's, which is the shape 유저 2026-09-24 named
  /// (「위아래 이동이 타임라인 내부로 샌다거나 그런거 싹 다 해결」).
  ///
  /// [row] is the timeline row to stand on when it is not the layer's own —
  /// one of its LANES, taken in the same publish, so re-standing on the
  /// lane you are on repaints nothing.
  ///
  /// 🗣️H98 (유저 2026-11-26: 「레이어이동도 재생헤드가 진짜 그림 준비되면
  /// 이동하는거랑 같은법」): a seat that changes what the canvas shows — the
  /// solo following it — waits for the picture of the row it goes to, as a
  /// move of the playhead does ([SelectionAccess.goToRow]).
  void _seatLayer(LayerId layerId, {TimelineRowAddress? row}) =>
      _selection.goToRow(layerId, () => _seatLayerNow(layerId, row: row));

  /// [_seatLayer] as it lands — letting go of the ranges it leaves
  /// ([_rangesLetGoOff]) unless it [keepsTheRanges].
  void _seatLayerNow(
    LayerId layerId, {
    TimelineRowAddress? row,
    bool keepsTheRanges = false,
  }) {
    var stood = false;
    // ALREADY-ACTIVE IS FREE. Every timeline cell tap calls this before it
    // seeks — `select()` sends the layer and the frame — and the seek itself
    // is deliberately notify-free (it rides the cursor notifier). This was
    // not: clicking a second cell in the row you are already on announced
    // app-wide and rebuilt the whole panel, which is what made cell
    // selection feel like it lagged behind the pointer.
    if (_selection.activeLayerId != layerId) {
      _controllers.layerController.selectLayer(layerId);
      // ↩️The solo followed the active layer from here, and from no other
      // door (F-327). It follows at the announcement below now, which every
      // door passes ([followActiveLayer]).
      stood = true;
    }
    // R10 #13: the TIMELINE's row moves with the layer — and the rail's row
    // with it, where the stand is the timeline's ([_railFollowsTheTimeline]).
    // ↩️It did NOT touch the rail's row (2026-07-27: 「that stays where the
    // user put it」) until I-126.
    _timelineRow = row ?? LayerRowAddress(layerId);
    final cleared = !keepsTheRanges && _rangesLetGoOff(layerId);
    if (_railFollowsTheTimeline() && _inSight(WorkingPanel.storyboard)) {
      stood = true;
    }
    // The drawn row rides its own notifier, so leaving a property lane for
    // its layer row repaints the rail even when nothing else changed —
    // "already active is free" stays true for the session notify.
    publishCurrentRow();
    announceStand(moved: stood, more: cleared);
  }

  /// Announces a stand that [moved] a row — as no more than that, unless it
  /// changed [more] or changes the rows themselves
  /// ([_aStandChangesTheRows]).
  void announceStand({required bool moved, required bool more}) {
    if (more || (moved && _aStandChangesTheRows)) {
      _changes.notifyChanged();
    } else if (moved) {
      _changes.notifyStood();
    }
  }

  /// Lets go of the ranges a seat on [layerId] leaves; whether any went. A
  /// band lives on the rows it COVERS: standing on a row outside them drops
  /// it — the cut's and the conte panel's over the track alike
  /// ([_bandLetGoOff]). The lane selection lives on its one layer.
  ///
  /// ↩️F-263 (유저 2026-10-02): 「프레임 여러행,여러프레임 복수선택하고
  /// 이동하려고 클릭할때, 선택내의 현재 행을 클릭해야 이동시작가능함.
  /// 선택된곳 어디든 클릭하면 이동시작하도록」. It read 「a frame-range
  /// selection is single-layer (UI-R8): moving to another row drops it」 and
  /// asked the ANCHOR row — true when a selection was one row. Since it
  /// spans rows (UI-R17 #8), a press on any other row it covered was let
  /// through by the press's own question ([standOnRow], T10: inside the
  /// selection holds it) and then dropped here, so the drag that followed
  /// swept a new selection instead of carrying this one.
  /// ↩️It asked the cut's band alone, of the layer seated: the conte
  /// panel's band stayed up past a stand outside it (card a-stand-outside-
  /// the-conte-band-keeps-it).
  bool _rangesLetGoOff(LayerId layerId) {
    final band = _bandLetGoOff();
    final lanes = _selection.laneRangeSelection.value;
    if (lanes == null || lanes.layerId == layerId) {
      return band;
    }
    _rangeSelections.clearLaneRangeSelection();
    return true;
  }

  /// Lets the band go that does not hold where the stand landed; whether it
  /// did ([RangeSelections.letTheBandGoOff]). The cut's band is asked of
  /// the timeline's row — a stand on the storyboard seats the timeline on
  /// the cut's layer its row draws —, the conte panel's of the row stood on
  /// in the panel worked in ([currentRow]).
  bool _bandLetGoOff() => _rangeSelections.letTheBandGoOff(
    cutRow: timelineStandingRow,
    stoodOn: currentRow,
  );

  /// Whether a stand changes more of a row than that it is stood on: a
  /// filter spares the row stood on, and a solo follows it.
  bool get _aStandChangesTheRows =>
      _railView.rowFilter.value.isActive || _solo.layerVisibilitySoloEnabled;

  /// Whether standing at [from] is standing somewhere other than [there] —
  /// the question an undo asks before it takes an edit back (I-41).
  ///
  /// A different cut or frame is; a different row is only while [there]'s
  /// row is still one of the cut's rows — asked of the rows the cut SHOWS
  /// (a track SE row stands there too, and is not in the cut's document).
  /// ⚠️A row that is gone is taken back right where the cut and frame
  /// match: a walk to it would arrive nowhere, and every press after it
  /// would walk again. A place whose cut is gone is nowhere to walk to —
  /// from a gap ([from] null) too, which is elsewhere from any cut.
  /// ↩️A gap walked before this was asked, to a cut that was gone too
  /// (F-559, 2026-11-04).
  ///
  /// A row is asked of the panel being worked in too ([_onAnotherRow]).
  bool isElsewhere(StandingPlace there, {required StandingPlace? from}) {
    if (_project.cutById(there.cut) == null) {
      return false;
    }
    if (from == null) {
      return true;
    }
    if (there.cut != from.cut || there.frame != from.frame) {
      return true;
    }
    final row = there.layer;
    if (row != null &&
        row != from.layer &&
        _project.layerById(row) != null) {
      return true;
    }
    return _onAnotherRow(there, from: from);
  }

  /// Whether the panel being worked in stands on another row at [from] than
  /// at [there], on the same layer: the timeline on another of its lanes, or
  /// off them; the storyboard on another row of its rail. ⛔Of that panel
  /// alone — a walk that moved the other one only would press for nothing
  /// the user can see.
  ///
  /// ⚠️A lane that is gone is the layer's own row, as a row that is gone is
  /// nowhere to walk to ([isElsewhere]).
  bool _onAnotherRow(StandingPlace there, {required StandingPlace from}) =>
      switch (_working.value) {
        WorkingPanel.timeline =>
          there.layer == from.layer && _laneAt(there) != _laneAt(from),
        WorkingPanel.storyboard => switch (there.rail) {
          final rail? => rail != from.rail && _railShows(rail),
          null => false,
        },
      };

  /// The lane of [place]'s layer stood on there — null on the layer's own
  /// row, and on a lane the layer has no more.
  LaneRowAddress? _laneAt(StandingPlace place) => switch (place) {
    (:final layer?, :final lane?, cut: _, rail: _, frame: _) => switch (
      LaneRowAddress(layer, lane)
    ) {
      final row when _hasLane(row) => row,
      _ => null,
    },
    _ => null,
  };

  /// Whether the row [lane] names still has it ([LaneVerbs.hasLane]) — the
  /// row in hand, for a conte or a camera row of the storyboard's rail.
  bool _hasLane(LaneRowAddress lane) => _rowHasLane(
    _rowSelectionVerbs.layerActedOn(lane.layerId),
    lane.laneId,
  );

  /// Whether the storyboard's rail would light [row], stood on: a row it no
  /// longer shows resolves back to the track's ([storyboardStandingRow]).
  bool _railShows(TimelineRowAddress row) =>
      _railRowAnswering(row) == row && (row is! LaneRowAddress || _hasLane(row));

  /// 🚨★★★I-41 — WALKS THE USER TO [place]: its cut, its row, its frame, and
  /// then shows the row.
  ///
  /// 🗣️유저 2026-09-24: 「그곳으로 이동해서 편집되돌리고」, with F-169's ②
  /// 「언두시에 접혀있는 레이어로 이동하면 펼치고 해당 레이어에 서게」 and ③
  /// 「스크롤밖이면 스크롤 조정」. What hides the row opens: its folders
  /// ([_openFoldersAbove]), then the rail's view of it ([keepStandingShown]
  /// with reveal), and the rails scroll it into view.
  ///
  /// ⚠️Only the cut, the row and the frame move (유저: 「화면 확대·스크롤·
  /// 선택범위·도구는 그대로」). The row is the lane stood on where it was one
  /// (F-727), and the storyboard's own while it is the panel worked in — the
  /// rail follows the timeline otherwise (I-126).
  ///
  /// [landed] once the user stands there — the walk waits for the frame's
  /// picture, and a move that comes first takes its place: one that never
  /// lands calls nothing.
  void standOn(StandingPlace place, {VoidCallback? landed}) {
    if (_project.cutById(place.cut) == null) {
      return;
    }
    // Its cut, its row and its frame land together, once the frame has its
    // picture (the-standing-canvas-composes-a-frame-twice-before-its-
    // picture-Q3 = stand: 「되돌리기」 among the doors that switch the cut).
    _selection.goToCut(
      place.cut,
      place.frame,
      // Its row with them (H98): the picture the walk waits for is the one
      // shown standing there.
      onRow: place.layer,
      stand: () {
        final row = place.layer;
        if (row != null && _project.layers.any((layer) => layer.id == row)) {
          _openFoldersAbove(row);
          // The walk moves where the timeline stands, not which panel you
          // are working in — an undo is a key, not a touch.
          // 🗣️It keeps every range as it is (I-41 「선택범위 … 그대로」;
          // a-stand-outside-the-conte-band-keeps-it-Q1, 유저 2026-12-04
          // 「되돌리기만 띠를 그대로」). ↩️It let the cut's band go when it
          // landed outside it, as a stand does.
          _seatLayerNow(row, row: _laneAt(place), keepsTheRanges: true);
        }
        _standTheRailOn(place.rail);
        _selection.selectFrameIndex(place.frame);
        keepStandingShown(reveal: true);
        _rangeSelections.revealSelection();
        landed?.call();
      },
    );
  }

  /// Puts the storyboard's rail on [row] while it is the panel worked in and
  /// still shows it — the stand alone: which panel is worked in, the track
  /// and the timeline's seat are the walk's own ([standOn]).
  void _standTheRailOn(TimelineRowAddress? row) {
    if (_working.value != WorkingPanel.storyboard ||
        row == null ||
        !_railShows(row)) {
      return;
    }
    final before = storyboardStandingRow;
    _storyboardRow = row;
    publishCurrentRow();
    announceStand(moved: storyboardStandingRow != before, more: false);
  }

  /// Where the user stands on each panel, as a place keeps it: the lane of
  /// the timeline's row, and the storyboard's row.
  ({String? lane, TimelineRowAddress rail}) get standingRows => (
    lane: switch (timelineStandingRow) {
      final LaneRowAddress row when _hasLane(row) => row.laneId,
      _ => null,
    },
    rail: storyboardStandingRow,
  );

  /// Opens every shut folder above [row], OUTSIDE history.
  ///
  /// ⛔A fold is an edit that undoes (유저 2026-08-29) — but this one is not
  /// the user's: it is the walk an undo makes, and written into history it
  /// would clear the redo side and make the NEXT undo re-fold the folder
  /// instead of taking the edit back, breaking both halves of I-41's
  /// answer (「다음 언두가 편집을 되돌린다」, 「리두대칭」). Decided on the
  /// I-41 card at 착수, 2026-09-24.
  void _openFoldersAbove(LayerId row) {
    final stack = _project.layers;
    final layer = stack.byId(row)!;
    final shut = [
      for (final folder in LayerFolderIndex(stack).ancestryOf(layer.folderId))
        if (folder.collapsed) folder.id,
    ];
    if (shut.isEmpty) {
      return;
    }
    shut.forEach(_openFold);
    _changes.notifyChanged();
  }

  /// Opens [row]'s fold — a folder's members, a base's attach group
  /// (`Layer.collapsed`) — OUTSIDE history ([_openFoldersAbove] says why),
  /// on every row the fold's own command writes ([headMirrorTargets]): its
  /// fold is its link group's (F-302) and its head's (I-73), and a walk that
  /// opened this cut's alone would leave one fold folded two ways. The rail
  /// reads it at once ([RailView.readFolds]).
  ///
  /// ONE write for the two folds the standing law opens: the folders above
  /// a row an undo walks back to, and the side of the attach group a row you
  /// went to rides ([attachSide], I-175 — that side alone opens). ↩️The
  /// attach group's was a write of its own on the rail's view until F-360,
  /// and the folders' reached the link group alone.
  ///
  /// Every row in ONE write ([ProjectRepository.updateLayers]), as the
  /// fold's own command writes them: a conte row's fold is its row's in
  /// every cut of the track (a-shift-click-over-cuts-hangs-the-app-at-1500-
  /// cuts, 2026-11-30).
  void _openFold(LayerId row, {AttachedPlacement? attachSide}) {
    final repository = _project.repository;
    final project = repository.requireProject();
    // A folder and a base stand in a cut; a row no cut holds folds nothing.
    final cutId = cutIdOfLayer(
      project,
      row,
      standing: _timeline.editingSession.activeCutId,
    );
    if (cutId == null) {
      return;
    }
    final uses = headMirrorTargets(project, cutId: cutId, layerId: row);
    repository.updateLayers({
      for (final use in uses)
        use.layerId: (layer) => attachSide == null
            ? UpdateLayerCollapsedCommand.writeCollapsed(layer, false)
            : UpdateLayerAttachFoldsCommand.writeFoldedAttaches(
                layer,
                layer.foldedAttaches.difference({attachSide}),
              ),
    });
    _railView.readFolds(repository.currentProject);
  }

  /// 🚨★★THE STANDING LAW (F-169, 유저 2026-09-24): ①「보이는거만 선택가능하고
  /// 안보이는거 선택되는상황엔 다른 보이는레이어 선택하도록」 ②「언두시에 접혀있는
  /// 레이어로 이동하면 펼치고 해당 레이어에 서게」.
  ///
  /// Asked after everything that can leave the active layer's row off the
  /// screen — a cut command's rebuild (a delete's hand-off, an undo, a redo),
  /// a cut switch, a new row, and the rail's own view changes — through the
  /// same [layerRowHiddenBy] the grids draw by. When the row is hidden:
  ///   - [reveal]: you WENT there — made the row, or an undo brought you back
  ///     to it. What hides it opens: its attach group unfolds (UI-R20 #9 —
  ///     a fresh attach layer is visible the moment it is made), its section
  ///     shows. A shut folder above it opens on the undo's walk
  ///     ([_openFoldersAbove], I-41), not here. ↩️This read 「what the
  ///     rail's VIEW hides it with — a folder's fold is the document's」
  ///     until F-360 made the attach group's fold the document's too; the
  ///     two still open where they did.
  ///   - otherwise another row takes the standing: the head of the fold it
  ///     is in (the attach group's base, the outermost shut folder — the
  ///     fold law's swallower, R5 #11), else the nearest shown row ABOVE it
  ///     on screen, else the first shown row (UI-R6 #3's order). See
  ///     [_standInFor].
  ///
  /// [filterSparesStanding]: a filter never hides the row you are editing
  /// ([TimelineRowFilter.allowsRow]). False when the PROGRAM picked the row —
  /// a hand-off, a cut switch — or the filter was just set (UI-R6 #3): an
  /// exemption is not a way onto the screen.
  void keepStandingShown({
    bool reveal = false,
    bool filterSparesStanding = true,
  }) {
    _keepStoryboardStandingShown();
    final activeId = _selection.activeLayerId;
    final stack = _project.layers;
    final activeIndex = stack.indexWhere((layer) => layer.id == activeId);
    if (activeIndex == -1) {
      return;
    }
    final active = stack[activeIndex];
    final places = SectionPlaces(stack);
    LayerRowHiddenBy? hiddenBy(Layer layer, {LayerId? spared}) =>
        layerRowHiddenBy(
          layer,
          places: places,
          hiddenSections: _railView.hiddenSections.value,
          rowFilter: _railView.rowFilter.value,
          attachFoldedRowIds: _railView.attachFoldedRowIds.value,
          standingLayerId: spared,
          fxEnabledOf: _fxEnabledOf,
        );
    if (hiddenBy(active, spared: filterSparesStanding ? active.id : null) ==
        null) {
      return;
    }
    // ③ (유저 2026-09-24): 「스크롤 너머의 다른 인덱스에 있는거라면 … 스크롤밖이면
    // 스크롤 조정하는것도 … 법/규칙 통일」. Either way the row you stand on
    // just came onto the screen without a pointer on it, so the rails bring
    // it into view — the law every pointerless move keeps (R5, 2026-08-09).
    if (reveal) {
      _openViewAround(active, stack);
      if (hiddenBy(active, spared: active.id) == null) {
        _rangeSelections.revealSelection();
        return;
      }
    }
    final standIn = _standInFor(active, stack, hiddenBy);
    if (standIn != null && standIn.id != active.id) {
      _seatLayer(standIn.id);
      _rangeSelections.revealSelection();
    }
  }

  /// 🗣️F-199 (유저 2026-09-27): 「콘티패널도 타임라인이랑 동일하게 se나
  /// 카메라섹션 접을수있게 로직통일」. The storyboard's rail leaves a hidden
  /// section out by the set the timeline's grids read, so a storyboard
  /// standing on one of its rows goes where the fold law sends a row that
  /// vanished — its track's V row ([handOffOnFold]). F-169's hand-off, said
  /// of the other rail.
  void _keepStoryboardStandingShown() {
    final hidden = _railView.hiddenSections.value;
    final wordsShown = _railView.conteWordsShown.value;
    if (hidden.isEmpty && wordsShown) {
      return;
    }
    Track? hiddenRowTrack(TimelineRowAddress address) {
      final layerId = switch (address) {
        LayerRowAddress(:final layerId) || LaneRowAddress(:final layerId) =>
          layerId,
        TrackRowAddress() => null,
      };
      final track = layerId == null
          ? null
          : _trackSe.trackOwnedRailOwner(layerId);
      if (layerId == null || track == null) {
        return null;
      }
      // The words row (I-219) is in no section: its own switch hides it.
      if (trackIdOfConteWordsRow(layerId) != null) {
        return wordsShown ? null : track;
      }
      // The conte rows and the camera row are rows of this rail by their own
      // addresses, and sit in the sections the timeline puts their kinds in
      // (I-73).
      final kind = trackIdOfConteRow(layerId) != null
          ? LayerKind.storyboard
          : trackIdOfCameraRow(layerId) != null
          ? LayerKind.camera
          : [track.transitionLayer, ...track.seLayers]
                .where((candidate) => candidate.id == layerId)
                .firstOrNull
                ?.kind;
      return kind != null && hidden.contains(timelineSectionForLayerKind(kind))
          ? track
          : null;
    }

    final track = hiddenRowTrack(storyboardStandingRow);
    if (track == null) {
      return;
    }
    handOffOnFold(
      swallower: TrackRowAddress(track.id),
      vanished: (address) => hiddenRowTrack(address) != null,
      panel: WorkingPanel.storyboard,
    );
  }

  /// [keepStandingShown]'s reveal: the section [layer] sits in shows, and
  /// the side of the attach group it rides unfolds ([_openFold]). One write
  /// each, only when shut.
  void _openViewAround(Layer layer, List<Layer> stack) {
    final section = SectionPlaces(stack).sectionOf(layer);
    final hidden = _railView.hiddenSections.value;
    if (hidden.contains(section)) {
      _railView.hiddenSections.value = {...hidden}..remove(section);
    }
    final baseId = attachGroupBaseOf(layer, stack);
    final side = attachGroupSideOf(layer, stack);
    if (baseId != null &&
        side != null &&
        _railView.attachFoldedRowIds.value.contains(layer.id)) {
      // Every use of the base unfolds with it (F-302) — every row that
      // wears its head (I-73).
      _openFold(baseId, attachSide: side);
    }
  }

  /// The row that stands in for hidden [layer]: the base of the attach group
  /// that folded it away, else the nearest shown row above it, else the
  /// first shown row. Null when no row is on screen.
  ///
  /// A shut FOLDER needs no arm of its own: its row sits right above its run
  /// on screen, so the nearest shown row above a member IS the outermost
  /// shut folder. An attach group's base can sit BELOW its rows (an above
  /// attach), and the fold law hands to the base wherever it sits (UI-R24
  /// #4) — a landing answers the same.
  ///
  /// Candidates are judged WITHOUT the filter's exemption — none of them is
  /// standing yet.
  Layer? _standInFor(
    Layer layer,
    List<Layer> stack,
    LayerRowHiddenBy? Function(Layer layer) hiddenBy,
  ) {
    var candidate = layer;
    if (hiddenBy(layer) == LayerRowHiddenBy.attachFold) {
      final baseId = attachGroupBaseOf(layer, stack);
      // A base never rides a group of its own, so one step is the whole way.
      final base = baseId == null ? null : stack.byId(baseId);
      if (base != null && hiddenBy(base) == null) {
        return base;
      }
      candidate = base ?? layer;
    }
    final display = horizontalLayerDisplayOrder(stack);
    final from = display.indexWhere((row) => row.id == candidate.id);
    // Screen-up = earlier in horizontal display order.
    for (var index = from - 1; index >= 0; index -= 1) {
      if (hiddenBy(display[index]) == null) {
        return display[index];
      }
    }
    return display.where((row) => hiddenBy(row) == null).firstOrNull;
  }
}

/// What of the stand is news ([Standing.activeLayerListenable],
/// [Standing.stoodCutListenable]). It holds no answer of its own: [value] is
/// the session's, so the two cannot come apart, and its listeners hear when
/// an announcement saw that answer move ([follow]).
class _StandNews<T> with ChangeNotifier implements ValueListenable<T> {
  _StandNews(this._read);

  final T Function() _read;

  /// The answer last told — none till the first announcement.
  Object? _told;

  @override
  T get value => _read();

  /// Whether the answer moved since it was last told — told now if it did.
  bool follow() {
    final now = _read();
    if (now == _told) {
      return false;
    }
    _told = now;
    notifyListeners();
    return true;
  }
}
