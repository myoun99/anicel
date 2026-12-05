import 'dart:math' as math;

import '../../../controllers/timeline_controller.dart';
import '../../../models/attached_layer_resolve.dart'
    show isSyncedAttachedLayer;
import '../../../models/cut.dart';
import '../../../models/cut_end_gap.dart';
import '../../../models/cut_id.dart';
import '../../../models/held_blocks.dart' show HeldBand;
import '../../../models/layer.dart';
import '../../../models/layer_id.dart';
import '../../../models/storyboard_coverage.dart' show storyboardConteStart;
import '../../../models/timeline_coverage.dart' show TimelineBlockEdge;
import '../../../models/timeline_frame_range.dart'
    show TimelineFrameRangeSelection;
import '../../../models/track_transitions.dart' show cutDrawnFrameCount;
import '../../../services/project_lookup.dart' show cutIdOfLayer;
import '../../storyboard_layer_policy.dart';
import '../../timeline/timeline_drag_preview.dart';
import '../folders_and_attachments.dart';
import '../range_selections.dart';
import '../row_written_by_id.dart';
import '../session_roles.dart';
import '../track_se_display.dart';
import 'edge_drag_roles.dart';
import 'editor_drag_session.dart';

/// The cut-length half of a storyboard row's comma drag, snapshotted at the
/// press: the cut whose length rides the row's end, the row it rides, and
/// what both — plus the following cut's gap — measured before the gesture.
typedef CutSyncCapture = ({
  CutId cutId,
  LayerId layerId,
  int beforeDuration,
  int beforeRowEnd,
  CutId? nextCutId,
  int nextBeforeGap,
});

/// A synced cut resize: the durations and the gaps one release commits with
/// the layer edits.
typedef CutResize = ({Map<CutId, int> durations, Map<CutId, int> gaps});

/// What an exposure comma BEGIN is handed beyond [EdgeDragRoles]: the
/// cut-local SE lens — the one of these the drag keeps — and the four it
/// asks ONCE and never again (does this row own its own timing, does the
/// retime law stand the gripped row down, what does the live selection
/// cover, which of its rows may a retime touch).
typedef ExposureBeginRoles = ({
  TrackSeDisplay trackSe,
  FoldersAndAttachments folders,
  RetimeLaw retime,
  SelectionAccess selection,
  RangeSelections rangeSelections,
});

/// The live selection, when the dragged edge acts on it: a drawing block's
/// edge inside it, on a row it covers (UI-R17 #3). Null when the grip is
/// the block's alone.
TimelineFrameRangeSelection? _bandTheGripActsOn({
  required ExposureBeginRoles beginRoles,
  required ExposureGrip grip,
}) {
  final live = beginRoles.selection.frameRangeSelection.value;
  if (live == null ||
      // A row that reshapes never — a movie kept as a reference — is left
      // out of the selection's retime, so a grip on it trims its own block
      // alone rather than retiming every other row and not it.
      beginRoles.retime.standsDownFromRetime(grip.layerId) ||
      !live.coversLayer(grip.layerId) ||
      !live.contains(grip.blockStartIndex)) {
    return null;
  }
  return live;
}

/// The TRACK's band's blocks, by row, when the grip's block — at [start],
/// in its row's own keys — is one of them: every block it holds on every
/// row it spans, each row in its own keys — an S row's on the track, a
/// cut's conte rows' in each cut the band reaches
/// ([RangeSelections.trackSelectionBlockStartsByLayer]). Null when the
/// band does not hold that block.
///
/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위
/// 작동하게 … 싹 다」) with F-629 (12-01: 「일반 레이어와 최대한 똑같이」): a
/// grip inside the band is the band's, as inside the cut's selection.
/// ↩️The storyboard's grips — keyed on the track, or on another cut's
/// frames — acted on no band (UI-R18 #1's seam): the only bulk was the
/// cut's own selection's.
Map<LayerId, List<int>>? _trackBandTheGripActsOn({
  required ExposureBeginRoles beginRoles,
  required LayerId layerId,
  required int start,
}) {
  final held = beginRoles.rangeSelections.trackSelectionBlockStartsByLayer();
  return beginRoles.retime.standsDownFromRetime(layerId) ||
          !(held?[layerId]?.contains(start) ?? false)
      ? null
      : held;
}

/// The live selection held for the drag, so it follows its blocks through
/// the drag (F-619) — whether the grip acts on it or pushes its blocks from
/// beside it (F-619-Q1). However many blocks it holds — one is the
/// single-block drag's, more the bulk's — it is held: the count picks which
/// retime answers, never whether the band follows. [start] is the grip's
/// block in its row's own keys.
HeldBand? _holdTheBand({
  required ExposureBeginRoles beginRoles,
  required ExposureGrip grip,
  required int start,
}) {
  final cutLocal =
      !grip.startIsGlobal &&
      _bandTheGripActsOn(beginRoles: beginRoles, grip: grip) != null;
  final onTheTrack = _trackBandTheGripActsOn(
    beginRoles: beginRoles,
    layerId: grip.layerId,
    start: start,
  );
  return beginRoles.rangeSelections.holdBand(
    actsOnIt: cutLocal || onTheTrack != null,
  );
}

