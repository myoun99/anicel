import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'memo_token.dart';
import 'property_lane_model.dart';
import 'row_berths.dart';
import 'timeline_frame_range_gesture.dart';
import 'timeline_cells_row_facts.dart';
import 'timeline_grid_hooks.dart';
import 'timeline_frame_geometry.dart';
import 'timeline_frame_window.dart'
    show TimelineNextPage;
import 'timeline_grid_metrics.dart';
import 'timeline_lane_graph.dart';
import 'timeline_row_edges.dart';
import 'timeline_section_runs.dart' show timelineDisplayRowExtent;
import 'window_move_keep.dart';

import '../widgets/named.dart';

class TimelineFrameRowsScrollBody extends StatefulWidget {
  const TimelineFrameRowsScrollBody({
    super.key,
    required this.rows,
    required this.edges,
    required this.berths,
    required this.pass,
    this.firstRowIndex = 0,
    required this.hooks,
    required this.frames,
    required this.geometry,
    this.zoom,
    this.leadingLayerSpacerHeight = 0,
    this.trailingLayerSpacerHeight = 0,
    this.pinnedLeadingRow,
    this.pinnedLeadingOffset = 0,
    this.pinnedTrailingRow,
    this.pinnedTrailingOffset = 0,
    required this.metrics,
    this.rangeGesture,
    this.laneRange,
    this.windowBucket,
    this.frameAxisController,
    this.nextPage,
  });

  /// The frames the rows are laid along, the content's whole — what a
  /// row's box is as long as, and a lane row's frames. The host's, which
  /// it publishes where it lays its frames: a zoom step builds no part of
  /// this body (F-658 ③), and the boxes follow it as they lay out.
  final TimelineFrameGeometryHandle frames;

  /// [frames] seen through the frame axis' window — what every row follows
  /// (R28 #4). The host's, so the grid sheet under the rows is laid by the
  /// same window ([TimelineGridSheet.geometry]).
  final TimelineFrameGeometryHandle geometry;

  /// The zoom the host's frames are laid at, as it steps
  /// (`LaidZoom.shown`) — what builds a lane row again, the rows' one part
  /// that reads the zoom as it builds (its marks' sizes and its press's
  /// cell): the conte's lanes' way. None, and a lane row is built with the
  /// body alone.
  final ValueListenable<double>? zoom;

  /// What the session answers to the rows — the grid's ONE bundle, which
  /// the x-sheet's columns read too ([timelineCellsRowFacts]). The body
  /// used to take some thirty of its fields one by one, a third list of
  /// the answers both grids must agree on.
  final TimelineGridHooks hooks;

  /// PRO-TIMELINE scrolling (UI-R15→R16): with these set the drawing rows
  /// build once for the full bounds (their painters window themselves off
  /// the quantized bucket — repaint per span crossing, pure translation
  /// between) and the sparse rows re-window under the same bucket — a
  /// scroll rebuilds nothing here.
  final ValueListenable<int>? windowBucket;

  /// The frame axis' scrollable, which the rows' header graphs keep their
  /// guest tags in the view by ([TimelineCellsRowGrid.frameAxisController]).
  final ScrollController? frameAxisController;

  /// Where a playing run's next turn stands the frame axis
  /// ([TimelineCellsRowGrid.nextPage]).
  final TimelineNextPage? Function()? nextPage;

  /// Display rows: layer rows interleaved with expanded property lanes.
  /// May be a layer-axis WINDOW of the full row list — the spacer heights
  /// preserve the scroll geometry of the rows sliced away.
  final List<TimelineDisplayRow> rows;

  /// Where the FULL row list sits along the layer axis — [rows] begins at
  /// its row [firstRowIndex].
  final TimelineRowEdges edges;

  /// Which elements each row is built in — the rail's berths, so a row's
  /// two halves are kept, and handed over, together ([RowBerths]).
  final RowBerthMap berths;

  /// The grid's build the rows are laid in ([WindowMoveKeep]).
  final Object pass;

  final int firstRowIndex;

  /// Layer-axis spacers standing in for the rows above/below the built
  /// window (the vertical counterpart of the frame-axis spacers).
  final double leadingLayerSpacerHeight;
  final double trailingLayerSpacerHeight;

  /// A5/D42: a row a drag is HOLDING, carved out of the spacer it falls in
  /// so its State (the range gesture mid-move) survives the window sliding
  /// past it — the rail's pin, applied to the cells. [pinnedLeadingOffset]
  /// is the height above the pinned row inside the leading region; the
  /// spacer totals are unchanged, so scroll geometry never notices.
  final TimelineDisplayRow? pinnedLeadingRow;
  final double pinnedLeadingOffset;
  final TimelineDisplayRow? pinnedTrailingRow;
  final double pinnedTrailingOffset;

