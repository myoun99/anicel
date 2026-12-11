import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/timeline/property_lanes_for_row.dart';

import '../../helpers/a_row_of_a_kind_unread.dart';
import '../../helpers/reference_to.dart';

/// 🚨Card a-cut-change-rebuilds-the-conte-seats-looking-up-every-layer
/// (검증/메인PC 12-10): a row's twirl asks whether it has lanes, and the
/// conte's heads built the row's whole list of lanes, valued, at every cut
/// a scrub crossed to read it. [rowTwirlsLanes] answers it alone — and the
/// list ([propertyLanesForRow]) holds a lane exactly where it says yes.
void main() {
  const base = LayerId('base');

  Layer row(
    LayerKind kind, {
    String id = 'row',
    List<LayerEffect> effects = const [],
    bool attached = false,
    bool shows = false,
  }) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: const [],
    effects: effects,
    attachedToLayerId: attached ? base : null,
    attachedPlacement: AttachedPlacement.above,
    attachedMode: AttachedMode.free,
    mediaReference: shows ? referenceTo('clip.mp4') : null,
  );

  final baseRow = Layer(id: base, name: 'base', frames: const []);

  List<Layer> rowsWith(Layer layer) => [baseRow, layer];

  bool listed(Layer layer) => propertyLanesForRow(
    layer: layer,
    rows: rowsWith(layer),
    expandedGroupKeys: const {},
    valueSourceAt: null,
    poseCentre: null,
    hasPlugin: null,
    pluginOutcomes: null,
  ).isNotEmpty;

  final blur = LayerEffect.defaults(
    id: const EffectId('blur'),
    kind: EffectKind.blur,
  );

  final cases = <String, (Layer, bool)>{
    for (final kind in const [
      LayerKind.animation,
      LayerKind.image,
      LayerKind.storyboard,
      LayerKind.instruction,
      LayerKind.folder,
      LayerKind.se,
    ])
      'a ${kind.name} row': (row(kind), true),
    'an adjustment row with an effect': (
      row(LayerKind.adjustment, effects: [blur]),
      true,
    ),
    'an adjustment row with none': (row(LayerKind.adjustment), false),
    'the transition row': (row(LayerKind.transition), false),
    'a row of a kind this build has no word for': (
      aRowOfAKindUnread(),
      false,
    ),
    'an attach row wearing its base': (
      row(LayerKind.animation, attached: true),
      false,
    ),
    'an attach row wearing its base, showing a file': (
      row(LayerKind.animation, attached: true, shows: true),
      true,
    ),
  };

  for (final MapEntry(key: name, value: (layer, twirls)) in cases.entries) {
    test('$name ${twirls ? 'twirls' : 'does not twirl'}, as its list says', () {
      expect(rowTwirlsLanes(layer, rowsWith(layer)), twirls);
      expect(listed(layer), twirls);
    });
  }

  test('a camera row twirls — its lanes are its cut\'s camera track', () {
    expect(rowTwirlsLanes(row(LayerKind.camera), const []), isTrue);
  });
}