/// Captures the bulk-retime set when the dragged edge sits inside the live
/// selection (UI-R17 #3 → UI-R18 #1: SE rows join through the commit-key
/// seam — starts and before-layers are COMMIT forms). Null when this is a
/// single-block drag.
Map<LayerId, BulkRetimeRow>? _captureBulk({
  required EdgeDragRoles roles,
  required ExposureBeginRoles beginRoles,
  required ExposureGrip grip,
  required int start,
}) {
  final rows =
      (grip.startIsGlobal
          ? null
          : _cutLocalBulk(beginRoles: beginRoles, grip: grip)) ??
      _trackBulk(
        roles: roles,
        beginRoles: beginRoles,
        layerId: grip.layerId,
        start: start,
      );
  if (rows == null) {
    return null;
  }
  final multiBlock =
      rows.length > 1 || (rows[grip.layerId]?.starts.length ?? 0) > 1;
  return multiBlock ? rows : null;
}

/// The track's band's share of [_captureBulk]
/// ([_trackBandTheGripActsOn]): each row it holds blocks on, written where
/// it lives.
Map<LayerId, BulkRetimeRow>? _trackBulk({
  required EdgeDragRoles roles,
  required ExposureBeginRoles beginRoles,
  required LayerId layerId,
  required int start,
}) {
  final held = _trackBandTheGripActsOn(
    beginRoles: beginRoles,
    layerId: layerId,
    start: start,
  );
  return held == null
      ? null
      : {
          for (final MapEntry(key: id, value: starts) in held.entries)
            if (!beginRoles.retime.standsDownFromRetime(id))
              if (roles.project.rowWrittenById(id) case final before?)
                id: (starts: starts, before: before),
        };
}

/// The cut's own selection's share of [_captureBulk].
Map<LayerId, BulkRetimeRow>? _cutLocalBulk({
  required ExposureBeginRoles beginRoles,
  required ExposureGrip grip,
}) {
  final live = _bandTheGripActsOn(beginRoles: beginRoles, grip: grip);
  if (live == null) {
    return null;
  }
  final rows = <LayerId, BulkRetimeRow>{};
  for (final row in beginRoles.rangeSelections.retimableSpanRows(live)) {
    final starts = beginRoles.rangeSelections.selectionBlockStarts(
      row.display,
      live.startIndex,
      live.endIndexExclusive,
    );
    if (starts.isEmpty) {
      continue;
    }
    rows[row.id] = (
      starts: [
        for (final start in starts)
          beginRoles.trackSe.commitBlockStart(row.id, start),
      ],
      before: row.commit,
    );
  }
  return rows;
}

/// Snapshots the cut-length half of an exposure comma drag (feedback #9).
///
/// A storyboard row ANYWHERE in the drag brings its cut's length along —
/// whether it is the row the pointer grabbed ([anchor]) or one the bulk
/// selection reaches. Both entry paths ask this, so the anchor's kind cannot
/// be what decides whether the pair stays synced.
List<CutSyncCapture> _captureCutSyncs({
  required EdgeDragRoles roles,
  required Map<LayerId, BulkRetimeRow>? bulk,
  required Layer? anchor,
}) => cutSyncsOf(
  roles.project,
  bulk == null ? [?anchor] : [for (final row in bulk.values) row.before],
);

/// The cut-length half (feedback #9) of an edit of [rows]: for each row
/// that tiles its cut ([ridesCutLength]), that cut as it stands — every cut
/// its own.
///
/// 🗣️I-73-cross-cut-sweep ②: a band reaches the conte of every cut it
/// spans, and each of those cuts ends where its own conte does. ↩️It was
/// the ACTIVE cut's, for the first such row: the cut-local selection, the
/// only one an edit took, held no other cut's.
List<CutSyncCapture> cutSyncsOf(ProjectAccess project, Iterable<Layer> rows) {
  final model = project.repository.requireProject();
  return [
    for (final row in rows)
      if (ridesCutLength(row))
        if (cutIdOfLayer(model, row.id) case final cutId?)
          if (project.cutById(cutId) case final cut?)
            cutSyncSnapshotFor(project: project, cut: cut, row: row),
  ];
}

/// The resize [syncs] owe once their rows are as [afters] has them: each
/// cut ends where its row now ends ([cutSyncResizeFor]) — the furthest of
/// them where the drag moved more than one of a cut's rows. Null where no
/// such row's end moved.
///
/// ⚖️Mine (F-650, 2026-12-05): the conte and every row riding it each ride
/// the cut's length, so one drag can move two of a cut's ends; the cut
/// takes the furthest, which every row then holds to (「항상 컷 끝까지
/// 길이를 가진다」) — none of them is cut short of what the drag gave it.
/// 🧪The last one read won: a band over the conte and its rider grew each
/// block a frame, and the cut took the rider's end, a frame short of the
/// conte's last panel.
CutResize? cutsResizedFor({
  required ProjectAccess project,
  required List<CutSyncCapture> syncs,
  required List<Layer> afters,
}) {
  final durations = <CutId, int>{};
  final gaps = <CutId, int>{};
  for (final sync in syncs) {
    final after = afters.byId(sync.layerId);
    final resize = after == null
        ? null
        : cutSyncResizeFor(
            project: project,
            sync: sync,
            afterRow: after,
            afters: afters,
          );
    final duration = resize?.durations[sync.cutId];
    if (resize != null &&
        duration != null &&
        duration > (durations[sync.cutId] ?? 0)) {
      durations[sync.cutId] = duration;
      gaps.addAll(resize.gaps);
    }
  }
  return durations.isEmpty ? null : (durations: durations, gaps: gaps);
}

