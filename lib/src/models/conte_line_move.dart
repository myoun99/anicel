import 'dart:collection';

import '../core/collection_equality.dart' show listsMatch;
import 'attached_layer_resolve.dart' show isSyncedAttachedLayer;
import 'block_run_move.dart';
import 'cel_rekey.dart' show CelCutCarry, CelCutCrossing;
import 'conte_group.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'timeline_coverage.dart';
import 'timeline_exposure.dart';
import 'timeline_repeat.dart';

/// A TRACK'S CONTE READ AS ONE ROW, AND A RUN OF ITS PANELS MOVED ALONG IT
/// (I-73-cross-cut-sweep ②).
///
/// 🗣️유저 2026-12-01: 「다른컷간 블록 선택범위작동하게 … 진짜 일반 어태치행이랑
/// 가까워지도록 하는식 다른컷끼리 콘티행 드래그로 블록 이동한다던가 싹 다」.
/// 🗣️Q1 (12-02 → a): 「블록이 옮겨 가고 컷 길이가 따라간다」, memo 「일반행의
/// 블록 자리교체랑 같은느낌?」 — yes: the move is the one rule every row's
/// blocks move by ([planBlockRunMove]), asked of the track's cuts' conte
/// rows laid end to end. A cut's conte tiles its cut, so that line has no
/// room anywhere and every move it allows is a reorder — inside one cut
/// exactly the move that cut's row alone makes. What the line adds is the
/// cut BOUNDARIES: they belong to the panels, so a panel that crosses one
/// leaves the cut it was in shorter by its length and the cut it joins
/// longer, and the cuts between keep their lengths and slide.
///
/// ⚖️Mine (card I-73-cross-cut-sweep, 12-02 02:08, not the user's): where
/// a run stands BETWEEN two cuts — after the last panel of one and before
/// the first of the next — the hand decides which it is in: over the panel
/// it last passed, the half it came in by is that panel's cut and the half
/// beyond it the next (12-30, card
/// a-block-trades-places-by-a-rule-the-hand-expects: ↩️pushed on past the
/// seat, which a hand that trades at the panel's edge never is). Over none
/// yet, or with no hand on it: pushed on past where it stands, the cut it
/// is pushed into; standing exactly there, the cut of the panel it last
/// passed. So a panel at a cut's end pushed a frame on joins the next cut
/// without changing places.
///
/// ⚖️Mine too: the gaps between cuts stay between the same cuts (the line
/// is read without them), and a move that would leave a cut no panel is
/// none — a whole cut's conte is the cut, and moving the cut is the V
/// row's drag.
typedef ConteLineCut = ({CutId cutId, Layer row});

/// The frames of a cut's own row a band holds there.
typedef ConteLinePiece = ({CutId cutId, int start, int endExclusive});

/// What a move of a run of panels along a track's conte leaves.
class ConteLineMovePlan {
  const ConteLineMovePlan({
    required this.rows,
    required this.lengths,
    required this.crossings,
    required this.landed,
  });

  /// Each conte row the move rewrote, as it lands, by its cut.
  final Map<CutId, Layer> rows;

  /// Each cut whose length the move changed, and its new length.
  final Map<CutId, int> lengths;

  /// The cels that changed cut, in the order of the line.
  final List<CelCutCrossing> crossings;

  /// Where the run stands now, in its cut's own frames.
  final ConteLinePiece landed;
}

/// One panel of the line: the cut it stands in and its block there.
typedef _Panel = ({int cut, TimelineDrawingBlock block});

/// A run of the line's panels: the indices of its first and last.
typedef _Run = ({int runStart, int runEnd});

typedef _CrossingRefused =
    bool Function(
      CutId cutId,
      FrameId cel,
      Map<int, TimelineExposure> laneAfter,
    );

