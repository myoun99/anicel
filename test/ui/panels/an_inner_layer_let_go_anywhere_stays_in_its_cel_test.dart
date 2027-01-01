import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart' show CelNodeHeld;
import 'package:anicel/src/ui/panels/inner_layer_carry.dart';
import 'package:anicel/src/ui/panels/layer_panel_lines.dart'
    show celPlacesListed;

/// Every way up to five things can stand in a cel, layers and folders, each
/// of them carried over each line of the layer panel and let go on either
/// half of it: all the cel held is in it still (card
/// inner-layers-are-proven-from-every-side ②, 2026-12-31 — a place inside
/// what is no folder took what was put there out of the cel).
void main() {
  test('🚨a layer let go on any line of its cel stands in its cel', () {
    var landings = 0;
    for (var many = 1; many <= 5; many += 1) {
      for (final shape in _forestsOf(many)) {
        final cel = _celOf(shape);
        if (cel == null) {
          continue;
        }
        final lines = celPlacesListed(cel);
        for (final carried in lines) {
          for (final (line, aimed) in lines.indexed) {
            for (final down in [0.25, 0.75]) {
              final drop = innerLayerDropAt(
                cel,
                [_held(carried)],
                (line: line, down: down, held: _held(aimed)),
                celOf: (held) => held.cel,
              );
              if (drop == null) {
                continue;
              }
              landings += 1;
              final landed = cel.moved([carried], drop.to.at);
              expect(
                _all(landed.nodes)..sort(),
                _all(cel.nodes)..sort(),
                reason: '$carried let go at ${drop.to.at} of ${cel.nodes}',
              );
              expect(
                _all([landed.nodeAt(drop.to.at)!]),
                _all([cel.nodeAt(carried)!]),
                reason: 'it stands where the line showed it would',
              );
            }
          }
        }
      }
    }
    expect(landings, greaterThan(1000));
  });
}

CelNodeHeld _held(CelNodePlace at) =>
    (row: const LayerId('row'), cel: const FrameId('cel'), at: at);

/// What stands in [nodes], a folder by its name.
List<String> _all(List<CelLayerNode> nodes) => [
  for (final node in nodes)
    ...switch (node) {
      CelLayer(:final number) => ['$number'],
      CelFolder(:final name, :final nodes) => ['$name', ..._all(nodes)],
    },
];

/// The ways [many] things stand one over another or in one another, each a
/// list of what it holds — null for a layer, which holds nothing.
Iterable<List<Object?>> _forestsOf(int many) sync* {
  if (many == 0) {
    yield const [];
    return;
  }
  for (final rest in _forestsOf(many - 1)) {
    yield [null, ...rest];
  }
  for (var inside = 0; inside < many; inside += 1) {
    for (final held in _forestsOf(inside)) {
      for (final rest in _forestsOf(many - 1 - inside)) {
        yield [held, ...rest];
      }
    }
  }
}

/// A cel holding [shape], its layers numbered and its folders named in
/// order — null where no layer is in it, which is no cel.
CelLayers? _celOf(List<Object?> shape) {
  var layers = 0;
  var folders = 0;
  List<CelLayerNode> of(List<Object?> shape) => [
    for (final node in shape)
      if (node is List<Object?>)
        CelFolder(name: 'folder ${folders += 1}', nodes: of(node))
      else
        CelLayer(number: layers += 1),
  ];
  final nodes = of(shape);
  return layers == 0 ? null : CelLayers(nodes: nodes);
}
