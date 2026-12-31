import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): a cel's layers are
/// added, copied, put in order and in folders inside it.
void main() {
  CelLayer layer(int number, [String? name]) =>
      CelLayer(number: number, name: name);
  CelFolder folder(List<CelLayerNode> nodes) =>
      CelFolder(nodes: nodes, name: 'f');

  /// The tree as its layers' numbers, a folder's in brackets.
  String shape(CelLayers cel) {
    String of(CelLayerNode node) => switch (node) {
      CelLayer(:final number) => '$number',
      CelFolder(:final nodes) => '(${nodes.map(of).join(' ')})',
    };
    return cel.nodes.map(of).join(' ');
  }

  final cel = CelLayers(
    nodes: [
      layer(1),
      folder([layer(2), folder([layer(3)]), layer(4)]),
      layer(5),
    ],
  );

  /// Numbers from [first] on, one for each asking.
  int Function() from(int first) {
    var next = first;
    return () => next++;
  }

  test('a layer is where its number is found, in whatever folder', () {
    expect(cel.placeOf(1), [0]);
    expect(cel.placeOf(3), [1, 1, 0]);
    expect(cel.placeOf(5), [2]);
    expect(cel.placeOf(6), isNull);
    expect(cel.nodeAt([1, 1, 0]), layer(3));
    expect(cel.nodeAt([1, 3]), isNull);
    expect(cel.nodeAt([0, 0]), isNull);
  });

  test('🎯a new one stands directly over the one it was asked over', () {
    final over = cel.withLayerOver([1, 1, 0], number: 8, name: 'n');
    expect(shape(over), '1 (2 (3 8) 4) 5');
    expect(over.nodeAt([1, 1, 1]), layer(8, 'n'));
    expect(shape(cel.withLayerOver([0], number: 8)), '1 8 (2 (3) 4) 5');
  });

  test('one taken out leaves the rest, a folder with all it holds — and the '
      'last layer stays', () {
    expect(shape(cel.without([1, 0])!), '1 ((3) 4) 5');
    expect(shape(cel.without([1])!), '1 5');
    expect(CelLayers(nodes: [layer(1)]).without([0]), isNull);
    expect(CelLayers(nodes: [folder([layer(1)])]).without([0]), isNull);
  });

  test('🎯a copy stands over its own, its pictures the copies of theirs', () {
    final (:layers, :copyOf) = cel.duplicated(
      [1],
      numbered: from(8),
      nameOf: (node) => '${node.name}+',
    );
    expect(shape(layers), '1 (2 (3) 4) (8 (9) 10) 5');
    expect(copyOf, {8: 2, 9: 3, 10: 4});
    expect(layers.nodeAt([2])!.name, 'f+');
    expect(layers.nodeAt([2, 1])!.name, 'f');
  });

  test('🎯one carried stands where it was let go, in the tree without it', () {
    expect(shape(cel.moved([0], [1])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([0], [0, 1])), '(2 1 (3) 4) 5');
    expect(shape(cel.moved([1, 1, 0], [0])), '3 1 (2 () 4) 5');
    expect(shape(cel.moved([1], [2])), '1 5 (2 (3) 4)');
    expect(cel.moved([1, 1], [1, 1]), same(cel));
    expect(cel.moved([7], [0]), same(cel));
  });

  test('🚨one put down at a place inside what is no folder stands there '
      'instead, under it — nothing put down is lost', () {
    expect(shape(cel.moved([0], [1, 0])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([0], [1, 0, 0])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([0], [0, 0, 0])), '(1 2 (3) 4) 5');
    expect(shape(cel.moved([1], [0, 0])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([0], [9, 0])), '(2 (3) 4) 5 1');
  });

  test('one is laid, named and shut by itself, and nothing else is', () {
    const half = (
      opacity: 0.5,
      blendMode: LayerBlendMode.multiply,
      isVisible: false,
      clipsToBelow: true,
      layerColor: null,
    );
    final laid = cel.relaid([1, 1, 0], half);
    expect(laid.nodeAt([1, 1, 0])!.laying, half);
    expect(laid.relaid([1, 1, 0], laidPlain), cel);
    final named = cel.renamed([1], 'g');
    expect(named.nodeAt([1])!.name, 'g');
    expect(named.renamed([1], null).nodeAt([1])!.name, isNull);
    expect(shape(named), shape(cel));
    final shut = cel.turned([1], collapsed: true);
    expect((shut.nodeAt([1])! as CelFolder).collapsed, isTrue);
    expect(shut.turned([1], collapsed: false), cel);
    expect(cel.turned([0], collapsed: true), cel);
    expect(cel.laidBy(half).laying, half);
    expect(cel.laidBy(half).laidBy(laidPlain), cel);
  });

  test('🎯one merged down stands where the one under it did, showing the '
      'two — and clips where that did', () {
    final whole = cel.mergedDown([2], number: 8)!;
    expect(shape(whole.layers), '1 8');
    expect(shape(whole.pair), '(2 (3) 4) 5');
    expect(whole.layers.nodeAt([1]), layer(8, 'f'));

    const clipping = (
      opacity: 0.5,
      blendMode: LayerBlendMode.multiply,
      isVisible: true,
      clipsToBelow: true,
      layerColor: null,
    );
    final clipped = cel.relaid([1, 1], clipping).mergedDown(
      [1, 2],
      number: 8,
    )!;
    expect(shape(clipped.layers), '1 (2 8) 5');
    final one = clipped.layers.nodeAt([1, 1])!.laying;
    expect((one.opacity, one.blendMode), (1.0, LayerBlendMode.normal));
    expect(one.clipsToBelow, isTrue);
    final lower = clipped.pair.nodeAt([0])!.laying;
    expect((lower.opacity, lower.blendMode), (0.5, LayerBlendMode.multiply));
    expect(lower.clipsToBelow, isFalse);

    // A shut eye is opened, as a merge of rows opens it (I-78-Q7).
    const shut = (
      opacity: 1.0,
      blendMode: LayerBlendMode.normal,
      isVisible: false,
      clipsToBelow: false,
      layerColor: null,
    );
    final opened = cel
        .relaid([1, 1, 0], shut)
        .relaid([2], shut)
        .mergedDown([2], number: 8)!
        .pair;
    expect(opened, whole.pair);

    for (final onNothing in [
      <int>[],
      [0],
      [1, 0],
      [9],
    ]) {
      expect(cel.mergesDown(onNothing), isFalse, reason: '$onNothing');
      expect(cel.mergedDown(onNothing, number: 8), isNull);
    }
    expect(cel.mergesDown([1, 2]), isTrue);
  });

  test('one put in a folder stands in it, and what a folder holds stands in '
      'its place once it is gone', () {
    final put = cel.foldered([0], name: 'new', laying: laidPlain);
    expect(shape(put), '(1) (2 (3) 4) 5');
    expect(put.nodeAt([0])!.name, 'new');
    expect(put.unfoldered([0]), cel);
    expect(shape(cel.unfoldered([1])), '1 2 (3) 4 5');
    expect(cel.unfoldered([0]), cel);
  });
}
