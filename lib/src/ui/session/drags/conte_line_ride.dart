import '../../../models/cel_rekey.dart' show CelCutCrossing;
import '../../../models/conte_group.dart' show conteRowAtSeat;
import '../../../models/conte_line_move.dart';
import '../../../models/cut_id.dart';
import '../../../models/frame_id.dart';
import '../../../models/layer.dart';
import '../../../models/storyboard_timeline_layout.dart';
import '../../../models/timeline_coverage.dart' show drawingBlocks;
import '../../../models/timeline_exposure.dart';
import '../../../models/timeline_repeat.dart'
    show ghostFreeTimeline, rederiveRunBehaviors;
import '../../../models/track_conte_row.dart' show trackConteRowId;
import '../../../models/track_frame_axis.dart';
import '../../../models/track_frame_range.dart';
import '../../../models/track_transitions.dart' show cutDrawnFrameCount;
import '../../../services/project_lookup.dart' show celBankLanesOf;
import '../../storyboard_layer_policy.dart'
    show
        ConteRowPiece,
        conteRowGlobalFrameOf,
        conteRowPieces,
        minimumCutDurationForCamera;
import '../../timeline/timeline_drag_preview.dart';
import '../session_roles.dart';

/// One step of a [ConteLineRide]: the rows it leaves — the conte's, and
/// the synced rows riding it that carry cels — the cuts it lays again, the
/// cels it carries into other cuts, and how far the run went on the track.
typedef ConteLineStep = ({
  List<({Layer before, Layer after})> rows,
  Map<CutId, ({int before, int after})> lengths,
  List<CelCutCrossing> crossings,
  int went,
});

/// THE TRACK'S CONTE ON A MOVE OF THE TRACK'S BAND (I-73-cross-cut-sweep ②).
///
/// 🗣️유저 2026-12-01: 「다른컷끼리 콘티행 드래그로 블록 이동한다던가 싹 다」 ·
/// Q1 (12-02 → a): 「블록이 옮겨 가고 컷 길이가 따라간다」. The band's panels
/// on the track's conte base go as ONE row's blocks ([planConteLineMove]):
/// through one cut as that cut's row alone takes them, and on into the
/// next, the cuts' lengths following; the synced rows riding the conte take
/// their cels along ([conteRidersCarried]), Q2 refusing where a cut has no
/// such row.
///
/// It is the conte's part of a band move — one subject beside the S rows'
/// blocks, the lanes and the transition row, going the frames the group
/// goes.
class ConteLineRide {
  ConteLineRide._({
    required ProjectAccess project,
    required List<StoryboardTimelineLayoutEntry> entries,
    required List<ConteLineCut> line,
    required List<ConteLinePiece> band,
    required int runStart,
    required int grabFrame,
  }) : _project = project,
       _entries = entries,
       _line = line,
       _band = band,
       _runStart = runStart,
       _grabFrame = grabFrame;

  /// The ride of [live] on its track's [axis], the hand down at [grabFrame]
  /// — null where the band holds no whole panel of the track's conte base.
  static ConteLineRide? of(
    TrackFrameRangeSelection live, {
    required ProjectAccess project,
    required TrackFrameAxis axis,
    int? grabFrame,
  }) {
    final base = trackConteRowId(live.trackId);
    if (!live.spanRows.any((row) => row.blockLayerId == base)) {
      return null;
    }
    final entries = [
      for (final entry in axis.entries)
        if (conteRowAtSeat(entry.cut, 0) != null) entry,
    ];
    final pieces = conteRowPieces(
      entries,
      seat: 0,
      start: live.startFrame,
      endExclusive: live.endFrameExclusive,
    );
    final runStart = _firstWholePanelStart(pieces);
    if (runStart == null) {
      return null;
    }
    return ConteLineRide._(
      project: project,
      entries: entries,
      line: [
        for (final entry in entries)
          (cutId: entry.cut.id, row: conteRowAtSeat(entry.cut, 0)!),
      ],
      band: [
        for (final piece in pieces)
          (
            cutId: piece.entry.cut.id,
            start: piece.start,
            endExclusive: piece.endExclusive,
          ),
      ],
      runStart: runStart,
      grabFrame: grabFrame ?? runStart,
    );
  }

  final ProjectAccess _project;

  /// The track's cuts that hold a conte base, in track order, as they lay
  /// when the hand went down.
  final List<StoryboardTimelineLayoutEntry> _entries;
  final List<ConteLineCut> _line;
  final List<ConteLinePiece> _band;

  /// Where the run's first panel starts on the track, and where the hand
  /// went down.
  final int _runStart;
  final int _grabFrame;