/// D22: the image row is edge-less now, so it can no longer be the cut-sync
/// anchor either — the STORYBOARD rows are the riders (otherwise a bulk
/// drag spanning an image row would silently switch which row drives the cut
/// resize).
///
/// 🗣️F-650 (유저 2026-12-05: 「일반 콘티 레이어랑 법 통일. 항상 컷 끝까지
/// 길이를 가진다던가」): a row riding the conte is one of them — its last
/// edge is the cut's end, so its comma moves the cut as the conte's does
/// ([layerCoversWithoutGaps]). ↩️I-73 (2026-10-08) took it out, and its
/// blocks ran on past the cut's end instead.
bool ridesCutLength(Layer layer) =>
    layerCoversWithoutGaps(layer) && !layer.kind.holdsSingleCel;

CutSyncCapture cutSyncSnapshotFor({
  required ProjectAccess project,
  required Cut cut,
  required Layer row,
}) {
  final next = _nextCutInTrack(project, cut.id);
  return (
    cutId: cut.id,
    layerId: row.id,
    beforeDuration: cut.duration,
    beforeRowEnd: _storedRowEndOf(row),
    nextCutId: next?.id,
    nextBeforeGap: next?.leadingGapFrames ?? 0,
  );
}

/// The cut after [cutId] on its own track, or null at the track's end.
Cut? _nextCutInTrack(ProjectAccess project, CutId cutId) {
  for (final track in project.repository.requireProject().tracks) {
    final cuts = track.cuts;
    for (var index = 0; index < cuts.length; index += 1) {
      if (cuts[index].id == cutId) {
        return index + 1 < cuts.length ? cuts[index + 1] : null;
      }
    }
  }
  return null;
}

/// Where [layer]'s stored row ends — the cut-length twin the sync rule keeps
/// the cut's duration equal to.
int _storedRowEndOf(Layer layer) {
  var end = 0;
  for (final entry in layer.timeline.entries) {
    if (!entry.value.isDrawing || entry.value.ghost) {
      continue;
    }
    final blockEnd = entry.key + (entry.value.length ?? 1);
    if (blockEnd > end) {
      end = blockEnd;
    }
  }
  // In the CONTE's frames, which is what the cut's length counts: a cut an
  // O.L arrives into keeps its panels after the のりしろ it owes (F-227).
  return end - storyboardConteStart(layer.timeline);
}

/// What the press grabbed: the row, the block's start key and which edge.
///
/// [startIsGlobal] states which AXIS that key is in — cut-local as
/// displayed, or a TRUE global frame (the storyboard's track-global SE
/// strips, UI-R7 #5). One argument because it is one fact: the grip's own
/// answer to "what did the pointer go down on", passed unchanged from the
/// host through the verb to the factory that judges it.
typedef ExposureGrip = ({
  LayerId layerId,
  int blockStartIndex,
  TimelineBlockEdge edge,
  bool startIsGlobal,
});

/// One row's share of a BULK retime: its selected blocks' COMMIT-form start
/// keys, and the COMMIT form of the row those keys address.
///
/// ONE entry per row, not two maps keyed alike. The update used to look the
/// row up in a second map and `continue` when it was missing — a branch that
/// existed only because two maps could disagree about who is in the bulk.
typedef BulkRetimeRow = ({List<int> starts, Layer before});

/// The EXPOSURE COMMA drag — a block's edge on the timeline, the x-sheet or
/// the storyboard strip — as its own object: what the press grabbed, the
/// snapshots it previews against, its bulk and cut-sync captures, and the
/// one result the release commits.
///
/// 🚨Round G5-2 (2026-09-10) gave it the shape its siblings in `drags/`
/// already had. It was eleven `_edgeDrag*` fields on the long-lived
/// [EdgeDragVerbs], so they existed with no drag in flight and a press that
/// never moved could commit whatever an earlier one had left — which is why
/// two entry points each had to blank the whole set first, and why one of
/// them blanked it BEFORE it knew whether it could accept. A refusal is now
/// a factory answering null, and the "forget everything" list is gone
/// because dropping the object is the forgetting.
class ExposureEdgeDrag implements EditorDragSession {
  ExposureEdgeDrag._({
    required EdgeDragRoles roles,
    required TrackSeDisplay trackSe,
    required Layer before,
    required TimelineBlockEdge edge,
    required int blockStart,
    required Map<LayerId, BulkRetimeRow>? bulk,
    required List<CutSyncCapture> cutSyncs,
    required HeldBand? band,
  }) : _roles = roles,
       _trackSe = trackSe,
       _before = before,
       _edge = edge,
       _blockStart = blockStart,
       _bulk = bulk,
       _cutSyncs = cutSyncs,
       _band = band;

