import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/set_toggle.dart';
import '../../models/attached_layer_resolve.dart' show AttachStands;
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart' show LayerRowAddress;
import '../../services/cel_layers_laid.dart' show celEyeShutOver;
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../media/media_pool_chooser.dart' show MediaFileChooser;
import '../session/cel_layer_verbs.dart' show CelNodeHeld;
import '../session/tab_rail_wiring.dart';
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart' show CelLayerNodeWords;
import '../timeline/held_row_pin.dart';
import '../timeline/layer_controls_row_facts.dart';
import '../timeline/layer_label_controls.dart' show layerSectionLabelSlotWidth;
import '../timeline/layer_matte_entrance.dart' show LayerMatteEntrance;
import '../timeline/layer_row_cel.dart';
import '../timeline/layer_row_drag.dart';
import '../timeline/layer_timeline_display_adapter.dart'
    show horizontalLayerDisplayOrder;
import '../timeline/press_menu.dart' show PanelPressMenus;
import '../timeline/press_menu_scope.dart';
import '../timeline/property_lane_model.dart';
import '../timeline/rail_column_swipe.dart';
import '../timeline/rail_eyes.dart';
import '../timeline/rail_stand.dart';
import '../timeline/row_picture.dart' show RowPictures;
import '../timeline/row_berths.dart';
import '../timeline/session_row_drag_hooks.dart';
import '../timeline/timeline_grid_hooks.dart';
import '../timeline/timeline_grid_metrics.dart';
import '../timeline/timeline_row_selection_bands.dart';
import '../timeline/timeline_row_window_walk.dart';
import '../timeline/timeline_section_zones.dart';
import '../timeline/timeline_swipe_columns.dart';
import '../timeline/timeline_tile_raster_source.dart'
    show timelineSubstrateGeneration;
import '../timeline/timeline_visible_range.dart';
import '../timeline/toolbar_panel_context.dart' show TimelineToolbarPanelContext;
import '../widgets/carry_edge_pan.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/empty_state_text.dart';
import 'inner_layer_carry.dart';
import 'inner_layer_hands.dart';
import 'layer_cel_row.dart';
import 'layer_panel_lines.dart';
import 'layers_panel_view.dart';

/// The cut's layers as a panel of their own (유저 2026-12-29, card
/// layers-have-a-panel-of-their-own) — THE TIMELINE'S ROWS standing in
/// another place, as the effects panel's lanes are (I-199-Q1 「패널은 「다른
/// 자리」일 뿐」): the same rows in the same order, their buttons the same
/// ([TabRailWiring.rows]), each with the cel it stands on beside its name.
///
/// ⛔No layer row of the panel's own. What it adds is under one
/// ([LayerCelRow]): a layer's cels, where [view] lists them all — the
/// timeline shows those as frames — and the layers inside a cel, which the
/// timeline never shows (유저 2026-12-29: 「타임라인에는 안 보인다」).
///
/// A row's property lanes are not opened here: its twirl opens its cels.
class LayersPanel extends StatefulWidget {
  const LayersPanel({
    super.key,
    required this.session,
    required this.rail,
    required this.view,
    this.innerPictures,
    this.chooseReferenceFile,
    this.transformOptions,
  });

  final EditorSessionManager session;
  final TabRailWiring rail;
  final LayersPanelView view;

  /// The rows' pictures of the layer numbered so inside each cel.
  final RowPictures Function(int number)? innerPictures;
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

  LayerPanelLaid _laid = layLayerPanel(const [], extent: 0, under: (_) => []);
  double _viewport = 0;

  /// What was stood on as the list last turned to it ([_turnToTheStand]).
  ({LayerId? layer, FrameId? cel})? _turnedTo;

  /// The cels whose layers this build listed under their rows, where the
  /// cels are not ([_list.boxesNow]).
  List<FrameId> _boxes = const [];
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

  LayerPanelList get _list => LayerPanelList(_session, widget.view);

  void _turnCels(LayerId layer) {
    final shut = _session.panelViews.shutCels;
    setState(() => shut.value = toggledSet(shut.value, layer));
  }

  /// Stands on [cel] of [layer]: the playhead goes to where it first shows,
  /// and stays where it is if it already shows it.
  void _goTo(LayerId layer, CelFirstShown cel) => _session.standOnRow(
    LayerRowAddress(layer),
    frameIndex: _list.standsOn(layer, cel) ? null : cel.at,
  );

  // ── the lines ────────────────────────────────────────────────────────

  void _stoodElsewhere() {
    _light(_list.standLine(_laid));
    // A run's playhead turns no list: it would never hold still.
    if (_session.playbackRig.playback.isActive) return;
    if (!listEquals(_list.boxesNow(_laid), _boxes)) setState(() {});
    if (_list.standNow() != _turnedTo) _turnToTheStand();
  }