  /// The step the hand [delta] frames along the track from where it went
  /// down makes — null where it moves nothing: the run where it was, in the
  /// cut it was in, or a move refused (a cut left with no panel, below the
  /// frames its camera's keys need, or a cel another lane of its bank still
  /// shows; a synced row's cel with no row to go to, Q2).
  ConteLineStep? step(int delta) {
    final plan = planConteLineMove(
      line: _line,
      band: _band,
      frameDelta: _lineFrameAt(_grabFrame + delta) - _lineFrameAt(_grabFrame),
      crossingRefused: _crossingRefused,
    );
    if (plan == null || !_keepsTheCameras(plan.lengths)) {
      return null;
    }
    final cuts = {for (final entry in _entries) entry.cut.id: entry.cut};
    final riders = conteRidersCarried(cuts, plan.crossings);
    if (riders == null) {
      return null;
    }
    final before = {
      for (final entry in _entries)
        for (final layer in entry.cut.layers) layer.id: layer,
    };
    return (
      rows: [
        for (final MapEntry(key: cutId, value: row) in plan.rows.entries)
          (before: before[row.id]!, after: _rederived(cutId, row)),
        for (final MapEntry(key: id, value: row) in riders.rows.entries)
          (before: before[id]!, after: row),
      ],
      lengths: {
        for (final MapEntry(key: cutId, value: length)
            in plan.lengths.entries)
          cutId: (before: cuts[cutId]!.duration, after: length),
      },
      crossings: [...plan.crossings, ...riders.crossings],
      went: _landedOnTheTrack(plan) - _runStart,
    );
  }

  /// [step] as the hand sees it under the drag: the rows, and the cuts laid
  /// again as the release will lay them ([cutTrimPreviewAsReleased]).
  BlockMoveDragPreview previewOf(ConteLineStep step) {
    final rows = {for (final row in step.rows) row.after.id: row.after};
    return BlockMoveDragPreview(
      previewLayers: rows,
      cuts: step.lengths.isEmpty
          ? null
          : cutTrimPreviewAsReleased(
              _project.repository,
              CutTrimDragPreview(
                previewDurations: {
                  for (final MapEntry(key: cutId, value: length)
                      in step.lengths.entries)
                    cutId: length.after,
                },
                previewLayers: rows,
              ),
            ),
      cutCrossings: step.crossings,
    );
  }

  /// [row] — a conte base [planConteLineMove] laid again — with its run
  /// edges derived for its cut, as every move's row is written.
  Layer _rederived(CutId cutId, Layer row) => rederiveRunBehaviors(
    row,
    drawnFrameCount:
        cutDrawnFrameCount(_project.repository.requireProject(), cutId) ??
        _project.cutById(cutId)?.duration ??
        0,
  );

  /// Where the frame [frame] of the track lies on the line — the frames of
  /// the cuts end to end, a gap between two read as the end of the one
  /// before it.
  int _lineFrameAt(int frame) {
    var line = 0;
    for (final entry in _entries) {
      final length = entry.endFrame - entry.startFrame;
      if (frame < entry.endFrame) {
        return line + (frame - entry.startFrame).clamp(0, length);
      }
      line += length;
    }
    return line;
  }

  /// Where the run [plan] lands starts on the track: its cut moved by every
  /// length the move changed before it.
  int _landedOnTheTrack(ConteLineMovePlan plan) {
    var shift = 0;
    for (final entry in _entries) {
      if (entry.cut.id == plan.landed.cutId) {
        return conteRowGlobalFrameOf(entry, plan.landed.start) + shift;
      }
      final length = plan.lengths[entry.cut.id];
      if (length != null) {
        shift += length - (entry.endFrame - entry.startFrame);
      }
    }
    return _runStart;
  }

  /// Whether a cel leaving [cutId]'s conte would leave a lane of its bank
  /// still showing it — a linked cut's (F-136), or the row's own once it is
  /// [laneAfter].
  bool _crossingRefused(
    CutId cutId,
    FrameId cel,
    Map<int, TimelineExposure> laneAfter,
  ) {
    final row = _line.where((cut) => cut.cutId == cutId).firstOrNull?.row;
    return row == null ||
        celBankLanesOf(
          _project.repository.requireProject(),
          cutId: cutId,
          layerId: row.id,
        ).exposes(cel, lane: laneAfter);
  }

  /// Whether every cut [lengths] shortens keeps the frames its camera's
  /// keys need (I-73-camera-row-Q4, [minimumCutDurationForCamera]) — a
  /// trim stops there, and a move that would go past it is none.
  bool _keepsTheCameras(Map<CutId, int> lengths) {
    final project = _project.repository.requireProject();
    for (final entry in _entries) {
      final length = lengths[entry.cut.id];
      if (length != null &&
          length < entry.cut.duration &&
          length <
              minimumCutDurationForCamera(
                entry.cut,
                drawnFrameCount:
                    cutDrawnFrameCount(project, entry.cut.id) ??
                    entry.cut.duration,
              )) {
        return false;
      }
    }
    return true;
  }

  /// Where the first panel [pieces] hold whole starts on the track; null
  /// where they hold none.
  static int? _firstWholePanelStart(List<ConteRowPiece> pieces) {
    for (final piece in pieces) {
      for (final block in drawingBlocks(ghostFreeTimeline(piece.layer))) {
        if (block.startIndex >= piece.start &&
            block.endIndexExclusive <= piece.endExclusive) {
          return conteRowGlobalFrameOf(piece.entry, block.startIndex);
        }
      }
    }
    return null;
  }
}
