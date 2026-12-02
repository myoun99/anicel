part of '../layer_timeline_grid.dart';

/// THE ROW DRAGS — a rail row made draggable — as their own object.
///
/// 🚨A collaborator carved out of `_LayerTimelineGridState` (the audit's
/// SRP cut, 2026-09-02). It reaches the State through `_state`.
class _LayerGridRowDrags {
  _LayerGridRowDrags(this._state);

  final _LayerTimelineGridState _state;

  /// The slot is this row's place among the layer rows ON SCREEN, and the
  /// list handed to the policy is those rows' layers — see [layerRowsOf]
  /// for why it cannot be [TimelineDisplayRow.layerIndex] and
  /// `widget.layers` (F-31).
  ///
  /// A LANE row (an fx chain header, a parameter lane) goes down the same
  /// wrapper: which target it gets is a question about the ROW, answered
  /// inside [layerRowDragWrapper], not about which grid is asking. This
  /// grid and the sheet had each spelled that routing out — the same four
  /// gates, the same subject, the same tail (the audit's clone scan,
  /// round 8, the grids' second-largest pair).
  Widget draggable(TimelineDisplayRow row, Widget child) => layerRowDragWrapper(
    row: row,
    dragRows: () => _state._dragRows,
    // The grabbed row's own extent — a big row's three rows (I-187).
    rowExtent: _state._metrics.layerRowExtent(big: row.big),
    dragEdges: () => _state._dragEdges,
    axis: Axis.horizontal,
    hooks: _state.widget.hooks.rowDragHooks,
    onRowSelectionSpan: _state.widget.hooks.onRowSelectionSpan,
    pin: _state._heldRow,
    child: child,
  );

  /// What [draggable] builds [row]'s wrapper from — the rail keeps the
  /// wrapped row while this holds (F-244).
  LayerRowDragInputs inputsFor(TimelineDisplayRow row) => layerRowDragInputs(
    row: row,
    drawnRows: _state._dragRows,
    hooks: _state.widget.hooks.rowDragHooks,
    onRowSelectionSpan: _state.widget.hooks.onRowSelectionSpan,
  );
}
