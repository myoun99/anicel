import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/set_toggle.dart';
import '../../models/attached_layer_resolve.dart' show AttachStands;
import '../../models/frame.dart' show celNumberOrMark;
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart' show LayerRowAddress;
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../media/media_pool_chooser.dart' show MediaFileChooser;
import '../session/tab_rail_wiring.dart';
import '../text/app_strings.dart' show AppText;
import '../timeline/held_row_pin.dart';
import '../timeline/layer_controls_row_facts.dart';
import '../timeline/layer_label_controls.dart' show layerSectionLabelSlotWidth;
import '../timeline/layer_matte_entrance.dart' show LayerMatteEntrance;
import '../timeline/layer_row_cel.dart';
import '../timeline/layer_row_drag.dart';
import '../timeline/layer_timeline_display_adapter.dart'
    show horizontalLayerDisplayOrder;
import '../timeline/property_lane_model.dart';
import '../timeline/rail_column_swipe.dart';
import '../timeline/rail_eyes.dart';
import '../timeline/rail_stand.dart';
import '../timeline/row_berths.dart';
import '../timeline/session_row_drag_hooks.dart';
import '../timeline/timeline_grid_hooks.dart';
import '../timeline/timeline_grid_metrics.dart';
import '../timeline/timeline_row_edges.dart';
import '../timeline/timeline_row_selection_bands.dart';
import '../timeline/timeline_row_window_walk.dart';
import '../timeline/timeline_section_zones.dart';
import '../timeline/timeline_swipe_columns.dart';
import '../timeline/timeline_tile_raster_source.dart'
    show timelineSubstrateGeneration;
import '../timeline/timeline_visible_range.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/empty_state_text.dart';
import 'layer_cel_row.dart';
import 'layers_panel_view.dart';

/// The cut's layers as a panel of their own (유저 2026-12-29, card
/// layers-have-a-panel-of-their-own) — THE TIMELINE'S ROWS standing in
/// another place, as the effects panel's lanes are (I-199-Q1 「패널은 「다른
/// 자리」일 뿐」): the same rows in the same order, their buttons the same
/// ([TabRailWiring.rows]), each with the cel it stands on beside its name.
///
/// ⛔No layer row of the panel's own. What it adds is under one: a layer's
/// cels ([LayerCelRow]), where [view] lists them all — the timeline shows
/// those as frames.
///
/// A row's property lanes are not opened here: its twirl opens its cels.
class LayersPanel extends StatefulWidget {
  const LayersPanel({
    super.key,
    required this.session,
    required this.rail,
    required this.view,
    this.chooseReferenceFile,
    this.transformOptions,
  });

  final EditorSessionManager session;
  final TabRailWiring rail;
  final LayersPanelView view;
  final MediaFileChooser? chooseReferenceFile;
  final ValueNotifier<TransformToolOptions>? transformOptions;

  /// The width the rows need: the rail's own, and the picture's.
  static double minContentWidthIn(BuildContext context, LayersPanelView view) =>
      timelineRailMetricsIn(context).railRowExtent +
      layerRowPictureSlot(view.pictures.height) +
      ContentScrollbar.laneIn(context);

  @override
  State<LayersPanel> createState() => _LayersPanelState();
}

/// One line of the panel: the [row]th of the timeline's rows, or, under it,
/// a cel of it.
typedef _Line = ({int row, CelFirstShown? cel});

/// What one build lays, read by what turns a pointer into a row between
/// builds and by the window.
typedef _Laid = ({
  List<TimelineDisplayRow> rows,
  List<_Line> lines,

  /// Where the rows stand along the list — a layer's open cels the ROOM
  /// after its row, which is no row: nothing dragged, swept or selected
  /// down the rows counts one ([TimelineRowSlot.room]).
  TimelineRowEdges rowEdges,

  /// Where every line stands, the cels' too: what the window is cut from.
  TimelineRowEdges lineEdges,
});

class _LayersPanelState extends State<LayersPanel> {
  EditorSessionManager get _session => widget.session;

