import '../../models/cel_layers.dart';
import '../../models/layer_blend_mode.dart';
import '../../services/media/still_file_writing.dart' show StillPixels;
import 'still_image_encoders.dart';

/// How a layered file lays a row of a cel by its own strength and blend, and
/// whether the row lays more over the cel than those ([throughAChain]).
typedef CelRowLaid = ({
  String name,
  double opacity,
  LayerBlendMode blendMode,
  bool visible,
  bool clipped,
  bool throughAChain,
});

/// A row's cel of [layers] as a layered file keeps it: one picture where it
/// holds one plain layer, else a folder of the row's with each of them in
/// it, as the cel has them (🗣️유저 2026-12-29, card
/// a-cel-holds-layers-of-its-own: a cel's PSD holds its layers apart).
///
/// One picture still where the row lays more over them than a strength and
/// a blend, or the cel shows in a colour: a file cannot
/// say a chain or a colour over a folder, and the picture is what the app
/// shows.
///
/// [draw] draws the cel holding what it is handed instead of its own.
ExportLayerNode celRowApart(
  CelRowLaid row,
  CelLayers layers, {
  required String Function(CelLayerNode node) nameOf,
  required Future<StillPixels> Function(CelLayers held) draw,
}) {
  final laying = layers.laying;
  if (layers.isPlain || row.throughAChain || _isColoured(laying)) {
    return ExportLayerRow(
      name: row.name,
      opacity: row.opacity,
      blendMode: row.blendMode,
      visible: row.visible,
      clipped: row.clipped,
      draw: () => draw(layers),
    );
  }
  final apart = _Apart(nameOf, draw);
  final held = apart.rowsOf(layers.nodes);
  final alone =
      _passes(laying, asACel: true) && laying.opacity >= 1 && laying.isVisible;
  return ExportLayerFolder(
    name: row.name,
    opacity: row.opacity,
    blendMode: row.blendMode == LayerBlendMode.normal
        ? LayerBlendMode.passThrough
        : row.blendMode,
    visible: row.visible,
    clipped: row.clipped,
    children: alone
        ? held
        : [
            // The cel's own box, between the row and what it holds.
            ExportLayerFolder(
              name: row.name,
              opacity: laying.opacity,
              blendMode: _passes(laying, asACel: true)
                  ? LayerBlendMode.passThrough
                  : _isolating(laying.blendMode),
              visible: laying.isVisible,
              children: held,
            ),
          ],
  );
}

final class _Apart {
  const _Apart(this.nameOf, this.draw);

  final String Function(CelLayerNode node) nameOf;
  final Future<StillPixels> Function(CelLayers held) draw;

  List<ExportLayerNode> rowsOf(List<CelLayerNode> nodes) => [
    for (final node in nodes)
      switch (node) {
        CelFolder(:final nodes, :final laying) when !_isColoured(laying) =>
          ExportLayerFolder(
            name: nameOf(node),
            opacity: laying.opacity,
            blendMode: _passes(laying)
                ? LayerBlendMode.passThrough
                : _isolating(laying.blendMode),
            visible: laying.isVisible,
            clipped: laying.clipsToBelow,
            children: rowsOf(nodes),
          ),
        _ => ExportLayerRow(
          name: nameOf(node),
          opacity: node.laying.opacity,
          blendMode: _isolating(node.laying.blendMode),
          visible: node.laying.isVisible,
          clipped: node.laying.clipsToBelow,
          draw: () => draw(CelLayers(nodes: [_inItsColorAlone(node)])),
        ),
      },
  ];

  /// [node] shown whole and in no blend, cut by nothing, in its colour: the
  /// picture the file lays by the rest.
  static CelLayerNode _inItsColorAlone(CelLayerNode node) {
    final laying = (
      opacity: 1.0,
      blendMode: LayerBlendMode.normal,
      isVisible: true,
      clipsToBelow: false,
      layerColor: node.laying.layerColor,
    );
    return switch (node) {
      CelLayer(:final number) => CelLayer(number: number, laying: laying),
      CelFolder(:final nodes) => CelFolder(nodes: nodes, laying: laying),
    };
  }
}

bool _isColoured(CelLaying laying) => laying.layerColor?.isOn ?? false;

/// Whether what is laid by [laying] leaves what it holds in its place, at
/// whatever strength — Photoshop's Pass Through mixes by it as the app does
/// (`CompositePassing`) —: a cel by the plain blend too (`CelLaid`).
bool _passes(CelLaying laying, {bool asACel = false}) =>
    !laying.blendMode.isolatesGroup ||
    asACel && laying.blendMode == LayerBlendMode.normal;

LayerBlendMode _isolating(LayerBlendMode blend) =>
    blend.isolatesGroup ? blend : LayerBlendMode.normal;
