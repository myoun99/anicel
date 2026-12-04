import 'dart:math' as math;

import 'dart:collection';

import 'package:flutter/foundation.dart' show mapEquals;

import '../../../models/cel_bank_lanes.dart' show layerLeavingWhatItOrphaned;
import '../../../models/cut.dart';
import '../../../models/cut_end_gap.dart';
import '../../../models/cut_id.dart';
import '../../../models/block_run_lead_edge.dart';
import '../../../models/storyboard_panel_slots.dart';
import '../../../models/layer.dart';
import '../../../models/layer_kind.dart';
import '../../../models/storyboard_coverage.dart';
import '../../../models/storyboard_timeline_layout.dart';
import '../../../models/timeline_exposure.dart';
import '../../../models/timeline_coverage.dart' show TimelineBlockEdge;
import '../../../models/timeline_repeat.dart' show ghostFreeTimeline;
import '../../../models/track_id.dart';
import '../../../models/track_transitions.dart' show cutDrawnFrameCount;
import '../../../models/held_blocks.dart' show HeldBand;
import '../../../services/editing/cut_deletion_helpers.dart' show CutsLeaving;
import '../../../services/project_lookup.dart' show celBankLanesOf;
import '../../storyboard_layer_policy.dart';
import '../../timeline/timeline_drag_preview.dart';
import 'edge_drag_roles.dart';
import 'editor_drag_session.dart';

/// A cut TRIM's previewed answer: the durations, the gaps, the conte-row
/// rewrite that rides them, and the cuts a lead edge pulled back past whole
/// [leaving] with the trailing gap that holds the end line after them
/// (I-179) — null when none do.
typedef CutTrimResult = ({
  Map<CutId, int> durations,
  Map<CutId, int> gaps,
  List<({Layer before, Layer after})> rowEdits,
  ({Set<CutId> cuts, int trailingFrames})? leaving,
});

/// The plain duration/gap drag on a cut's edge, as its own object.
///
/// 🚨Sealed over the two EDGES, because the edge is not a property of a
/// trim — it decides what the drag even is, and the two arms share no
/// mid-drag state (R10 R4). It used to be a `TimelineBlockEdge?` field
/// beside eleven others on the session, of which four belonged to the lead
/// arm and one to the trailing arm: the update read the lead's order and
/// index through `!` and its panel through `?? 0`, because nothing but the
/// shape of the code said they were set together. The edge is now the
/// runtime type, and each arm carries exactly its own capture.
sealed class CutTrimDrag implements EditorDragSession {
  CutTrimDrag._({
    required EdgeDragRoles roles,
    required CutId cutId,
    required Map<CutId, int> beforeDurations,
    required Map<CutId, int> beforeGaps,
    required HeldBand? band,
  }) : _roles = roles,
       _cutId = cutId,
       _beforeDurations = beforeDurations,
       _beforeGaps = beforeGaps,
       _band = band;

  /// Starts a duration/gap drag on [cutId]'s [edge]; null when the cut is
  /// not on any track's layout — no object, no drag.
  ///
  /// - the LEAD edge is one verb for every cut (R10 R4) and the same rule a
  ///   drawing block's front edge follows ([planBlockRunLeadEdge], I-21):
  ///   the track is flattened into panels — a cut without a conte row is
  ///   one panel — and [panelIndex] names the panel the grip belongs to.
  ///   That panel's END holds, so nothing behind it moves, and the block in
  ///   FRONT keeps its head and trades frames across the boundary: the
  ///   previous panel of this cut, or the previous cut's last panel.
  ///   Pulled outward, the edge spends the gap in front first and then that
  ///   block's frames, down to one; pulled back past its panel, it sweeps
  ///   on and DELETES what it passes whole, the cut itself among them
  ///   (I-179: 「컷블록은 앞엣지 조절해서 컷 삭제 되는게 의도」).
  ///   ↩️The cut GLUED in front used to translate wholesale with the
  ///   difference left at the head of the film, and a cut with a conte row
  ///   used its own law where nobody grew and the cut's length gave way.
  ///   I-21 (유저 2026-09-12) retired both;
  /// - the TRAILING edge trims the duration, growth eating the following
  ///   gap first. (A cut WITH a storyboard row never reaches this arm on
  ///   that edge — feedback #9 sends it to the row's last comma instead.)
  static CutTrimDrag? begin({
    required EdgeDragRoles roles,
    required CutId cutId,
    required TimelineBlockEdge edge,
    required HeldBand? band,
    int panelIndex = 0,
  }) {
    final layout = buildStoryboardTimelineLayout(
      roles.project.repository.requireProject(),
    );
    StoryboardTimelineLayoutEntry? entry;
    for (final candidate in layout) {
      if (candidate.cutId == cutId) {
        entry = candidate;
        break;
      }
    }
    if (entry == null) {
      return null;
    }
    return switch (edge) {
      TimelineBlockEdge.start => _beginLead(
        roles: roles,
        layout: layout,
        entry: entry,
        panelIndex: panelIndex,
        band: band,
      ),
      TimelineBlockEdge.end => _beginTrail(
        roles: roles,
        layout: layout,
        entry: entry,
        band: band,
      ),
    };
  }