  /// Grabs the [grip]'s edge; null when there is no such block. A direction
  /// row's spans are its blocks (R27), so they retime here as blocks — the
  /// span-only shift they had (no ripple) went with the span map. Track-SE
  /// rows convert to the global axis here; a spill-in block's start edge is
  /// rejected (its real start lives in an earlier cut). A grip that already
  /// states a TRUE global start needs no window conversion and no spill
  /// synthesis.
  static ExposureEdgeDrag? begin({
    required EdgeDragRoles roles,
    required ExposureBeginRoles beginRoles,
    required ExposureGrip grip,
  }) {
    // SYNCED attach rows own no timing — no comma grips (the BASE's grips
    // move both, W5); free attach rows drag like normal (UI-R21).
    if (beginRoles.folders.isSyncedAttachedLayerId(grip.layerId)) {
      return null;
    }
    if (roles.project.isTrackSeLayerId(grip.layerId)) {
      return _beginOnTrackSeRow(
        roles: roles,
        beginRoles: beginRoles,
        grip: grip,
      );
    }

    final layer = roles.project.layerById(grip.layerId);
    if (layer == null) {
      return null;
    }
    // ⛔[LayerKind.takesAuthoredCels], not `holdsDrawings`: a DIRECTION
    // row's span is its block (R27), so its comma is the block's comma —
    // the same retime every other row's block takes, drawing and all.
    final isDrawingBlock =
        layer.kind.takesAuthoredCels &&
        // D22: the image row is edge-less (1 cell + fixed hold) — the grips
        // are gone from its chrome, and the session refuses too so the gate
        // and the dispatch stay one answer (T25).
        !layer.kind.holdsSingleCel &&
        (layer.timeline[grip.blockStartIndex]?.isDrawing ?? false);
    if (!isDrawingBlock) {
      return null;
    }

    return _grabbed(
      roles: roles,
      beginRoles: beginRoles,
      layer: layer,
      grip: grip,
    );
  }

  /// [grip] taken on [layer], a row of the ACTIVE cut — the cut whose
  /// frames the live selection names — as every such grip is taken,
  /// wherever it was pressed: an edge inside the selection retimes the
  /// WHOLE selection (UI-R17 #3/#8) — every selected block on every spanned
  /// layer follows the delta live, one undo step on release — a storyboard
  /// row in the drag brings its cut's length along (feedback #9), and the
  /// band follows its blocks (F-619).
  static ExposureEdgeDrag _grabbed({
    required EdgeDragRoles roles,
    required ExposureBeginRoles beginRoles,
    required Layer layer,
    required ExposureGrip grip,
  }) {
    final bulk = _captureBulk(
      roles: roles,
      beginRoles: beginRoles,
      grip: grip,
      start: grip.blockStartIndex,
    );
    return ExposureEdgeDrag._(
      roles: roles,
      trackSe: beginRoles.trackSe,
      before: layer,
      edge: grip.edge,
      blockStart: grip.blockStartIndex,
      bulk: bulk,
      cutSyncs: _captureCutSyncs(roles: roles, bulk: bulk, anchor: layer),
      band: _holdTheBand(
        beginRoles: beginRoles,
        grip: grip,
        start: grip.blockStartIndex,
      ),
    );
  }

  /// The same grip on a TRACK-SE row: the block is addressed on the global
  /// axis, so the row and the start key convert before anything is captured.
  static ExposureEdgeDrag? _beginOnTrackSeRow({
    required EdgeDragRoles roles,
    required ExposureBeginRoles beginRoles,
    required ExposureGrip grip,
  }) {
    final global = roles.project.trackSeGlobalLayerById(grip.layerId);
    if (global == null) {
      return null;
    }
    final window = beginRoles.trackSe.trackSeWindow;
    if (!grip.startIsGlobal &&
        grip.edge == TimelineBlockEdge.start &&
        window.isSpillInStart(global, grip.blockStartIndex)) {
      return null;
    }
    final globalStart = grip.startIsGlobal
        ? grip.blockStartIndex
        : window.globalBlockStartFor(global, grip.blockStartIndex);
    if (!(global.timeline[globalStart]?.isDrawing ?? false)) {
      return null;
    }
    // SE rows join the selection bulk (UI-R18 #1): the cut's selection by
    // their display-local starts, the track's band by their own — the
    // storyboard's global-keyed grips act on the track's band
    // (I-73-cross-cut-sweep ②).
    final bulk = _captureBulk(
      roles: roles,
      beginRoles: beginRoles,
      grip: grip,
      start: globalStart,
    );
    return ExposureEdgeDrag._(
      roles: roles,
      trackSe: beginRoles.trackSe,
      before: global,
      edge: grip.edge,
      blockStart: globalStart,
      bulk: bulk,
      // The bulk can reach DOWN to the cut's storyboard row, and that row
      // brings its cut's length with it wherever the drag was anchored
      // (feedback #9). The anchor's own kind must not be what decides: an
      // SE-anchored bulk used to retime the row and leave the cut behind,
      // which is the "drawing outside its cut" state that round exists to
      // make unreachable.
      cutSyncs: _captureCutSyncs(roles: roles, bulk: bulk, anchor: null),
      band: _holdTheBand(beginRoles: beginRoles, grip: grip, start: globalStart),
    );
  }

  /// Starts a comma drag on the block keyed [blockStartIndex] (cut-local) of
  /// [cut]'s storyboard row — an INNER panel's trailing edge on the strip.
  /// The edge unification: every trailing edge on a storyboard row is the
  /// SAME comma verb, so the panel's comma resizes, the later panels ripple
  /// along glued, and the cut's length rides the row end (feedback #9) —
  /// where the retired division verb moved a boundary and pinned the length.
  /// Null when the cut has no storyboard row, or no such drawing block
  /// ([beginOnRowOf], whose conte case this is).
  static ExposureEdgeDrag? beginStoryboardComma({
    required EdgeDragRoles roles,
    required ExposureBeginRoles beginRoles,
    required Cut cut,
    required int blockStartIndex,
  }) {
    final row = storyboardLayerForCut(cut);
    return row == null
        ? null
        : beginOnRowOf(
            roles: roles,
            beginRoles: beginRoles,
            cut: cut,
            grip: (
              layerId: row.id,
              blockStartIndex: blockStartIndex,
              edge: TimelineBlockEdge.end,
              startIsGlobal: false,
            ),
          );
  }

