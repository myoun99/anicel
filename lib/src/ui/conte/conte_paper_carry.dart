import 'package:flutter/widgets.dart' show BuildContext;

import '../../core/identity_memo.dart';
import '../../models/conte/conte_carry.dart';
import '../../models/conte/conte_lines_ride.dart';
import '../../models/conte/conte_page_tabs.dart';
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/conte_group.dart' show contePanelsOf;
import '../../models/cut_id.dart';
import '../../models/cut_position.dart' show cutPositionOnCurrentTimeline;
import '../../models/frame_id.dart';
import '../../models/project.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track.dart';
import '../../models/track_conte_row.dart';
import '../editor_session_manager.dart';
import '../range_move_asking_first.dart';
import '../timeline/memo_token.dart' show ByIdentity;
import '../timeline/timeline_drag_preview.dart'
    show projectWithTimelineDragPreview;

/// Where a cell of the sheet finds its picture: a cut, and a frame of it.
typedef ContePictureAt = ({String cutId, int frame});

/// ONE HANDLE OF THE CONTE'S PAPER UNDER THE HAND, from the press to the
/// release: what it carries, how far, and the sheet as the release would
/// leave it.
///
/// 🗣️유저 2026-12-29: 「타임라인이랑 규칙 동일하게 다른컷에도 이동가능하고.
/// 물론 어태치된것들 따라이동. 이런거 최대한 기존 규칙 통일하면서 있던거
/// 재사용」 — a panel is moved by the drag that moves a band of the track's
/// conte row (`FrameRangeMoveDragVerbs.beginTrackRangeMoveDrag`), a cut by
/// the V row's (`CutMoveVerbs`): their previews, their refusals, their one
/// undo. A handle inside a band that is held carries the band, as a block
/// inside one does.
class ContePaperCarry {
  ContePaperCarry._(
    this._session, {
    required this.tab,
    required this.pages,
    required ConteSheetSource source,
    required double from,
    required Track track,
  }) : _source = source,
       _from = from,
       _track = track;

  /// The carry of [tab] — a handle of the sheet [source], laid on [pages] —
  /// by a hand that went down [from] cells into it ([conteCellsBefore]).
  /// Null where its cut is gone.
  static ContePaperCarry? take(
    EditorSessionManager session, {
    required ConteTab tab,
    required ConteSheetSource source,
    required List<ContePageLayout> pages,
    required double from,
  }) {
    final at = cutPositionOnCurrentTimeline(
      session.repository.requireProject(),
      CutId(tab.cell.cutId),
    );
    return at == null
        ? null
        : ContePaperCarry._(
            session,
            tab: tab,
            pages: pages,
            source: source,
            from: from,
            track: at.track,
          );
  }

  final EditorSessionManager _session;

  final ConteTab tab;

  /// The sheet as it lay when the hand went down: what the hand's travel is
  /// read on. ⛔Not the sheet it shows meanwhile — cells that move under
  /// the hand would carry it.
  final List<ContePageLayout> pages;

  final ConteSheetSource _source;
  final double _from;
  final Track _track;

  bool get _isCut => carriesTheCut(tab.of);

  late final List<ConteStop> _stops = _isCut
      ? conteCutStops(_track)
      : contePanelStops(_track);

  /// How many cells the hand has gone, in halves.
  double _gone = 0;

  /// What goes with the hand — null until it first goes half a cell, and
  /// where nothing would take it.
  ConteRun? _run;
  bool _begun = false;

  /// Whether the sheet shows something else than it did.
  bool get moves => _run != null && _session.dragPreview.value != null;

  /// The hand is [cells] cells into the sheet.
  void handAt(double cells) {
    final gone = ((cells - _from) * 2).truncateToDouble() / 2;
    if (gone == _gone) {
      return;
    }
    _gone = gone;
    if (!_begun) {
      _begun = true;
      _run = _isCut ? _takeTheCut() : _takeThePanel();
    }
    final run = _run;
    if (run == null) {
      return;
    }
    if (_isCut) {
      _session.cutMove.updateCutMoveDrag(conteCutsGone(_stops, run, gone));
    } else {
      _session.rangeMove.updateFrameRangeMoveDrag(
        frameDelta: contePanelsGone(_stops, run, gone),
      );
    }
  }

  ConteRun? _takeTheCut() {
    final cut = CutId(tab.cell.cutId);
    final held = _session.storyboardRows.storyboardSelectedCutIds;
    return _session.cutMove.beginCutMoveDrag(cut)
        ? _runOf((stop) => stop.cut == cut, (stop) => held.contains(stop.cut))
        : null;
  }