  /// The lead edge TRADES with the block in front of it (I-21), so the
  /// whole track's order, gaps AND durations join the drag snapshot: the
  /// cut that gives up frames is somebody else's, and `commit` reads every
  /// before-value it is about to change.
  ///
  /// ⛔A snapshot of the dragged cut alone is what the old law needed —
  /// there, nothing in front ever resized. Keeping it that narrow made
  /// `commit` read a null for the neighbour the moment the law changed.
  static CutLeadTrimDrag _beginLead({
    required EdgeDragRoles roles,
    required List<StoryboardTimelineLayoutEntry> layout,
    required StoryboardTimelineLayoutEntry entry,
    required int panelIndex,
    required HeldBand? band,
  }) {
    final trackEntries = [
      for (final candidate in layout)
        if (candidate.trackId == entry.trackId) candidate,
    ];
    return CutLeadTrimDrag._(
      roles: roles,
      cutId: entry.cutId,
      beforeDurations: {
        for (final candidate in trackEntries)
          candidate.cutId: candidate.cut.duration,
      },
      beforeGaps: {
        for (final candidate in trackEntries)
          candidate.cutId: candidate.cut.leadingGapFrames,
      },
      order: [for (final candidate in trackEntries) candidate.cutId],
      panelIndex: panelIndex,
      band: band,
    );
  }

  static CutTrailTrimDrag _beginTrail({
    required EdgeDragRoles roles,
    required List<StoryboardTimelineLayoutEntry> layout,
    required StoryboardTimelineLayoutEntry entry,
    required HeldBand? band,
  }) {
    StoryboardTimelineLayoutEntry? next;
    for (final candidate in layout) {
      if (candidate.trackId == entry.trackId &&
          candidate.cutIndex == entry.cutIndex + 1) {
        next = candidate;
        break;
      }
    }
    return CutTrailTrimDrag._(
      roles: roles,
      cutId: entry.cutId,
      beforeDurations: {entry.cutId: entry.cut.duration},
      beforeGaps: {
        entry.cutId: entry.cut.leadingGapFrames,
        if (next != null) next.cutId: next.cut.leadingGapFrames,
      },
      nextCutId: next?.cutId,
      band: band,
    );
  }

  final EdgeDragRoles _roles;
  final CutId _cutId;
  final Map<CutId, int> _beforeDurations;
  final Map<CutId, int> _beforeGaps;

  /// The live band, held so it follows the conte panels it holds where the
  /// trim re-tiles them, each step and past the release's refresh, and
  /// back as it was found when the drag is let go of (F-619-Q1).
  final HeldBand? _band;

  /// What the release would commit; null while the drag has not left its
  /// frame. Fields, never the preview channel: a consumer clearing
  /// the session's `dragPreview` mid-drag must not void the commit.
  CutTrimResult? _after;

  /// The durations, gaps and removed cuts this edge resolves
  /// [cumulativeDelta] to. The whole difference between the two arms — see
  /// each override.
  CutLayoutPlan _plan(int cumulativeDelta);