  /// Grabs the [grip]'s edge on a row of [cut], the block keyed in the
  /// row's own frames: the storyboard strip's grips, on the conte's panels
  /// and on the blocks of the rows riding it (I-73).
  ///
  /// Any cut's rows drag there, not only the active cut's: the row comes in
  /// through the cut, which is why this is NOT [begin] — that path resolves
  /// the layer and the cut sync through the ACTIVE cut and would sync the
  /// wrong one.
  ///
  /// A row that tiles its cut takes the cut's length along
  /// ([ridesCutLength] — the conte, feedback #9); any other is re-timed
  /// alone, as its grip on the timeline re-times it. Null when the cut
  /// holds no such row, the row owns no timing (a SYNCED attach row: its
  /// base's grips move both, W5) or holds no such drawing block of its own.
  ///
  /// 🗣️F-629 (유저 2026-12-01): 「블록 여럿을 고르고 엣지를 조절하면 일반
  /// 레이어처럼 한꺼번에 안 되고 누른 블록만 조절된다 · 일반 레이어와 최대한
  /// 똑같이」 — a grip on the strip is taken as the timeline takes it
  /// ([_grabbed]): inside the selection, the whole of it; outside, its own
  /// block, the band held beside it (F-619-Q1). ↩️The strip acted on no
  /// band, every grip re-timing its own block alone.
  ///
  /// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위
  /// 작동하게 … 싹 다」): the selection is the TRACK's band, so every cut's
  /// grip is taken the one way, and a band over several cuts retimes what it
  /// holds in each, each cut's length riding its own conte
  /// ([cutsResizedFor]). ↩️The band was the ACTIVE cut's selection: another
  /// cut's frames were outside it, its grip re-timing its own block alone.
  static ExposureEdgeDrag? beginOnRowOf({
    required EdgeDragRoles roles,
    required ExposureBeginRoles beginRoles,
    required Cut cut,
    required ExposureGrip grip,
  }) {
    final row = cut.layers
        .where((layer) => layer.id == grip.layerId)
        .firstOrNull;
    final entry = row?.timeline[grip.blockStartIndex];
    // ↩️A key before frame 0 was refused here by name (2026-07-29: junk the
    // coverage rule tolerated). A layer holds none since its timeline is
    // copied through `nonNegativeIndexedCopy` (2026-09-06), so there is no
    // such entry to find.
    if (row == null ||
        isSyncedAttachedLayer(row) ||
        entry == null ||
        !entry.isDrawing ||
        entry.ghost) {
      return null;
    }
    return _grabbed(
      roles: roles,
      beginRoles: beginRoles,
      layer: row,
      grip: grip,
    );
  }

  /// The strip's trailing-edge drag on [cut]'s storyboard row: the LAST
  /// cell's comma, with the cut's length riding it (feedback #9 — the cut
  /// block's last edge is the ROW's edge when the row exists). Joins the
  /// ordinary exposure comma machinery, so the strip, the timeline row and
  /// the X-sheet are one verb.
  static ExposureEdgeDrag? beginStoryboardLastComma({
    required EdgeDragRoles roles,
    required ExposureBeginRoles beginRoles,
    required Cut cut,
  }) {
    final row = storyboardLayerForCut(cut);
    if (row == null) {
      return null;
    }
    int? lastKey;
    for (final entry in row.timeline.entries) {
      if (entry.value.isDrawing && !entry.value.ghost) {
        lastKey = entry.key;
      }
    }
    if (lastKey == null) {
      return null;
    }
    return beginStoryboardComma(
      roles: roles,
      beginRoles: beginRoles,
      cut: cut,
      blockStartIndex: lastKey,
    );
  }

  final EdgeDragRoles _roles;

  /// Which rows are track-owned and what the open cut shows of them: every
  /// preview here asks it for the row's two forms
  /// ([TrackSeDisplay.previewFormsOf]). Asked PER ROW, because a bulk drag
  /// can carry SE rows the press never grabbed.
  final TrackSeDisplay _trackSe;

  /// What the press grabbed — the row (GLOBAL form for track SE), the edge
  /// and the block's start key in that row's own axis. Final: a drag
  /// without them cannot be constructed, so nothing downstream re-asks
  /// whether there is one.
  final Layer _before;
  final TimelineBlockEdge _edge;
  final int _blockStart;

  /// UI-R17 #3/#8: when the dragged edge belongs to a block INSIDE the frame
  /// range selection, the drag retimes EVERY selected block on EVERY spanned
  /// layer together (null = single-block drag).
  final Map<LayerId, BulkRetimeRow>? _bulk;

  /// Non-null while the dragged (or bulk-spanned) row is a cut-owned
  /// STORYBOARD row (feedback #9): its stored extent and its cut's length
  /// are one thing, so a comma that moves the row's end moves the cut's end
  /// with it — previewed together, committed as ONE undo step.
  final List<CutSyncCapture> _cutSyncs;

  /// The live selection when the grip acts on it, held so it follows its
  /// blocks — each step over the preview, on release over what landed, and
  /// back as it was found when the drag is let go of (F-619).
  final HeldBand? _band;

  /// What the release would commit: the layer edits and, when a storyboard
  /// row's end moved with them, the synced cut resize. Null while the delta
  /// lands on "no change".
  ///
  /// ⛔Fields, never the preview channel: a consumer clearing [dragPreview]
  /// mid-drag must not void the commit. And ONE field where there were
  /// three — the single-block result, the bulk result and the resize — which
  /// took the commit two branches and three null checks to reunite. A resize
  /// riding no edits was never a state; now it cannot be written down.
  ({List<({Layer before, Layer after})> edits, CutResize? resize})? _result;

