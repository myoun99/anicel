import 'dart:math' as math;

import '../core/collection_equality.dart';
import 'held_blocks.dart' show FrameSpan;
import 'layer.dart';
import 'layer_id.dart';
import 'range_snap.dart';
import 'timeline_coverage.dart';
import 'timeline_row_address.dart';

/// One layer's selected frame RANGE (UI-R8, TVP-style): [startIndex,
/// endIndexExclusive) snapped to whole exposure blocks. View state — never
/// persisted.
class TimelineFrameRangeSelection {
  const TimelineFrameRangeSelection({
    required this.layerId,
    required this.startIndex,
    required this.endIndexExclusive,
    this.layerIds = const [],
    this.rows = const [],
  }) : assert(endIndexExclusive > startIndex, 'Range must cover frames.');

  /// The ANCHOR layer (where the drag started) — single-layer flows keep
  /// reading this.
  final LayerId layerId;
  final int startIndex;
  final int endIndexExclusive;

  /// The Excel-style layer SPAN (UI-R17 #8): display-ordered eligible
  /// layers from anchor to head. Empty = the anchor layer alone.
  ///
  /// ⚠️Derived from [rows] whenever the drag supplied them — the layer rows
  /// of the span, in order. It stays because the many single-kind consumers
  /// ask exactly this question.
  final List<LayerId> layerIds;

  /// 🚨★★★ WHAT THE DRAG ACTUALLY SWEPT — every row it crossed, in the order
  /// the rail draws them, whatever KIND those rows are (유저 확정 2026-08-12:
  /// 「선택 객체 하나가 종류 섞인 행들을 담고, 각 동사가 행 종류별로 알아서 처리」).
  ///
  /// This is the authoritative span. [layerIds] used to be, and being a list
  /// of `LayerId` it could not spell a lane row or a group header at all —
  /// which is why a span drawn straight through them left them out.
  ///
  /// Empty when no row list was in reach of the drag (the storyboard's cut
  /// axis, older tests); [coversRow] then falls back to the layer question,
  /// so nothing reads differently than it did before rows existed.
  final List<TimelineRowAddress> rows;

  /// The layers whose BLOCKS this selection covers, anchor-only selections
  /// included.
  ///
  /// 🚨F-87: off [rows] whenever the drag swept them — the LAYER rows among
  /// them ([TimelineRowAddress.blockLayerId]) and nothing else. A swept lane
  /// is its own row and holds its own keys; its layer's blocks are covered
  /// when the layer's row is. ↩️The anchor stood in when no layer row was
  /// swept, and the drag's own derivation counted every lane as its layer:
  /// a band over one fx row deleted the frames of a row it never lit.
  List<LayerId> get spanLayerIds => rows.isNotEmpty
      ? [
          ...{for (final row in rows) ?row.blockLayerId},
        ]
      : layerIds.isEmpty
      ? [layerId]
      : layerIds;

  bool coversLayer(LayerId id) => rows.isNotEmpty
      ? rows.any((row) => row.blockLayerId == id)
      : layerIds.isEmpty
      ? id == layerId
      : layerIds.contains(id);

  /// Whether THIS row — of any kind — is in the swept run.
  ///
  /// 🚨★★★H20 (유저 2026-08-23, **두 번째**): 「블록 선택하고 이동할때
  /// **트랜스폼쪽이나 fx쪽이 선택범위ui 작동**해버리는데 대체 누가? 내가 저번에
  /// 그렇게 하지 말라고한거같은데 또 멋대로 만들어냈거든? fx랑 블록이랑 같이
  /// 움직이게할거면 **둘다 유저가 선택하게 할거니까** … **선택한 곳만
  /// 움직이게하라고**」
  ///
  /// ⛔THE LANE FALLBACK WAS A RULE NOBODY ASKED FOR. It read
  /// `LaneRowAddress(:final layerId) => coversLayer(layerId)` — "select a
  /// layer's cells and you have selected all of its lanes too". A lane row
  /// is its OWN row on the rail; a drag that never touched it did not select
  /// it, and the four range-MOVE paths all publish without [rows], so every
  /// block move fell into this fallback and lit up the whole transform group.
  ///
  /// ★A lane is covered when the drag actually swept it, and never by
  /// inheritance from its layer.
  bool coversRow(TimelineRowAddress row) {
    if (rows.isNotEmpty) {
      return rows.contains(row);
    }
    return switch (row) {
      LayerRowAddress(:final layerId) => coversLayer(layerId),
      LaneRowAddress() => false,
      TrackRowAddress() => false,
    };
  }

  int get lengthFrames => endIndexExclusive - startIndex;

  bool contains(int frameIndex) =>
      frameIndex >= startIndex && frameIndex < endIndexExclusive;