  /// The conte-row rewrite this edge owes for [planned], mid-drag. Empty on
  /// the trailing edge: nothing on the row moves until the release, which
  /// re-tiles it to the cut's new length.
  List<({Layer before, Layer after})> _rowEditsForPlan(CutLayoutPlan planned) =>
      const [];

  /// Applies the drag's cumulative frame delta as a live preview on
  /// the session's `dragPreview` (the repository is NOT touched).
  @override
  void update(int cumulativeDelta) {
    final planned = _plan(cumulativeDelta);
    // The conte row is re-keyed by the SAME drag, and it is re-keyed HERE
    // rather than at the release: the strip and the timeline both re-derive
    // panels from (row, duration), so a preview that moved only the duration
    // showed the LAST panel shrinking for the whole gesture and then jumped
    // to the real answer on pointer-up.
    final rowEdits = _rowEditsForPlan(planned);
    final changed =
        planned.durations[_cutId] != _beforeDurations[_cutId] ||
        planned.gaps.entries.any(
          (entry) => _beforeGaps[entry.key] != entry.value,
        );
    if (!changed) {
      _after = null;
      _roles.dragPreview.value = null;
      _band?.restore();
      return;
    }
    final repository = _roles.project.repository;
    final preview = cutTrimPreviewAsReleased(
      repository,
      CutTrimDragPreview(
        previewDurations: planned.durations,
        previewGaps: planned.gaps,
        previewOrder: _orderWithout(planned.removed),
        previewLayers: {for (final edit in rowEdits) edit.after.id: edit.after},
      ),
    );
    _after = (
      durations: planned.durations,
      gaps: planned.gaps,
      rowEdits: rowEdits,
      // The end line the hand sees is the one the release holds.
      leaving: planned.removed.isEmpty
          ? null
          : (
              cuts: planned.removed,
              trailingFrames: projectWithTimelineDragPreview(
                repository.requireProject(),
                preview,
              ).trailingFrames,
            ),
    );
    _roles.dragPreview.value = preview;
    _band?.follow({for (final edit in rowEdits) edit.after.id: edit.after});
  }

  /// The dragged cut's track as the release leaves it once [removed] are
  /// gone — the preview's order; empty when no cut goes.
  Map<TrackId, List<CutId>> _orderWithout(Set<CutId> removed) {
    final track = removed.isEmpty
        ? null
        : _roles.project.trackOwningCut(_cutId);
    if (track == null) {
      return const {};
    }
    return {
      track.id: [
        for (final cut in track.cuts)
          if (!removed.contains(cut.id)) cut.id,
      ],
    };
  }

  /// Commits the drag as a single undo step (no-op when nothing changed):
  /// the command's execute applies the final durations AND gaps — and the
  /// band over the panels as they landed, after the refresh that lets it
  /// go.
  @override
  void commit() {
    _land();
    _band?.follow();
  }

  void _land() {
    final after = _after;
    _roles.dragPreview.value = null;
    if (after == null) {
      return;
    }

    final scopedBeforeDurations = {
      for (final id in after.durations.keys) id: _beforeDurations[id]!,
    };
    final scopedBeforeGaps = {
      for (final id in after.gaps.keys) id: _beforeGaps[id]!,
    };

    // "The cut ENDS WHERE THE ROW ENDS" (see [ExposureEdgeDrag]). A drag
    // that changes the duration without going near the row would leave a
    // conte cut's stored row ending somewhere the cut no longer does — and
    // the next end/comma drag, which derives the duration FROM the row end,
    // would snap the cut back to the stale one and shove the cuts behind it.
    //
    // The two edges pay that debt at opposite ends of the row. A LEAD drag
    // already decided which panel gives way, back when it knew the pointer's
    // grip. A TRAILING one has no such record, and its last panel simply
    // follows the new end.
    final rowEdits = after.rowEdits.isNotEmpty
        ? after.rowEdits
        : _rowEditsForResizedCuts(
            beforeDurations: scopedBeforeDurations,
            afterDurations: after.durations,
          );
    final leaving = after.leaving;
    if (rowEdits.isNotEmpty || leaving != null) {
      _roles.controllers.timelineController
          .commitLayerTimelineDragsWithCutDurations(
            edits: rowEdits,
            beforeDurations: scopedBeforeDurations,
            afterDurations: after.durations,
            beforeGaps: scopedBeforeGaps,
            afterGaps: after.gaps,
            leaving: _deleting(leaving),
            description: 'Trim cut duration',
          );
      _roles.changes.refreshAfterCutCommand();
      _roles.changes.warmActiveCut();
      _roles.changes.notifyChanged();
      return;
    }

    _roles.project.cutCommandCoordinator.commitCutDurationDrag(
      beforeDurations: scopedBeforeDurations,
      afterDurations: after.durations,
      beforeGaps: scopedBeforeGaps,
      afterGaps: after.gaps,
    );
    _roles.changes.refreshAfterCutCommand();
    _roles.changes.notifyChanged();
  }

