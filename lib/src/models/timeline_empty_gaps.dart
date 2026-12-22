import 'dart:math' as math;

import 'layer.dart';
import 'timeline_coverage.dart';

/// The uncovered runs of [layer]'s timeline inside
/// `[startIndex, endIndexExclusive)` — the index space is whatever the
/// timeline's own keys speak (cut-local for cut layers, GLOBAL for track SE
/// rows), which is what lets #16's track rung and the cell path share one
/// walk — by its blocks, so a range is asked however far it runs.
/// ↩️It asked cell by cell, and a row asked to past every end
/// (`timelineRowBuiltTo`) never answered.
///
/// D20 (2026-08-18) rewrote the coverage half: GHOST coverage is authoring
/// room — 「고스트일 뿐이니 생성 허용」 — the same sentence
/// `TimelineController.canCreateDrawingAt` reads, so the single-cell verb
/// and the range verb cannot answer "is this cell free" differently. (The
/// old comment said the opposite: "ghost coverage counts as covered".) A
/// range over a repeat/hold tail therefore fills the projected cells with
/// authored ones, and the rederive pass re-clamps the projection around
/// them.
///
/// Lived in the session manager until 2026-09-03 (the audit's Round 6); it
/// touches nothing of the session's, so it lives with the coverage law it
/// reads.
List<({int startIndex, int length})> emptyGapsBetween(
  Layer layer,
  int startIndex,
  int endIndexExclusive,
) {
  final gaps = <({int startIndex, int length})>[];
  var free = math.max(0, startIndex);
  void freeUntil(int taken) {
    if (taken > free) {
      gaps.add((startIndex: free, length: taken - free));
    }
  }

  for (final block in drawingBlocks(layer.timeline)) {
    if (block.startIndex >= endIndexExclusive) {
      break;
    }
    if (block.entry.ghost) {
      continue;
    }
    freeUntil(block.startIndex);
    free = math.max(free, block.endIndexExclusive);
  }
  freeUntil(endIndexExclusive);
  return gaps;
}
