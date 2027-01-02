import 'package:flutter/widgets.dart';

import '../../models/attached_layer_resolve.dart' show attachBaseIdOf;
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart'
    show CelNodeRowAddress, SelectableRowAddress;
import '../../services/cut_frame_composite_plan.dart'
    show celPassesAt, exposedCelIdAt;
import '../editor_session_manager.dart';
import '../session/session_roles.dart' show CelPictureKeys;
import '../timeline/layer_controls_row_facts.dart' show LayerControlsRowGrid;
import '../timeline/layer_row_cel.dart' show layerRowExtentWith;
import '../timeline/layer_timeline_display_adapter.dart'
    show horizontalLayerDisplayOrder;
import '../timeline/property_lane_model.dart' show TimelineDisplayRow;
import '../timeline/timeline_cell_exposure_state.dart' show timelineOwnCelAt;
import '../timeline/timeline_grid_hooks.dart' show TimelineGridHooks;
import '../timeline/timeline_grid_metrics.dart' show timelineRailMetricsIn;
import '../timeline/timeline_row_edges.dart';
import 'layers_panel_view.dart';

/// One line of the layer panel: the [row]th of the timeline's rows, [at] no
/// place; or under it a [cel] of it, or what stands [at] a place in that cel.
///
/// 🗣️F-763 (관제 2027-01-01, by the user's law that no UI pops into
/// existence): where the row shows no cel, the line of the one it stands on
/// is there all the same, of no [cel].
typedef LayerPanelLine = ({int row, CelFirstShown? cel, CelNodePlace? at});

/// What one build of the panel lays, read by what turns a pointer into a row
/// between builds and by the window.
typedef LayerPanelLaid = ({
  List<TimelineDisplayRow> rows,
  List<LayerPanelLine> lines,

  /// Where the rows stand along the list — what stands under a layer the
  /// ROOM after its row, which is no row: nothing dragged, swept or selected
  /// down the rows counts one ([TimelineRowSlot.room]).
  TimelineRowEdges rowEdges,

  /// Where every line stands: what the window is cut from.
  TimelineRowEdges lineEdges,
});

/// What the lines of a build are called.
extension LayerPanelLineNames on LayerPanelLaid {
  /// What [line] is of, wherever it stands: a row by its address, as its drag
  /// takes its pin, and by that of its row a line of no cel.
  SelectableRowAddress keyOf(LayerPanelLine line) =>
      switch ((line.cel, line.at)) {
        (final shown?, final at?) => CelNodeRowAddress((
          row: rows[line.row].layer.id,
          cel: shown.cel,
          at: at,
        )),
        _ => rows[line.row].address,
      };

  /// What tells [line] from every other: a line of no cel has its row's key.
  Object idOf(LayerPanelLine line) => switch (line) {
    (row: _, cel: null, at: _?) => (none: keyOf(line)),
    _ => keyOf(line),
  };
}

/// [rows], each [extent] tall with the lines [under] it as tall.
LayerPanelLaid layLayerPanel(
  List<TimelineDisplayRow> rows, {
  required double extent,
  required List<LayerPanelLine> Function(int row) under,
}) {
  final lines = <LayerPanelLine>[];
  final slots = <TimelineRowSlot>[];
  for (var row = 0; row < rows.length; row += 1) {
    final its = under(row);
    lines
      ..add((row: row, cel: null, at: null))
      ..addAll(its);
    slots.add((extent: extent, room: extent * its.length, joinsNext: false));
  }
  return (
    rows: rows,
    lines: lines,
    rowEdges: TimelineRowEdges(slots),
    lineEdges: TimelineRowEdges.uniform(lines.length, extent),
  );
}

/// The places in [layers] the panel lists, the topmost first — none in a
/// folder that is shut.
///
/// Top down whatever way the cels are listed: a stack reads as it lies, as
/// the rows of a cut do.
List<CelNodePlace> celPlacesListed(CelLayers layers) {
  final places = <CelNodePlace>[];
  void list(List<CelLayerNode> nodes, CelNodePlace inside) {
    for (var at = nodes.length - 1; at >= 0; at -= 1) {
      final place = [...inside, at];
      places.add(place);
      if (nodes[at] case CelFolder(:final nodes, collapsed: false)) {
        list(nodes, place);
      }
    }
  }

  list(layers.nodes, const []);
  return places;
}