  /// Has the list show the line stood on once this frame has laid it: a
  /// cel just drawn has no line before.
  void _turnToTheStand() {
    _turnedTo = _list.standNow();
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
    final line = _list.standLine(_laid);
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

  /// The [index]th line, a cel's or of a layer inside one.
  Widget _celRow(LayerControlsRowGrid grid, int index) {
    final (:row, cel: shown, :at) = _laid.lines[index];
    final layer = _laid.rows[row].layer;
    final cel = shown!;
    final held = (row: layer.id, cel: cel.cel, at: at);
    final face = _faceOf(layer, cel, held);
    final node = face.node;
    final verbs = _session.celLayers;
    return LayerCelRow(
      face: face,
      look: (
        pictures: switch (node) {
          null => grid.hooks.rowPictures,
          CelLayer(:final number) => widget.innerPictures?.call(number),
          CelFolder() => null,
        },
        pictureHeight: widget.view.pictures.height,
        twoLines: widget.view.pictures.twoLines,
        columns: grid.metrics.railColumns,
        optionalColumns: grid.hooks.optionalRailColumns,
        moves: _celMoves,
      ),
      standOf: () => (
        current: _list.standsOn(layer.id, cel),
        stood: index < _laid.lines.length && index == _list.standLine(_laid),
      ),
      hands: (
        pick: () {
          // The layer first: what stands on the cel stands on it.
          if (node case CelLayer(:final number)) {
            _session.standingCelLayers.pick(cel.cel, number);
          }
          _goTo(layer.id, cel);
          _light(_list.standLine(_laid));
        },
        settled: grid.hooks.onSettledPress,
        menu: (context, press) =>
            node != null &&
            openInnerLayerMenu(
              context,
              press,
              _session,
              on: (held: held, node: node),
            ),
        show: (laid) => verbs.showLaid(held, laid),
        lay: (laid) => verbs.lay(held, laid),
      ),
    );
  }

  /// What the row of [held], in [cel] of [layer], says.
  LayerCelFace _faceOf(Layer layer, CelFirstShown cel, CelNodeHeld held) {
    final layers = layer.frameById(cel.cel)?.layers ?? CelLayers.plain;
    final node = held.at.isEmpty ? null : layers.nodeAt(held.at);
    return (
      layer: layer,
      cel: cel,
      at: held.at,
      node: node,
      nameOf: () =>
          node?.labelIn(AppText.strings) ??
          '${layer.name}${_list.wordAt(layer, cel.at)}',
      laying: node?.laying ?? layers.laying,
      hiddenAbove: celEyeShutOver(layers, held.at),
      passes: node == null && _list.passesAt(layer, cel.at),
      twirl: _twirlOf(held, node, layers),
    );
  }

  /// The twirl of a cel of several layers and of a folder inside one.
  ({bool open, VoidCallback turn})? _twirlOf(
    CelNodeHeld held,
    CelLayerNode? node,
    CelLayers layers,
  ) {
    final shut = _session.panelViews.shutInnerLayers;
    return switch (node) {
      CelLayer() => null,
      CelFolder(:final collapsed) => (
        open: !collapsed,
        turn: () => _session.celLayers.turn(held, collapsed: !collapsed),
      ),
      null when layers.isPlain => null,
      null => (
        open: !shut.value.contains(held.cel),
        turn: () =>
            setState(() => shut.value = toggledSet(shut.value, held.cel)),
      ),
    };
  }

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
                        line.at.join('/'),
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
                  _ => _celRow(grid, index),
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
    final rows = hooks.displayRows(
      horizontalLayerDisplayOrder(layers),
      lanesForLayer: (_) => const [],
    );
    _laid = layLayerPanel(
      rows,
      extent: layerRowExtentWith(
        widget.view.pictures.height,
        line: rail.layerRowHeight,
      ),
      under: (row) => _list.linesUnder(row, rows[row].layer),
    );
    _boxes = _list.boxesNow(_laid);
    _light(_list.standLine(_laid));
    return PressMenuScope(
      menus: PanelPressMenus.over(
        context,
        _session,
        panel: TimelineToolbarPanelContext(_session),
      ),
      child: RailStand<LayerId>(
        stood: _litRow,
        child: RailEyes.forLayers(
          layers,
          stack: layers,
          groups: attach.groups,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _scrolledList(hooks, rail, constraints.maxHeight),
          ),
        ),
      ),
    );
  }

  /// The timeline's rows and verbs, as this place stands them.
  TimelineGridHooks _hooks(BuildContext context, AttachStands attach) =>
      widget.rail.rows(context, (
        lanesOf: (_) => const [],
        rowDragHooks: _dragHooks,
        chooseReferenceFile: widget.chooseReferenceFile,
        transformOptions: widget.transformOptions,
        attach: attach,
        under: (
          has: (layer) =>
              _list.celsOf(layer).isNotEmpty || _list.boxUnder(layer) != null,
          open: {
            for (final layer in _session.layers)
              if (!_list.isShut(layer.id)) layer.id,
          },
          isOpen: (layer) => !_list.isShut(layer),
          toggle: _turnCels,
        ),
        // Each row shows its picture on its line.
        bigRows: false,
      ));

  Widget _scrolledList(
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
              wordOf: _list.wordOfRow,
              passes: _list.rowPasses,
              moves: _celMoves,
            ),
          );
          return CarryEdgePan(
            scrolled: controller,
            child: SingleChildScrollView(
              controller: controller,
              child: SizedBox(
                height: _laid.lineEdges.total,
                child: _berths.counting(
                  InnerLayersCarried(
                    laid: _laid,
                    namesAt: layerRowPictureSlot(widget.view.pictures.height),
                    onMoved: _session.celLayers.move,
                    child: _swept(grid, berths, constraints),
                  ),
                ),
              ),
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
