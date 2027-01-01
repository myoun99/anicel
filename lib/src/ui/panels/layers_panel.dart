import 'dart:async' show unawaited;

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
import '../../models/timeline_row_address.dart'
    show
        CelNodeHeld,
        CelNodeRowAddress,
        LayerRowAddress,
        SelectableRowAddress;
import '../../services/cel_layers_laid.dart' show celEyeShutOver;
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../media/media_pool_chooser.dart' show MediaFileChooser;
import '../session/session_roles.dart' show CelPictureKeys;
import '../session/tab_rail_wiring.dart';
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart' show CelLayerNodeWords;
import '../timeline/held_row_pin.dart';
import '../timeline/layer_color_window.dart' show openLayerColorWindow;
import '../timeline/layer_controls_row_facts.dart';
import '../timeline/layer_label_controls.dart'
    show RailSwipeColumn, layerSectionLabelSlotWidth;
import '../timeline/layer_matte_entrance.dart' show LayerMatteEntrance;
import '../timeline/layer_rail_columns.dart'
    show layerBigRowSlotWidth, layerRailEndPadding, layerRailLeadingWidth;
import '../timeline/layer_row_cel.dart';
import '../timeline/layer_row_drag.dart';
import '../timeline/layer_row_on_two_lines.dart';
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
import '../timeline/timeline_layer_controls_row.dart'
    show timelineLayerRowLeadingBorder;
import '../timeline/timeline_row_selection_bands.dart';
import '../timeline/timeline_row_window_walk.dart';
import '../timeline/timeline_section_zones.dart';
import '../timeline/timeline_swipe_columns.dart';
import '../timeline/timeline_tile_raster_source.dart'
    show timelineSubstrateGeneration;