  /// The cuts [leaving] go the way the cut delete takes them — its own
  /// commands, in the drag's step — the end line held after them.
  CutsLeaving? _deleting(({Set<CutId> cuts, int trailingFrames})? leaving) =>
      leaving == null
      ? null
      : (
          deletions: _roles.project.cutCommandCoordinator.deletionOf(
            leaving.cuts.toList(),
          ),
          trailingFrames: leaving.trailingFrames,
        );

  /// Drops an in-flight trim preview without touching history (the
  /// repository was never written during the drag).
  @override
  void cancel() {
    _roles.dragPreview.value = null;
    _band?.restore();
  }

  /// The storyboard-row rewrites a duration change owes, one per resized cut
  /// that HAS a row: the row re-tiled to the cut's new length, so its last
  /// panel ends exactly where the cut now does.
  ///
  /// Empty when no resized cut has a row — the overwhelmingly common case,
  /// and the one that keeps the plain cut-duration command as the commit.
  List<({Layer before, Layer after})> _rowEditsForResizedCuts({
    required Map<CutId, int> beforeDurations,
    required Map<CutId, int> afterDurations,
  }) => _conteRowEdits(afterDurations.keys, (cutId, row) {
    if (beforeDurations[cutId] == afterDurations[cutId]) {
      return null;
    }
    return storyboardTimelineFilledToCover(
      timeline: row.timeline,
      cutDuration: afterDurations[cutId]!,
      conteStart: storyboardConteStart(row.timeline),
    );
  });

  /// The conte-row edits for [cutIds], as [rewrite] answers them — the one
  /// walk both edges make: find the cut, find its row, keep only the rows a
  /// rewrite actually changed.
  ///
  /// ⛔THE EDGES DIFFER IN THE REWRITE, NOTHING ELSE. They each spelled this
  /// walk out until the clone scan caught the pair (I-21 ②); a second copy
  /// is how one edge would quietly stop skipping unchanged rows.
  List<({Layer before, Layer after})> _conteRowEdits(
    Iterable<CutId> cutIds,
    SplayTreeMap<int, TimelineExposure>? Function(CutId cutId, Layer row)
    rewrite,
  ) => _rowEdits(cutIds, (cut) => [?storyboardLayerForCut(cut)], rewrite);

  /// The edits of [cutIds]' rows [rowsOf] picks, as [rewrite] answers them
  /// ([_conteRowEdits]'s walk — the rows riding a conte take it too).
  List<({Layer before, Layer after})> _rowEdits(
    Iterable<CutId> cutIds,
    List<Layer> Function(Cut cut) rowsOf,
    SplayTreeMap<int, TimelineExposure>? Function(CutId cutId, Layer row)
    rewrite,
  ) {
    final edits = <({Layer before, Layer after})>[];
    for (final cutId in cutIds) {
      final cut = _roles.project.cutById(cutId);
      for (final row in cut == null ? const <Layer>[] : rowsOf(cut)) {
        final next = rewrite(cutId, row);
        // Against the REAL blocks: the ghosts holding the first and last
        // panel through the のりしろ (F-227) are derived, never what a
        // rewrite returns — comparing them in made every row look edited.
        if (next == null || mapEquals(next, ghostFreeTimeline(row))) {
          continue;
        }
        // A panel a lead edge swept away takes its cel with it, as a frame
        // block's does (F-136, I-179).
        edits.add((
          before: row,
          after: layerLeavingWhatItOrphaned(
            row,
            row.copyWith(timeline: next),
            bank: celBankLanesOf(
              _roles.project.repository.requireProject(),
              cutId: cutId,
              layerId: row.id,
            ),
          ),
        ));
      }
    }
    return edits;
  }
}

