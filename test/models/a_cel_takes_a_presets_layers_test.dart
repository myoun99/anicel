import 'dart:math' show max;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layer_preset.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_from_a_preset.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';

/// 🗣️유저 2026-12-31 (card a-cel-holds-layers-of-its-own): 「없는 이름만
/// 더한다」 — what a cel comes to hold of a preset's layers, and where.
void main() {
  String words(CelLayerNode node) =>
      node.name ??
      switch (node) {
        CelLayer(:final number) => 'Layer $number',
        CelFolder() => 'Folder',
      };

  const multiply = (
    opacity: 0.5,
    blendMode: LayerBlendMode.multiply,
    isVisible: true,
    clipsToBelow: true,
    layerColor: null,
  );

  CelLayer layer(int number, [String? name, CelLaying laying = laidPlain]) =>
      CelLayer(number: number, name: name, laying: laying);

  CelLayers cel(List<CelLayerNode> nodes) => CelLayers(nodes: nodes);

  /// What stands in [layers] as a person reads it, the lowest first.
  Object read(CelLayers layers) {
    List<Object> of(List<CelLayerNode> nodes) => [
      for (final node in nodes)
        switch (node) {
          CelLayer() => words(node),
          CelFolder(:final nodes) => {words(node): of(nodes)},
        },
    ];
    return of(layers.nodes);
  }

  final preset = cel([
    layer(1, 'paint'),
    layer(2, 'shadow', multiply),
    layer(3, 'light'),
    layer(4, 'lines'),
  ]);

  /// [preset] put on a cel holding [onto], [used] the last number a layer of
  /// it was given.
  CelLayers put(
    CelLayers preset,
    CelLayers onto, {
    bool asBorn = false,
    int? used,
  }) {
    var last =
        used ??
        [for (final layer in onto.layers) layer.number].reduce(max);
    return onto.withThoseOf(
      preset,
      asBorn: asBorn,
      numbered: () => last += 1,
      nameOf: words,
    );
  }

  test('🎯a cel as it is born holds the preset\'s in the stead of its one '
      'layer, the lowest under the picture it was born with', () {
    final got = put(preset, CelLayers.plain, asBorn: true);
    expect(got.nodes, preset.nodes);
  });

  test('one whose others were taken out hands out no number twice', () {
    final got = put(preset, cel([layer(1)]), asBorn: true, used: 3);
    expect([for (final layer in got.layers) layer.number], [1, 4, 5, 6]);
  });

  test('🎯only those of no name in it yet, each where the preset has it — '
      'and what stood there stands as it stood', () {
    final held = cel([
      layer(2, 'lines', multiply),
      layer(5, 'rough'),
      layer(7, 'paint'),
    ]);
    final got = put(preset, held);
    // Over the paint it stands over in the preset, one over the other.
    expect(read(got), ['lines', 'rough', 'paint', 'shadow', 'light']);
    expect(got.layers.take(3), held.layers, reason: 'as they were laid');
    expect([for (final layer in got.layers.skip(3)) layer.number], [8, 9]);
    expect(got.layers.elementAt(3).laying, multiply);
  });

  test('with none under it, right under the one it stands under', () {
    expect(read(put(preset, cel([layer(1), layer(2, 'light')]))), [
      'Layer 1',
      'paint',
      'shadow',
      'light',
      'lines',
    ]);
  });

  test('🎯over the last of them that stands beside it, where one it stands '
      'over in the preset stands in a folder here', () {
    final held = cel([
      layer(1, 'rough'),
      layer(2, 'paint'),
      CelFolder(name: 'fix', nodes: [layer(3, 'shadow')]),
    ]);
    expect(read(put(preset, held)), [
      'rough',
      'paint',
      'light',
      'lines',
      {
        'fix': ['shadow'],
      },
    ]);
  });

  test('with no name in both, on top', () {
    expect(read(put(preset, cel([layer(1, 'rough')]))), [
      'rough',
      'paint',
      'shadow',
      'light',
      'lines',
    ]);
  });

  test('🚨put on again it adds nothing, a name held twice among them', () {
    final twice = cel([layer(1, 'a'), layer(2, 'a'), layer(3)]);
    final once = put(twice, cel([layer(1, 'a')]));
    expect(read(once), ['a', 'a', 'Layer 3']);
    expect(put(twice, once), once);
    // One nobody named is told by what it reads as.
    expect(put(cel([layer(1, 'Layer 1')]), cel([layer(1)])), cel([layer(1)]));
  });

  test('a folder of the name takes what it lacks; a new one takes what the '
      'cel has nowhere, and is none where that is nothing', () {
    CelFolder folder(String name, List<CelLayerNode> nodes) =>
        CelFolder(name: name, nodes: nodes);
    final folders = cel([
      folder('fix', [layer(1, 'a'), layer(2, 'b')]),
      layer(3, 'top'),
    ]);
    expect(
      read(
        put(
          folders,
          cel([
            layer(1),
            folder('fix', [layer(2, 'b')]),
          ]),
        ),
      ),
      [
        'Layer 1',
        {
          'fix': ['a', 'b'],
        },
        'top',
      ],
    );
    expect(read(put(folders, cel([layer(1, 'b')]))), [
      'b',
      {
        'fix': ['a'],
      },
      'top',
    ]);
    expect(read(put(folders, cel([layer(1, 'a'), layer(2, 'b')]))), [
      'a',
      'b',
      'top',
    ]);
    // A layer is no folder, whatever both are called.
    expect(read(put(folders, cel([layer(1, 'fix')]))), [
      'fix',
      {
        'fix': ['a', 'b'],
      },
      'top',
    ]);
  });

  test('how the cel itself is laid is the cel\'s own, taken by no preset and '
      'changed by none', () {
    final laid = CelLayers(nodes: [layer(1)], laying: multiply);
    expect(put(preset, laid, asBorn: true).laying, multiply);
    expect(put(preset, laid).laying, multiply);
    expect(laid.keptBy(words).laying, laidPlain);
  });

  test('🎯a preset keeps each layer under the name it reads as, laid as it '
      'is, and a file gives it back whole', () {
    final kept = cel([
      CelFolder(
        nodes: [layer(4, null, multiply)],
        laying: multiply,
        collapsed: true,
      ),
      layer(9, 'lines'),
    ]).keptBy(words);
    expect(
      kept,
      cel([
        CelFolder(
          name: 'Folder',
          nodes: [layer(1, 'Layer 4', multiply)],
          laying: multiply,
          collapsed: true,
        ),
        layer(2, 'lines'),
      ]),
    );
    final preset = CelLayerPreset(id: 'p', name: 'P', layers: kept);
    final back = CelLayerPreset.fromJson(preset.toJson())!;
    expect((back.id, back.name, back.layers), ('p', 'P', kept));
    final renamed = preset.renamed('Q');
    expect((renamed.id, renamed.name, renamed.layers), ('p', 'Q', kept));
  });

  test('a preset that is not whole is none', () {
    for (final json in <Object?>[
      null,
      7,
      {'id': 'p', 'name': 'P'},
      {'id': 'p', 'name': 'P', 'cel': <String, dynamic>{}},
      {
        'id': 'p',
        'name': 'P',
        'cel': <String, dynamic>{'layers': 3},
      },
      {
        'id': 1,
        'name': 'P',
        'cel': CelLayers.plain.toJson(),
      },
    ]) {
      expect(CelLayerPreset.fromJson(json), isNull, reason: '$json');
    }
  });
}