  final ScrollController _scroll = ScrollController();

  /// The rows' berths and what is kept in them, as the rail's
  /// ([KeptLayerControlsRows]).
  final RowBerths _berths = RowBerths();
  late final KeptLayerControlsRows _kept = KeptLayerControlsRows(_draggable);
  late final TimelineRowDragHooks _dragHooks = sessionRowDragHooks(
    _session,
    standing: () => _session.standing.timelineStandingRow,
    takesFiles: true,
  );
  final HeldRowPin _held = HeldRowPin();

  /// Every row is built while it is held or in view ([_window]).
  final ValueNotifier<int> _relaid = ValueNotifier(0);
  late final TimelineRowWindowWalk _walk = TimelineRowWindowWalk(
    view: _viewNow,
    relay: () => _relaid.value += 1,
  );

  /// The layer whose ROW is lit: the one stood on, but where the cel it
  /// stands on has a line of its own, which is lit instead.
  final ValueNotifier<LayerId?> _litRow = ValueNotifier(null);

  /// What moves the cel a row stands on: the playhead and the document.
  late final Listenable _celMoves = Listenable.merge([
    _session,
    _session.playheadCursors.cutFrame,
    _session.standing.activeLayerListenable,
  ]);

  _Laid _laid = (
    rows: const [],
    lines: const [],
    rowEdges: TimelineRowEdges.uniform(0, 0),
    lineEdges: TimelineRowEdges.uniform(0, 0),
  );
  double _viewport = 0;