import '../timeline/timeline_visible_range.dart';
import '../timeline/toolbar_panel_context.dart' show TimelineToolbarPanelContext;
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
      switch (timelineRailMetricsIn(context)) {
        final rail when view.pictures.twoLines =>
          LayerRowOnTwoLines.pictureAt +
              LayerRowOnTwoLines.leastPastThePicture(rail.railColumns) +
              layerRailEndPadding +
              timelineLayerRowLeadingBorder * 2,
        final rail => rail.railRowExtent - layerBigRowSlotWidth,
      } +
      layerRowPictureSlot(view.pictures.height) +
      ContentScrollbar.laneIn(context);

  /// Where the rows' names start.
  double get _namesAt =>
      (view.pictures.twoLines
          ? LayerRowOnTwoLines.pictureAt
          : layerRailLeadingWidth - layerBigRowSlotWidth) +
      layerRowPictureSlot(view.pictures.height);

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

  /// What moves the cel a row stands on — the playhead and the document —
  /// and what a stroke on an empty one turns: its name's ink.
  late final Listenable _celMoves = Listenable.merge([
    _session,
    _session.playheadCursors.cutFrame,
    _session.standing.activeLayerListenable,
    _session.layerStack.celTintRevision,
    // A run turns no list ([_stoodElsewhere]), and the playhead stands where
    // it left it before it has ended: its end turns it. ↩️Nothing did, and a
    // film played within one cut left the cel of the frame it began on.
    _session.playbackRig.playback.isActiveListenable,
  ]);

  /// The lines under the rows, swept as those are and carried in their cel.
  late final InnerLayerCarry _carry = InnerLayerCarry(
    _session,
    standing: () => switch (_list.standLine(_laid)) {
      -1 => _session.standing.timelineStandingRow,
      final line => _keyOf(_laid.lines[line]),
    },
  );

  LayerPanelLaid _laid = layLayerPanel(const [], extent: 0, under: (_) => []);
  double _viewport = 0;

  /// What was stood on as the list last turned to it ([_turnToTheStand]).
  ({LayerId? layer, FrameId? cel, int? inner})? _turnedTo;

  /// The cels stood on that this build listed ([LayerPanelList.celsStoodOn]).
  List<FrameId> _celsListed = const [];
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
    if (oldWidget.view != widget.view) {
      _turnToTheStand();
    }
  }

  @override
  void dispose() {
    _celMoves.removeListener(_stoodElsewhere);
    // No hand holds a line it cannot see: said once this frame is built, as
    // what hears it is being built.
    final selection = _session.rowSelectionVerbs;
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => selection.letGoOfCelNodesBut(const {}),
    );
    _walk.dispose();
    _relaid.dispose();
    _litRow.dispose();
    _carry.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── the cels ─────────────────────────────────────────────────────────

  LayerPanelList get _list => LayerPanelList(_session, widget.view);

  void _turnCels(LayerId layer) {
    final shut = _session.panelViews.shutCels;
    setState(() => shut.value = toggledSet(shut.value, layer));
    _foldInto(LayerRowAddress(layer), (held) => held.row == layer);
  }

  /// What a fold has put away goes from the selection into [swallower], as on
  /// the timeline (`RowSelection.foldRowSelection`). An opened one put
  /// nothing away: none of what is in it was selected.
  void _foldInto(
    SelectableRowAddress swallower,
    bool Function(CelNodeHeld held) within,
  ) => _session.rowSelectionVerbs.foldRowSelection(
    vanished: (row) => row is CelNodeRowAddress && within(row.held),
    swallower: swallower,
  );

  /// 🚨THE HAND HOLDS NO LINE IT CANNOT SEE: what this build lists no more
  /// goes out of it once the frame is built, whatever took it — a playhead,
  /// another view, a cut gone to, a folder shut, an undo. What a fold hands
  /// on went first ([_foldInto], `Standing.handOffOnFold`).
  ///
  /// ↩️The times a line goes were counted, and the ones not counted left it
  /// held: an inner layer of one cut, selected with every cel listed, went
  /// with a Delete pressed on the next (F-759, 상담 2027-01-01).
  void _letGoOfTheGone() {
    if (_session.rowSelectionVerbs.selectedCelNodes.isEmpty) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _session.rowSelectionVerbs.letGoOfCelNodesBut({
        for (final line in _laid.lines) _keyOf(line),
      });
    });
  }

  /// Stands on what is [held] in [cel]: the playhead goes to
  /// where it first shows, and stays where it is if it already shows it.
  void _goTo(CelNodeHeld held, CelFirstShown cel) => _session.standOnRow(
    CelNodeRowAddress(held),
    frameIndex: _list.standsOn(held.row, cel) ? null : cel.at,
  );

  // ── the lines ────────────────────────────────────────────────────────

  void _stoodElsewhere() {
    _light(_list.standLine(_laid));
    // A run's playhead turns no list: it would never hold still.
    if (_session.playbackRig.playback.isActive) return;
    if (!listEquals(_list.celsStoodOn(_laid), _celsListed)) {
      setState(() {});
    }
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
  /// timeline shows its cel here; a press here pressed what is shown — and
  /// with it its cel's own line, which says whose it is, where both have
  /// room.
  void _showTheStand() {
    _turnAsked = false;
    if (!mounted || !_scroll.hasClients || _viewport <= 0) return;
    final line = _list.standLine(_laid);
    if (line < 0) return;
    final edges = _laid.lineEdges;
    final to = edges.endOf(line);
    final at = _scroll.offset;
    if (to > at && edges.startOf(line) < at + _viewport) return;
    final head = _laid.lines.lastIndexWhere(
      (line) => line.at?.isEmpty ?? true,
      line,
    );
    final from = edges.startOf(
      to - edges.startOf(head) <= _viewport ? head : line,
    );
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
        : _laid.lines.indexWhere((line) => _keyOf(line) == held);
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
        // A sweep goes over the lines between the rows too.
        onRowSelectionSpan: (_, delta) => _sweptOver(delta),
        selectRowDeltaAt: (offset) =>
            (offset / _laid.lineEdges.extentOf(0)).floor(),
        pin: _held,
        child: child,
      );

  void _sweptOver(int lines) =>
      _session.rowSelectionVerbs.updateRowSelectionOver([
        for (final line in _laid.lines) _keyOf(line),
      ], lines);

  /// The [index]th line, a cel's or of what is inside one: grabbed as every
  /// row of a rail is ([LayerRowDragTarget]) — all over but on its controls,
  /// by the pen and the mouse, a finger scrolling the list — to be swept, or
  /// carried where it is selected and inside a cel. Where a cel stands is the
  /// timeline's to say.
  Widget _celRow(
    LayerControlsRowGrid grid,
    int index,
    CelFirstShown cel,
    CelNodePlace at,
  ) {
    final line = _laid.lines[index];
    final key = _keyOf(line);
    final held = (row: _laid.rows[line.row].layer.id, cel: cel.cel, at: at);
    final face = _faceOf(_laid.rows[line.row].layer, cel, held);
    final row = LayerCelRow(
      face: face,
      look: _lookOf(grid, switch (face.node) {
        null => grid.hooks.rowPictures,
        CelLayer(:final number) => widget.innerPictures?.call(number),
        CelFolder() => null,
      }),
      standOf: () => (
        drawn: _session.layerStack.celHasContentForLayer(face.layer, cel.at),
        stood: index < _laid.lines.length && index == _list.standLine(_laid),
      ),
      hands: _handsOn(held, cel, face, settled: grid.hooks.onSettledPress),
    );
    return face.node == null
        ? LayerRowDragTarget.selectOnly(
            subject: KeyRowSubject(key),
            rowExtent: _laid.lineEdges.extentOf(0),
            axis: Axis.horizontal,
            hooks: _carry.hooks,
            onSelectCrossed: _sweptOver,
            onGripTaken: () => _held.take(key),
            onGripReleased: () => _held.release(key),
            grip: () => [LayerCelRow.chipOf(face)],
            child: row,
          )
        : LayerRowDragTarget(
            subject: KeyRowSubject(key),
            slotBefore: null,
            rowExtent: _laid.lineEdges.extentOf(0),
            axis: Axis.horizontal,
            hooks: _carry.hooks,
            onGripTaken: () => _held.take(key),
            onGripReleased: () => _held.release(key),
            grip: () => [
              for (final it in _carry.carriedBy(held))
                LayerCelRow.chipOf(_faceOf(face.layer, cel, it)),
            ],
            onSelectCrossed: _sweptOver,
            onCrossed: (steps, _, inRow) => _carry.crossed(
              _laid,
              held,
              from: _laid.lines.indexWhere((line) => _keyOf(line) == key),
              hand: (steps: steps, inRow: inRow),
            ),
            child: row,
          );
  }

  /// The [index]th line, of the cel its row shows where it shows none: the
  /// row's own to a hand — a press stands on it, a drag sweeps from it — with
  /// nothing on it to turn.
  Widget _noCelRow(LayerControlsRowGrid grid, int index) {
    final layer = _laid.rows[_laid.lines[index].row].layer;
    final LayerCelFace face = (
      layer: layer,
      cel: null,
      at: const [],
      node: null,
      nameOf: () => '',
      laying: laidPlain,
      hiddenAbove: false,
      passes: false,
      twirl: null,
    );
    return LayerRowDragTarget.selectOnly(
      subject: KeyRowSubject(_keyOf(_laid.lines[index])),
      rowExtent: _laid.lineEdges.extentOf(0),
      axis: Axis.horizontal,
      hooks: _carry.hooks,
      // Counted from the line of the row, the one over this.
      onSelectCrossed: (lines) => _sweptOver(lines + 1),
      grip: () => [LayerCelRow.chipOf(face)],
      child: LayerCelRow(
        face: face,
        look: _lookOf(grid, grid.hooks.rowPictures),
        standOf: () => (drawn: false, stood: false),
        hands: (
          pick: () => _session.standOnRow(LayerRowAddress(layer.id)),
          settled: grid.hooks.onSettledPress,
          menu: (_, _) => false,
          doubleClick: (_) => () {},
          openColor: (_, _) {},
          show: (_) {},
          lay: (_) {},
        ),
      ),
    );
  }

  /// How a line under a row stands, [pictures] beside its name.
  LayerCelLook _lookOf(LayerControlsRowGrid grid, RowPictures? pictures) => (
    pictures: pictures,
    pictureHeight: widget.view.pictures.height,
    twoLines: widget.view.pictures.twoLines,
    size: Size(grid.metrics.railRowExtent, _laid.lineEdges.extentOf(0)),
    columns: grid.metrics.railColumns,
    optionalColumns: grid.hooks.optionalRailColumns,
    moves: _celMoves,
  );

  /// What a press on the line of [held], in [cel], does.
  LayerCelHands _handsOn(
    CelNodeHeld held,
    CelFirstShown cel,
    LayerCelFace face, {
    required VoidCallback? settled,
  }) {
    final node = face.node;
    final verbs = _session.celLayers;
    List<CelNodeHeld> actedOn() =>
        _session.rowSelectionVerbs.celNodesActedOnBy(held);
    // 🗣️F-765-Q2 (유저 2027-01-01): 「누른 폴더는 아무것도 안하는게 기존
    // 규칙에 맞지않나?」 — a folder's line is pressed for nothing. ↩️It took
    // the playhead to its cel.
    void pick() {
      if (node is CelFolder) return;
      // The layer first: what stands on the cel stands on it.
      if (node case CelLayer(:final number)) {
        verbs.standOn(held.row, cel.cel, number);
      }
      _goTo(held, cel);
      _light(_list.standLine(_laid));
    }

    return (
      pick: pick,
      settled: node is CelFolder ? null : settled,
      // After the very pick its tap makes, as a layer's row opens its own.
      menu: (context, press) {
        // What is held with it before the press stands anywhere: a stand
        // lets the selection go.
        final all = actedOn();
        pick();
        return node == null
            ? openCelMenu(
                context,
                press,
                _session,
                on: (laying: face.laying, held: all),
              )
            : openInnerLayerMenu(
                context,
                press,
                _session,
                on: (pressed: held, held: all, node: node),
              );
      },
      openColor: (anchor, ofThePair) => openLayerColorWindow(
        anchor,
        innerLayerColorHand(verbs, laying: face.laying, held: actedOn()),
        ofThePair,
      ),
      doubleClick: (context) {
        if (node == null) {
          return () => unawaited(nameCelStoodOn(context, _session));
        }
        final on = (pressed: held, held: actedOn(), node: node);
        return () => unawaited(renameInnerLayer(context, _session, on: on));
      },
      show: (laid) => verbs.showLaid(actedOn(), laid),
      lay: (laid) => verbs.lay(actedOn(), laid),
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
          node?.labelIn(AppText.strings) ?? _list.nameOf(layer, cel),
      laying: node?.laying ?? layers.laying,
      hiddenAbove: celEyeShutOver(layers, held.at),
      passes: node == null && _list.passesAt(layer, cel.at),
      twirl: _twirlOf(held, node),
    );
  }

  /// The twirl of a cel, over its layers, and of a folder inside one.
  ({bool open, VoidCallback turn})? _twirlOf(
    CelNodeHeld held,
    CelLayerNode? node,
  ) {
    final shut = _session.panelViews.shutInnerLayers;
    return switch (node) {
      CelLayer() => null,
      CelFolder(:final collapsed) => (
        open: !collapsed,
        turn: () {
          _session.celLayers.turn(held, collapsed: !collapsed);
          _foldInto(
            CelNodeRowAddress(held),
            (it) =>
                it.row == held.row &&
                it.cel == held.cel &&
                it.at.length > held.at.length &&
                celPlaceIsIn(it.at, held.at),
          );
        },
      ),
      null => (
        open: !shut.value.contains(_session.celOf(held)),
        turn: () {
          final cel = _session.celOf(held);
          setState(() => shut.value = toggledSet(shut.value, cel));
          _foldInto(
            CelNodeRowAddress(held),
            (it) => it.at.isNotEmpty && _session.celOf(it) == cel,
          );
        },
      ),
    };
  }

  /// What [line] is of, wherever it stands: a row by its address, as its drag
  /// takes its pin, and by that of its row a line of no cel.
  SelectableRowAddress _keyOf(LayerPanelLine line) =>
      switch ((line.cel, line.at)) {
        (final shown?, final at?) => CelNodeRowAddress((
          row: _laid.rows[line.row].layer.id,
          cel: shown.cel,
          at: at,
        )),
        _ => _laid.rows[line.row].address,
      };

  /// What tells [line] from every other: a line of no cel has its row's key.
  Object _idOf(LayerPanelLine line) => switch (line) {
    (row: _, cel: null, at: _?) => (none: _keyOf(line)),
    _ => _keyOf(line),
  };

  /// The lines in the window, each where it stands.
  Widget _windowedLines(LayerControlsRowGrid grid, RowBerthMap berths) =>
      Stack(
        children: [
          for (final index in _window())
            if (_laid.lines[index] case final line)
              Positioned(
                key: line.at == null
                    ? berths.keyOf(_laid.rows[line.row])
                    : ValueKey<Object>(_idOf(line)),
                left: 0,
                right: 0,
                top: _laid.lineEdges.startOf(index),
                height: _laid.lineEdges.extentOf(index),
                child: switch ((line.cel, line.at)) {
                  (_, null) => _kept.layerRow(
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
                  (final cel?, final at?) => _celRow(grid, index, cel, at),
                  (null, _) => _noCelRow(grid, index),
                },
              ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (_session.activeCutOrNull == null) {
      _laid = layLayerPanel(const [], extent: 0, under: (_) => []);
      _letGoOfTheGone();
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
    _celsListed = _list.celsStoodOn(_laid);
    _light(_list.standLine(_laid));
    _letGoOfTheGone();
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
          has: _list.listsUnder,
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
            ),
          );
          return SingleChildScrollView(
            controller: controller,
            child: SizedBox(
              height: _laid.lineEdges.total,
              child: _berths.counting(
                InnerLayersCarried(
                  carry: _carry,
                  extent: _laid.lineEdges.extentOf(0),
                  namesAt: widget._namesAt,
                  child: _swept(grid, berths, constraints),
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
    return RailColumnSwipe<LayerPanelLine>(
      axis: Axis.vertical,
      columns: _sweptColumns(
        timelineSwipeColumns(
          hooks: timelineRailSwipeHooks(hooks, grid.layers),
        ),
      ),
      rowsIn: (from, to) => railRowsAlong(
        from: from,
        to: to,
        edges: laid.lineEdges,
        built: TimelineVisibleRange(
          startIndex: 0,
          endIndexExclusive: laid.lines.length,
        ),
        rowAt: (index) => (
          row: laid.lines[index],
          id: _idOf(laid.lines[index]),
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
                  rows: [for (final line in laid.lines) _keyOf(line)],
                  edges: laid.lineEdges,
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

  /// The columns of the rail's rows, swept over every line: a layer's row
  /// turns what it turns on the timeline, a line under it its own button's
  /// ([layerCelButtonIn]) — 🗣️F-759 (유저 2027-01-01): 「비지블버튼같은거도
  /// 드래그해서 여러개 일괄조작같은거 타임라인패널에서 쓰던거 그대로」.
  List<RailToggleColumn<LayerPanelLine>> _sweptColumns(
    List<RailToggleColumn<TimelineDisplayRow>> ofRows,
  ) => [
    for (final (:column, :valueOf, :toggle) in ofRows)
      (
        column: column,
        valueOf: (line) => line.at == null
            ? valueOf(_laid.rows[line.row])
            : _buttonOf(line, column)?.on,
        toggle: (line) => line.at == null
            ? toggle(_laid.rows[line.row])
            : _buttonOf(line, column)?.turn(),
      ),
  ];

  /// The button [line] has in [column], as the document has it now: a sweep
  /// asks before the panel is built again.
  ({bool on, VoidCallback turn})? _buttonOf(
    LayerPanelLine line,
    Object column,
  ) {
    final layer = _session.layerById(_laid.rows[line.row].layer.id);
    final (row: _, :cel, :at) = line;
    if (layer == null ||
        cel == null ||
        at == null ||
        column is! RailSwipeColumn) {
      return null;
    }
    final held = (row: layer.id, cel: cel.cel, at: at);
    return layerCelButtonIn(
      column,
      _faceOf(layer, cel, held),
      (laid) => _session.celLayers.lay([held], laid),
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
