import 'package:flutter/widgets.dart';

import '../listenable_rebind.dart';
import 'property_lane_model.dart' show TimelineDisplayRow, indexOfDisplayRow;
import 'timeline_edge_auto_pan.dart'
    show pageToPlayhead, revealSelectionOnBothAxes, revealedRowOf;
import 'timeline_grid_hooks.dart';
import 'timeline_grid_metrics.dart';
import 'timeline_row_edges.dart';
import 'timeline_row_freeze.dart' show RowFreeze;

/// A timeline grid as its reveal reads it ([TimelineGridReveal]) — the
/// timeline's and the x-sheet's alike: its scroll along the frames and its
/// scroll across the rows, whichever way each runs on screen.
abstract interface class TimelineRevealHost {
  bool get mounted;

  TimelineGridHooks get hooks;

  TimelineGridMetrics get metrics;

  ScrollController get frameScroll;

  ScrollController get rowScroll;

  /// The rows the latest pass drew, and where each stands across.
  List<TimelineDisplayRow> get drawnRows;
  TimelineRowEdges get rowEdges;

  /// The rows a section pin freezes in view, and where (F-689) — none
  /// where nothing is pinned.
  RowFreeze get rowFreeze;

  /// Whether row [index] of [drawnRows] is one [rowFreeze] holds.
  bool isFrozenRow(int index);
}

/// SCROLLING A GRID TO ITS CURSOR — bringing a selection back on screen,
/// and turning the page under a playing playhead — made by one hand for
/// both grids, asked of each one's own axes. ↩️The x-sheet's was an object
/// carved out of its state (the audit's SRP cut, 2026-09-02) and the
/// timeline's stood in its state, the same algorithm twice (card
/// near-miss-copies-in-the-timeline-and-conte, 2026-12-04: their
/// `didUpdateWidget` 90% alike, their playback page 83%).
///
/// ⚠️TWO LAWS LIVE HERE, AND THEY ARE NOT THE SAME ONE (F-110): a selection
/// walk moves the least it can and keeps a neighbour in sight; a playback
/// page stands the playhead at the start of the window and does nothing at
/// all until it leaves. Both are written once in `timeline_edge_auto_pan`.
final class TimelineGridReveal {
  TimelineGridReveal(this._grid);

  final TimelineRevealHost _grid;

  /// Hears [now]'s ticks, and [was]'s no more: null [was] as the grid
  /// comes, null [now] as it goes.
  void follow(TimelineGridHooks? was, TimelineGridHooks? now) {
    rebindListener(
      was?.revealSelectionTick,
      now?.revealSelectionTick,
      _revealAfterTheFrame,
    );
    rebindListener(was?.frameCursor, now?.frameCursor, _turnThePage);
  }

  /// The reveal runs AFTER the frame the selection moved in: the rows this
  /// pass built are what the row index counts in, and on a row step they
  /// have not been rebuilt yet when the tick arrives.
  ///
  /// ⚠️MUTANT SURVIVES (2026-12-04, as it did before the grids shared it):
  /// revealing at the tick instead leaves every suite green — the page
  /// turn's, the x-sheet's reveal, the undo walk's, the shown row's and the
  /// folded storyboard's among them. Kept: it is the law both grids carried
  /// (a6530b077), and no suite steps onto a row that the next pass is the
  /// first to draw, which is the case it answers.
  void _revealAfterTheFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_grid.mounted) {
        _reveal();
      }
    });
  }

  /// Brings the SELECTION back into view on both axes (R5, user
  /// 2026-08-09): the frame under the cursor along the frame axis, the row
  /// it stands on across the rows — the frames run across the timeline and
  /// down the x-sheet, so one tick lands on two different controllers
  /// without either side knowing the other's.
  ///
  /// Answered by each grid rather than sent to it, because "where is the
  /// selection" is a question about THAT surface's geometry — the
  /// storyboard asks it of a global axis, off the same tick.
  ///
  /// One row/cell of margin, so a walk keeps a neighbour in sight and reads
  /// as a walk rather than as a jump to the edge. ★And the SAME row walk on
  /// both ([indexOfDisplayRow], round 8's grid unification): the sheet once
  /// looked for the active layer's own column and nothing else, so a
  /// selection standing on a LANE column scrolled to the layer beside it.
  void _reveal() {
    final hooks = _grid.hooks;
    final metrics = _grid.metrics;
    final freeze = _grid.rowFreeze;
    final at = indexOfDisplayRow(
      _grid.drawnRows,
      current: hooks.currentRowHooks?.currentRow.value,
      activeLayerId: hooks.activeLayerId,
    );
    revealSelectionOnBothAxes(
      frames: (
        controller: _grid.frameScroll,
        extent: metrics.frameCellWidth,
        at: hooks.frameCursor.value,
      ),
      rows: (
        controller: _grid.rowScroll,
        // A frozen row is always in view: nothing scrolls to it.
        item: _grid.isFrozenRow(at)
            ? null
            : revealedRowOf(_grid.rowEdges, at, metrics.layerRowHeight),
        lead: freeze.lead,
        trail: freeze.trail,
      ),
    );
  }

  /// F-110: the frame axis turns a PAGE when playback carries the playhead
  /// out of the window — 유저 2026-09-12: 「넘어가면 룰러가 왼쪽에 오도록
  /// 스크롤바 한번만 이동」; down the x-sheet the same law reads as the
  /// playhead row coming to the top.
  ///
  /// ⛔The cursor is what is listened to, not the playback listenable: the
  /// cursor is the frame THIS axis counts in and it is already set when it
  /// notifies, where two listeners on the playback notifier would have to
  /// fire in the order they happened to be added.
  ///
  /// ⛔And only the FRAME axis. A cut plays down one row, so a playback tick
  /// says nothing about which row the grid should stand on — [pageToPlayhead]
  /// takes one axis for that reason and the reveal takes two.
  void _turnThePage() {
    final hooks = _grid.hooks;
    if (hooks.playbackFrame?.value == null) {
      return;
    }
    pageToPlayhead((
      controller: _grid.frameScroll,
      extent: _grid.metrics.frameCellWidth,
      at: hooks.frameCursor.value,
    ));
  }
}