  /// What was stood on as the list last turned to it ([_turnToTheStand]).
  ({LayerId? layer, FrameId? cel})? _turnedTo;
  bool _turnAsked = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrolled);
    _celMoves.addListener(_stoodElsewhere);
    _turnToTheStand();
  }

  @override
  void didUpdateWidget(LayersPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Other rows, or rows of another height: the one stood on is elsewhere.
    if (oldWidget.view != widget.view) _turnToTheStand();
  }

  @override
  void dispose() {
    _celMoves.removeListener(_stoodElsewhere);
    _walk.dispose();
    _relaid.dispose();
    _litRow.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── the cels ─────────────────────────────────────────────────────────

  int get _frame => _session.playheadCursors.cutFrame.value;

  /// The cels listed under [layer]'s row: a drawing row's, but an image
  /// row's single one, which its own row is.
  List<CelFirstShown> _celsOf(Layer layer) =>
      widget.view.allCels &&
          layer.kind.isDrawingCel &&
          !layer.kind.holdsSingleCel
      ? celsFirstShownIn(layer)
      : const [];

  bool _isShut(LayerId layer) =>
      _session.panelViews.shutCels.value.contains(layer);

  void _turnCels(LayerId layer) {
    final shut = _session.panelViews.shutCels;
    setState(() => shut.value = toggledSet(shut.value, layer));
  }

  /// The name [layer]'s block at [frame] writes — none where the row shows
  /// no cel.
  String _wordAt(Layer layer, int frame) {
    if (!layer.kind.isDrawingCel) return '';
    final cel = _session.frameVerbs.celForLayer(layer, frame);
    return cel == null ? '' : celNumberOrMark(cel, kind: layer.kind);
  }

  /// What a layer's row writes after its name: the cel it stands on, where
  /// the cels are not listed under it.
  String _wordOfRow(LayerId id) {
    final layer = _session.layerById(id);
    return layer == null || _celsOf(layer).isNotEmpty
        ? ''
        : _wordAt(layer, _frame);
  }

  bool _standsOn(LayerId layer, CelFirstShown cel) {
    final cut = _session.activeCutOrNull;
    return cut != null &&
        exposedCelIdAt(cut: cut, layerId: layer, frameIndex: _frame) == cel.cel;
  }

  /// Stands on [cel] of [layer]: the playhead goes to where it first shows,
  /// and stays where it is if it already shows it.
  void _goTo(LayerId layer, CelFirstShown cel) => _session.standOnRow(
    LayerRowAddress(layer),
    frameIndex: _standsOn(layer, cel) ? null : cel.at,
  );

  // ── the lines ────────────────────────────────────────────────────────

  _Laid _layLines(List<TimelineDisplayRow> rows, double extent) {
    final lines = <_Line>[];
    final slots = <TimelineRowSlot>[];
    for (var index = 0; index < rows.length; index += 1) {
      final layer = rows[index].layer;
      final cels = _isShut(layer.id)
          ? const <CelFirstShown>[]
          : _celsOf(layer);
      lines
        ..add((row: index, cel: null))
        ..addAll([
          for (final cel in widget.view.topDown ? cels : cels.reversed)
            (row: index, cel: cel),
        ]);
      slots.add((
        extent: extent,
        room: extent * cels.length,
        joinsNext: false,
      ));
    }
    return (
      rows: rows,
      lines: lines,
      rowEdges: TimelineRowEdges(slots),
      lineEdges: TimelineRowEdges.uniform(lines.length, extent),
    );
  }

  /// The line stood on — the active layer's cel where it has a line, its
  /// row where it has none.
  int _standLine() {
    final active = _session.activeLayerId;
    var row = -1;
    for (var index = 0; index < _laid.lines.length; index += 1) {
      final line = _laid.lines[index];
      if (_laid.rows[line.row].layer.id != active) continue;
      switch (line.cel) {
        case null:
          row = index;
        case final cel when _standsOn(active!, cel):
          return index;
        default:
      }
    }
    return row;
  }

  void _stoodElsewhere() {
    _light(_standLine());
    // A run's playhead turns no list: it would never hold still.
    if (_session.playbackRig.playback.isActive) return;
    if (_standNow() != _turnedTo) _turnToTheStand();
  }

  /// The layer stood on and the cel it shows there.
  ({LayerId? layer, FrameId? cel}) _standNow() {
    final layer = _session.activeLayerId;
    final cut = _session.activeCutOrNull;
    return (
      layer: layer,
      cel: layer == null || cut == null
          ? null
          : exposedCelIdAt(cut: cut, layerId: layer, frameIndex: _frame),
    );
  }

  /// Has the list show the line stood on once this frame has laid it: a
  /// cel just drawn has no line before.
  void _turnToTheStand() {
    _turnedTo = _standNow();
    if (_turnAsked) return;
    _turnAsked = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _showTheStand())
      ..ensureVisualUpdate();
  }

  void _light(int line) => _litRow.value =
      line >= 0 && _laid.lines[line].cel != null
      ? null
      : _session.activeLayerId;

  /// Brings the line stood on into view where none of it is — a step on the
  /// timeline shows its cel here; a press here pressed what is shown.
  void _showTheStand() {
    _turnAsked = false;
    if (!mounted || !_scroll.hasClients || _viewport <= 0) return;
    final line = _standLine();
    if (line < 0) return;
    final from = _laid.lineEdges.startOf(line);
    final to = _laid.lineEdges.endOf(line);
    final at = _scroll.offset;
    if (to > at && from < at + _viewport) return;
    _scroll.jumpTo(
      (from < at ? from : to - _viewport).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      ),
    );
  }

  // ── the window ───────────────────────────────────────────────────────

  TimelineRowView? _viewNow() => _viewport <= 0
      ? null
      : (
          edges: _laid.lineEdges,
          scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
          viewportExtent: _viewport,
        );

  void _scrolled() {
    if (_walk.moved()) _relaid.value += 1;
  }

  /// The lines built now: those in view and a notch more each way, and a
  /// row a drag holds, whose grip goes with its elements ([HeldRowPin]).
  List<int> _window() {
    final laid =
        _walk.laid() ??
        TimelineVisibleRange(
          startIndex: 0,
          endIndexExclusive: _laid.lines.length,
        );
    final held = _held.held;
    final pinned = held == null
        ? -1
        : _laid.lines.indexWhere(
            (line) =>
                line.cel == null && _laid.rows[line.row].address == held,
          );
    return [
      for (
        var index = laid.startIndex;
        index < laid.endIndexExclusive;
        index += 1
      )
        index,
      if (pinned >= 0 &&
          (pinned < laid.startIndex || pinned >= laid.endIndexExclusive))
        pinned,
    ];
  }

  // ── the rows ─────────────────────────────────────────────────────────

  Widget _draggable(TimelineDisplayRow row, Widget child) =>
      layerRowDragWrapper(
        row: row,
        dragRows: () => _laid.rows,
        rowExtent: _laid.lineEdges.extentOf(0),
        dragEdges: () => _laid.rowEdges,
        axis: Axis.horizontal,
        hooks: _dragHooks,
        onRowSelectionSpan: _session.rowSelectionVerbs.updateRowSelection,
        pin: _held,
        child: child,
      );

  Widget _celRow(LayerControlsRowGrid grid, Layer layer, CelFirstShown cel) =>
      LayerCelRow(
        layer: layer,
        cel: cel,
        wordOf: () => _wordAt(layer, cel.at),
        pictures: grid.hooks.rowPictures,
        pictureHeight: widget.view.pictures.height,
        twoLines: widget.view.pictures.twoLines,
        moves: _celMoves,
        standOf: () {
          final current = _standsOn(layer.id, cel);
          return (
            current: current,
            stood: current && _session.activeLayerId == layer.id,
          );
        },
        onPressed: () => _goTo(layer.id, cel),
        onSettledPress: grid.hooks.onSettledPress,
      );

  /// The lines in the window, each where it stands.
  Widget _windowedLines(LayerControlsRowGrid grid, RowBerthMap berths) =>
      Stack(
        children: [
          for (final index in _window())
            if (_laid.lines[index] case final line)
              Positioned(
                key: line.cel == null
                    ? berths.keyOf(_laid.rows[line.row])
                    : ValueKey<Object>((
                        _laid.rows[line.row].layer.id,
                        line.cel!.cel,
                      )),
                left: 0,
                right: 0,
                top: _laid.lineEdges.startOf(index),
                height: _laid.lineEdges.extentOf(index),
                child: switch (line.cel) {
                  null => _kept.layerRow(
                    berths,
                    _laid.rows[line.row],
                    grid,
                    drag: layerRowDragInputs(
                      row: _laid.rows[line.row],
                      drawnRows: _laid.rows,
                      hooks: grid.hooks.rowDragHooks,
                      onRowSelectionSpan: grid.hooks.onRowSelectionSpan,
                    ),
                  ),
                  final cel => _celRow(grid, _laid.rows[line.row].layer, cel),
                },
              ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (_session.activeCutOrNull == null) {
      return EmptyStateText(
        AppText.strings.noCutSelected,
        key: const ValueKey<String>('layers-empty-no-cut'),
        place: EmptyStatePlace.stage,
      );
    }
    final layers = _session.layers;
    final attach = AttachStands.of(layers);
    final hooks = _hooks(context, attach);
    final rail = timelineRailMetricsIn(context);
    _laid = _layLines(
      hooks.displayRows(
        horizontalLayerDisplayOrder(layers),
        lanesForLayer: (_) => const [],
      ),
      layerRowExtentWith(
        widget.view.pictures.height,
        line: rail.layerRowHeight,
      ),
    );
    _light(_standLine());
    return RailStand<LayerId>(
      stood: _litRow,
      child: RailEyes.forLayers(
        layers,
        stack: layers,
        groups: attach.groups,
        child: LayoutBuilder(
          builder: (context, constraints) =>
              _list(hooks, rail, constraints.maxHeight),
        ),
      ),
    );
  }

  /// The timeline's rows and verbs, as this place stands them.
  TimelineGridHooks _hooks(BuildContext context, AttachStands attach) =>
      widget.rail.rows(
        context,
        lanesOf: (_) => const [],
        rowDragHooks: _dragHooks,
        chooseReferenceFile: widget.chooseReferenceFile,
        transformOptions: widget.transformOptions,
        attach: attach,
        under: (
          has: (layer) => _celsOf(layer).isNotEmpty,
          open: {
            for (final layer in _session.layers)
              if (!_isShut(layer.id)) layer.id,
          },
          isOpen: (layer) => !_isShut(layer),
          toggle: _turnCels,
        ),
        // Each row shows its picture on its line.
        bigRows: false,
      );

  Widget _list(
    TimelineGridHooks hooks,
    TimelineGridMetrics rail,
    double height,
  ) {
    _viewport = height;
    final berths = _berths.berthsFor(
      _laid.rows,
      world: timelineSubstrateGeneration(
        projectId: _session.repository.requireProject().id.value,
        cutId: _session.activeCutId?.value,
      ),
    );
    return ContentScrollbar(
      controller: _scroll,
      builder: (context, controller) => LayoutBuilder(
        builder: (context, constraints) {
          final metrics = rail.copyWith(
            layerRowHeight: _laid.lineEdges.extentOf(0),
            layerControlsWidth:
                constraints.maxWidth + rail.sectionLabelGutterWidth,
          );
          final LayerControlsRowGrid grid = (
            hooks: hooks,
            layers: horizontalLayerDisplayOrder(_session.layers),
            metrics: metrics,
            axis: Axis.horizontal,
            keyPrefix: 'layers',
            mainExtent: null,
            cel: (
              pictureHeight: widget.view.pictures.height,
              twoLines: widget.view.pictures.twoLines,
              wordOf: _wordOfRow,
              moves: _celMoves,
            ),
          );
          return SingleChildScrollView(
            controller: controller,
            child: SizedBox(
              height: _laid.lineEdges.total,
              child: _berths.counting(_swept(grid, berths, constraints)),
            ),
          );
        },
      ),
    );
  }

  /// The lines and what is laid over all of them, as the rail's are: the
  /// column sweep, a carry's lines, the section zones and the selection.
  Widget _swept(
    LayerControlsRowGrid grid,
    RowBerthMap berths,
    BoxConstraints constraints,
  ) {
    final hooks = grid.hooks;
    final laid = _laid;
    return RailColumnSwipe<TimelineDisplayRow>(
      axis: Axis.vertical,
      columns: timelineSwipeColumns(
        hooks: timelineRailSwipeHooks(hooks, grid.layers),
      ),
      rowsIn: (from, to) => railRowsAlong(
        from: from,
        to: to,
        edges: laid.rowEdges,
        built: TimelineVisibleRange(
          startIndex: 0,
          endIndexExclusive: laid.rows.length,
        ),
        rowAt: (index) => (
          row: laid.rows[index],
          id: laid.rows[index].layer.id.value,
        ),
      ),
      child: RailRowLines(
        drag: _dragHooks.drag,
        child: _matted(
          hooks,
          Stack(
            children: [
              Positioned.fill(
                child: ValueListenableBuilder<int>(
                  valueListenable: _relaid,
                  builder: (context, _, _) => _windowedLines(grid, berths),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                child: TimelineSectionZones(laid.rows, laid.rowEdges),
              ),
              Positioned.fill(
                left: layerSectionLabelSlotWidth,
                child: TimelineRowSelectionBands(
                  selection: _session.rowSelection,
                  rows: [for (final row in laid.rows) row.address],
                  edges: laid.rowEdges,
                  crossExtent:
                      constraints.maxWidth - layerSectionLabelSlotWidth,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [rows] as the place a matte is drawn onto, as the rail's are.
  Widget _matted(TimelineGridHooks hooks, Widget rows) =>
      switch (hooks.layerMatte) {
        null => rows,
        final hands => LayerMatteEntrance(
          key: const ValueKey<String>('layers-layer-matte-entrance'),
          rowAxis: Axis.vertical,
          rows: () => (rows: _laid.rows, edges: _laid.rowEdges),
          hands: hands,
          child: rows,
        ),
      };
}