  final TimelineGridMetrics metrics;

  /// The range select/move gesture bundle (UI-R8 — the block-body move
  /// handle's successor); null keeps rows display-only.
  final TimelineRangeGestureCallbacks? rangeGesture;

  /// The LANE selection domain's gesture bundle (UI-R23 #3 part 2); null
  /// keeps the lane bands display-only.
  final TimelineLaneRangeCallbacks? laneRange;

  @override
  State<TimelineFrameRowsScrollBody> createState() =>
      _TimelineFrameRowsScrollBodyState();
}

class _TimelineFrameRowsScrollBodyState
    extends State<TimelineFrameRowsScrollBody> {
  /// The cells rows' memo, berth by berth: a row of the same SHAPE comes
  /// back as the cached widget INSTANCE, so Flutter skips its subtree and
  /// only the pieces that draw what changed are built again — a commit's
  /// untouched layers come back as the same Layer instances and draw
  /// nothing new, and a cut switch repaints ([TimelineCellsRowFacts],
  /// [BerthWorld]). Lane rows, which are few, are not memoized
  /// ([keptTimelineCellsRow], the x-sheet's columns' too).
  final KeptTimelineCellsRows _rowMemo = KeptTimelineCellsRows();

  /// What the rows keep while only the window moves — the frame side's
  /// rows and an open graph's lanes alike.
  final WindowMoveKeep _keep = WindowMoveKeep();

  // ⛔No frames of its own: the host lays them and publishes them
  // ([TimelineFrameRowsScrollBody.frames] and its window), where a zoom
  // step and a scroll reach them without building this body. ↩️The body
  // made its window from its fields and republished it from its build and
  // at every bucket crossing, so a zoom step had to build it — and with
  // it every row's box (F-658 ③).

  /// Every row is named for its own id; a lane row adds which lane it is.
  /// R10 dropped the folder prefix with the folder's private band — a
  /// folder row is a cells row now, so it is named like one.
  String _rowNameSuffix(TimelineDisplayRow row) =>
      row.lane?.laneId ?? 'cells';

  /// The frames this body lays its lane rows over, and their selection
  /// domain ([timelineLaneRowFrom]) — as the host laid them last.
  TimelineLaneRowSpan get _laneRowSpan => (
    startIndex: widget.frames.value.frameStartIndex,
    endIndexExclusive: widget.frames.value.frameEndIndexExclusive,
    laneRange: widget.laneRange,
  );

  /// [row] as this pass built it, or a pass before while what it is built
  /// from holds ([WindowMoveKeep]).
  Widget _buildRow(TimelineDisplayRow row) {
    final key = widget.berths.keyOf(row);
    return _keep.row(
      key,
      () => (
        name: 'timeline-row-${row.layer.id}-${_rowNameSuffix(row)}',
        height: timelineDisplayRowExtent(row, widget.metrics),
        row: ByIdentity(_layeredRow(row)),
      ),
      (facts) => _rowOf(key, facts),
    );
  }

  /// The row built in its berth [key] and named for its layer — a key
  /// spelled from the layer remade every row's cells on a cut switch
  /// (I-57).
  ///
  /// 🚨F-244: in a box of the row's own size — what makes the tick layer's
  /// constraints tight. Its length is the frames' ([TimelineFrameRowsScroll
  /// Body.frames]), read as the box lays out: a zoom step moves it and
  /// builds no box (F-658 ③), and a box the keep hands back is never a
  /// length behind. ↩️The box was as long as the content at the build — a
  /// fact of the row, so a step had to build the body to move it, and a
  /// box held over a step would have cut the row short of its cells.
  Widget _rowOf(RowBerthKey key, _RowFacts facts) => Named(
    facts.name,
    key: key,
    child: TimelineFrameAxisBox(
      geometry: widget.frames,
      crossAxisExtent: facts.height,
      axis: Axis.horizontal,
      child: facts.row.value,
    ),
  );

  /// The rows as their cells see them, at [metrics] — the x-sheet's columns
  /// read the same record turned on its side.
  TimelineCellsRowGrid _gridAt(TimelineGridMetrics metrics) => (
    hooks: widget.hooks,
    metrics: metrics,
    geometry: widget.geometry,
    windowBucket: widget.windowBucket,
    frameAxisController: widget.frameAxisController,
    nextPage: widget.nextPage,
    rangeGesture: widget.rangeGesture,
    axis: Axis.horizontal,
    keyPrefix: 'timeline',
  );

  /// The rows as their cells see them: a cells row reads the zoom as it
  /// lays out and paints (R28 #4), so the metrics it is handed are the
  /// host's at whatever zoom the body was built.
  TimelineCellsRowGrid get _cellsRowGrid => _gridAt(widget.metrics);

  /// [build] built again by every zoom step ([TimelineFrameRowsScrollBody.
  /// zoom]) — a lane row, which reads the zoom as it builds.
  Widget _onTheZoom(Widget Function() build) => switch (widget.zoom) {
    final zoom? => ValueListenableBuilder<double>(
      valueListenable: zoom,
      builder: (_, _, _) => build(),
    ),
    null => build(),
  };

  /// A lane row at the frames as they are laid — built on the zoom
  /// ([_onTheZoom]), as the conte's lanes are; its marks' sizes and its
  /// press's cell read the zoom as it builds
  /// (`TimelineLaneFrameRow._markerSizeAt`).
  Widget _laneRow(TimelineDisplayRow row) => _onTheZoom(
    () => timelineGatedRow(
      row,
      widget.hooks.dragPreview,
      (context, layer) => timelineLaneRowFrom(
        row,
        layer,
        _gridAt(widget.metrics.atCell(widget.frames.value.frameCellExtent)),
        _laneRowSpan,
      ),
    ),
  );

  Widget _layeredRow(TimelineDisplayRow row) => row.isLane
      ? _laneRow(row)
      : keptTimelineCellsRow(_rowMemo, widget.berths, row, _cellsRowGrid);

  /// The window's rows as this body lays them ([timelineFrameSide]). The
  /// window holds a graph's lanes whole ([TimelineRowEdges.window]).
  List<Widget> _windowRows() => timelineFrameSide(
    (
      rows: widget.rows,
      first: widget.firstRowIndex,
      edges: widget.edges,
      kept: _keep.ofThePass,
    ),
    _cellsRowGrid,
    cells: _buildRow,
    laneRange: widget.laneRange,
  );

  @override
  Widget build(BuildContext context) {
    // ↩️The view's breadth made a pass of its own, for the rows read it as
    // they were built: every pixel the rail splitter or the dock moved built
    // every row of cells again (row-extent-drag-rebuilds-every-visible-row).
    // It rides the geometry the host publishes, which the rows follow.
    _keep.lay(widget.pass);
    final pinnedLeading = widget.pinnedLeadingRow;
    final pinnedTrailing = widget.pinnedTrailingRow;
    final leadingPinExtent = pinnedLeading == null
        ? 0.0
        : timelineDisplayRowExtent(pinnedLeading, widget.metrics);
    final trailingPinExtent = pinnedTrailing == null
        ? 0.0
        : timelineDisplayRowExtent(pinnedTrailing, widget.metrics);
    final children = <Widget>[
      // A5/D42: a pinned (held) row is carved out of its spacer — the
      // total extent is unchanged, so the scroll geometry never notices.
      if (pinnedLeading != null) ...[
        if (widget.pinnedLeadingOffset > 0)
          SizedBox(height: widget.pinnedLeadingOffset),
        _buildRow(pinnedLeading),
        if (widget.leadingLayerSpacerHeight -
                widget.pinnedLeadingOffset -
                leadingPinExtent >
            0)
          SizedBox(
            height:
                widget.leadingLayerSpacerHeight -
                widget.pinnedLeadingOffset -
                leadingPinExtent,
          ),
      ] else if (widget.leadingLayerSpacerHeight > 0)
        SizedBox(
          key: const ValueKey<String>('timeline-leading-layer-spacer'),
          height: widget.leadingLayerSpacerHeight,
        ),
      ..._windowRows(),
      if (pinnedTrailing != null) ...[
        if (widget.pinnedTrailingOffset > 0)
          SizedBox(height: widget.pinnedTrailingOffset),
        _buildRow(pinnedTrailing),
        if (widget.trailingLayerSpacerHeight -
                widget.pinnedTrailingOffset -
                trailingPinExtent >
            0)
          SizedBox(
            height:
                widget.trailingLayerSpacerHeight -
                widget.pinnedTrailingOffset -
                trailingPinExtent,
          ),
      ] else if (widget.trailingLayerSpacerHeight > 0)
        SizedBox(
          key: const ValueKey<String>('timeline-trailing-layer-spacer'),
          height: widget.trailingLayerSpacerHeight,
        ),
      if (widget.rows.isEmpty)
        TimelineFrameAxisBox(
          geometry: widget.frames,
          crossAxisExtent: widget.metrics.layerRowHeight,
          axis: Axis.horizontal,
          child: null,
        ),
    ];

    return KeyedSubtree(
      key: const ValueKey<String>('timeline-frame-rows-scroll-body'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

/// What a row of cells is built from: the name it is found by, its box's
/// breadth, and the row in it — its memo's, the same widget while the memo
/// hands it back.
typedef _RowFacts = ({
  String name,
  double height,
  ByIdentity<Widget> row,
});