  /// Applies the drag's current cumulative frame delta as a live preview on
  /// the session's `dragPreview` — the repository is NOT touched — with the
  /// band it acts on over the blocks as previewed.
  @override
  void update(int cumulativeDelta) {
    _preview(cumulativeDelta);
    final edits = _result?.edits ?? const [];
    _band?.follow({for (final edit in edits) edit.after.id: edit.after});
  }

  void _preview(int cumulativeDelta) {
    // Bulk selection retime (UI-R17 #3/#8): the edge delta becomes a LENGTH
    // delta on every selected block of every spanned layer (end edge:
    // +delta, start edge: dragging right shrinks); the ripple packs/pushes
    // downstream per layer. One composite undo on release.
    final bulk = _bulk;
    if (bulk != null) {
      _updateBulk(cumulativeDelta, bulk);
      return;
    }

    final after = _draggedLayer(cumulativeDelta);
    // No notifyEditActivity here: composites self-validate against the
    // committed edit, the drag-end warm request re-renders what changed, and
    // the idle gate's REAL-time delay would leave timers pending under the
    // fake test clock.
    if (after == _before) {
      _result = null;
      _roles.dragPreview.value = null;
      return;
    }
    // A storyboard row's comma moves its cut's end with it (feedback #9):
    // the resize previews and commits WITH the row, never beside it.
    final resize = cutsResizedFor(
      project: _roles.project,
      syncs: _cutSyncs,
      afters: [after],
    );
    _result = (edits: [(before: _before, after: after)], resize: resize);
    if (resize != null) {
      _roles.dragPreview.value = cutTrimPreviewAsReleased(
        _roles.project.repository,
        CutTrimDragPreview(
          previewDurations: resize.durations,
          previewGaps: resize.gaps,
          previewLayers: {after.id: after},
        ),
      );
      return;
    }
    // Track-SE drags: the preview channel carries the DISPLAY form (the row
    // gates render cut-local clones) PLUS the global form for the
    // storyboard's track-global strips (UI-R7 #7); the commit uses
    // [_result].
    final forms = _trackSe.previewFormsOf(after);
    _roles.dragPreview.value = ExposureEdgeDragPreview(
      previewLayer: forms.shown,
      globalPreviewLayer: forms.global,
    );
  }

  void _updateBulk(int cumulativeDelta, Map<LayerId, BulkRetimeRow> bulk) {
    final edits = <({Layer before, Layer after})>[];
    final previews = <LayerId, Layer>{};
    final globals = <LayerId, Layer>{};
    for (final entry in bulk.entries) {
      final beforeLayer = entry.value.before;
      final after = _edge == TimelineBlockEdge.start
          ? _bulkLeadEdgeLayer(beforeLayer, entry.value, cumulativeDelta)
          : _roles.controllers.timelineController.retimedLayerForBlocks(
              layer: beforeLayer,
              newLengthByStart: {
                for (final start in entry.value.starts)
                  if (beforeLayer.timeline[start]?.isDrawing ?? false)
                    start:
                        beforeLayer.timeline[start]!.length! + cumulativeDelta,
              },
            );
      if (after != null && after != beforeLayer) {
        edits.add((before: beforeLayer, after: after));
        // Track-SE rows preview in their DISPLAY form (cut-local axis); the
        // commit keeps the global form (UI-R18 #1 seam) — which the
        // storyboard's strips show (UI-R7 #7).
        final forms = _trackSe.previewFormsOf(after);
        previews[entry.key] = forms.shown;
        if (forms.global case final global?) {
          globals[entry.key] = global;
        }
      }
    }
    if (edits.isEmpty) {
      _result = null;
      _roles.dragPreview.value = null;
      return;
    }
    // A storyboard row in the bulk drags its cut's length along (feedback
    // #9) — one preview, one release, each cut its own.
    final resize = cutsResizedFor(
      project: _roles.project,
      syncs: _cutSyncs,
      afters: [for (final edit in edits) edit.after],
    );
    _result = (edits: edits, resize: resize);
    _roles.dragPreview.value = _bulkPreview(resize, previews, globals);
  }

  /// A bulk step's preview: the rows' [previews] — [globals] their global
  /// forms, where a row has one — with [resize]'s cut lengths when the
  /// step drags them along.
  TimelineDragPreview _bulkPreview(
    CutResize? resize,
    Map<LayerId, Layer> previews,
    Map<LayerId, Layer> globals,
  ) => resize != null
      ? cutTrimPreviewAsReleased(
          _roles.project.repository,
          CutTrimDragPreview(
            previewDurations: resize.durations,
            previewGaps: resize.gaps,
            previewLayers: previews,
            previewGlobalLayers: globals,
          ),
        )
      : previews.length == 1
      ? ExposureEdgeDragPreview(
          previewLayer: previews.values.single,
          globalPreviewLayer: globals.values.firstOrNull,
        )
      : BlockMoveDragPreview(
          previewLayers: previews,
          previewGlobalLayers: globals,
        );

