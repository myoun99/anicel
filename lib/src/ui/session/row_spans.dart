import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_frame_range.dart' show exposureBlockAt;
import '../../models/range_snap.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track_conte_row.dart' show trackConteRowOf;
import '../../models/track_frame_axis.dart';
import '../../models/track_id.dart';
import '../../services/playback/playback_frame_mapping.dart';
import '../storyboard_layer_policy.dart' show trackConteRowShown;
import '../timeline/instruction_span_editing.dart';
import 'folder_bands.dart';
import 'project_settings.dart';
import 'session_roles.dart';
import 'track_se_display.dart';
import 'transitions.dart';

/// The blocks a track-owned row's [material] makes, as a snap lane: a sound
/// row's sounds, or — [spans] — the transition row's spans. One reading for
/// the select-drag that snaps to them and the standing wash that stands on
/// them (F-248), so a row cannot select one block and stand on another.
RangeBlockAt trackRowMaterialBlocks(Layer material, {required bool spans}) =>
    spans
    ? (index) {
        final covering = instructionSpanCovering(
          material.instructions,
          index,
        );
        return covering == null
            ? null
            : RangeBlock(
                startIndex: covering.key,
                endIndexExclusive: covering.key + covering.value.length,
              );
      }
    : (index) => exposureBlockAt(material, index);

/// WHAT A ROW SPANS — where a row's material starts and ends, and what a
/// range drag over it may snap to.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP
/// cut, round 8's G3, 2026-09-07). The four reads were scattered down the
/// host between the drags that ask them, and they are one subject: given a
/// row, what does it cover? The cut row answers in cuts, the track-owned
/// rows in their authored blocks, a folder row in its members' merged runs,
/// and every row offers the snap lane its own material makes.
///
/// ⛔It selects NOTHING. The verb that turns a span into a selection is
/// [RangeSelections.selectRowSpanForCurrentRow] — which holds one of these
/// — because a selection is the range object's to make.
///
/// 🚨TWO LANES CARVED THIS SAME LAW OUT AT ONCE (2026-09-07): G3's row
/// lane wrote `RowSpans` and G3's cut/track lane wrote `TrackSpans`, with
/// [trackCutSpan], [trackRowAuthoredSpan] and [trackRowSnapLane] the same
/// algorithm in both. `RowSpans` landed first and keeps the name;
/// `TrackSpans` was deleted and the two reads only it had —
/// [trackGlobalFrameOf] and [trackStackContributionsAt] — were carried
/// here, because where a cut's frame sits on the GLOBAL axis is the same
/// question as where a row's material sits on it.
class RowSpans {
  RowSpans({
    required ProjectAccess project,
    required FolderBands folderBands,
    required ProjectSettings projectSettings,
    required TrackSeDisplay trackSe,
    required Transitions transitions,
  }) : _project = project,
       _folderBands = folderBands,
       _projectSettings = projectSettings,
       _trackSe = trackSe,
       _transitions = transitions;

  final ProjectAccess _project;
  final FolderBands _folderBands;
  final ProjectSettings _projectSettings;
  final TrackSeDisplay _trackSe;
  final Transitions _transitions;

  /// D40, the cut row: [trackId]'s whole cut span — the first cut's start
  /// through the last cut's end — or null when the track has no cuts.
  ({int startFrame, int endFrameExclusive})? trackCutSpan(TrackId trackId) {
    final entries = _projectSettings.axisForTrack(trackId).entries;
    if (entries.isEmpty) {
      return null;
    }
    return (
      startFrame: entries.first.startFrame,
      endFrameExclusive: entries.last.endFrame,
    );
  }

  /// D40, the track-owned rows: [layerId]'s authored span on the global
  /// axis — an S row's first block start through its last block end, or
  /// the transition row's first span start through its last span end.
  /// Null for empty rows (and for ids that are no track row at all).
  ({int startFrame, int endFrameExclusive})? trackRowAuthoredSpan(
    LayerId layerId,
  ) {
    final transitionTrack = _transitions.trackTransitionOwner(layerId);
    if (transitionTrack != null) {
      final events = transitionTrack.transitionLayer.instructions;
      if (events.isEmpty) {
        return null;
      }
      // Transition spans are keyed by START and carry their own length,
      // so NEITHER end can be read off the map's order: both are swept.
      int? first;
      var lastExclusive = 0;
      for (final entry in events.entries) {
        // ⚠️MUTANT SURVIVES, equivalent (2026-09-08): `<` → `<=` and `>` →
        // `>=` below both keep the answer. The map is a SplayTreeMap, so
        // the walk is already ascending — a strict and a loose compare
        // assign the same values in the same order. The sweep is kept
        // because the invariant it does not lean on is the map's ORDER,
        // which is what the comment above says.
        if (first == null || entry.key < first) {
          first = entry.key;
        }
        final end = entry.key + entry.value.length;
        if (end > lastExclusive) {
          lastExclusive = end;
        }
      }
      return (startFrame: first!, endFrameExclusive: lastExclusive);
    }
    final layer = _trackSe.trackSeAnywhere(layerId)?.layer;
    if (layer == null) {
      return null;
    }
    int? first;
    var lastExclusive = 0;
    for (final entry in layer.timeline.entries) {
      if (entry.value.ghost) {
        continue;
      }
      first ??= entry.key;
      lastExclusive = entry.key + entry.value.length!;
    }
    if (first == null) {
      return null;
    }
    return (startFrame: first, endFrameExclusive: lastExclusive);
  }

