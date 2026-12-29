import 'dart:convert';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-cel-holds-layers-of-its-own (유저 2026-12-29): a cel's layers go
/// into its file with it, and come back as they were.
void main() {
  Frame cel([CelLayers? layers]) =>
      Frame(id: const FrameId('a'), duration: 1, name: '1', layers: layers);

  Frame written(Frame frame) => Frame.fromJson(
    jsonDecode(jsonEncode(frame.toJson())) as Map<String, dynamic>,
  );

  test('every layer, folder and laying comes back as it was', () {
    final layers = CelLayers(
      nodes: [
        CelFolder(
          nodes: const [
            CelLayer(number: 3, name: '선화'),
            CelLayer(
              number: 1,
              laying: (
                opacity: 0.25,
                blendMode: LayerBlendMode.multiply,
                isVisible: false,
                clipsToBelow: true,
                layerColor: LayerColor(
                  main: 0xFFFF0000,
                  sub: 0xFF00FF00,
                  isOn: false,
                ),
              ),
            ),
          ],
          name: '머리',
          collapsed: true,
          laying: (
            opacity: 0.5,
            blendMode: LayerBlendMode.passThrough,
            isVisible: true,
            clipsToBelow: false,
            layerColor: const LayerColor(main: 0xFF0000FF),
          ),
        ),
        const CelLayer(number: 7),
      ],
      laying: (
        opacity: 0.75,
        blendMode: LayerBlendMode.screen,
        isVisible: false,
        clipsToBelow: false,
        layerColor: null,
      ),
    );

    expect(written(cel(layers)), cel(layers));
  });

  test('a cel holding no layer at all comes back holding none', () {
    final empty = cel(CelLayers(nodes: const []));

    expect(written(empty).layers.nodes, isEmpty);
  });

  test('🚨a cel as it is born writes nothing of it — whatever was made in '
      'it and deleted since', () {
    final plain = cel().toJson();

    expect(plain.keys, isNot(contains('inner')));
    expect(
      cel(CelLayers(nodes: const [CelLayer.first], made: 4)).toJson(),
      plain,
    );
  });

  test('one plain layer in a cel that is not laid plainly is written', () {
    final faint = cel(
      CelLayers(
        nodes: const [CelLayer.first],
        laying: (
          opacity: 0.5,
          blendMode: LayerBlendMode.normal,
          isVisible: true,
          clipsToBelow: false,
          layerColor: null,
        ),
      ),
    );

    expect(written(faint).layers.laying.opacity, 0.5);
  });

  test('what each thing leaves at its default is not written', () {
    expect(
      cel(CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]))
          .toJson()['inner'],
      {
        'layers': [
          {'n': 1},
          {'n': 2},
        ],
      },
    );
  });

  test('a thing this build has no word for is passed over', () {
    final read = CelLayers.fromJson({
      'layers': [
        {'n': 2},
        {'star': 5},
      ],
    });

    expect(read.nodes, const [CelLayer(number: 2)]);
  });
}
