import 'dart:math' show Random;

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
    final over = cel.withOver(
      [1, 1, 0],
      const CelLayer(number: 8, name: 'n'),
    );
    expect(shape(over), '1 (2 (3 8) 4) 5');
    expect(over.nodeAt([1, 1, 1]), layer(8, 'n'));
    expect(
      shape(cel.withOver([0], const CelLayer(number: 8))),
      '1 8 (2 (3) 4) 5',
    );
  });

  test('one taken out leaves the rest, a folder with all it holds — and the '
      'last layer stays', () {
    expect(shape(cel.without([[1, 0]])!), '1 ((3) 4) 5');
    expect(shape(cel.without([[1]])!), '1 5');
    expect(
      shape(cel.without([[0], [1, 0], [1, 1, 0]])!),
      '(() 4) 5',
      reason: 'several at once, wherever they stand',
    );
    expect(CelLayers(nodes: [layer(1)]).without([[0]]), isNull);
    expect(
      CelLayers(nodes: [folder([layer(1)])]).without([[0]]),
      isNull,
    );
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
    expect(shape(cel.moved([[0]], [1])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([[0]], [0, 1])), '(2 1 (3) 4) 5');
    expect(shape(cel.moved([[1, 1, 0]], [0])), '3 1 (2 () 4) 5');
    expect(shape(cel.moved([[1]], [2])), '1 5 (2 (3) 4)');
    expect(cel.moved([[1, 1]], [1, 1]), same(cel));
    expect(cel.moved([[7]], [0]), same(cel));
    expect(
      shape(cel.moved([[0], [1, 1, 0], [1, 2]], [0])),
      '1 3 4 (2 ()) 5',
      reason: 'several land one over the other, as they stood',
    );
  });

  test('🚨one put down at a place inside what is no folder stands there '
      'instead, under it — nothing put down is lost', () {
    expect(shape(cel.moved([[0]], [1, 0])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([[0]], [1, 0, 0])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([[0]], [0, 0, 0])), '(1 2 (3) 4) 5');
    expect(shape(cel.moved([[1]], [0, 0])), '(2 (3) 4) 1 5');
    expect(shape(cel.moved([[0]], [9, 0])), '(2 (3) 4) 5 1');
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
    final put = cel.foldered([[0]], name: 'new', laying: laidPlain);
    expect(shape(put), '(1) (2 (3) 4) 5');
    expect(put.nodeAt([0])!.name, 'new');
    expect(
      shape(cel.foldered([[0], [1, 0], [2]], name: null, laying: laidPlain)),
      '((3) 4) (1 2 5)',
      reason: 'several go in the one folder, where the topmost stood',
    );
    expect(put.unfoldered([0]), cel);
    expect(shape(cel.unfoldered([1])), '1 2 (3) 4 5');
    expect(cel.unfoldered([0]), cel);
  });

  test('🎯what another cel held is taken in under numbers of this one\'s, and '
      'a cel all was taken from keeps a layer', () {
    final other = [
      layer(1, 'a'),
      folder([layer(2, 'b')]),
    ];
    ({CelLayers layers, Map<int, int> copyOf}) takenIn(CelNodePlace at) =>
        cel.takingIn(
          other,
          at,
          numbered: from(6),
          nameOf: (node) => '${node.name}+',
        );
    final (:layers, :copyOf) = takenIn([1, 1]);
    expect(shape(layers), '1 (2 6 (7) (3) 4) 5');
    expect(copyOf, {6: 1, 7: 2});
    expect(layers.nodeAt([1, 1])!.name, 'a+');
    expect(layers.nodeAt([1, 2, 0])!.name, 'b+', reason: 'and in a folder');
    expect(
      shape(takenIn([2, 0]).layers),
      '1 (2 (3) 4) 6 (7) 5',
      reason: 'no such folder: under what stands there',
    );

    expect(shape(cel.leftBy([[0], [2]], numbered: from(6))), '(2 (3) 4)');
    expect(shape(cel.leftBy([[0], [1], [2]], numbered: from(6))), '6');
    expect(
      shape(
        CelLayers(
          nodes: [folder(const []), layer(1)],
        ).leftBy([[1]], numbered: from(6)),
      ),
      '() 6',
    );
  });

  group('🚨a folder a hand holds is that folder after an edit, or none — '
      'never another, whose delete takes what was not selected', () {
    CelLayers of(List<CelLayerNode> nodes) => CelLayers(nodes: nodes);

    test('one dissolved is let go, and the one round it is not held for '
        'it', () {
      final before = of([
        folder([
          folder([layer(1)]),
          layer(2),
        ]),
      ]);
      final after = before.unfoldered([0, 0]);
      expect(after.placeSince(before, [0, 0]), isNull);
      expect(after.placeSince(before, [0]), [0]);

      final alone = of([
        folder([
          folder([layer(1)]),
        ]),
      ]);
      expect(
        alone.unfoldered([0, 0]).placeSince(alone, [0, 0]),
        isNull,
        reason: 'the one round it holds the very same',
      );
    });

    test('one what it held was carried out of is still held, and not the '
        'one that holds it now', () {
      final before = of([
        folder([layer(1)]),
        folder([layer(2)]),
      ]);
      final after = before.moved([[0, 0]], [1, 0]);
      expect(shape(after), '() (1 2)', reason: 'premise');
      expect(after.placeSince(before, [0]), [0]);

      final intoAnEmpty = of([
        folder(const []),
        folder([layer(1)]),
      ]);
      final swapped = intoAnEmpty.moved([[1, 0]], [0, 0]);
      expect(shape(swapped), '(1) ()', reason: 'premise');
      expect(swapped.placeSince(intoAnEmpty, [0]), [0]);
      expect(swapped.placeSince(intoAnEmpty, [1]), [1]);
    });

    test('a copy of one is another', () {
      final before = of([
        folder([
          folder([layer(1)]),
        ]),
      ]);
      final twice = before
          .duplicated([0], numbered: from(2), nameOf: (_) => null)
          .layers;
      expect(shape(twice), '((1)) ((2))', reason: 'premise');
      final left = twice.without([[0]])!;
      expect(left.placeSince(twice, [0]), isNull);
      expect(left.placeSince(twice, [0, 0]), isNull);
      expect(left.placeSince(twice, [1, 0]), [0, 0]);
    });

    test('one put in another, or carried out of it, is still held', () {
      final alone = of([
        folder([layer(1)]),
      ]);
      final within = alone.foldered([[0]], name: null, laying: laidPlain);
      expect(shape(within), '((1))', reason: 'premise');
      expect(within.placeSince(alone, [0]), [0, 0]);
      final out = within.unfoldered([0]);
      expect(out.placeSince(within, [0, 0]), [0]);
    });

    test('one laid, named or shut with what it holds is still held', () {
      final before = of([
        layer(1),
        folder([
          folder([layer(2)]),
        ]),
      ]);
      final shut = laidPlain.withEye(isVisible: false);
      final after = before
          .relaid([1], shut)
          .relaid([1, 0], shut)
          .relaid([1, 0, 0], shut);
      for (final place in const [
        [1],
        [1, 0],
        [1, 0, 0],
      ]) {
        expect(after.placeSince(before, place), place);
      }
    });

    test('whatever is done to whatever tree', () {
      Object? told(CelLayerNode? node) => switch (node) {
        null => null,
        CelLayer(:final number) => number,
        CelFolder(:final self) => self,
      };
      List<CelNodePlace> places(List<CelLayerNode> nodes) => [
        for (final (at, node) in nodes.indexed) ...[
          [at],
          if (node case CelFolder(:final nodes))
            for (final inside in places(nodes)) [at, ...inside],
        ],
      ];
      for (var seed = 0; seed < 60; seed += 1) {
        final by = Random(seed);
        var now = of([layer(1), layer(2), layer(3)]);
        var next = 4;
        final seen = [now];
        for (var step = 0; step < 40; step += 1) {
          final all = places(now.nodes);
          CelNodePlace any() => all[by.nextInt(all.length)];
          final before = now;
          now = switch (by.nextInt(9)) {
            0 => now.withOver(any(), layer(next++)),
            1 => now.withOver(any(), CelFolder(nodes: const [])),
            2 => now.without([any()]) ?? now,
            3 || 4 => now.foldered(
              celPlacesTaken([any(), any()]),
              name: null,
              laying: laidPlain,
            ),
            5 || 6 => now.unfoldered(any()),
            7 => now.moved([any()], any()),
            // Back to how it was, as an undo goes.
            _ => seen[by.nextInt(seen.length)],
          };
          seen.add(now);
          for (final place in all) {
            final was = before.nodeAt(place);
            final since = now.placeSince(before, place);
            final reason =
                'seed $seed, step $step: ${shape(before)} → ${shape(now)}, '
                '$place → $since';
            final still = [
              for (final it in places(now.nodes))
                if (told(now.nodeAt(it)) == told(was)) it,
            ];
            expect(since, still.singleOrNull, reason: reason);
          }
        }
      }
    });
  });
}