  /// "Where does this row's blocks live" as a snap lane, or null for a row
  /// that has none to snap to.
  RangeBlock? Function(int)? trackRowSnapLane(
    TimelineRowAddress row,
    TrackFrameAxis axis,
  ) {
    switch (row) {
      case TrackRowAddress():
        return axis.cutBlockAt;
      case LayerRowAddress(:final layerId):
        // A conte row snaps to its panels, cut by cut (I-73-cross-cut-
        // sweep) — as a cut's own row snaps to its blocks — read off the
        // row as it is SHOWN, the one its standing wash stands on (F-248).
        //
        // 🗣️conte-band-pixel-verbs-and-attach-snap ② (유저 2026-12-04:
        // 「콘티패널에서 기준이 아닌 다른 행(싱크나 프리나?) 선택범위로
        // 선택할때, 블록대로 선택되는게 아니라 빈공간 선택하는것처럼
        // 자유롭게 선택되버리는데」). ↩️It read each cut's row as STORED, and
        // a synced row stores no timeline — its panels are the conte's, as
        // the cut shows it: the sweep found none to snap to.
        if (trackConteRowOf(layerId) case (:final seat, :final trackId)) {
          return trackRowMaterialBlocks(
            trackConteRowShown(trackId, axis.entries, seat: seat),
            spans: false,
          );
        }
        // Resolved on the row's OWN track: the active-track lookup left
        // every unselected track's sounds snapless.
        final layer = _trackSe.trackSeAnywhere(layerId)?.layer;
        if (layer != null) {
          return trackRowMaterialBlocks(layer, spans: false);
        }
        // 🚨The transition row snaps to its SPANS, and a row with no snap lane
        // at all produced no span — which cleared the selection instead of
        // making one. Its blocks are instruction events rather than exposures,
        // so the material differs and the shape does not.
        final transition = _transitions
            .trackTransitionOwner(layerId)
            ?.transitionLayer;
        if (transition == null) {
          return null;
        }
        return trackRowMaterialBlocks(transition, spans: true);
      case LaneRowAddress():
        // Lane keys are POINTS, not blocks — the lane domain's own rule
        // ("raw cells, no block snap"), so there is nothing to snap to.
        return null;
    }
  }

  /// The snap lane a FOLDER row selects against (R9 #1): the very runs its
  /// band draws, which are its subtree members' exposures merged. Empty for
  /// every row that owns its own blocks.
  List<({int start, int endExclusive})> aggregateRunsForRow(Layer layer) {
    if (!layer.kind.groupsLayers) {
      return const [];
    }
    // R10: the band cache's runs, so the snap and the painted band are one
    // answer. This used to walk the subtree fresh on every call — inside
    // the select-drag loop.
    return _folderBands.folderBandRunsOf(layer.id);
  }

  /// Whether [layerId] names a SINGLE-CEL (image) row of the active cut:
  /// its one covering block is pinned by the write normalization, so the
  /// reshaping verbs (range move, push/pull, comma set, X-here) stand
  /// down — committing them would be reverted in the same write, leaving
  /// a phantom no-op on the undo stack.
  bool isSingleCelLayerId(LayerId layerId) {
    final layer = _project.layerById(layerId);
    return layer != null && layer.kind.holdsSingleCel;
  }

  /// The GLOBAL frame of [cutId]'s local [frameIndex] on its track's axis
  /// — what the track-owned lanes are keyed in. A frame of the cut's OWN
  /// (the picture's) counts from where its material starts, which is ahead
  /// of the conte start in a cut an O.L arrives into
  /// ([TrackFrameAxis.globalOf] — the session's ONE converter; ↩️this read
  /// the media start off the project for itself while the axis counted from
  /// the cut's start, and the two answered six frames apart in such a cut).
  int trackGlobalFrameOf(CutId cutId, int frameIndex) =>
      _projectSettings.projectAxis().globalOf(cutId, frameIndex) ?? frameIndex;

  /// The multitrack display resolution WITH transitions: every track's
  /// covered cut at [globalFrame], in project track order, and an O.L
  /// answers with BOTH cuts — leaving one first, each carrying its share
  /// of the frame. Unlike `TimelineAccess.trackFrameAxis` this is never
  /// scoped to the selected track and has no whole-layout fallback: a
  /// track that gaps here simply contributes nothing. One reader for the
  /// parked canvas, all-cuts playback and the camera-size bake.
  List<TrackStackContribution> trackStackContributionsAt(int globalFrame) =>
      resolveTrackStackContributions(
        layout: _projectSettings.projectLayout(),
        spansOf: _transitions.transitionSpansOfTrack,
        globalFrameIndex: globalFrame,
      );
}