  /// A bulk LEAD-edge step for one row — the same law a single grip
  /// follows, reaching as far as the SELECTION does (I-21, 유저
  /// 2026-09-12: 「선택한 블록의 앞에 있는 선택된 모든 블록을 차례대로
  /// 1코마될때까지 밀고, 그 다음도 … 불도저로 쭉 미는느낌. 마지막 선택된
  /// 블록의 헤드에서 멈추도록」).
  ///
  /// ⛔The TRAILING edge keeps the uniform retime above: a bulk trailing
  /// drag re-times every selected block by the same amount, which is the
  /// verb that has always been there and is not what this feedback was
  /// about.
  ///
  /// The row's own dragged block is the one under the pointer where the
  /// pointer is; on the OTHER rows of the selection it is the last selected
  /// block, because that is the one whose front edge faces the same
  /// direction the hand is pulling.
  ///
  /// PULLED BACK, the band's blocks are thinned out on every row it spans
  /// ([TimelineController.thinnedLayerForBlocks]), whichever block's edge
  /// the hand holds. 🗣️I-179-Q1 (유저 2026-11-19): 「솎아내기 — 당긴 칸
  /// 수만큼 건너뛰며 남긴다」. ↩️The held block swept on past its own end
  /// (I-179's single law) — on the other rows the last selected one, out
  /// past the band.
  Layer? _bulkLeadEdgeLayer(
    Layer before,
    BulkRetimeRow row,
    int cumulativeDelta,
  ) {
    final starts = [...row.starts]..sort();
    if (starts.isEmpty) {
      return null;
    }
    if (cumulativeDelta > 0) {
      return _roles.controllers.timelineController.thinnedLayerForBlocks(
        layer: before,
        blockStarts: starts,
        pull: cumulativeDelta,
      );
    }
    final anchor = before.id == _before.id ? _blockStart : starts.last;
    final targetStart = starts.contains(anchor) ? anchor : starts.last;
    // Everything selected IN FRONT of it is what the bulldozer may reach.
    final reach = starts.where((start) => start < targetStart).length;
    return _roles.controllers.timelineController.leadEdgeLayerForBlock(
      layer: before,
      blockStartIndex: targetStart,
      delta: cumulativeDelta,
      reach: math.max(1, reach),
    );
  }

  Layer _draggedLayer(int delta) {
    return _roles.controllers.timelineController.shiftedLayerForEdge(
          layer: _before,
          blockStartIndex: _blockStart,
          edge: _edge,
          delta: delta,
        ) ??
        _before;
  }

  /// Commits the drag as a single undo step (no-op when nothing changed):
  /// the command's execute applies the final result to the repository — and,
  /// for a storyboard row, the cut resize its comma implied (feedback #9:
  /// one undo restores both or a drawing lands outside its cut) — and the
  /// band it acts on over the blocks as they landed. After the write: a
  /// cut that moved with its conte row refreshes and lets the band go.
  @override
  void commit() {
    _land();
    _band?.follow();
  }

  void _land() {
    final result = _result;
    _roles.dragPreview.value = null;
    if (result == null) {
      return;
    }
    final resize = result.resize;
    if (resize == null) {
      _roles.controllers.timelineController.commitLayerTimelineDrags(
        result.edits,
      );
      _roles.changes.warmActiveCut();
      _roles.changes.notifyChanged();
      return;
    }
    // No re-tile here: "the row tiles its cut" is a WRITE-TIME invariant now
    // ([cutWithCoveringStoryboardRow]), so it holds for this commit, for the
    // undo replay, and for the verbs that never come through a drag at all.
    //
    // No fade re-anchor rides along any more (R4): the fade keys are the
    // TRACK's, on the global axis — a cut resize edits the cut, not them.
    commitWithCutSync(
      controller: _roles.controllers.timelineController,
      edits: result.edits,
      syncs: _cutSyncs,
      resize: resize,
      description: 'Retime storyboard cells',
    );
    _roles.changes.refreshAfterCutCommand();
    _roles.changes.warmActiveCut();
    _roles.changes.notifyChanged();
  }

  /// Drops an in-flight drag preview without touching history (the
  /// repository was never written during the drag), the band back where
  /// it was found.
  @override
  void cancel() {
    _roles.dragPreview.value = null;
    _band?.restore();
  }
}

/// Commits [edits] with the cut resize [sync] and [resize] imply, as ONE undo
/// step (feedback #9: one undo restores both, or a drawing lands outside its
/// cut) — the comma drag's release and the comma buttons' press.
void commitWithCutSync({
  required TimelineController controller,
  required List<({Layer before, Layer after})> edits,
  required List<CutSyncCapture> syncs,
  required CutResize resize,
  required String description,
}) => controller.commitLayerTimelineDragsWithCutDurations(
  edits: edits,
  beforeDurations: {
    for (final sync in syncs)
      if (resize.durations.containsKey(sync.cutId))
        sync.cutId: sync.beforeDuration,
  },
  afterDurations: resize.durations,
  beforeGaps: {
    for (final sync in syncs)
      if (sync.nextCutId case final next? when resize.gaps.containsKey(next))
        next: sync.nextBeforeGap,
  },
  afterGaps: resize.gaps,
  description: description,
);