/// How tall every line of the layer panel stands in [view], open or folded.
double layersPanelLineExtentIn(BuildContext context, LayersPanelView view) =>
    layerRowExtentWith(
      view.pictures.height,
      line: timelineRailMetricsIn(context).layerRowHeight,
    );

/// What moves the cel a row of [session] stands on — the playhead and the
/// document — and what a stroke on an empty one turns: its name's ink.
Listenable celStandMovesIn(EditorSessionManager session) => Listenable.merge([
  session,
  session.playheadCursors.cutFrame,
  session.standing.activeLayerListenable,
  session.layerStack.celTintRevision,
  // A run turns no list, and the playhead stands where it left it before it
  // has ended: its end turns it. ↩️Nothing did, and a film played within one
  // cut left the cel of the frame it began on.
  session.playbackRig.playback.isActiveListenable,
]);

/// What the layer panel lists under each row of [session] in [view], and
/// which of its lines is stood on.
final class LayerPanelList {
  const LayerPanelList(this.session, this.view);

  final EditorSessionManager session;
  final LayersPanelView view;

  int get _frame => session.playheadCursors.cutFrame.value;

  /// What the panel's rows are laid by, [width] wide.
  LayerControlsRowGrid gridIn(
    BuildContext context,
    TimelineGridHooks hooks,
    double width,
  ) {
    final rail = timelineRailMetricsIn(context);
    return (
      hooks: hooks,
      layers: horizontalLayerDisplayOrder(session.layers),
      metrics: rail.copyWith(
        layerRowHeight: layersPanelLineExtentIn(context, view),
        layerControlsWidth: width + rail.sectionLabelGutterWidth,
      ),
      axis: Axis.horizontal,
      keyPrefix: 'layers',
      mainExtent: null,
      cel: (
        pictureHeight: view.pictures.height,
        twoLines: view.pictures.twoLines,
      ),
    );
  }

  /// The rows listed of [rows], the timeline's: every one, or the one stood
  /// on — whatever kind it is, and where a shut folder hides it too, as the
  /// folded panel has it.
  List<TimelineDisplayRow> rowsOf(List<TimelineDisplayRow> rows) {
    if (view.allLayers) return rows;
    final stood = session.activeLayerId;
    final alone = [
      for (final row in rows)
        if (row.layer.id == stood) row,
    ];
    final layer = stood == null ? null : session.layerById(stood);
    return alone.isEmpty && layer != null
        ? [TimelineDisplayRow.layer(layer, layerIndex: 0)]
        : alone;
  }

  /// The cels listed under [layer]'s row, each a line of its own over the
  /// layers inside it: every one it shows, or the one it stands on.
  ///
  /// 🗣️F-763 (유저 2027-01-01): 「지금셀보기든 뭐든, 행 박스, 그 아래 현재 셀
  /// 박스, 이너레이어 이 구조가 되도록 … 이걸 기본 구조로」 — the two views
  /// differ in how many cels they list, and in nothing else. ↩️The one a row
  /// stood on had no line, its row standing for it, and an image row's single
  /// one had none in either.
  List<CelFirstShown> celsOf(Layer layer) => !layer.kind.isDrawingCel
      ? const []
      : view.allCels
      ? celsFirstShownIn(layer)
      : [?_celStoodOnIn(layer)];

  /// The row's own cel, and not the one its name is of: ↩️a synced attach
  /// row listed by its base's (검증/서피스 2026-12-31).
  CelFirstShown? _celStoodOnIn(Layer layer) =>
      switch (timelineOwnCelAt(layer, _frame)) {
        final cel? => (cel: cel.id, at: _frame),
        null => null,
      };

  bool isShut(LayerId layer) =>
      session.panelViews.shutCels.value.contains(layer);

  /// The layer stood on, the cel it shows there and the number of the layer
  /// stood on in that.
  ({LayerId? layer, FrameId? cel, int? inner}) standNow() {
    final layer = session.activeLayerId;
    final cut = session.activeCutOrNull;
    final cel = layer == null || cut == null
        ? null
        : exposedCelIdAt(cut: cut, layerId: layer, frameIndex: _frame);
    final frame = cel == null ? null : cut?.layers.byId(layer!)?.frameById(cel);
    return (
      layer: layer,
      cel: cel,
      inner: frame == null
          ? null
          : session.standingCelLayers.numberIn(layer!, frame),
    );
  }

