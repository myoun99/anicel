import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../session/effects_and_fx.dart' show ActiveRowChain, TrackChain;
import '../session/tab_rail_wiring.dart';
import '../storyboard/storyboard_lane_lists.dart' show KeptStoryboardLanes;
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
/// 자리」일 뿐」. So these are the rails' OWN rows — the lanes the timeline
/// opens under the cut's active layer, or the conte under the V row stood
/// on ([TabRailWiring.laneLabels], [timelineLaneLabel]) — with the same
/// twirls, switches, keys and values, and a twirl here is a twirl there.
/// ⛔No panel-only row: what the room changes is how a member looks, never
/// what it is.
///
/// On top, the bar's own Fx pill ([fxCommandPill]) — the add menu of the
/// panel worked in ([workingPanelContextOf]), and the rows below are the
/// chain it adds to. With none held the list is empty and the bar stays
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
  /// ([TabRailWiring.laneLabels]).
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

/// What the panel shows: a row, the lanes it opens, and whether its
/// labels' frames are on the track's axis rather than the cut's.
typedef _Subject = ({
  Layer row,
  List<PropertyLaneRow> Function(Layer layer) lanesOf,
  bool frameIsGlobal,
});

class _EffectsPanelState extends State<EffectsPanel> {
  /// The held row's lanes, handed back as the same lanes while what they
  /// are read from holds — as the timeline host keeps its own.
  final _lanes = KeptTimelineLanes();

  List<PropertyLaneRow> _lanesOf(Layer layer) => _lanes.of(
    layer,
    session: widget.session,
    expandedGroupKeys: widget.rail.expandedLaneGroupKeys,
  );

  /// A V row's, kept as the conte's rail keeps them — its lane carrier one
  /// object while the track stands.
  late final _trackLanes = KeptStoryboardLanes(
    widget.session.repository.requireProject,
  );

  /// The chain [panel]'s Fx adds to ([ToolbarPanelContext.effectChainHolder])
  /// as a row of lanes: the cut's held row, on the cut's frames, or a V
  /// row's lane carrier, on the track's (R4b) — or none.
  _Subject? _subjectOf(ToolbarPanelContext panel) {
    final session = widget.session;
    switch (panel.effectChainHolder) {
      case ActiveRowChain():
        // ⚠️The row itself, not its folder band: the band differs only in
        // its blocks, and this panel lays no cells.
        final layer = session.activeLayer;
        return layer == null
            ? null
            : (row: layer, lanesOf: _lanesOf, frameIsGlobal: false);
      case TrackChain(:final trackId):
        final track = session.trackById(trackId);
        if (track == null) {
          return null;
        }
        final reads = (
          expandedGroupKeys: widget.rail.expandedLaneGroupKeys,
          poseCentre: session.camera.cameraFrameSize,
          hasPlugin: session.fxPlugins.has,
          outcomes: session.fxPlugins.outcomes,
        );
        return (
          row: _trackLanes.carrierOf(track),
          lanesOf: (_) => _trackLanes.trackEffects(track, reads),
          frameIsGlobal: true,
        );
      case null:
        return null;
    }
  }

  /// [subject]'s lane rows, as a rail lays them under its row — the same
  /// display rows, with the open header graphs seated in them.
  List<TimelineDisplayRow> _rowsOf(_Subject subject) => seatLaneGraphs(
    [
      for (final row in buildTimelineDisplayRows(
        layers: [subject.row],
        expandedLayerIds: {subject.row.id},
        lanesForLayer: subject.lanesOf,
      ))
        if (row.isLane) row,
    ],
    widget.rail.laneGraphs,
    selection: {...widget.session.rowSelection.value},
  );

  @override
  Widget build(BuildContext context) {
    final panel = workingPanelContextOf(widget.session, waitIn: context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fxBar(context, panel),
        Expanded(child: _laneList(context, _subjectOf(panel))),
      ],
    );
  }

  /// The bar over the rows: [panel]'s own Fx pill, its add menu.
  Widget _fxBar(BuildContext context, ToolbarPanelContext panel) => SizedBox(
    height: TimelineCommandBar.heightIn(context),
    child: Padding(
      padding: TimelineCommandBar.padding,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: fxCommandPill(
          TimelineBarMenus(session: widget.session, panel: panel),
          keyValue: 'effects-panel-fx-button',
        ),
      ),
    ),
  );

  /// [subject]'s lane rows, one under another at the panel's width — none
  /// where it holds nothing, the list and its bar standing all the same.
  Widget _laneList(BuildContext context, _Subject? subject) {
    final shown = switch (subject) {
      null => null,
      final subject => (
        rows: _rowsOf(subject),
        hooks: widget.rail.laneLabels(
          context,
          frameIsGlobal: subject.frameIsGlobal,
          standIn: widget.session.workingPanel,
          lanesOf: subject.lanesOf,
          transformOptions: widget.transformOptions,
        ),
      ),
    };
    final rows = shown?.rows ?? const <TimelineDisplayRow>[];
    final metrics = timelineRailMetricsIn(context);
    return ContentScrollbar(
      builder: (context, controller) => LayoutBuilder(
        builder: (context, constraints) => ListView.builder(
          controller: controller,
          itemCount: rows.length,
          itemExtent: metrics.layerRowHeight,
          itemBuilder: (context, index) => timelineLaneLabel(
            shown!.hooks,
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
    );
  }
}