/// The LEAD (start) edge: the END stays put and the LENGTH changes, so
/// nothing behind moves; a GLUED predecessor rides the boundary in either
/// direction and a separated one lets its gap absorb the move; growth is
/// walled by frame 0, and a pull back past the grabbed panel sweeps on —
/// the panels and the cuts it passes whole are gone (I-179).
///
/// Two behaviours used to live here — this one's ancestor opened the dragged
/// cut's own leading gap, and a cut WITH a conte row went somewhere else
/// entirely (a lead retime that pinned the start and pulled the followers
/// in). Neither was what the timeline does, and the fork is why the
/// storyboard read as a different instrument.
final class CutLeadTrimDrag extends CutTrimDrag {
  CutLeadTrimDrag._({
    required super.roles,
    required super.cutId,
    required super.beforeDurations,
    required super.beforeGaps,
    required super.band,
    required List<CutId> order,
    required int panelIndex,
  }) : _order = order,
       _panelIndex = panelIndex,
       super._();

  /// Track cut order, snapshotted because the drag reads every cut's
  /// panels against the layout it started from.
  ///
  /// ⛔The dragged cut's ORDINAL went with the second law (I-21 ②): the
  /// target is found by (cut, panel) in the flattened run now, so an index
  /// into the cut list would be a second way to say the same thing.
  final List<CutId> _order;

  /// Which conte PANEL this drag grabbed, cut-local. Every panel hangs a
  /// front grip on the strip (user's rule 2026-08-02), and the panel you
  /// grabbed is the one that loses commas — so the verb cannot be resolved
  /// from the cut alone.
  final int _panelIndex;

  /// The panel layout the last [_plan] answered with, so the row half of
  /// the same answer is READ rather than computed twice — the base
  /// `update` asks for the plan and the row edits separately.
  List<int>? _plannedPanelLengths;
  List<StoryboardPanelSlot> _plannedPanels = const [];

  @override
  CutLayoutPlan _plan(int cumulativeDelta) {
    // ★THE TRACK AS PANELS (I-21 ②, 유저 2026-09-12). A cut with a conte
    // row is several blocks; a cut without one is a single block that
    // happens to be the whole cut. Flattened that way, 「앞 컷의 마지막
    // 콘티 블록」 and 「앞 컷 자체」 stop being two cases — both are "the
    // block in front" — and the shared lead-edge rule answers for both.
    //
    // ↩️What this replaced: the cut axis clamped against a floor derived
    // from the grabbed panel, and then a SECOND law re-keyed the row so
    // that nobody grew and the cut's length absorbed the difference. Two
    // laws for one gesture, disagreeing with the frame axis by design.
    final before = [
      for (final id in _order)
        (
          id: id,
          leadingGapFrames: _beforeGaps[id]!,
          // Nothing but the dragged cut changes duration mid-drag, and the
          // preview never touches the repository, so a live read IS the
          // before-value for every slot.
          duration: _roles.project.cutById(id)?.duration ?? 1,
          divisionKeys: _divisionKeysOf(id),
        ),
    ];
    final panels = panelSlotsOfCuts(before);
    final targetIndex = panels.indexWhere(
      (panel) => panel.cutId == _cutId && panel.panelIndex == _panelIndex,
    );
    if (targetIndex == -1) {
      _plannedPanelLengths = null;
      _plannedPanels = const [];
      return (durations: const {}, gaps: const {}, removed: const {});
    }
    BlockRunLeadEdgeLayout planned(int delta) => planBlockRunLeadEdge(
      slots: [for (final panel in panels) panel.slot],
      targetIndex: targetIndex,
      frameDelta: delta,
    );
    final delta = _floorBounded(cumulativeDelta);
    var layout = planned(delta);
    final short = _cameraShortfall(panels, layout.lengths);
    if (short > 0) {
      layout = planned(delta - short);
    }
    _plannedPanels = panels;
    _plannedPanelLengths = layout.lengths;
    return cutsFromPanelLayout(
      panels: panels,
      leadingGaps: layout.leadingGaps,
      lengths: layout.lengths,
      before: before,
    );
  }