  /// This selection ending at [endExclusive] — the same rows from the same
  /// start, over the cels a retime made longer or shorter.
  TimelineFrameRangeSelection endingAt(int endExclusive) =>
      spanning((start: startIndex, endExclusive: endExclusive));

  /// This selection over [span] — the same rows, over the blocks an edit
  /// acting on it moved (a held band following them).
  TimelineFrameRangeSelection spanning(FrameSpan span) =>
      TimelineFrameRangeSelection(
        layerId: layerId,
        layerIds: layerIds,
        rows: rows,
        startIndex: span.start,
        endIndexExclusive: span.endExclusive,
      );

  /// This selection on the rows its own are [now].
  TimelineFrameRangeSelection followed(RowsNow now) => switch (rowsFollowed(
    rows,
    now,
  )) {
    final rows? => TimelineFrameRangeSelection(
      layerId: layerId,
      layerIds: layerIds,
      rows: rows,
      startIndex: startIndex,
      endIndexExclusive: endIndexExclusive,
    ),
    null => this,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimelineFrameRangeSelection &&
          other.layerId == layerId &&
          other.startIndex == startIndex &&
          other.endIndexExclusive == endIndexExclusive &&
          listEquals(other.layerIds, layerIds) &&
          // [rows] joins the identity, or a drag that grows from a layer row
          // onto its lanes — same layers, same frames, more rows — would
          // compare EQUAL and the notifier would never publish it.
          listEquals(other.rows, rows);

  @override
  int get hashCode => Object.hash(
    layerId,
    startIndex,
    endIndexExclusive,
    Object.hashAll(layerIds),
    Object.hashAll(rows),
  );

  @override
  String toString() =>
      'TimelineFrameRangeSelection($layerId, [$startIndex, '
      '$endIndexExclusive), span: $spanLayerIds)';
}

/// A property-lane selected frame RANGE (UI-R23 #3 part 2; MULTI-LANE
/// since R26 #3): the lane-scoped selection domain within ONE layer's
/// lane group — INDEPENDENT of the layer's frame-range selection (frame
/// selection ⊥ transform keys; the two are mutually exclusive, starting
/// one clears the other). Raw cells, no block snapping (lane keys are
/// points). View state — never persisted.
class TimelineLaneSelection {
  const TimelineLaneSelection({
    required this.layerId,
    required this.laneId,
    required this.startIndex,
    required this.endIndexExclusive,
    this.laneIds = const [],
  }) : assert(endIndexExclusive > startIndex, 'Range must cover frames.');

  final LayerId layerId;

  /// The ANCHOR lane id [transformPropertyLanes] emits ('position',
  /// 'scale', …) — single-lane flows keep reading this.
  final String laneId;
  final int startIndex;
  final int endIndexExclusive;

  /// The lane-row SPAN (R26 #3, the cell selection's layerIds idiom):
  /// display-ordered lanes of the SAME layer from anchor to head. Empty
  /// = the anchor lane alone.
  final List<String> laneIds;

  /// The lanes this selection covers, anchor-only selections included.
  List<String> get spanLaneIds => laneIds.isEmpty ? [laneId] : laneIds;

  int get lengthFrames => endIndexExclusive - startIndex;

  bool contains(int frameIndex) =>
      frameIndex >= startIndex && frameIndex < endIndexExclusive;

  bool coversLane(LayerId layer, String lane) =>
      layer == layerId &&
      (laneIds.isEmpty ? lane == laneId : laneIds.contains(lane));

