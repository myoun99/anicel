import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/timeline_row_address.dart';
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../session/effects_and_fx.dart' show ActiveRowChain, TrackChain;
import '../session/tab_rail_wiring.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../storyboard/storyboard_lane_lists.dart' show KeptStoryboardLanes;
import '../timeline/fx_command_pill.dart';
import '../timeline/held_row_pin.dart';
import '../timeline/lane_graph_seats.dart'
    show seatLaneGraphs, selectionSeatedIn;
import '../timeline/layer_rail_columns.dart' show noOptionalRailColumns;
import '../timeline/layer_row_drag.dart'
    show TimelineRowDragHooks, layerRowDragWrapper;
import '../timeline/memo_token.dart' show BySet;
import '../timeline/press_menu.dart' show PanelPressMenus;
import '../timeline/press_menu_scope.dart' show PressMenuScope;
import '../timeline/property_lane_model.dart';
import '../timeline/session_row_drag_hooks.dart' show sessionRowDragHooks;
import '../timeline/timeline_bar_menus.dart';
import '../timeline/timeline_grid_metrics.dart';
import '../timeline/timeline_lane_label.dart';
import '../timeline/timeline_lane_provider.dart';
import '../timeline/timeline_row_edges.dart' show TimelineRowEdges;
import '../timeline/timeline_row_selection_bands.dart'
    show TimelineRowSelectionBands;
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
/// On its sill, the Fx pill ([effectsFxPill]) — the add menu of the panel
/// worked in ([workingPanelContextOf]), and the rows are the chain it adds
/// to. With none held the list is empty and the pill stays (⛔없다가 생기는
/// UI).
/// The effects panel's Fx pill, on its sill: the add menu of the panel
/// worked in, built again as that panel changes.
///
/// 🗣️I-212 (유저 2026-12-10): 「이펙트패널도 fx를 문턱에 넣는데 이건
/// 자주쓸거니까 설정버튼 나중에 생기더라도 그대로 문턱에서 설정버튼밖에
/// 두는식」. ↩️A bar over the rows held it.
Widget effectsFxPill(EditorSessionManager session) => ListenableBuilder(
  listenable: session.workingPanelListenable,
  builder: (context, _) => fxCommandPill(
    context,
    TimelineBarMenus(
      session: session,
      panel: workingPanelContextOf(session, waitIn: context),
    ),
    keyValue: 'effects-panel-fx-button',
  ),
);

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

  /// A V row's, kept as the conte's rail keeps them.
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
          lanesOf: (_) => _trackLanes.track(track, reads),
          frameIsGlobal: true,
        );
      case null:
        return null;
    }
  }

  /// The rails' row drags, selecting from the row the panel worked in stands
  /// on.
  late final TimelineRowDragHooks _rowDragHooks = sessionRowDragHooks(
    widget.session,
    standing: () => widget.session.standing.currentRow,
  );

  /// The rows drawn, and where each sits — read by a drag at its event.
  var _drawn = const <TimelineDisplayRow>[];
  var _edges = TimelineRowEdges.uniform(0, 0);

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
    selection: {..._selectionShown()},
  );

  /// The part of the row selection an open graph's rows show, as the
  /// timeline reads its own ([selectionSeatedIn]): the bands hear the rest.
  Set<TimelineRowAddress> _selectionShown() => selectionSeatedIn(
    widget.session.rowSelection.value,
    widget.rail.laneGraphs,
  );

  /// The rows' press menus (I-188) are the panel's worked in, as its Fx is.
  @override
  Widget build(BuildContext context) {
    final panel = workingPanelContextOf(widget.session, waitIn: context);
    return PressMenuScope(
      menus: PanelPressMenus.over(context, widget.session, panel: panel),
      child: SlicedListenableBuilder<BySet<TimelineRowAddress>>(
        listenable: widget.session.rowSelection,
        slice: () => BySet(_selectionShown()),
        builder: (context, _) => _laneList(context, _subjectOf(panel)),
      ),
    );
  }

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
    _drawn = rows;
    _edges = TimelineRowEdges.uniform(rows.length, metrics.layerRowHeight);
    return ContentScrollbar(
      builder: (context, controller) => LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            ListView.builder(
              controller: controller,
              itemCount: rows.length,
              itemExtent: metrics.layerRowHeight,
              itemBuilder: (context, index) => _KeptWhileHeld(
                key: ValueKey<TimelineRowAddress>(rows[index].address),
                builder: (pin) => layerRowDragWrapper(
                  row: rows[index],
                  dragRows: () => _drawn,
                  rowExtent: metrics.layerRowHeight,
                  dragEdges: () => _edges,
                  axis: Axis.horizontal,
                  hooks: _rowDragHooks,
                  onRowSelectionSpan:
                      widget.session.rowSelectionVerbs.updateRowSelection,
                  pin: pin,
                  child: timelineLaneLabel(shown!.hooks, rows[index], (
                    metrics: metrics,
                    width: constraints.maxWidth,
                    height: null,
                    axis: Axis.horizontal,
                    keyPrefix: 'effects',
                    leadingInset: 0,
                    // No layer rows beside it to line a column up with.
                    optionalColumns: noOptionalRailColumns,
                  )),
                ),
              ),
            ),
            Positioned.fill(
              child: _bands(controller, width: constraints.maxWidth),
            ),
          ],
        ),
      ),
    );
  }

  /// The row selection's bands over the rows, as far down as the list is
  /// scrolled.
  Widget _bands(ScrollController controller, {required double width}) =>
      IgnorePointer(
        child: ClipRect(
          child: AnimatedBuilder(
            animation: controller,
            builder: (context, bands) => Transform.translate(
              offset: Offset(
                0,
                controller.hasClients ? -controller.offset : 0,
              ),
              child: bands,
            ),
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minHeight: 0,
              maxHeight: _edges.total,
              child: SizedBox(
                height: _edges.total,
                child: TimelineRowSelectionBands(
                  selection: widget.session.rowSelection,
                  rows: [for (final row in _drawn) row.address],
                  edges: _edges,
                  crossExtent: width,
                ),
              ),
            ),
          ),
        ),
      );
}

/// A row of the list that stays built while its grip is held, however far
/// the drag scrolls it — what the rail's window does with its own pin.
class _KeptWhileHeld extends StatefulWidget {
  const _KeptWhileHeld({super.key, required this.builder});

  final Widget Function(HeldRowPin pin) builder;

  @override
  State<_KeptWhileHeld> createState() => _KeptWhileHeldState();
}

class _KeptWhileHeldState extends State<_KeptWhileHeld>
    with AutomaticKeepAliveClientMixin
    implements HeldRowPin {
  @override
  TimelineRowAddress? held;

  @override
  bool get wantKeepAlive => held != null;

  @override
  void take(TimelineRowAddress row) {
    held = row;
    updateKeepAlive();
  }

  @override
  void release(TimelineRowAddress row) {
    held = null;
    if (mounted) {
      updateKeepAlive();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.builder(this);
  }
}
