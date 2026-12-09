import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../session/tab_rail_wiring.dart';
import '../timeline/fx_command_pill.dart';
import '../timeline/lane_graph_seats.dart' show seatLaneGraphs;
import '../timeline/layer_rail_columns.dart' show noOptionalRailColumns;
import '../timeline/property_lane_model.dart';
import '../timeline/timeline_bar_menus.dart';
import '../timeline/timeline_command_bar.dart';
import '../timeline/timeline_grid_metrics.dart';
import '../timeline/timeline_lane_label.dart';
import '../timeline/timeline_lane_provider.dart';
import '../timeline/toolbar_panel_context.dart';
import '../widgets/content_scrollbar.dart';

/// THE EFFECTS PANEL (🗣️I-199, 유저: AE 같은 이펙트 패널 — 타임라인 · 콘티의
/// fx 와 멤버 · 조작이 최대한 같게): the held row's fx rows, stood one under
/// another at the panel's width.
///
/// 🗣️I-199-Q1 (유저 2026-12-09): 「같은 행을 세로로 넓게 — 패널은 「다른
/// 자리」일 뿐」. So these are the timeline's OWN rows — the lanes its rail
/// opens under the cut's active layer ([TabRailWiring.cutLaneLabels],
/// [timelineLaneLabel]), with the same twirls, switches, keys and values,
/// and a twirl here is a twirl there. ⛔No panel-only row: what the room
/// changes is how a member looks, never what it is.
///
/// On top, the bar's own Fx pill ([fxCommandPill]) — the add menu, for the
/// same row. With nothing held the list is empty and the bar stays
/// (⛔없다가 생기는 UI).
class EffectsPanel extends StatefulWidget {
  const EffectsPanel({
    super.key,
    required this.session,
    required this.rail,
    this.transformOptions,
  });

  final EditorSessionManager session;

  /// The rail's view as this build took it — its twirls and graphs.
  final TabRailWiring rail;

  /// The transform tool's, for a Scale lane's link
  /// ([TabRailWiring.cutLaneLabels]).
  final ValueNotifier<TransformToolOptions>? transformOptions;

  /// The least width its rows are laid at where [context] shows it: the
  /// rail's own row ([TimelineGridMetrics.railRowExtent]) beside the list's
  /// bar — a narrower group scrolls it on that floor, never squeezes a row
  /// over its own end.
  static double minContentWidthIn(BuildContext context) =>
      timelineRailMetricsIn(context).railRowExtent +
      ContentScrollbar.laneIn(context);

  @override
  State<EffectsPanel> createState() => _EffectsPanelState();
}

class _EffectsPanelState extends State<EffectsPanel> {
  /// The held row's lanes, handed back as the same lanes while what they
  /// are read from holds — as the timeline host keeps its own.
  final _lanes = KeptTimelineLanes();

  List<PropertyLaneRow> _lanesOf(Layer layer) => _lanes.of(
    layer,
    session: widget.session,
    expandedGroupKeys: widget.rail.expandedLaneGroupKeys,
  );

  /// The held row as the timeline shows it (a folder's union band), or
  /// none.
  Layer? get _held => switch (widget.session.activeLayer) {
    final layer? => widget.session.folderBands.folderBandLayerFor(layer),
    null => null,
  };

  /// [layer]'s lane rows, as the timeline's rail lays them under it — the
  /// same display rows, with the open header graphs seated in them.
  List<TimelineDisplayRow> _rowsOf(Layer layer) => seatLaneGraphs(
    [
      for (final row in buildTimelineDisplayRows(
        layers: [layer],
        expandedLayerIds: {layer.id},
        lanesForLayer: _lanesOf,
      ))
        if (row.isLane) row,
    ],
    widget.rail.laneGraphs,
    selection: {...widget.session.rowSelection.value},
  );

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final held = _held;
    final rows = held == null ? const <TimelineDisplayRow>[] : _rowsOf(held);
    final metrics = timelineRailMetricsIn(context);
    final hooks = widget.rail.cutLaneLabels(
      context,
      lanesOf: _lanesOf,
      transformOptions: widget.transformOptions,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: TimelineCommandBar.heightIn(context),
          child: Padding(
            padding: TimelineCommandBar.padding,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: fxCommandPill(
                TimelineBarMenus(
                  session: session,
                  panel: TimelineToolbarPanelContext(session, waitIn: context),
                ),
                keyValue: 'effects-panel-fx-button',
              ),
            ),
          ),
        ),
        Expanded(
          child: ContentScrollbar(
            builder: (context, controller) => LayoutBuilder(
              builder: (context, constraints) => ListView.builder(
                controller: controller,
                itemCount: rows.length,
                itemExtent: metrics.layerRowHeight,
                itemBuilder: (context, index) => timelineLaneLabel(
                  hooks,
                  rows[index],
                  (
                    metrics: metrics,
                    width: constraints.maxWidth,
                    height: null,
                    axis: Axis.horizontal,
                    keyPrefix: 'effects',
                    leadingInset: 0,
                    // No layer rows beside it to line a column up with.
                    optionalColumns: noOptionalRailColumns,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
