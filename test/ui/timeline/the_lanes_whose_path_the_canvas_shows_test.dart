import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/camera_work_marks.dart' show CameraPathLook;
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/mask_outline.dart' show MaskShape;
import 'package:anicel/src/ui/timeline/canvas_path_lanes.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/reference_lane_policy.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/fx_plugin_file.dart';

/// Every fx × every lane of it: which paths the canvas shows while it is
/// stood on (every-path-is-bent-where-its-key-stands). A lane whose keys
/// walk a path shows its own, a header every member's.
void main() {
  const blur = EffectId('blur');
  const number = EffectId('number');
  const mask = EffectId('mask');
  const plugin = EffectId('plugin');
  final effects = [
    LayerEffect.defaults(id: blur, kind: EffectKind.radialBlur),
    LayerEffect.defaults(id: number, kind: EffectKind.celNumber),
    LayerEffect(id: mask, kind: EffectKind.mask, drawn: MaskShape.rect),
    LayerEffect.defaults(
      id: plugin,
      kind: EffectKind.plugin,
      plugin: fxPluginDescriptionOf(
        'test.two',
        params: const [
          {'id': 'p', 'kind': 'point', 'label': 'P'},
          {'id': 'q', 'kind': 'point', 'label': 'Q'},
        ],
      ),
    ),
  ];
  List<String> on(String lane) => canvasPathLanesOn(lane, effects);

  test('a transform: its header both, its position and its anchor their own, '
      'no other lane any', () {
    for (final header in [
      transformGroupHeaderLane.laneId,
      seNameTagGroupLaneId,
    ]) {
      expect(on(header), ['position', 'anchor-point'], reason: header);
    }
    expect(on('position'), ['position']);
    expect(on('anchor-point'), ['anchor-point']);
    // Told apart, the X and the Y walk the one path together.
    expect(on('position-x'), ['position']);
    expect(on('position-y'), ['position']);
    for (final lane in ['scale', 'rotation', 'opacity']) {
      expect(on(lane), isEmpty, reason: lane);
    }
  });

  test('🎯two paths one header shows are told apart — an anchor\'s from a '
      'position\'s, an effect\'s second point\'s from its first\'s — and each '
      'is told the same on its own lane', () {
    CameraPathLook look(String lane) => canvasPathLookOf(lane, effects);
    expect(look('position'), CameraPathLook.own);
    expect(look('anchor-point'), CameraPathLook.anchor);
    expect(look(referencePositionLaneId), CameraPathLook.own);
    expect(look(effectLaneId(plugin, 'p')), CameraPathLook.own);
    expect(look(effectLaneId(plugin, 'q')), CameraPathLook.next);
    expect(look(effectLaneId(blur, 'center')), CameraPathLook.own);
  });

  test('a file\'s reference: its header and its position, its position\'s', () {
    expect(on(referenceGroupLaneId), [referencePositionLaneId]);
    expect(on(referencePositionLaneId), [referencePositionLaneId]);
    expect(on(referenceScaleLaneId), isEmpty);
    expect(on(referenceRotationLaneId), isEmpty);
  });

  test('an effect: its header every point of it, a point its own, a number '
      'none — and never another effect\'s', () {
    for (final (id, points) in [
      (blur, ['center']),
      (number, ['position']),
      (mask, [maskCenterId]),
      (plugin, ['p', 'q']),
    ]) {
      expect(on(effectGroupLaneId(id)), [
        for (final point in points) effectLaneId(id, point),
      ], reason: '$id');
      for (final lane in effects.singleWhere((e) => e.id == id).lanes) {
        expect(on(effectLaneId(id, lane)), [
          if (points.contains(lane)) effectLaneId(id, lane),
        ], reason: '$id $lane');
      }
    }
    expect(on(effectGroupLaneId(const EffectId('gone'))), isEmpty);
  });
}