  ConteRun? _takeThePanel() {
    final at = _stops.indexWhere(
      (stop) => stop.cut == CutId(tab.cell.cutId),
    );
    final panel = _stops[at + tab.cell.cellIndex];
    final conte = trackConteRowId(_track.id);
    final row = LayerRowAddress(conte);
    final band = _session.trackFrameRangeSelection.value;
    final inTheBand =
        band != null &&
        band.trackId == _track.id &&
        band.coversRow(row) &&
        band.startFrame <= panel.start &&
        panel.end <= band.endFrameExclusive;
    if (!inTheBand) {
      _session.rangeSelections.updateTrackRangeSelection(
        trackId: _track.id,
        anchorRow: row,
        anchorGlobalFrame: panel.start,
        headGlobalFrame: panel.end - 1,
      );
    }
    final taken = _session.trackFrameRangeSelection.value;
    return taken != null &&
            _session.rangeMove.beginTrackRangeMoveDrag(conte, panel.start)
        ? _runOf(
            (stop) => stop == panel,
            (stop) =>
                taken.startFrame <= stop.start &&
                stop.end <= taken.endFrameExclusive,
          )
        : null;
  }

  /// The stop the hand took and those beside it that go with it — alone
  /// where the band is broken between them, as the drags have it.
  ConteRun _runOf(
    bool Function(ConteStop stop) taken,
    bool Function(ConteStop stop) held,
  ) {
    final at = _stops.indexWhere(taken);
    final band = [
      for (final (index, stop) in _stops.indexed)
        if (held(stop)) index,
    ];
    return band.contains(at) && band.last - band.first == band.length - 1
        ? (first: band.first, last: band.last)
        : (first: at, last: at);
  }

  final _shown = IdentityMemo<Project>();

  /// [project] as letting go now leaves it: under the drag's own preview,
  /// the lines of dialogue riding it ([projectWithLinesRidden]).
  Project shown(Project project) {
    final preview = moves ? _session.dragPreview.value : null;
    return preview == null
        ? project
        : _shown.resolve(
            identity: preview,
            key: ByIdentity(project),
            build: () => projectWithLinesRidden(
              project,
              projectWithTimelineDragPreview(project, preview),
            ),
          );
  }

  /// Where each cel's picture was — its first, for one shown twice.
  late final Map<FrameId, ContePictureAt> _pictures = {
    for (final cut in _source.cuts.reversed)
      for (final cell in cut.cells.reversed)
        if (cell.frameId case final cel?) cel: _pictureOf(cut, cell),
  };

  static ContePictureAt _pictureOf(ConteCutSource cut, ConteCellSource cell) =>
      (cutId: cut.cutId.value, frame: cell.pictureFrame);

  final _celsShown = IdentityMemo<Map<ContePictureAt, FrameId>>();

  /// Where the picture that [source] — the sheet laid from [shown] — has at
  /// [at] is to be found while the hand carries: nothing is written yet, so
  /// a panel's is where it was when the hand went down.
  ContePictureAt pictureAt(ConteSheetSource source, ContePictureAt at) {
    final cel = _celsShown.resolve(
      identity: source,
      build: () => {
        for (final cut in source.cuts)
          for (final cell in cut.cells)
            if (cell.frameId case final cel?) _pictureOf(cut, cell): cel,
      },
    )[at];
    return _pictures[cel] ?? at;
  }

  /// Lets go: what the sheet shows is written, the lines of dialogue with
  /// it, as one undo — or, where nothing moved, nothing is.
  Future<void> drop(BuildContext context) async {
    if (!moves) {
      letGo();
      return;
    }
    if (_isCut) {
      _session.contePanels.ridingLines(
        'Move cuts',
        _session.cutMove.endCutMoveDrag,
      );
      return;
    }
    await releaseRangeMoveAskingFirst(
      context,
      _session,
      through: (release) =>
          _session.contePanels.ridingLines('Move frame range', release),
    );
  }

  /// Lets go of it where it was.
  void letGo() {
    if (_run == null) {
      return;
    }
    if (_isCut) {
      _session.cutMove.cancelCutMoveDrag();
    } else {
      _session.rangeMove.cancelFrameRangeMoveDrag();
    }
  }

  /// The cell what was carried stands at now: its cut and the frame of the
  /// conte's it starts on.
  ({CutId cut, int frame}) landed() {
    final (cutId: _, :cel, :nth) = tab.of;
    final track = _session.repository
        .requireProject()
        .tracks
        .firstWhere((it) => it.id == _track.id);
    final panels = [
      for (final cut in track.cuts)
        for (final panel in contePanelsOf(cut))
          if (cel != null && panel.frameId == cel)
            (cut: cut.id, frame: panel.startIndex),
    ];
    return nth < panels.length
        ? panels[nth]
        : (cut: CutId(tab.cell.cutId), frame: tab.cell.source.startFrame);
  }
}
