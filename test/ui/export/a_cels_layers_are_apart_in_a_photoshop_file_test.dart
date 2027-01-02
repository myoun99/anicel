import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/ui/export/export_cel_layer_rows.dart';
import 'package:anicel/src/ui/export/still_image_encoders.dart';

/// A cel's Photoshop document holds the layers inside the cel apart (유저
/// 2026-12-29, card a-cel-holds-layers-of-its-own), as the cel lays them.
void main() {
  const normal = LayerBlendMode.normal;
  const multiply = LayerBlendMode.multiply;
  const through = LayerBlendMode.passThrough;

  CelLaying lay({
    double opacity = 1,
    LayerBlendMode blend = normal,
    bool visible = true,
    bool clips = false,
    LayerColor? color,
  }) => (
    opacity: opacity,
    blendMode: blend,
    isVisible: visible,
    clipsToBelow: clips,
    layerColor: color,
  );
  const color = LayerColor(main: 0xFF0000FF, sub: 0xFFFFFFFF);

  late List<CelLayers> drawn;
  setUp(() => drawn = []);

  ExportLayerNode rowOf(
    CelLayers layers, {
    double opacity = 1,
    LayerBlendMode blend = normal,
    bool throughAChain = false,
  }) => celRowApart(
    (
      name: 'A',
      opacity: opacity,
      blendMode: blend,
      visible: true,
      clipped: false,
      throughAChain: throughAChain,
    ),
    layers,
    nameOf: (node) => switch (node) {
      CelLayer(:final number) => '$number',
      CelFolder() => 'folder',
    },
    draw: (held) async {
      drawn.add(held);
      return (pixels: Uint8List(4), width: 1, height: 1, channels: 4);
    },
  );

  /// [node] and what is in it, as words.
  String said(ExportLayerNode node) {
    final how = [
      node.name,
      if (node.opacity != 1) '${node.opacity}',
      if (node.blendMode != normal) node.blendMode.name,
      if (!node.visible) 'hidden',
      if (node.clipped) 'clipped',
    ].join(' ');
    return switch (node) {
      ExportLayerRow() => how,
      ExportLayerFolder(:final children) =>
        '$how[${children.map(said).join(', ')}]',
    };
  }

  final two = CelLayers(
    nodes: [
      CelLayer.first,
      CelLayer(number: 2, laying: lay(opacity: 0.5, blend: multiply)),
    ],
  );

  test('a cel of one plain layer is one row, as it was', () {
    expect(said(rowOf(CelLayers.plain)), 'A');
  });

  test('each layer of a cel is a row in a folder of its row', () {
    expect(said(rowOf(two)), 'A passThrough[1, 2 0.5 multiply]');
  });

  test('the row passes them through at a strength too, and lays them as one '
      'picture where it has a blend', () {
    expect(
      said(rowOf(two, opacity: 0.5)),
      'A 0.5 passThrough[1, 2 0.5 multiply]',
    );
    expect(
      said(rowOf(two, blend: multiply)),
      'A multiply[1, 2 0.5 multiply]',
    );
  });

  test("a folder, an eye and a clip of the cel are the file's", () {
    final layers = CelLayers(
      nodes: [
        CelFolder(
          nodes: [
            CelLayer.first,
            CelLayer(number: 2, laying: lay(clips: true)),
          ],
          laying: lay(blend: through),
        ),
        CelFolder(nodes: const [CelLayer(number: 3)], laying: lay()),
        CelFolder(
          nodes: const [CelLayer(number: 5)],
          laying: lay(opacity: 0.5, blend: through),
        ),
        CelLayer(number: 4, laying: lay(visible: false)),
      ],
    );
    expect(
      said(rowOf(layers)),
      'A passThrough[folder passThrough[1, 2 clipped], folder[3], '
          'folder 0.5 passThrough[5], 4 hidden]',
    );
  });

  test("the cel's own box stands between the row and its layers where it "
      'says anything', () {
    CelLayers held(CelLaying laying) =>
        CelLayers(nodes: two.nodes, laying: laying);
    expect(
      said(rowOf(held(lay(opacity: 0.5)))),
      'A passThrough[A 0.5 passThrough[1, 2 0.5 multiply]]',
    );
    expect(
      said(rowOf(held(lay(visible: false)))),
      'A passThrough[A passThrough hidden[1, 2 0.5 multiply]]',
    );
    expect(
      said(rowOf(held(lay(blend: multiply)))),
      'A passThrough[A multiply[1, 2 0.5 multiply]]',
    );
  });

  test('what a file cannot say over a folder makes it one picture: a chain, '
      'and a colour', () {
    expect(said(rowOf(two, throughAChain: true)), 'A');
    expect(
      said(rowOf(CelLayers(nodes: two.nodes, laying: lay(color: color)))),
      'A',
    );
    final colouredFolder = CelLayers(
      nodes: [
        CelFolder(
          nodes: two.nodes,
          laying: lay(opacity: 0.5, blend: through, color: color),
        ),
      ],
    );
    expect(said(rowOf(colouredFolder)), 'A passThrough[folder 0.5]');
  });

  test('a layer is drawn by itself, whole and in its colour', () async {
    final layers = CelLayers(
      nodes: [
        CelLayer.first,
        CelLayer(
          number: 2,
          laying: lay(
            opacity: 0.5,
            blend: multiply,
            visible: false,
            clips: true,
            color: color,
          ),
        ),
      ],
    );
    final folder = rowOf(layers) as ExportLayerFolder;
    await (folder.children.last as ExportLayerRow).draw();
    expect(drawn.single.nodes, [
      CelLayer(number: 2, laying: lay(color: color)),
    ]);
  });
}
