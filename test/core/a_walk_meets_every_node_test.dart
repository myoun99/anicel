import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';

/// [preorderNodes] · [holdsRow] — the walks over a composite's rows a step
/// of a stroke makes.
void main() {
  test('every node is met once, a parent before what it holds, in order', () {
    final tree = [
      _Named('a', [
        _Named('b', [_Named('c'), _Named('d')]),
        _Named('e'),
      ]),
      _Named('f'),
      _Named('g', [_Named('h')]),
    ];
    expect(preorderNodes(tree).map((node) => node.name).join(), 'abcdefgh');
    expect(preorderNodes(<_Named>[]), isEmpty);
  });

  test('a node holds the row it is, and one however deep inside it, and is '
      'asked no further than that row', () {
    final asked = <String>[];
    bool holds(CompositeNode<String> node, String row) {
      asked.clear();
      return holdsRow(node, (each) {
        asked.add(each);
        return each == row;
      });
    }

    const leaf = CompositeLeaf('a');
    expect(holds(leaf, 'a'), isTrue);
    expect(holds(leaf, 'b'), isFalse);

    const clip = CompositeClip<String>(
      base: CompositeLeaf('base'),
      scope: [CompositeLeaf('one'), CompositeLeaf('two')],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
    );
    expect(holds(clip, 'one'), isTrue);
    expect(asked, isNot(contains('two')));
    expect(holds(clip, 'two'), isTrue);
    expect(holds(clip, 'three'), isFalse);
    expect(asked, containsAll(<String>['base', 'one', 'two']));
  });
}

final class _Named implements TreeNode<_Named> {
  _Named(this.name, [this.children = const []]);

  final String name;

  @override
  final List<_Named> children;
}
