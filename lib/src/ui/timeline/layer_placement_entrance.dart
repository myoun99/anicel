import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../services/import/import_layer_spot.dart' show DroppedFiles;
import '../media/media_asset_drop_target.dart';
import 'axis_turn.dart' show partAlong;
import 'layer_drop_policy.dart' show layerRowsOf, nearestLayerGap;
import 'property_lane_model.dart' show TimelineDisplayRow;
import 'timeline_row_edges.dart';
import 'timeline_row_freeze.dart' show frozenRowsShownAt;

/// The layer area as a place entrance: a file from the pool let go between
/// two rows becomes a new layer at that gap (유저 2026-09-11, 미디어 배치
/// 라운드: 「레이어 영역(가로선) → 새 레이어」).
///
/// While it hovers, the rows' OWN caret shows the gap: the host hands the
/// gap to the row drag's channel, so the code that draws a moved row's line
/// draws this one too — there is no second line widget to drift from it.
///
/// It reports and stops there, like every entrance: which gap, among which
/// layers, carrying which file. Whether a row may go there is the
/// session's answer, and so is what the drop opens.
class LayerPlacementEntrance extends StatelessWidget {
  const LayerPlacementEntrance({
    super.key,
    required this.rowAxis,
    required this.rows,
    required this.onDrop,
    this.onHover,
    this.onLeave,
    this.accepts,
    this.lead = 0,
  });

  /// The axis the rows run along: down the rail, across the sheet.
  final Axis rowAxis;

  /// Where along [rowAxis] this box begins in the strip of rows: 0 for a
  /// box that is the strip, the rows' extent for the room past the last of
  /// them — where the body is longer than its rows (F-372).
  final double lead;

  /// The rows as drawn and where they sit along [rowAxis], read when the
  /// drag moves rather than when this built: the gap is counted in what is
  /// on screen (F-31).
  final ({List<TimelineDisplayRow> rows, TimelineRowEdges edges}) Function()
  rows;

  final void Function(List<Layer> displayLayers, int slot, DroppedFiles dropped)
  onDrop;
  final void Function(List<Layer> displayLayers, int slot, DroppedFiles dropped)?
  onHover;
  final VoidCallback? onLeave;

  /// Whether that file can land at that gap — the chip's answer; null is
  /// yes.
  final bool Function(List<Layer> displayLayers, int slot, DroppedFiles dropped)?
  accepts;

  @override
  Widget build(BuildContext context) => MediaAssetDropTarget(
    framed: false,
    accepts: accepts == null
        ? null
        : (data, globalPosition) {
            final gap = _gapAt(context, globalPosition);
            return accepts!(gap.layers, gap.slot, data.dropped);
          },
    onHover: (data, globalPosition) {
      final gap = _gapAt(context, globalPosition);
      onHover?.call(gap.layers, gap.slot, data.dropped);
    },
    onLeave: onLeave,
    onDrop: (data, globalPosition) {
      final gap = _gapAt(context, globalPosition);
      onDrop(gap.layers, gap.slot, data.dropped);
    },
  );

  ({List<Layer> layers, int slot}) _gapAt(
    BuildContext context,
    Offset globalPosition,
  ) {
    final drawn = rows();
    return (
      layers: [for (final row in layerRowsOf(drawn.rows)) row.layer],
      slot: nearestLayerGap(
        drawn.rows,
        stripPlaceAt(context, rowAxis, globalPosition, lead: lead),
        drawn.edges,
      ),
    );
  }
}

/// Where along a strip of rows [globalPosition] stands, for an entrance
/// laid over it — the widget at [context], its box the strip from [lead]
/// on: the window's spacers stand for whole rows, so a local offset along
/// [rowAxis], [lead] added, is the place the rows' edges count in.
///
/// F-689: over the band, a place among the frozen rows.
double stripPlaceAt(
  BuildContext context,
  Axis rowAxis,
  Offset globalPosition, {
  double lead = 0,
}) {
  final box = context.findRenderObject();
  final local = box is RenderBox && box.hasSize
      ? box.globalToLocal(globalPosition)
      : Offset.zero;
  return frozenRowsShownAt(context, lead + partAlong(rowAxis, local));
}
