part of '../xsheet_timeline_grid.dart';

/// THE COLUMNS — the sheet's columns, one per displayed row: which column
/// is at an x, the swipe columns the rail sweeps, the gate a column
/// passes, and building them — as their own object.
///
/// 🚨A collaborator carved out of `_XSheetTimelineGridState` (the audit's
/// SRP cut, 2026-09-02). It reaches the State through `_state`.
class _XSheetGridColumns {
  _XSheetGridColumns(this._state);

  final _XSheetTimelineGridState _state;

  /// The layer columns a STRETCH of strip-local x covers — the x-sheet's
  /// answer to the rail's "which rows did the sweep pass over" (F-66; why
  /// a stretch rather than a point is in [RailColumnSwipe.rowsIn]).
  ///
  /// 🚨THE RAIL'S OWN WALK ([railRowsAlong]) — this sheet IS the rail
  /// turned on its side, [edges] its columns where the rail's are its rows.
  /// ⛔So the walk is not written here a second time; what is this grid's
  /// own is only what a column at an index is. Every column is built, so
  /// the whole strip is the window.
  ///
  /// A LANE column is still IN the list — it carries none of these toggles,
  /// so the column itself reads null and the sweep steps over it, exactly
  /// as it does for the rail's lane rows.
  ///
  /// The columns a pin freezes stand where its band holds them (F-689,
  /// [railRowsShownAlong]).
  List<RailSwipeRow<TimelineDisplayRow>> columnsIn(
    double fromX,
    double toX,
    List<TimelineDisplayRow> entries,
    TimelineRowEdges edges,
  ) {
    final carriedEnd = entries.length - _state._freeze.count;
    List<RailSwipeRow<TimelineDisplayRow>> along(
      double from,
      double to,
      int first,
      int end,
    ) => railRowsAlong<TimelineDisplayRow>(
      from: from,
      to: to,
      edges: edges,
      built: TimelineVisibleRange(startIndex: first, endIndexExclusive: end),
      rowAt: (index) => (row: entries[index], id: entries[index].address),
    );
    final positions = _state._layerScrollController.positions;
    return railRowsShownAlong(
      from: fromX,
      to: toX,
      freeze: _state._rowFreeze,
      view: positions.length == 1 ? positions.single : null,
      frozen: (from, to) => along(from, to, carriedEnd, entries.length),
      carried: (from, to) => along(from, to, 0, carriedEnd),
    );
  }

  /// The sweepable columns — ONE list for both grids ([timelineSwipeColumns]).
  List<RailToggleColumn<TimelineDisplayRow>> swipeColumns() =>
      timelineSwipeColumns(
        hooks: timelineRailSwipeHooks(
          _state.widget.hooks,
          _state.widget.layers,
        ),
      );

  /// One column: a layer of its own size, and in it the row's gate — an
  /// edge-drag step shows the preview layer in the drag target's column
  /// only. A layer's CELLS column is kept while its shape is what it was
  /// ([keptTimelineCellsRow] — the timeline's rows' memo, F-244); a lane's
  /// is built every pass, and every zoom step ([_laneColumn]).
  Widget _gatedColumn(TimelineDisplayRow entry, TimelineCellsRowGrid grid) {
    // 🚨F-244: a layer of the column's own size, as the horizontal rows have
    // — a drag step rebuilds the dragged column in ITS scope, not the grid's.
    // Its length is the frames' ([_XSheetTimelineGridState._frameGeometry]),
    // read as the box lays out: a zoom step moves it and builds no box, nor
    // the columns (F-658 ③). Built in its BERTH and named for its layer, as
    // the timeline's rows are (I-57) — and, as theirs is (11-19), handed
    // back while what it is built from holds: a pass that changes another
    // column builds none of this one. ↩️The box was as long as the content
    // at the build, so a step had to build the columns to move it.
    final berths = _state._berths;
    final facts = (
      name: 'xsheet-column-${entry.layer.id}-${entry.lane?.laneId ?? 'cells'}',
      width: timelineDisplayRowExtent(entry, _state._metrics),
      column: ByIdentity(
        entry.isLane
            ? _laneColumn(entry)
            : keptTimelineCellsRow(_kept, berths, entry, grid),
      ),
    );
    return _boxed.keep(
      berths,
      entry,
      facts,
      () => Named(
        facts.name,
        key: berths.keyOf(entry),
        child: TimelineFrameAxisBox(
          geometry: _state._frameGeometry,
          crossAxisExtent: facts.width,
          axis: Axis.vertical,
          child: facts.column.value,
        ),
      ),
    );
  }

