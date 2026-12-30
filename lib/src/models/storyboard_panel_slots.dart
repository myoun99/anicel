// THE TRACK AS PANELS — one flat run of blocks, so a storyboard front edge
// is the SAME motion the frame axis and the cut axis already make.
//
// 🗣️유저 2026-09-12 (I-21, hands-on ②): 「스토리보드패널의 컷블록 내
// 콘티블록이 다르게 작동함 … 앞 컷이 그냥 컷블록이면 컷이 1코마될때까지
// 미는거지. 프레임블록이랑 똑같은 하나의 법으로. 근데 그 컷 블록에
// 콘티블록있으면 그 블록의 헤드까지. 이것도 똑같은 법인거지.」
//
// ★THE TRICK IS THE UNIT, NOT THE RULE. A cut with a conte row is several
// panels; a cut without one is a single panel that happens to be the whole
// cut. Flatten the track that way and 「앞 컷의 마지막 콘티 블록」 and 「앞
// 컷 자체」 stop being two cases — they are both just "the slot in front".
// [planBlockRunLeadEdge] then answers, and [cutsFromPanelLayout] reads the
// answer back as cut durations, cut gaps and conte-row keys.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'block_run_move.dart';
import 'cut_id.dart';
import 'storyboard_coverage.dart'
    show storyboardConteStart, storyboardCoverageCells;
import 'timeline_exposure.dart';

/// One panel of the flattened track: which cut it belongs to, its ordinal
/// inside that cut, and the slot the shared rule reads.
typedef StoryboardPanelSlot = ({CutId cutId, int panelIndex, BlockMoveSlot slot});

/// What one cut contributes: its leading gap, its duration, and its conte
/// row's division keys (cut-local, ascending, first key at 0 — empty when
/// the cut has no conte row, which makes it ONE panel).
typedef StoryboardCutInput = ({
  CutId id,
  int leadingGapFrames,
  int duration,
  List<int> divisionKeys,
});

/// The track flattened to panels, in order.
///
/// A cut's FIRST panel carries the cut's leading gap; the rest carry none,
/// because panels inside a cut tile it without gaps. A cut whose conte row
/// has no keys contributes exactly one panel of the cut's whole duration.
List<StoryboardPanelSlot> panelSlotsOfCuts(List<StoryboardCutInput> cuts) {
  final slots = <StoryboardPanelSlot>[];
  for (final cut in cuts) {
    final keys = cut.divisionKeys.isEmpty ? const [0] : cut.divisionKeys;
    for (var index = 0; index < keys.length; index += 1) {
      final start = index == 0 ? 0 : keys[index];
      final end = index + 1 < keys.length ? keys[index + 1] : cut.duration;
      slots.add((
        cutId: cut.id,
        panelIndex: index,
        slot: (
          leadingGap: index == 0 ? cut.leadingGapFrames : 0,
          length: end - start,
        ),
      ));
    }
  }
  return slots;
}

/// What a cut-axis drag leaves: the cuts' new [durations] and leading
/// [gaps], and the cuts it [removed].
typedef CutLayoutPlan = ({
  Map<CutId, int> durations,
  Map<CutId, int> gaps,
  Set<CutId> removed,
});

/// What a panel layout means for the cuts: each cut's duration is the sum
/// of its panels, and its leading gap is the gap its first panel kept.
///
/// A cut every panel of which went to no length is GONE (I-179, 유저
/// 2026-11-19: 「컷블록은 앞엣지 조절해서 컷 삭제 되는게 의도」): it is
/// [CutLayoutPlan.removed], and the gap in front of it joins the next cut
/// that stays, so nothing behind moves.
///
/// Sparse on purpose, like every other plan on this axis: only what
/// actually changed, so a caller can tell "nothing moved" from "moved by
/// zero". [before] is the cuts in the panels' order.
CutLayoutPlan cutsFromPanelLayout({
  required List<StoryboardPanelSlot> panels,
  required List<int> leadingGaps,
  required List<int> lengths,
  required List<StoryboardCutInput> before,
}) {
  final durations = <CutId, int>{};
  final gaps = <CutId, int>{};
  for (var i = 0; i < panels.length; i += 1) {
    final cutId = panels[i].cutId;
    durations[cutId] = (durations[cutId] ?? 0) + lengths[i];
    if (panels[i].panelIndex == 0) {
      gaps[cutId] = leadingGaps[i];
    }
  }
  final removed = <CutId>{};
  int? carried;
  for (final cut in before) {
    if (durations[cut.id] == 0) {
      removed.add(cut.id);
      carried = (carried ?? 0) + gaps.remove(cut.id)!;
      durations.remove(cut.id);
      continue;
    }
    if (durations[cut.id] == cut.duration) {
      durations.remove(cut.id);
    }
    // The cut right behind the ones that left stands on a new boundary,
    // so its gap is said even where the number is the one it had.
    if (carried != null) {
      gaps[cut.id] = gaps[cut.id]! + carried;
      carried = null;
    } else if (gaps[cut.id] == cut.leadingGapFrames) {
      gaps.remove(cut.id);
    }
  }
  return (durations: durations, gaps: gaps, removed: removed);
}

