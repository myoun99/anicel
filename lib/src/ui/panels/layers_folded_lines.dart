import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/attached_layer_resolve.dart' show AttachStands;
import '../../models/cel_layers_edited.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../editor_session_manager.dart';
import '../session/tab_rail_wiring.dart';
import '../timeline/collapsed_row_overlay.dart' show FoldedOverArtwork;
import '../timeline/held_row_pin.dart';
import '../timeline/layer_controls_row_facts.dart';
import '../timeline/property_lane_model.dart' show TimelineDisplayRow;
import '../timeline/rail_eyes.dart';
import '../timeline/row_picture.dart' show RowPictures;
import '../widgets/content_scrollbar.dart';
import 'inner_layer_carry.dart';
import 'layer_cel_lines.dart';
import 'layer_panel_lines.dart';
import 'layers_panel.dart';
import 'layers_panel_view.dart';

/// The layer panel folded: the cel stood on and, under it, the layer stood
/// on inside that — 🗣️F-771 (유저 2027-01-01): 「레이어패널에도 접힘
/// 오버레이 ui 추가. 셀박스/현 서있는 레이어 이렇게 2단구성으로」.
///
/// The open panel's own lines ([LayerCelLines]), at its own height and where
/// it lays them, seen through the glass every folded row is
/// ([FoldedOverArtwork]). Two lines always: where the row stood on shows no
/// cel their place is there all the same (관제 2027-01-01, by F-763's law).
class LayersFoldedLines extends StatefulWidget {
  const LayersFoldedLines({
    super.key,
    required this.session,
    required this.rail,
    required this.view,
    this.innerPictures,
  });

  final EditorSessionManager session;
  final TabRailWiring rail;
  final LayersPanelView view;
  final RowPictures Function(int number)? innerPictures;

  static double heightIn(BuildContext context, LayersPanelView view) =>
      layersPanelLineExtentIn(context, view) * 2;

  @override
  State<LayersFoldedLines> createState() => _LayersFoldedLinesState();
}

class _LayersFoldedLinesState extends State<LayersFoldedLines> {
  EditorSessionManager get _session => widget.session;

  late final Listenable _celMoves = celStandMovesIn(_session);

  late final InnerLayerCarry _carry = InnerLayerCarry(
    _session,
    standing: () => _session.standing.timelineStandingRow,
    // No hand takes a line off this one.
    letGo: (_, _) {},
  );

  /// The panel's lines, to no hand: the glass lets every press through.
  late final LayerCelLines _lines = LayerCelLines(
    _session,
    list: () => _list,
    laid: () => _laid,
    carry: _carry,
    pin: HeldRowPin(),
    moves: _celMoves,
    innerPictures: () => widget.innerPictures,
    relist: (_) {},
    light: () {},
    chromeless: true,
  );

  /// The one cel is the one stood on, whatever the open panel lists.
  LayerPanelList get _list =>
      LayerPanelList(_session, widget.view.copyWith(allCels: false));

  LayerPanelLaid _laid = layLayerPanel(const [], extent: 0, under: (_) => []);

  /// What was stood on as the lines were last built.
  ({LayerId? layer, FrameId? cel, int? inner})? _builtOn;

  @override
  void initState() {
    super.initState();
    _celMoves.addListener(_stoodElsewhere);
  }

  @override
  void dispose() {
    _celMoves.removeListener(_stoodElsewhere);
    _carry.dispose();
    super.dispose();
  }

  void _stoodElsewhere() {
    // A run's playhead turns no line, as it turns none of the open panel's.
    if (_session.playbackRig.playback.isActive) return;
    if (_list.standNow() != _builtOn) setState(() {});
  }

  /// The cel [layer] stands on and the layer stood on in it, as many of the
  /// two as there are.
  List<LayerPanelLine> _linesOf(Layer layer) {
    final cel = _list.celsOf(layer).firstOrNull;
    final frame = cel == null ? null : layer.frameById(cel.cel);
    final inner = frame?.layers.placeOf(
      _session.standingCelLayers.numberIn(layer.id, frame),
    );
    return [
      (row: 0, cel: cel, at: const []),
      if (inner != null) (row: 0, cel: cel, at: inner),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _builtOn = _list.standNow();
    final extent = layersPanelLineExtentIn(context, widget.view);
    final layer = switch (_session.activeLayerId) {
      final id? => _session.layerById(id),
      null => null,
    };
    _laid = layLayerPanel(
      [if (layer != null) TimelineDisplayRow.layer(layer, layerIndex: 0)],
      extent: extent,
      under: (_) => _linesOf(layer!),
    );
    final layers = _session.layers;
    final attach = AttachStands.of(layers);
    return FoldedOverArtwork(
      height: LayersFoldedLines.heightIn(context, widget.view),
      child: RailEyes.forLayers(
        layers,
        stack: layers,
        groups: attach.groups,
        // The scrollbar's lane is the open panel's, and its columns stand
        // short of it.
        child: Padding(
          padding: EdgeInsets.only(right: ContentScrollbar.laneIn(context)),
          child: LayoutBuilder(
            builder: (context, constraints) => _asWideAsItNeeds(
              context,
              constraints.maxWidth,
              (width) => _stood(_gridIn(context, attach, width), extent),
            ),
          ),
        ),
      ),
    );
  }

  /// [lines] over [room], or as wide as the panel's rows need where that is
  /// less: cut at the edge, as the open panel's are.
  Widget _asWideAsItNeeds(
    BuildContext context,
    double room,
    Widget Function(double width) lines,
  ) {
    final width = math.max(
      room,
      LayersPanel.minContentWidthIn(context, widget.view) -
          ContentScrollbar.laneIn(context),
    );
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: width,
        maxWidth: width,
        child: lines(width),
      ),
    );
  }

  LayerControlsRowGrid _gridIn(
    BuildContext context,
    AttachStands attach,
    double width,
  ) => _list.gridIn(
    context,
    widget.rail.rows(context, (
      lanesOf: (_) => const [],
      rowDragHooks: _carry.hooks,
      chooseReferenceFile: null,
      transformOptions: null,
      attach: attach,
      under: null,
      bigRows: false,
    )),
    width,
  );

  Widget _stood(LayerControlsRowGrid grid, double extent) => Column(
    children: [
      for (var index = 1; index < 3; index += 1)
        SizedBox(
          height: extent,
          child: switch (_laid.lines.elementAtOrNull(index)) {
            (row: _, :final cel?, :final at?) => _lines.row(
              grid,
              index,
              cel,
              at,
            ),
            (row: _, cel: null, at: _) => _lines.noCelRow(grid, index),
            _ => null,
          },
        ),
    ],
  );
}