/// Plans moving the panels [band] holds whole along [line] — the track's
/// cuts' conte rows in track order — by [frameDelta] frames of the line
/// (the frames of its cuts, the gaps between them not counted), the hand
/// down on the line's frame [heldAt] — null where no hand holds it.
///
/// Null where the move changes nothing, where [band] holds no whole panel
/// or not one run of them, where it would leave a cut no panel, or where
/// [crossingRefused] refuses a cel that would change cut — asked with the
/// lane its row would be left (a cel something else in its cut still
/// shows: a linked cut's lane of the same bank, F-136).
ConteLineMovePlan? planConteLineMove({
  required List<ConteLineCut> line,
  required List<ConteLinePiece> band,
  required int frameDelta,
  int? heldAt,
  bool Function(
    CutId cutId,
    FrameId cel,
    Map<int, TimelineExposure> laneAfter,
  )?
  crossingRefused,
}) {
  if (frameDelta == 0) {
    return null;
  }
  final panels = <_Panel>[
    for (final (index, cut) in line.indexed)
      for (final block in drawingBlocks(ghostFreeTimeline(cut.row)))
        (cut: index, block: block),
  ];
  final run = _runOf(panels, line, band);
  if (run == null) {
    return null;
  }
  // The conte tiles its cut: no panel has room in front of it.
  final slots = <BlockMoveSlot>[
    for (final panel in panels) (leadingGap: 0, length: panel.block.length),
  ];
  final layout = planBlockRunMove(
    slots: slots,
    runStart: run.runStart,
    runEnd: run.runEnd,
    frameDelta: frameDelta,
    heldAt: heldAt,
    axisEndExclusive: _lengthOf([for (final panel in panels) panel.block]),
  );
  final runCut = _cutTheRunJoins(
    panels,
    layout,
    run,
    starts: slotStartsOf(slots),
    frameDelta: frameDelta,
    heldAt: heldAt,
  );
  final members = List.generate(line.length, (_) => <TimelineDrawingBlock>[]);
  for (final index in layout.order) {
    final moving = index >= run.runStart && index <= run.runEnd;
    members[moving ? runCut : panels[index].cut].add(panels[index].block);
  }
  if (members.any((cut) => cut.isEmpty)) {
    return null;
  }
  final crossings = _crossingsOf(line, panels, run, runCut);
  final rows = _rowsRelaid(line, panels, members, crossings);
  if (rows == null ||
      rows.isEmpty ||
      _anyRefused(crossings, rows, crossingRefused)) {
    return null;
  }
  final moved = [
    for (var index = run.runStart; index <= run.runEnd; index += 1)
      panels[index].block,
  ];
  return ConteLineMovePlan(
    rows: rows,
    lengths: _lengthsChanged(line, panels, members),
    crossings: crossings,
    landed: _landed(line[runCut], members[runCut], moved),
  );
}

/// The cels of [run]'s panels that leave their cut for [runCut], in the
/// order of the line.
List<CelCutCrossing> _crossingsOf(
  List<ConteLineCut> line,
  List<_Panel> panels,
  _Run run,
  int runCut,
) => [
  for (var index = run.runStart; index <= run.runEnd; index += 1)
    if (panels[index].cut != runCut)
      (
        from: line[panels[index].cut].cutId,
        fromRow: line[panels[index].cut].row.id,
        to: line[runCut].cutId,
        toRow: line[runCut].row.id,
        cel: panels[index].block.frameId,
      ),
];

/// Whether [refused] refuses any of [crossings] — each asked with the lane
/// [rows] leaves the row it leaves.
bool _anyRefused(
  List<CelCutCrossing> crossings,
  Map<CutId, Layer> rows,
  _CrossingRefused? refused,
) => crossings.any(
  (crossing) =>
      refused?.call(
        crossing.from,
        crossing.cel,
        rows[crossing.from]!.timeline,
      ) ??
      false,
);

/// Each cut of [line] whose length [members] changes, and its new length.
Map<CutId, int> _lengthsChanged(
  List<ConteLineCut> line,
  List<_Panel> panels,
  List<List<TimelineDrawingBlock>> members,
) => {
  for (final (index, cut) in line.indexed)
    if (_lengthOf(members[index]) != _lengthOfCut(panels, index))
      cut.cutId: _lengthOf(members[index]),
};

/// The run of [panels] [band] holds whole, as the indices of its first and
/// last; null when it holds none, or not one unbroken run.
_Run? _runOf(
  List<_Panel> panels,
  List<ConteLineCut> line,
  List<ConteLinePiece> band,
) {
  bool held(_Panel panel) => band.any(
    (piece) =>
        piece.cutId == line[panel.cut].cutId &&
        panel.block.startIndex >= piece.start &&
        panel.block.endIndexExclusive <= piece.endExclusive,
  );
  final heldAt = [
    for (final (index, panel) in panels.indexed)
      if (held(panel)) index,
  ];
  if (heldAt.isEmpty || heldAt.last - heldAt.first + 1 != heldAt.length) {
    return null;
  }
  return (runStart: heldAt.first, runEnd: heldAt.last);
}

/// The line cut [run] stands in where [layout] leaves it — the cut of the
/// panels on either side of it, or, between two cuts, the one the hand
/// decides (see the file's note). [starts] is where each panel stood on the
/// line.
int _cutTheRunJoins(
  List<_Panel> panels,
  BlockRunMoveLayout layout,
  _Run run, {
  required List<int> starts,
  required int frameDelta,
  required int? heldAt,
}) {
  // [BlockRunMoveLayout.order] holds the panels' indices, so a panel's
  // index is its rank before the move.
  final rank = layout.order.indexOf(run.runStart);
  final runLength = run.runEnd - run.runStart + 1;
  final behind = rank == 0 ? null : panels[layout.order[rank - 1]].cut;
  final ahead = rank + runLength >= layout.order.length
      ? null
      : panels[layout.order[rank + runLength]].cut;
  if (behind == null || ahead == null || behind == ahead) {
    return behind ?? ahead ?? panels[layout.order[rank]].cut;
  }
  if (heldAt != null && rank != run.runStart) {
    final on = rank > run.runStart;
    final passed = layout.order[on ? rank - 1 : rank + runLength];
    final length = panels[passed].block.length;
    // The frames the hand is into the panel it last passed, from the edge
    // it came in by.
    final into = heldAt + frameDelta - starts[passed];
    final beyond = 2 * (on ? into : length - 1 - into) >= length;
    return on == beyond ? ahead : behind;
  }
  final push = starts[run.runStart] + frameDelta - layout.starts[rank];
  if (push != 0) {
    return push > 0 ? ahead : behind;
  }
  return rank > run.runStart ? behind : ahead;
}