/// [timeline] with its division keys moved to where the panel layout put
/// them — the conte row's half of the same answer.
///
/// The keys are read straight off the panel lengths of that cut, from where
/// its conte starts in the cut's own frames ([storyboardConteStart] — 0,
/// or the のりしろ an arriving O.L asks for); every block keeps its entry
/// and its key moves, its breakdown dots kept to its end as a frame block's
/// are ([TimelineExposure.atLengthKeepingCellsToItsEnd]). The panels are the
/// row's REAL blocks: the ghosts that hold its first and last panel through
/// the のりしろ are the run-edge pass's, derived again once this is written.
/// A panel laid out at no length leaves the row (I-179). Null when nothing
/// moved.
SplayTreeMap<int, TimelineExposure>? conteTimelineFromPanels({
  required SplayTreeMap<int, TimelineExposure>? timeline,
  required List<int> panelLengths,
}) {
  if (timeline == null || panelLengths.isEmpty) {
    return null;
  }
  final entries = [
    for (final entry in timeline.entries)
      if (!entry.value.ghost) entry,
  ];
  if (entries.length != panelLengths.length) {
    return null;
  }
  final next = SplayTreeMap<int, TimelineExposure>();
  var cursor = storyboardConteStart(timeline);
  var moved = false;
  for (var i = 0; i < entries.length; i += 1) {
    if (panelLengths[i] == 0) {
      // A lead edge swept it away (I-179); the lengths tell it apart.
      continue;
    }
    if (entries[i].key != cursor) {
      moved = true;
    }
    next[cursor] = entries[i].value.atLengthKeepingCellsToItsEnd(
      panelLengths[i],
    );
    cursor += panelLengths[i];
  }
  return moved || !_sameLengths(entries, panelLengths) ? next : null;
}

/// The [lengths] of a cut's panels, in order, once the cut ends after
/// [total] frames — the CUT's length changed, not a panel's.
///
/// 🗣️F-756 (유저 2026-12-30): 「컷길이 변경은 엄청 줄이면 마지막패널부터 길이
/// 줄이기 시작해서 줄일수있는만큼 최대한 줄이도록. 패널갯수가 3개면 각각
/// 1코마가 최소한이니까」 — the last panel gives first, down to the one frame
/// it keeps, then the one before it. A growth is all the last one's.
/// ↩️The cut's end was the last panel's own comma, and stopped where that
/// panel had one frame left (유저 2026-07-27).
List<int> panelsEndingAt(List<int> lengths, int total) {
  final next = [...lengths];
  var over = lengths.fold(0, (sum, length) => sum + length) - total;
  if (over < 0) {
    next[next.length - 1] -= over;
  }
  for (var i = next.length - 1; i >= 0 && over > 0; i -= 1) {
    final given = math.min(over, next[i] - 1);
    next[i] -= given;
    over -= given;
  }
  return next;
}

/// [timeline] — the conte's row or one riding it — once its cut, [before]
/// frames long, is [after]: its panels as [panelsEndingAt] leaves them.
SplayTreeMap<int, TimelineExposure>? conteTimelineEndingAt({
  required SplayTreeMap<int, TimelineExposure>? timeline,
  required int before,
  required int after,
}) {
  final panels = [
    for (final cell in storyboardCoverageCells(
      timeline: timeline,
      cutDuration: before,
      conteStart: storyboardConteStart(timeline),
    ))
      cell.length,
  ];
  return panels.isEmpty
      ? null
      : conteTimelineFromPanels(
          timeline: timeline,
          panelLengths: panelsEndingAt(panels, after),
        );
}

bool _sameLengths(
  List<MapEntry<int, TimelineExposure>> entries,
  List<int> lengths,
) {
  for (var i = 0; i < entries.length; i += 1) {
    if (entries[i].value.length != lengths[i]) {
      return false;
    }
  }
  return true;
}