  /// [cumulativeDelta] as far as the glued cut in front lets it go when it
  /// GROWS the cut ([_roomOf]): drawing it out pushes that cut's camera keys
  /// in until they have no frames left (I-73-camera-row-Q4), and stops at
  /// the last division of its conte and of the rows riding it (F-650),
  /// which gives the frames once the gap between them is spent. Only on the
  /// cut's FIRST panel: an inner panel trades frames inside its own cut,
  /// whose length stays. A pull back is [_cameraShortfall]'s.
  int _floorBounded(int cumulativeDelta) {
    if (_panelIndex != 0) {
      return cumulativeDelta;
    }
    final index = _order.indexOf(_cutId);
    if (index <= 0) {
      return cumulativeDelta;
    }
    final gap = _beforeGaps[_cutId] ?? 0;
    // At its END, the cut in front stops at its own floor
    // ([minimumCutDurationFor]): its camera's keys out of frames, and the
    // last division of its conte and of a row riding it (F-650: those live
    // inside the cut as the conte does).
    return math.max(
      cumulativeDelta,
      -(gap + _roomOf(_order[index - 1], minimumCutDurationFor)),
    );
  }

  /// How many frames too short [lengths] leave a cut the edge stands in for
  /// its camera's keys: shrinking it from its front pushes them in until
  /// they have no frames left, and the edge HOLDS there until it has passed
  /// the cut whole — then the cut is gone, keys and all (I-179), as a frame
  /// block keeps its one frame and then goes. A cut that left asks nothing;
  /// one the drag did not shorten — behind the edge, or the one in front
  /// that grew — is never short.
  int _cameraShortfall(List<StoryboardPanelSlot> panels, List<int> lengths) {
    final kept = <CutId, int>{};
    for (var i = 0; i < panels.length; i += 1) {
      kept[panels[i].cutId] = (kept[panels[i].cutId] ?? 0) + lengths[i];
    }
    var short = 0;
    for (final MapEntry(key: id, value: length) in kept.entries) {
      final duration = _roles.project.cutById(id)?.duration ?? length;
      if (length > 0) {
        short = math.max(
          short,
          duration - _roomOf(id, minimumCutDurationForCamera) - length,
        );
      }
    }
    return short;
  }

  /// How far [id] may shrink before it reaches the floor [floorOf] reads.
  int _roomOf(
    CutId id,
    int Function(Cut cut, {required int drawnFrameCount}) floorOf,
  ) {
    final cut = _roles.project.cutById(id);
    if (cut == null) {
      return 0;
    }
    final project = _roles.project.repository.requireProject();
    final floor = floorOf(
      cut,
      drawnFrameCount: cutDrawnFrameCount(project, id) ?? cut.duration,
    );
    return math.max(0, cut.duration - floor);
  }

  /// The conte row's division keys for [id], in the CONTE's frames (the
  /// panels are the conte's; a cut an O.L arrives into keeps them after its
  /// のりしろ, F-227) — empty when the cut has no row, which is exactly what
  /// makes it one panel.
  List<int> _divisionKeysOf(CutId id) {
    final cut = _roles.project.cutById(id);
    final row = cut == null ? null : storyboardLayerForCut(cut);
    if (cut == null || row == null) {
      return const [];
    }
    final conteStart = storyboardConteStart(row.timeline);
    return [
      for (final key in storyboardDivisionKeys(
        timeline: row.timeline,
        cutDuration: cut.duration,
        conteStart: conteStart,
      ))
        key - conteStart,
    ];
  }

