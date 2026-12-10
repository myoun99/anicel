import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../models/fx_basis.dart';
import '../../models/layer.dart';
import '../../models/timeline_frame_range.dart' show TimelineLaneSelection;
import 'lane_graph.dart' show LaneGraphVerbs, LaneGraphsView;
import 'lane_row_slice.dart';
import 'layer_rail_columns.dart' show LayerRailOptionalColumns;
import 'property_lane_model.dart';
import 'timeline_current_row.dart';
import 'timeline_drag_preview.dart';
import 'timeline_grid_metrics.dart';
import 'timeline_lane_rows.dart';

/// WHAT A TIMELINE LANE'S LABEL HEARS — the rail's, the sheet's header and
/// the effects panel's (I-199): the lanes a layer opens, the drag in
/// flight, the frame read, and the verbs of its keys, values and group
/// header. One answer, so the three build one row ([timelineLaneLabel]).
typedef TimelineLaneLabelHooks = ({
  List<PropertyLaneRow> Function(Layer layer) lanesOf,
  ValueListenable<TimelineDragPreview?>? dragPreview,
  ValueListenable<int?>? frameCursor,
  ValueChanged<int>? onSelectFrame,
  PropertyLaneEditCallbacks? laneEdit,
  void Function(Layer layer, PropertyLaneRow lane)? onToggleLaneGroup,
  void Function(Layer layer, PropertyLaneRow lane)? onToggleLaneGroupEnabled,
  void Function(Layer layer, PropertyLaneRow lane, FxBasis basis)?
  onSetLaneGroupBasis,
  LaneGroupPress? onRasterizeLaneGroup,
  LaneGroupPress? onResetLaneGroup,
  ValueListenable<TimelineLaneSelection?>? laneSpan,
  TimelineCurrentRowHooks? currentRowHooks,
  LaneGraphsView laneGraphs,
  LaneGraphVerbs? laneGraphVerbs,
});

/// Where a lane's label stands: its grid's [metrics], its extent, which
/// way it reads, the prefix its keys wear, the indent before it and the
/// optional columns its grid's layer rows carry — so a group header's fx
/// lands in their fx column (R5 #7). What each place says for itself.
typedef TimelineLaneLabelPlace = ({
  TimelineGridMetrics metrics,
  double? width,
  double? height,
  Axis axis,
  String keyPrefix,
  double leadingInset,
  LayerRailOptionalColumns optionalColumns,
});

/// THE label of [row]'s lane, as the drag in flight shows its layer
/// ([TimelineDragPreviewRowGate] — the value column follows a key move per
/// step, R10): the timeline rail's, the sheet's header and the effects
/// panel's (I-199), each at its [place].
Widget timelineLaneLabel(
  TimelineLaneLabelHooks hooks,
  TimelineDisplayRow row,
  TimelineLaneLabelPlace place,
) => TimelineDragPreviewRowGate(
  dragPreview: hooks.dragPreview,
  layer: row.layer,
  slice: (layer) => laneRowSlice(layer, row.lane!.laneId),
  rowBuilder: (context, layer) =>
      timelineLaneControls(hooks, row, layer, place),
);

/// [row]'s lane label as [layer] shows it: the committed layer's is what a
/// kept label is kept by, a preview's what [timelineLaneLabel]'s gate
/// builds mid-drag.
///
/// ↩️The rail and the sheet each built it from the same hooks
/// (`_laneControls`, twice); the effects panel made it three, which merges
/// them (CLAUDE.md 절대명령 1).
TimelineLaneControlsRow timelineLaneControls(
  TimelineLaneLabelHooks hooks,
  TimelineDisplayRow row,
  Layer layer,
  TimelineLaneLabelPlace place,
) => TimelineLaneControlsRow(
  axis: place.axis,
  keyPrefix: place.keyPrefix,
  layer: layer,
  lane: previewedLaneRow(
    row: row,
    previewLayer: layer,
    lanesForLayer: hooks.lanesOf,
  ),
  metrics: place.metrics,
  width: place.width,
  height: place.height,
  leadingInset: place.leadingInset,
  frameCursor: hooks.frameCursor,
  onSelectFrame: hooks.onSelectFrame,
  laneEdit: hooks.laneEdit,
  onToggleLaneGroup: hooks.onToggleLaneGroup,
  onToggleLaneGroupEnabled: hooks.onToggleLaneGroupEnabled,
  onSetLaneGroupBasis: hooks.onSetLaneGroupBasis,
  onRasterizeLaneGroup: hooks.onRasterizeLaneGroup,
  onResetLaneGroup: hooks.onResetLaneGroup,
  laneSpan: hooks.laneSpan,
  currentRowHooks: hooks.currentRowHooks,
  optionalColumns: place.optionalColumns,
  laneGraphs: hooks.laneGraphs,
  laneGraphVerbs: hooks.laneGraphVerbs,
  seat: row.graph,
  folded: row.folded,
);
