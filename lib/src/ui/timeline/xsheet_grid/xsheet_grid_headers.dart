part of '../xsheet_timeline_grid.dart';

/// THE COLUMN HEADERS — a layer's header across the top of the sheet, a
/// lane's, their natural extents, and the draggable header the rail
/// reorders with — as their own object.
///
/// 🚨A collaborator carved out of `_XSheetTimelineGridState` (the audit's
/// SRP cut, 2026-09-02). It reaches the State through `_state`.
class _XSheetGridHeaders {
  _XSheetGridHeaders(this._state);

  final _XSheetTimelineGridState _state;

  /// The header block's NATURAL extent for this sheet — what the stood-up
  /// rail costs laid out in full. The window never changes it.
  double get _naturalHeaderBlockExtent =>
      XSheetTimelineGrid.naturalHeaderBlockExtent(
        optionalColumns: _state.widget.hooks.optionalRailColumns,
        columns: _state.widget.metrics.railColumns,
      );

  /// Just the column headers — the band strip has its own row above.
  double get naturalHeaderExtent =>
      _naturalHeaderBlockExtent - XSheetTimelineGrid._sectionBandHeight;

  /// One column header, made draggable along the sheet's own axis. A layer
  /// header moves the layer; an fx group header re-orders that layer's
  /// chain; every other lane header takes the span and nothing else
  /// (members do not move — the user's rule).
  ///
  /// A5-4 / F-16 / F-31: the SAME function the rail calls — the sheet used
  /// to copy its shape and drift behind it. It copied the LANE half too,
  /// and drifted there in exactly the same way (round 8), so the routing
  /// itself is the shared law now: the sheet only says which axis it is.
  ///
  /// The sheet lists the stack RAW where the rail reverses it, and the
  /// chain the other way round from the rail — neither is stated here.
  /// Both are inferred by the policy from the lists themselves.
  Widget draggableHeader(TimelineDisplayRow entry, Widget child) =>
      layerRowDragWrapper(
        row: entry,
        dragRows: () => _state._dragRows,
        rowExtent: _state._metrics.layerRowExtent(big: entry.big),
        dragEdges: () => _state._dragEdges,
        axis: Axis.vertical,
        hooks: _state.widget.hooks.rowDragHooks,
        onRowSelectionSpan: _state.widget.hooks.onRowSelectionSpan,
        // ⚠️No A5 grip pin here: this grid's LayerRailWindow is a paint
        // clip and the sheet builds every row, so nothing can unmount a
        // held column mid-drag (see [HeldRowPin]).
        child: child,
      );

  /// One lane's HEADER cell — the transposed rail row. R10 adds the drag
  /// gate for the same reason the horizontal rail has it: the blue value
  /// column must follow a key move per step, not sit on the committed
  /// track until the pointer lifts.
  Widget _laneHeader(TimelineDisplayRow entry) {
    // The header subscribes to the cursor itself, on a layer of its own
    // ([TimelineLaneControlsRow]).
    return timelineLaneLabel(
      _state.widget.hooks.laneLabels,
      entry,
      _lanePlace(entry),
    );
  }

  /// Where the sheet lays [entry]'s lane header: turned, across its
  /// column, at the natural extent like every other header — the rail
  /// window above is what cuts it.
  TimelineLaneLabelPlace _lanePlace(TimelineDisplayRow entry) => (
    metrics: _state._metrics,
    width: timelineDisplayRowExtent(entry, _state._metrics),
    height: naturalHeaderExtent,
    axis: Axis.vertical,
    keyPrefix: 'xsheet',
    leadingInset: 0,
    // The SAME answer the layer's own column header reads, so a group
    // header's fx lands in the sheet's fx row (R5 #7).
    optionalColumns: _state.widget.hooks.optionalRailColumns,
  );

  /// [entry]'s column header, draggable — kept while nothing it is built
  /// from changed: the rail's memo, turned on its side
  /// ([KeptLayerControlsRows], F-244): a commit rebuilt every header of
  /// the sheet. A lane's as the rail's lane rows are
  /// ([TimelineLaneControlsRow.facts]).
  Widget header(TimelineDisplayRow entry) {
    final grid = _controlsRowGrid;
    final drag = layerRowDragInputs(
      row: entry,
      drawnRows: _state._dragRows,
      hooks: grid.hooks.rowDragHooks,
      onRowSelectionSpan: grid.hooks.onRowSelectionSpan,
    );
    if (entry.isLane) {
      return _kept.keepLane(
        _state._berths,
        entry,
        (
          committed: timelineLaneControls(
            grid.hooks.laneLabels,
            entry,
            entry.layer,
            _lanePlace(entry),
          ),
          dragPreview: grid.hooks.dragPreview,
          drag: drag,
        ),
        () => _laneHeader(entry),
      );
    }
    final fold = _state._groupFoldFor(entry);
    final facts = layerControlsRowFacts(
      entry,
      grid,
      fold: fold,
      hasLanes: _state.widget.hooks.lanesOf(entry.layer).isNotEmpty,
    );
    return _kept.keep(
      _state._berths,
      entry,
      (
        facts: facts,
        drag: drag,
      ),
      () => layerControlsRowFrom(facts, entry, grid, fold),
    );
  }

  late final KeptLayerControlsRows _kept = KeptLayerControlsRows(
    draggableHeader,
  );

  /// Every column's [header] where [edges] puts it — the room after a
  /// graph's last lane left empty, and a column of no extent no box, as
  /// the rail leaves them (I-89 ③) — each in its column's BERTH, and named
  /// for its row as the rail's rows are ([Named]): kept while its name and
  /// its header as the memo hands it back hold, as the rail's rows are
  /// (11-19).
  ///
  /// Only those [from] up to [to] — the rest stand elsewhere (F-689, the
  /// columns a pin freezes) — the room before [from] kept.
  List<Widget> headers(
    List<TimelineDisplayRow> entries,
    TimelineRowEdges edges, {
    int from = 0,
    int? to,
  }) => [
    if (from > 0) SizedBox(width: edges.startOf(from)),
    for (var index = from; index < (to ?? entries.length); index += 1) ...[
      if (edges.extentOf(index) > 0) _named(entries[index]),
      if (edges.roomOf(index) > 0) SizedBox(width: edges.roomOf(index)),
    ],
  ];

  /// [entry]'s [header] in its berth, named for its row.
  Widget _named(TimelineDisplayRow entry) {
    final berths = _state._berths;
    final facts = (
      name: 'xsheet-header-${entry.layer.id}-${entry.lane?.laneId ?? 'row'}',
      header: ByIdentity(header(entry)),
    );
    return _namedHeaders.keep(
      berths,
      entry,
      facts,
      () => Named(
        facts.name,
        key: berths.keyOf(entry),
        child: facts.header.value,
      ),
    );
  }

  /// Each [header] in its berth, named ([_named]).
  final KeptByBerth<_NamedHeader> _namedHeaders = KeptByBerth();

  /// The header strip as its controls rows see it: the rail's record,
  /// turned on its side — each header laid out at the strip's natural
  /// extent, which the rail window above then cuts.
  LayerControlsRowGrid get _controlsRowGrid => (
    hooks: _state.widget.hooks,
    layers: _state.widget.layers,
    metrics: _state._metrics,
    axis: Axis.vertical,
    keyPrefix: 'xsheet',
    mainExtent: naturalHeaderExtent,
  );
}

/// What a header in its berth is built from: the name it is found by, and
/// the header — its memo's, the same widget while the memo hands it back.
typedef _NamedHeader = ({String name, ByIdentity<Widget> header});