  /// The conte rows this drag owes, read off the SAME panel layout the
  /// plan answered with — every cut whose panels moved, not only the one
  /// the grip is on, because a lead edge trades across cut boundaries now.
  ///
  /// Empty when the plan found nothing, when a cut has no row, or when a
  /// row and its panels disagree about how many blocks there are.
  @override
  List<({Layer before, Layer after})> _rowEditsForPlan(CutLayoutPlan planned) {
    final lengths = _plannedPanelLengths;
    if (lengths == null) {
      return const [];
    }
    final byCut = <CutId, List<int>>{};
    for (var i = 0; i < _plannedPanels.length; i += 1) {
      (byCut[_plannedPanels[i].cutId] ??= <int>[]).add(lengths[i]);
    }
    // A cut that leaves takes its row with it; there is nothing to re-key.
    final staying = [
      for (final cutId in byCut.keys)
        if (!planned.removed.contains(cutId)) cutId,
    ];
    final fronts = _frontsMoved(planned);
    return [
      ..._conteRowEdits(
        staying,
        (cutId, row) => conteTimelineFromPanels(
          timeline: row.timeline,
          panelLengths: byCut[cutId]!,
        ),
      ),
      ..._rowEdits(
        fronts.keys,
        _ridersOf,
        (cutId, row) => timelineKeptByItsEnd(
          ghostFreeTimeline(row),
          conteStart: storyboardConteStart(row.timeline),
          by: fronts[cutId]!,
        ),
      ),
    ];
  }

  /// How far [planned] moves the front of each cut it keeps whose end holds
  /// — the grabbed cut and those behind it a sweep reaches (the cuts in
  /// front keep their heads) — a growth positive.
  Map<CutId, int> _frontsMoved(CutLayoutPlan planned) => {
    for (final cutId in _order.skip(math.max(0, _order.indexOf(_cutId))))
      if (!planned.removed.contains(cutId))
        if (planned.durations[cutId] case final after?)
          if (after != _beforeDurations[cutId])
            cutId: after - _beforeDurations[cutId]!,
  };

  /// The rows riding [cut]'s conte: they keep its law (F-650), so a lead
  /// edge keeps their blocks over the panels they were drawn on
  /// ([timelineKeptByItsEnd]).
  static List<Layer> _ridersOf(Cut cut) => [
    for (final layer in cut.layers)
      if (layer.kind == LayerKind.storyboard && isAttachedLayer(layer)) layer,
  ];
}

/// The TRAILING (end) edge: the duration changes; growth consumes the
/// FOLLOWING cut's leading gap first (that cut holds still until the gap is
/// spent, then ripples). Shrinking follows the timeline's block language
/// (R10-⑦): only an ATTACHED next cut rides the boundary — a detached one
/// holds its global position (its gap grows by the shrink).
final class CutTrailTrimDrag extends CutTrimDrag {
  CutTrailTrimDrag._({
    required super.roles,
    required super.cutId,
    required super.beforeDurations,
    required super.beforeGaps,
    required super.band,
    required CutId? nextCutId,
  }) : _nextCutId = nextCutId,
       super._();

  /// The cut behind this one on the same track, or null at the track's end.
  final CutId? _nextCutId;

  @override
  CutLayoutPlan _plan(int cumulativeDelta) {
    // The trailing edge sits on the LAST panel, so its floor is the row's
    // full extent ([minimumCutDurationFor]) — and a frame to each camera
    // key; cuts with neither keep the plain one-frame floor.
    final trimmedCut = _roles.project.cutById(_cutId);
    final minDuration = trimmedCut == null
        ? 1
        : minimumCutDurationFor(
            trimmedCut,
            drawnFrameCount:
                cutDrawnFrameCount(
                  _roles.project.repository.requireProject(),
                  _cutId,
                ) ??
                trimmedCut.duration,
          );
    final beforeDuration = _beforeDurations[_cutId]!;
    final newDuration = math.max(minDuration, beforeDuration + cumulativeDelta);
    final gaps = <CutId, int>{};
    final nextId = _nextCutId;
    if (nextId != null) {
      gaps[nextId] = followingGapAfterEndMove(
        baseGap: _beforeGaps[nextId]!,
        growth: newDuration - beforeDuration,
      );
    }
    return (durations: {_cutId: newDuration}, gaps: gaps, removed: const {});
  }
}