/// Each row of [line] whose panels [members] changes, laid again from its
/// conte start, with the cels [crossings] carries in and out of it
/// ([CelCutCarry]); null where a cel crossing in meets one of the same name
/// there.
Map<CutId, Layer>? _rowsRelaid(
  List<ConteLineCut> line,
  List<_Panel> panels,
  List<List<TimelineDrawingBlock>> members,
  List<CelCutCrossing> crossings,
) {
  final carry = CelCutCarry([for (final cut in line) cut.row], crossings);
  final rows = <CutId, Layer>{};
  for (final (index, cut) in line.indexed) {
    final before = [
      for (final panel in panels)
        if (panel.cut == index) panel.block,
    ];
    if (listsMatch(before, members[index], identical)) {
      continue;
    }
    final timeline = SplayTreeMap<int, TimelineExposure>();
    var at = layerBlockFloor(cut.row);
    for (final block in members[index]) {
      timeline[at] = block.entry;
      at += block.length;
    }
    final laid = carry.relaid(cut.row, timeline);
    if (laid == null) {
      return null;
    }
    rows[cut.cutId] = laid;
  }
  return rows;
}

int _lengthOf(List<TimelineDrawingBlock> blocks) =>
    blocks.fold(0, (sum, block) => sum + block.length);

int _lengthOfCut(List<_Panel> panels, int cut) => _lengthOf([
  for (final panel in panels)
    if (panel.cut == cut) panel.block,
]);

/// Where [run] — the panels moved, in order — stands in [cut] once
/// [members] lays it.
ConteLinePiece _landed(
  ConteLineCut cut,
  List<TimelineDrawingBlock> members,
  List<TimelineDrawingBlock> run,
) {
  var start = layerBlockFloor(cut.row);
  for (final block in members) {
    if (identical(block, run.first)) {
      break;
    }
    start += block.length;
  }
  return (
    cutId: cut.cutId,
    start: start,
    endExclusive: start + _lengthOf(run),
  );
}

/// The rows riding the conte that [crossings] carry cels between, as they
/// land, and the cels: a SYNCED row's cel goes with the panel it hangs on
/// (it shows that panel's frames, linked to its cel —
/// [Layer.baseFrameLinks]), to the row at its seat in the cut the panel
/// joins. A free row keeps its own timing, and its blocks stay.
///
/// 🗣️Q2 (유저 2026-12-02 → a): 「내려놓지 않는다 — 원래 자리로」 — null where a
/// cut joined has no synced row at a seat a carried cel hangs on, or where
/// the cel is one another panel there still shows.
({Map<LayerId, Layer> rows, List<CelCutCrossing> crossings})?
conteRidersCarried(Map<CutId, Cut> cuts, List<CelCutCrossing> crossings) {
  final rows = <LayerId, Layer>{};
  final carried = <CelCutCrossing>[];
  for (final crossing in crossings) {
    final from = cuts[crossing.from];
    final to = cuts[crossing.to];
    if (from == null || to == null) {
      return null;
    }
    for (final (:seat, :row) in conteGroupOf(from)) {
      final cel = isSyncedAttachedLayer(row)
          ? row.baseFrameLinks[crossing.cel]
          : null;
      if (cel == null) {
        continue;
      }
      final target = conteRowAtSeat(to, seat);
      if (target == null || !isSyncedAttachedLayer(target)) {
        return null;
      }
      final moved = _riderCelMoved(
        rows[row.id] ?? row,
        rows[target.id] ?? target,
        panelCel: crossing.cel,
        cel: cel,
      );
      if (moved == null) {
        return null;
      }
      rows[row.id] = moved.source;
      rows[target.id] = moved.target;
      carried.add((
        from: crossing.from,
        fromRow: row.id,
        to: crossing.to,
        toRow: target.id,
        cel: cel,
      ));
    }
  }
  return (rows: rows, crossings: carried);
}

/// [source] and [target] with the rider [cel] — linked to [panelCel] —
/// moved from one to the other; null where another panel still shows it on
/// [source], or [target] holds a cel of that name.
({Layer source, Layer target})? _riderCelMoved(
  Layer source,
  Layer target, {
  required FrameId panelCel,
  required FrameId cel,
}) {
  final sharedThere = source.baseFrameLinks.entries.any(
    (link) => link.key != panelCel && link.value == cel,
  );
  if (sharedThere || target.frames.any((frame) => frame.id == cel)) {
    return null;
  }
  final frame = source.frameById(cel);
  return (
    source: source.copyWith(
      baseFrameLinks: {...source.baseFrameLinks}..remove(panelCel),
      frames: [
        for (final kept in source.frames)
          if (kept.id != cel) kept,
      ],
    ),
    target: target.copyWith(
      baseFrameLinks: {...target.baseFrameLinks, panelCel: cel},
      frames: [...target.frames, ?frame],
    ),
  );
}
