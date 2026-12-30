import 'dart:math' as math;

import '../conte_group.dart' show contePanelsOf;
import '../cut_id.dart';
import '../storyboard_timeline_layout.dart' show cutSpansOf;
import '../track.dart';
import 'conte_sheet_layout.dart';

/// HOW FAR A HAND ON THE CONTE'S PAPER CARRIES, in the frames the timeline's
/// own drags count.
///
/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「그거
/// 잡아서 타임라인에서 선택범위로 선택해서 서로 프레임 바꾸듯이 가능하게.
/// 타임라인이랑 규칙 동일하게」 — the paper moves nothing itself: it says how
/// far the hand went, and the drags the timeline's rows are moved by answer.
/// There a block passes its neighbour once the hand has gone that
/// neighbour's length; here every cell is as tall as the next, so ⚖️mine: a
/// CELL of the paper is its panel, whatever its length.

/// One thing a handle carries — a panel, or a cut — as its track lays it:
/// where it plays, and how many of the paper's cells it takes.
typedef ConteStop = ({CutId cut, int start, int end, int cells});

/// The panels of [track], in order.
List<ConteStop> contePanelStops(Track track) => [
  for (final (:cut, :startFrame, endFrame: _) in cutSpansOf(track))
    for (final panel in contePanelsOf(cut))
      (
        cut: cut.id,
        start: startFrame + panel.startIndex,
        end: startFrame + panel.endIndexExclusive,
        cells: 1,
      ),
];

/// The cuts of [track], in order.
List<ConteStop> conteCutStops(Track track) => [
  for (final (:cut, :startFrame, :endFrame) in cutSpansOf(track))
    (
      cut: cut.id,
      start: startFrame,
      end: endFrame,
      cells: contePanelsOf(cut).length,
    ),
];

/// The stops a drag carries: the first and the last of them.
typedef ConteRun = ({int first, int last});

/// How many of the stops beside [run] a hand [cells] of the paper's cells
/// from where it went down has passed — back up the paper below zero — and
/// whether it went on past the last of them.
({int passed, bool further}) _passed(
  List<ConteStop> stops,
  ConteRun run,
  double cells,
) {
  final step = cells < 0 ? -1 : 1;
  final edge = cells < 0 ? run.first : run.last;
  var left = cells.abs();
  var passed = 0;
  while (true) {
    final next = edge + (passed + 1) * step;
    if (next < 0 || next >= stops.length) {
      return (passed: passed, further: false);
    }
    if (left < stops[next].cells) {
      return (passed: passed, further: left > 0);
    }
    left -= stops[next].cells;
    passed += 1;
  }
}

/// The frames of the track [run] of [cuts] goes when the hand is [cells]
/// from where it went down: as far as it takes to pass the cuts it passed
/// (`planCutMove`), and none short of one — ⛔on the paper a cut trades
/// places, and is never slid into a gap before or after it.
int conteCutsGone(List<ConteStop> cuts, ConteRun run, double cells) {
  final (:passed, further: _) = _passed(cuts, run, cells);
  return switch (passed) {
    0 => 0,
    _ when cells < 0 =>
      cuts[run.first - passed].start - cuts[run.first].start,
    _ => cuts[run.last + passed].end - cuts[run.last].end,
  };
}

/// The frames of the track [run] of [panels] goes when the hand is [cells]
/// from where it went down: the lengths of the panels it passed, counted as
/// the line does, the gaps between cuts not (`planConteLineMove`).
///
/// Gone half a cell on and more, the hand is pushed past the seat it
/// reached, which is what says which of two cuts a panel between them is in
/// — the last of the one, or the first of the other. ⚖️Mine: past a panel
/// of one frame there is no such push, for one frame passes it.
int contePanelsGone(List<ConteStop> panels, ConteRun run, double cells) {
  final (:passed, :further) = _passed(panels, run, cells);
  final step = cells < 0 ? -1 : 1;
  final edge = cells < 0 ? run.first : run.last;
  int length(ConteStop stop) => stop.end - stop.start;
  var frames = 0;
  for (var past = 1; past <= passed; past += 1) {
    frames += length(panels[edge + past * step]);
  }
  if (further && length(panels[edge + (passed + 1) * step]) > 1) {
    frames += 1;
  }
  final before = panels
      .take(run.first)
      .fold(0, (sum, panel) => sum + length(panel));
  return _onTrack(panels, before + frames * step) - panels[run.first].start;
}

/// The track's frame at [at] of the line the [panels] lie in end to end.
int _onTrack(List<ConteStop> panels, int at) {
  var line = 0;
  for (final panel in panels) {
    final length = panel.end - panel.start;
    if (at < line + length) {
      return panel.start + math.max(0, at - line);
    }
    line += length;
  }
  return panels.last.end;
}

/// How many cells of the sheet lie before [y] — in the points of page
/// [page] — with the part of the one it is in.
double conteCellsBefore(List<ContePageLayout> pages, int page, double y) {
  final here = pages[page];
  final row = (y - here.metrics.bodyTop) / here.metrics.rowHeight;
  var before = 0;
  for (final above in pages.take(page)) {
    before += above.cells.length;
  }
  for (final cell in here.cells) {
    if (row < cell.rowOnPage + cell.rowSpan) {
      return before +
          math.max(0, row - cell.rowOnPage) / cell.rowSpan;
    }
    before += 1;
  }
  return before.toDouble();
}