  /// The name [layer]'s block at [frame] writes — none where the row shows
  /// no cel; a synced attach row's is its base's.
  String wordAt(Layer layer, int frame) => switch (layer.kind.isDrawingCel
      ? session.frameVerbs.celForLayer(layer, frame)
      : null) {
    null => '',
    final cel => celNumberOrMark(cel, kind: layer.kind),
  };

  /// What [cel] of [layer] is called: its base's name and the cel's, as its
  /// file is filed (`_CelBundle.filedAs`) — 🗣️F-763 (유저 2027-01-01):
  /// 「어태치행의 셀박스 … 이름은 기준행 따라가니까 기준행 셀박스대로 A7이
  /// 되야할거같은데」, as H88 has it of the export (「기준레이어 이름
  /// 따라가도록. 즉 A3」), whether the attach row is synced or free.
  String nameOf(Layer layer, CelFirstShown cel) {
    final base = session.layerById(attachBaseIdOf(layer)) ?? layer;
    return '${base.name}${wordAt(layer, cel.at)}';
  }

  /// Whether the layers of [layer]'s cel at [frame] pass through it.
  bool passesAt(Layer layer, int frame) => switch (session.activeCutOrNull) {
    null => false,
    final cut => celPassesAt(cut, layer, frame),
  };

  bool standsOn(LayerId layer, CelFirstShown cel) {
    final cut = session.activeCutOrNull;
    return cut != null &&
        exposedCelIdAt(cut: cut, layerId: layer, frameIndex: _frame) == cel.cel;
  }

  /// Whether [layer] lists anything under its row, its twirl shut or not.
  bool listsUnder(Layer layer) =>
      layer.kind.isDrawingCel && !view.allCels || celsOf(layer).isNotEmpty;

  /// The cels [laid] lists that the playhead alone turns: those stood on.
  List<FrameId> celsStoodOn(LayerPanelLaid laid) => view.allCels
      ? const []
      : [
          for (final row in laid.rows)
            for (final (:cel, at: _) in celsOf(row.layer)) cel,
        ];

  /// The lines under [layer]'s row: its cels, each over the layers inside
  /// it, however many it holds — 🗣️F-758 (유저 2027-01-01): 「기존 1개씩
  /// 고정적으로 존재하는 이너레이어가 표시안되는데, 존재하는건 보여야해.
  /// 숨기지말고.」 ↩️A cel of one plain layer listed none, standing for it.
  List<LayerPanelLine> linesUnder(int row, Layer layer) {
    if (isShut(layer.id)) return const [];
    final shut = session.panelViews.shutInnerLayers.value;
    final cels = celsOf(layer);
    if (cels.isEmpty && listsUnder(layer)) {
      return [(row: row, cel: null, at: const [])];
    }
    return [
      for (final cel in view.topDown ? cels : cels.reversed) ...[
        (row: row, cel: cel, at: const []),
        if (layer.frameById(cel.cel)?.layers case final layers?
            when !shut.contains(
              session.celOf((row: layer.id, cel: cel.cel, at: const [])),
            ))
          for (final at in celPlacesListed(layers))
            (row: row, cel: cel, at: at),
      ],
    ];
  }

  /// The line stood on: of the active layer's, the layer inside the cel it
  /// stands on, or the shut folder that one is in; the cel's own line where
  /// neither has one, and the layer's row where the cel has none.
  int standLine(LayerPanelLaid laid) {
    final active = session.activeLayerId;
    var stood = -1;
    for (var index = 0; index < laid.lines.length; index += 1) {
      final (:row, :cel, :at) = laid.lines[index];
      final layer = laid.rows[row].layer;
      if (layer.id != active) continue;
      if (at == null ||
          cel != null &&
              standsOn(layer.id, cel) &&
              _isStoodIn(layer, cel, at)) {
        stood = index;
      }
    }
    return stood;
  }

  /// Whether what is stood on in [cel] is what stands [at] a place in it, or
  /// is in a folder there that is shut, or anywhere in the cel where that is
  /// the cel itself.
  bool _isStoodIn(Layer layer, CelFirstShown cel, CelNodePlace at) {
    final frame = layer.frameById(cel.cel);
    if (at.isEmpty || frame == null) return at.isEmpty;
    final place = frame.layers.placeOf(
      session.standingCelLayers.numberIn(layer.id, frame),
    );
    return place != null &&
        celPlaceIsIn(place, at) &&
        switch (frame.layers.nodeAt(at)) {
          CelFolder(:final collapsed) => collapsed,
          _ => true,
        };
  }
}
