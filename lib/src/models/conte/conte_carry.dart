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
/// There a block passes its neighbour once the hand is over it
/// (`planBlockRunMove`); here every cell is as tall as the next, so ⚖️mine:
/// a CELL of the paper is its panel, whatever its length.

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

/// How many of the stops beside [run] a hand on the cell [hand] — counted
/// from the first of the [stops] — has reached into, and which way.
({int passed, int step}) _reached(
  List<ConteStop> stops,
  ConteRun run,
  double hand,
) {
  var top = 0;
  for (final stop in stops.take(run.first)) {
    top += stop.cells;
  }
  var passed = 0;
  while (passed < run.first && hand < top) {
    passed += 1;
    top -= stops[run.first - passed].cells;
  }
  if (passed > 0) {
    return (passed: passed, step: -1);
  }
  for (final stop in stops.getRange(run.first, run.last + 1)) {
    top += stop.cells;
  }
  while (run.last + passed + 1 < stops.length && hand >= top) {
    passed += 1;
    top += stops[run.last + passed].cells;
  }
  return (passed: passed, step: 1);
}

/// The frames of the track [run] of [cuts] goes when the hand is on the cell
/// [hand] of theirs: as far as it takes to pass the cuts it reached into
/// (`planCutMove`), and none short of one — ⛔on the paper a cut trades
/// places, and is never slid into a gap before or after it.
int conteCutsGone(List<ConteStop> cuts, ConteRun run, double hand) {
  final (:passed, :step) = _reached(cuts, run, hand);
  return switch (passed) {
    0 => 0,
    _ when step < 0 =>
      cuts[run.first - passed].start - cuts[run.first].start,
    _ => cuts[run.last + passed].end - cuts[run.last].end,
  };
}

/// The frames of the track [run] of [panels] goes when the hand, down on the
/// cell [from] of theirs, is on [hand]: the lengths of the panels it reached
/// into, counted as the line does, the gaps between cuts not
/// (`planConteLineMove`).
///
/// Over the far half of the last of them — or, over none, a quarter of a
/// cell along — the hand is pushed past the seat it reached, which is what
/// says which of two cuts a panel between them is in: the last of the one,
/// or the first of the other. ⚖️Mine: past a panel of one frame there is no
/// such push, for one frame passes it.
int contePanelsGone(
  List<ConteStop> panels,
  ConteRun run, {
  required double from,
  required double hand,
}) {
  final (:passed, step: way) = _reached(panels, run, hand);
  final step = passed == 0 && hand < from ? -1 : way;
  final edge = step < 0 ? run.first : run.last;
  int length(ConteStop stop) => stop.end - stop.start;
  var frames = 0;
  for (var past = 1; past <= passed; past += 1) {
    frames += length(panels[edge + past * step]);
  }
  final next = edge + (passed + 1) * step;
  final into = hand - hand.floorToDouble();
  final further = passed == 0
      ? (hand - from).abs() >= conteCarryBegins
      : step < 0
      ? into < 0.5
      : into >= 0.5;
  if (further &&
      next >= 0 &&
      next < panels.length &&
      length(panels[next]) > 1) {
    frames += 1;
  }
  final before = panels
      .take(run.first)
      .fold(0, (sum, panel) => sum + length(panel));
  return _onTrack(panels, before + frames * step) - panels[run.first].start;
}

/// How much of a cell the hand goes before what it holds comes with it.
const double conteCarryBegins = 0.25;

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
