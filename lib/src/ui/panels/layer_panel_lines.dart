import 'package:flutter/foundation.dart' show listEquals;

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../services/cut_frame_composite_plan.dart'
    show celPassesAt, exposedCelIdAt;
import '../editor_session_manager.dart';
import '../timeline/property_lane_model.dart' show TimelineDisplayRow;
import '../timeline/timeline_cell_exposure_state.dart' show timelineOwnCelAt;
import '../timeline/timeline_row_edges.dart';
import 'layers_panel_view.dart';

/// One line of the layer panel: the [row]th of the timeline's rows; or under
/// it a [cel] of it; or what stands [at] a place in that cel.
typedef LayerPanelLine = ({int row, CelFirstShown? cel, CelNodePlace at});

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
      ..add((row: row, cel: null, at: const []))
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

/// What the layer panel lists under each row of [session] in [view], and
/// which of its lines is stood on.
final class LayerPanelList {
  const LayerPanelList(this.session, this.view);

  final EditorSessionManager session;
  final LayersPanelView view;

  int get _frame => session.playheadCursors.cutFrame.value;

  /// The cels listed under [layer]'s row: a drawing row's, but an image
  /// row's single one, which its own row is.
  List<CelFirstShown> celsOf(Layer layer) =>
      view.allCels && layer.kind.isDrawingCel && !layer.kind.holdsSingleCel
      ? celsFirstShownIn(layer)
      : const [];

  bool isShut(LayerId layer) =>
      session.panelViews.shutCels.value.contains(layer);

  /// The layer stood on and the cel it shows there.
  ({LayerId? layer, FrameId? cel}) standNow() {
    final layer = session.activeLayerId;
    final cut = session.activeCutOrNull;
    return (
      layer: layer,
      cel: layer == null || cut == null
          ? null
          : exposedCelIdAt(cut: cut, layerId: layer, frameIndex: _frame),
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

  /// What a layer's row writes after its name: the cel it stands on, where
  /// the cels are not listed under it.
  String wordOfRow(LayerId id) {
    final layer = session.layerById(id);
    return layer == null || celsOf(layer).isNotEmpty
        ? ''
        : wordAt(layer, _frame);
  }

  /// Whether the layers of [layer]'s cel at [frame] pass through it.
  bool passesAt(Layer layer, int frame) => switch (session.activeCutOrNull) {
    null => false,
    final cut => celPassesAt(cut, layer, frame),
  };

  /// [passesAt] of a layer's own row, where it is the row of its cel.
  bool rowPasses(LayerId id) => switch (session.layerById(id)) {
    final layer? when celsOf(layer).isEmpty => passesAt(layer, _frame),
    _ => false,
  };

  bool standsOn(LayerId layer, CelFirstShown cel) {
    final cut = session.activeCutOrNull;
    return cut != null &&
        exposedCelIdAt(cut: cut, layerId: layer, frameIndex: _frame) == cel.cel;
  }

  /// The cel [layer]'s row stands on, whose layers are listed under it, where
  /// its cels are not ([celsOf]) — however many it holds.
  ///
  /// 🗣️F-758 (유저 2027-01-01): 「기존 1개씩 고정적으로 존재하는 이너레이어가
  /// 표시안되는데, 존재하는건 보여야해. 숨기지말고.」 ↩️A cel of one plain
  /// layer listed none, its row standing for it.
  ///
  /// The row's own cel, and not the one its name is of: ↩️a synced attach
  /// row listed by its base's (검증/서피스 2026-12-31).
  CelFirstShown? boxUnder(Layer layer) => switch (layer.kind.isDrawingCel
      ? timelineOwnCelAt(layer, _frame)
      : null) {
    final cel? when celsOf(layer).isEmpty => (
      cel: cel.id,
      at: _frame,
    ),
    _ => null,
  };

  List<FrameId> boxesNow(LayerPanelLaid laid) => [
    for (final row in laid.rows) ?boxUnder(row.layer)?.cel,
  ];

  List<LayerPanelLine> linesUnder(int row, Layer layer) {
    if (isShut(layer.id)) return const [];
    List<LayerPanelLine> inside(CelFirstShown cel) => [
      if (layer.frameById(cel.cel)?.layers case final layers?
          when !session.panelViews.shutInnerLayers.value.contains(cel.cel))
        for (final at in celPlacesListed(layers)) (row: row, cel: cel, at: at),
    ];
    if (boxUnder(layer) case final box?) return inside(box);
    final cels = celsOf(layer);
    return [
      for (final cel in view.topDown ? cels : cels.reversed) ...[
        (row: row, cel: cel, at: const []),
        ...inside(cel),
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
      if (cel == null ||
          standsOn(layer.id, cel) && _isStoodIn(layer, cel, at)) {
        stood = index;
      }
    }
    return stood;
  }

  /// Whether the layer stood on in [cel] is what stands [at] a place in it,
  /// in a folder there that is shut, or anywhere in the cel where that is
  /// the cel itself.
  bool _isStoodIn(Layer layer, CelFirstShown cel, CelNodePlace at) {
    final frame = layer.frameById(cel.cel);
    if (at.isEmpty || frame == null) return at.isEmpty;
    final number = session.standingCelLayers.numberIn(frame);
    return switch (frame.layers.nodeAt(at)) {
      CelLayer(number: final its) => its == number,
      CelFolder(collapsed: true) => switch (frame.layers.placeOf(number)) {
        final place? =>
          place.length > at.length &&
              listEquals(place.sublist(0, at.length), at),
        null => false,
      },
      _ => false,
    };
  }
}