/// [edits] committed with each cut moved to end where its row now ends,
/// as ONE undo step under [description] — where one of them is the row its
/// cut ends with ([ridesCutLength]) and that row's end moved: the comma's
/// law ([cutsResizedFor]), every cut its own (I-73-cross-cut-sweep ②: a
/// band reaches every cut's conte). True when it committed; false when no
/// cut moves with them, and nothing was committed.
bool commitKeepingTheCutOnItsRow({
  required ProjectAccess project,
  required TimelineController controller,
  required List<({Layer before, Layer after})> edits,
  required String description,
}) {
  final syncs = cutSyncsOf(project, [for (final edit in edits) edit.before]);
  final resize = cutsResizedFor(
    project: project,
    syncs: syncs,
    afters: [for (final edit in edits) edit.after],
  );
  if (resize == null) {
    return false;
  }
  commitWithCutSync(
    controller: controller,
    edits: edits,
    syncs: syncs,
    resize: resize,
    description: description,
  );
  return true;
}

/// A splice's rows ([TimelineController.splicedLayers]) committed as ONE
/// undo step under [description], the cut moved with its row where the
/// splice moved that row's end ([commitKeepingTheCutOnItsRow]). True when
/// the cut moved.
///
/// 🗣️F-352 (유저 2026-10-12): 「복붙할때 필요한 공간에 맞춰서 엔드라인
/// 늘리는것도 같이하도록. 같이한다기보다 근본/구조적으로 그렇게 되도록」 —
/// every splice the session makes that puts something in commits by this:
/// a paste, a duplicate, an unlink. ↩️They wrote the rows alone, and a
/// conte block pasted from another cut stood past the end line, outside
/// its cut.
///
/// ⛔NOT the cut (H75 ❌, 검증 2026-12-04): its lift puts nothing back, and
/// the hole it leaves is written as a delete's is (`FrameClipboard.cutAt`)
/// — by this, the conte's first or last block cut drew the cut in.
bool commitSpliceKeepingTheCutOnItsRow({
  required ProjectAccess project,
  required TimelineController controller,
  required List<({Layer before, Layer after})> edits,
  required String description,
}) {
  if (commitKeepingTheCutOnItsRow(
    project: project,
    controller: controller,
    edits: edits,
    description: description,
  )) {
    return true;
  }
  controller.commitLayerTimelineDrags(edits, description: description);
  return false;
}

/// The fewest frames [cut] may keep for its camera's keys
/// (I-73-camera-row-Q4, [minimumCutDurationForCamera]): a conte edit's end
/// pushes them in and stops there, as a trim's does. Its keys are not the
/// drag's, so
/// the committed camera is the right one to read; a row that would end
/// sooner is tiled out to the cut's end again by the write (and by the
/// preview, which settles as the write does).
int _cameraFloorOf(ProjectAccess project, Cut? cut) => cut == null
    ? 1
    : minimumCutDurationForCamera(
        cut,
        drawnFrameCount:
            cutDrawnFrameCount(project.repository.requireProject(), cut.id) ??
            cut.duration,
      );

/// The synced durations/gaps for the row's end having moved to
/// [afterRow]'s end, or null when it has not moved. [afters] are every row
/// the same edit lands, [afterRow] among them.
///
/// The cut ENDS WHERE THE ROW ENDS — that is what "always synced" means,
/// and taking it literally is also what makes the floor structural: a
/// row's end is its last block's end, so the duration can never land
/// before the last division (the `minimumCutDurationFor` guarantee the
/// plain trim clamps for by hand). Deriving the duration from a DELTA
/// instead would decouple the two the moment a stored row end differs
/// from the cut duration, and then the row's last comma clamps at one
/// frame while the duration keeps absorbing the whole delta.
///
/// 🚨F-91 · F-100: the comma BUTTONS commit by this too — one law for the
/// drag and the press ([commitWithCutSync]).
CutResize? cutSyncResizeFor({
  required ProjectAccess project,
  required CutSyncCapture sync,
  required Layer afterRow,
  required List<Layer> afters,
}) {
  final afterRowEnd = _storedRowEndOf(afterRow);
  // Nothing moved on the row = nothing to sync (a drag that never left
  // its frame must not snap a mismatched pair on its own).
  if (afterRowEnd == sync.beforeRowEnd) {
    return null;
  }
  // The structural floor above holds for the sync row's own divisions. The
  // cut's OTHER storyboard rows — the conte and the rows riding it, any of
  // which can anchor the sync (F-650) — hold divisions that are somebody
  // else's data: clamp to their floor explicitly so shrinking through one
  // row can never strand another's division outside the cut.
  //
  // Whichever row holds the divisions, the floor must be read off the form
  // THIS DRAG is previewing, not off the repository's: the drag never
  // writes mid-gesture, so a repository read answers about the row as it
  // was when the pointer went down. Reading a stale floor against a live
  // row end is `max()` comparing two different rows, and it pinned the
  // duration above the row's end — the committed desync the user hit,
  // invisible on the strip (whose last cell stretches to the duration) and
  // a hole in the timeline (which paints the stored blocks).
  //
  // On the sync row this collapses: a previewed row's end is its last
  // block's end, so its floor is never past `afterRowEnd`.
  final syncedCut = project.cutById(sync.cutId);
  final floor = syncedCut == null
      ? 1
      : minimumCutDurationForStoryboardRows([
          for (final layer in syncedCut.layers) afters.byId(layer.id) ?? layer,
        ]);
  final duration = math.max(
    math.max(floor, _cameraFloorOf(project, syncedCut)),
    afterRowEnd,
  );
  return (
    durations: {sync.cutId: duration},
    gaps: {
      // The FOLLOWING cut rides the cut's end, so its gap answers to how
      // far that end actually moved — not to how far the row's did.
      ?sync.nextCutId: followingGapAfterEndMove(
        baseGap: sync.nextBeforeGap,
        growth: duration - sync.beforeDuration,
      ),
    },
  );
}