  /// This selection on the lanes its own are [now].
  TimelineLaneSelection followed(RowsNow now) {
    final rows = rowsFollowed([
      for (final lane in spanLaneIds) LaneRowAddress(layerId, lane),
    ], now);
    if (rows == null) {
      return this;
    }
    final lanes = [
      for (final row in rows)
        if (row is LaneRowAddress) row.laneId,
    ];
    return TimelineLaneSelection(
      layerId: layerId,
      laneId: lanes.first,
      startIndex: startIndex,
      endIndexExclusive: endIndexExclusive,
      laneIds: lanes,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimelineLaneSelection &&
          other.layerId == layerId &&
          other.laneId == laneId &&
          other.startIndex == startIndex &&
          other.endIndexExclusive == endIndexExclusive &&
          listEquals(other.laneIds, laneIds);

  @override
  int get hashCode => Object.hash(
    layerId,
    laneId,
    startIndex,
    endIndexExclusive,
    Object.hashAll(laneIds),
  );

  @override
  String toString() =>
      'TimelineLaneSelection($layerId/$laneId, [$startIndex, '
      '$endIndexExclusive), span: $spanLaneIds)';
}

/// The layer's EXPOSURE lane as snap material. Ghost entries are text-only
/// (UI-R23 #6: repeat/hold instances and synced attach mirrors "aren't
/// blocks, they only carry text"), so they resolve as non-extending —
/// a span may land on them, it just never grows for them.
///
/// Resolves through the timeline's SplayTreeMap navigation, so a long row
/// costs O(log n) per drag step rather than a rebuilt block list.
RangeBlock? exposureBlockAt(Layer layer, int index) {
  final block = coveringDrawingBlockAt(layer.timeline, index);
  if (block == null) {
    return null;
  }
  return RangeBlock(
    startIndex: block.startIndex,
    endIndexExclusive: block.endIndexExclusive,
    extendsSelection: !block.entry.ghost,
  );
}

/// The layer's INSTRUCTION lane as snap material (UI-R22 #4: covering one
/// cell of a CAM event selects its whole span, the block rule).
///
/// Scanned rather than navigated: an instruction row holds a handful of
/// chips, and a plain scan keeps the answer right even if two events ever
/// overlap — it returns their UNION, which is what growing for each in turn
/// used to arrive at.
RangeBlock? instructionBlockAt(Layer layer, int index) {
  int? start;
  int? endExclusive;
  for (final entry in layer.instructions.entries) {
    final eventEnd = entry.key + entry.value.length;
    if (entry.key > index || eventEnd <= index) {
      continue;
    }
    start = start == null ? entry.key : math.min(start, entry.key);
    endExclusive = endExclusive == null
        ? eventEnd
        : math.max(endExclusive, eventEnd);
  }
  if (start == null || endExclusive == null) {
    return null;
  }
  return RangeBlock(startIndex: start, endIndexExclusive: endExclusive);
}

/// The block covering [index] in a merged run list — a FOLDER row's lane
/// (R9 #1). A folder holds no timeline of its own: what its band draws is
/// the union of its subtree members' exposures, so that union is also what
/// a range drag on it must snap to. Anything else would snap the selection
/// to blocks the row does not show.
RangeBlock? aggregateRunBlockAt(
  List<({int start, int endExclusive})> runs,
  int index,
) {
  for (final run in runs) {
    if (index >= run.start && index < run.endExclusive) {
      return RangeBlock(
        startIndex: run.start,
        endIndexExclusive: run.endExclusive,
      );
    }
  }
  return null;
}

/// Snaps a raw dragged span to whole blocks on EVERY row of a band at once —
/// THE shared rule ([snapSpanToBlocks]), handed all their lanes: grown
/// until no swept row's block is cut. No rows is the raw span (a band of
/// lanes alone: a lane's keys are points). One row is a drag on it.
///
/// A row's `runs` are the folder case: a row whose blocks are derived from
/// its members rather than owned. Empty for every ordinary row.
///
/// ↩️A band snapped each row on its own and grew the span until none moved
/// it — this rule again, by hand, around a per-row snap (F-87's clone).
RangeSpan? snapSpanToRowsBlocks({
  required List<({Layer layer, List<({int start, int endExclusive})> runs})>
  rows,
  required int anchorIndex,
  required int headIndex,
}) => snapSpanToBlocks(
  lanes: [
    for (final row in rows)
      ...rowBlockLanes(row.layer, aggregateRuns: row.runs),
  ],
  anchorIndex: anchorIndex,
  headIndex: headIndex,
);

/// The unit the cell [frameIndex] stands for on [layer]'s row, and whether
/// it is a block ([standingUnitAt]) — read off the lanes a drag on that row
/// snaps to, so what you stand on and what a click there selects are one
/// answer.
StandingUnit standingUnitOnRow(Layer layer, int frameIndex) =>
    standingUnitAt(lanes: rowBlockLanes(layer), index: frameIndex);

/// [layer]'s lanes of blocks: its exposures, its instruction events, and —
/// the folder case — the runs its members make ([aggregateRunBlockAt]).
///
/// ★WHAT A ROW'S BLOCKS ARE, for a cut's row and a track's alike — a sound
/// row, the transition row, the conte row as the track shows it
/// (`RowSpans.trackRowSnapLanes`, the storyboard's standing unit).
/// 🗣️a-track-row-s-blocks-are-assembled-twice ② (사본 인구조사, 유저
/// 2026-12-04 「사본같은건 프로들방식대로 잡고」): ↩️the track's rows read
/// their material through a lane of their own, a flag saying which
/// (`trackRowMaterialBlocks(spans:)`) — and where events overlapped, the
/// transition row took the one covering event where this takes their
/// union. The layer knows what its material is.
List<RangeBlockAt> rowBlockLanes(
  Layer layer, {
  List<({int start, int endExclusive})> aggregateRuns = const [],
}) => [
  (index) => exposureBlockAt(layer, index),
  (index) => instructionBlockAt(layer, index),
  if (aggregateRuns.isNotEmpty)
    (index) => aggregateRunBlockAt(aggregateRuns, index),
];