  /// A lane column at the frames as they are laid — built on the zoom
  /// ([LaidZoom.onTheZoom]), as the timeline's lane rows and the conte's
  /// lanes are: its marks' sizes and its press's cell read the zoom as it
  /// builds (`TimelineLaneFrameRow._markerSizeAt`).
  Widget _laneColumn(TimelineDisplayRow entry) => _state._laidZoom.onTheZoom(
    () => timelineGatedRow(
      entry,
      _state.widget.hooks.dragPreview,
      (context, layer) =>
          timelineLaneRowFrom(entry, layer, _cellsRowGrid(), _laneSpan),
    ),
  );

  final KeptTimelineCellsRows _kept = KeptTimelineCellsRows();

  /// Each column in its box ([_gatedColumn]), berth by berth.
  final KeptByBerth<_BoxedColumn> _boxed = KeptByBerth();

  /// The frames the sheet lays its lane columns over — all of them, as the
  /// timeline's rows body lays its lanes (a lane windows itself off the
  /// bucket) — and their selection domain ([timelineLaneRowFrom]).
  TimelineLaneRowSpan get _laneSpan => (
    startIndex: 0,
    endIndexExclusive: _state._frameScroll.renderedFrameCount,
    laneRange: _state._laneRange,
  );

  /// The sheet's columns as their cells see them — the timeline's rows'
  /// record, turned on its side.
  ///
  /// PRO-TIMELINE scrolling (UI-R15→R16, transposed): the cells column
  /// gets FULL bounds — its painter windows itself off the quantized
  /// bucket (repaint per span crossing), so the bucket pass diffs
  /// identical params and records nothing; the sparse widget-cell kinds
  /// re-window internally under the same bucket.
  TimelineCellsRowGrid _cellsRowGrid() => (
    hooks: _state.widget.hooks,
    metrics: _state._metrics,
    geometry: _state._windowedFrameGeometry,
    windowBucket: _state._frameWindowBucket,
    frameAxisController: _state._frameScrollController,
    nextPage: _state._nextPage,
    rangeGesture: _state._rangeGesture,
    axis: Axis.vertical,
    keyPrefix: 'xsheet',
  );

  /// One column per display row. A RepaintBoundary per column (mirrors the
  /// horizontal rows): the cursor layer repaints alone on ticks. The gate
  /// inside makes an edge-drag step rebuild exactly the dragged layer's
  /// column, and a commit — or a bucket crossing, or a zoom step — rebuilds
  /// none it did not change.
  ///
  /// An open graph's lanes are ONE graph, the timeline's way
  /// ([timelineFrameSide]).
  ///
  /// Only those [from] up to [to] — the rest stand elsewhere (F-689, the
  /// columns a pin freezes) — the room before [from] kept.
  Widget buildColumns(
    List<TimelineDisplayRow> entries,
    TimelineRowEdges edges, {
    int from = 0,
    int? to,
  }) {
    final grid = _cellsRowGrid();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (from > 0) SizedBox(width: edges.startOf(from)),
        ...timelineFrameSide(
          (
            rows: entries.sublist(from, to ?? entries.length),
            first: from,
            edges: edges,
            kept: timelineRowBuiltNow,
          ),
          grid,
          cells: (entry) => _gatedColumn(entry, grid),
          laneRange: _state._laneRange,
        ),
      ],
    );
  }
}

/// What a column in its box is built from: the name it is found by, its
/// box's breadth, and the column in it — its memo's, the same widget while
/// the memo hands it back.
typedef _BoxedColumn = ({
  String name,
  double width,
  ByIdentity<Widget> column,
});
