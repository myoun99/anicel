import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/effect_layouts.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/camera_lens_blur_passes.dart';

import 'package:anicel/src/services/shaded_passes.dart';

import '../helpers/a_chain_planned.dart';

/// A camera lens blur's pass, as its lanes lay it: its iris gathered out of
/// its rows summed ([IrisGatherPass]), the light read where its Highlight or
/// linear light asks. The iris's shape is the GPU's
/// (rust/src/kernels/effects/blur/iris_tests.rs).
void main() {
  IrisProperties iris(
    int sides, {
    double roundness = 0,
    double aspect = 1,
    double rotation = 0,
    double fringe = 0,
    double softness = 0,
    (double, double, double) colours = (1, 1, 1),
  }) => (
    sides: sides,
    roundness: roundness,
    aspect: aspect,
    rotation: rotation,
    fringe: fringe,
    softness: softness,
    colours: colours,
  );

  // ↩️Its row sums were passes of their own, pinned here as `row_sum.frag`
  // ran them, till the engine summed a row itself and the Flutter chain
  // went (the-flutter-fx-chain-is-a-second-chain): the engine's sums are
  // pinned by hand (rust/src/kernels/effects/blur/lens_tests.rs).

  /// Read as stored, nothing boosted.
  const asStored = (
    gain: 0.0,
    threshold: 1.0,
    saturation: 0.0,
    linear: false,
    preserves: 0.0,
  );

  group('the light', () {
    List<ShadedPass> passesOf(LensLight light) => cameraLensBlurPasses(
      (radius: 6, iris: iris(5), light: light),
      paper: null,
    );

    LensLight? lightOf(List<ShadedPass> passes) =>
        (passes.single as IrisGatherPass).light;

    test('is read by the iris, as it is boosted', () {
      const boosted = (
        gain: 40.0,
        threshold: 0.8,
        saturation: 0.5,
        linear: false,
        preserves: 0.25,
      );
      expect(lightOf(passesOf(boosted)), boosted);
    });

    test('is none where it is read as stored and nothing is boosted', () {
      expect(lightOf(passesOf(asStored)), isNull);
      LensLight boost(double gain, double threshold) => (
        gain: gain,
        threshold: threshold,
        saturation: 1,
        linear: false,
        preserves: 1,
      );
      expect(lightOf(passesOf(boost(0, 0))), isNull, reason: 'no gain');
      expect(
        lightOf(passesOf(boost(40, 1))),
        isNull,
        reason: 'past white, nothing is boosted',
      );
      expect(lightOf(passesOf(boost(40, 0.99))), isNotNull);
      const linear = (
        gain: 0.0,
        threshold: 1.0,
        saturation: 0.0,
        linear: true,
        preserves: 0.0,
      );
      expect(lightOf(passesOf(linear)), linear, reason: 'linear light alone');
    });
  });

  group('the kind', () {
    const paper = ui.Rect.fromLTWH(0, 0, 64, 64);

    /// The iris of a lens blur whose [lanes] are as they say, by id — the
    /// rest at their first values.
    IrisGatherPass irisOf(
      Map<String, double> lanes, {
      Map<String, LayerId?> layers = const {},
    }) =>
        shadedPassesOf(
              ResolvedLayerEffect(
                kind: EffectKind.cameraLensBlur,
                values: [
                  for (final spec in EffectKind.cameraLensBlur.parameters)
                    lanes[spec.id] ?? spec.defaultValue,
                ],
                layers: layers,
              ),
              paper: paper,
            ).last
            as IrisGatherPass;

    test('reads its lanes as the iris: the menu its sides, a percent its '
        'roundness, degrees its turn, the fringe as it is', () {
      final shape = EffectKind.cameraLensBlur.parameterSpec('irisShape')!;
      expect(
        [for (final choice in shape.choices) choice.id],
        [
          'triangle',
          'square',
          'pentagon',
          'hexagon',
          'heptagon',
          'octagon',
          'nonagon',
          'decagon',
        ],
      );
      for (var index = 0; index < shape.choices.length; index += 1) {
        final pass = irisOf({
          'blurRadius': 12,
          'irisShape': index.toDouble(),
          'irisRoundness': 30,
          'irisAspectRatio': 1.4,
          'irisRotation': 25,
          'irisDiffractionFringe': 200,
          'irisSoftness': 70,
          'irisAberration': 40,
          'irisEdgeColor': 0xFF00FF80,
        });
        expect(
          pass.iris,
          iris(
            3 + index,
            roundness: 0.3,
            aspect: 1.4,
            rotation: 25 * math.pi / 180,
            fringe: 200,
            softness: 0.7,
            colours: (1 - 0.4 * 0.3, 1, 1 - 0.4 * 0.3 * (1 - 128 / 255)),
          ),
          reason: shape.choices[index].id,
        );
        expect(pass.radius, 12);
        expect(pass.paper, isNull, reason: 'its edge repeats only when on');
        expect(pass.map, isNull, reason: 'no blur map named');
        expect(pass.light, isNull, reason: 'no gain, read as stored');
      }
    });

    test('reads its Highlight lanes as the light: the threshold over 255, '
        'the saturation a percent, the gain as it is', () {
      expect(
        irisOf({
          'blurRadius': 12,
          'highlightGain': 40,
          'highlightThreshold': 204,
          'highlightSaturation': 50,
          'highlightPreserve': 30,
          'useLinearWorkingSpace': 1,
        }).light,
        (
          gain: 40.0,
          threshold: 0.8,
          saturation: 0.5,
          linear: true,
          preserves: 0.3,
        ),
      );
      expect(
        irisOf({
          'blurRadius': 12,
          'useLinearWorkingSpace': 1,
        }).light?.linear,
        isTrue,
        reason: 'Use Linear Working Space alone',
      );
    });

    test('reads its blur map\'s lanes where it names a row: the channel its '
        'menu says, the focal distance as it is, the inversion', () {
      final channel = EffectKind.cameraLensBlur.parameterSpec(
        'blurMapChannel',
      )!;
      for (var index = 0; index < channel.choices.length; index += 1) {
        for (final inverts in [false, true]) {
          final pass = irisOf(
            {
              'blurRadius': 12,
              'blurMapChannel': index.toDouble(),
              'blurFocalDistance': 40,
              'invertBlurMap': inverts ? 1 : 0,
            },
            layers: {'blurMapLayer': const LayerId('map')},
          );
          final map = pass.map!;
          expect(map.channel.name, channel.choices[index].id);
          expect((map.focal, map.inverts), (40, inverts));
        }
      }
      expect(
        irisOf({'blurRadius': 12, 'blurFocalDistance': 40}).map,
        isNull,
        reason: 'no row named, no map',
      );
    });

    test('its radius is canvas pixels', () {
      expect(irisOf(const {'blurRadius': 12.0}).radius, 12);
    });

    test('begins at the Square, and at no blur', () {
      final effect = LayerEffect.defaults(
        id: const EffectId('lens'),
        kind: EffectKind.cameraLensBlur,
      );
      final shape = EffectKind.cameraLensBlur.parameterSpec('irisShape')!;
      expect(
        shape.choices[effect.parameters['irisShape']!.value.toInt()].id,
        'square',
      );
      expect(effect.parameters['blurRadius']!.value, 0);
    });

    test('parts the colours by the one its edge is to be, as bright as that '
        'may be: the most of it as large as the iris', () {
      (double, double, double) of(int edge, [double aberration = 1]) =>
          irisColoursOf(aberration: aberration, edge: edge);
      expect(of(0xFFFF0000), (1, 0.7, 0.7));
      expect(of(0xFF00FF00), (0.7, 1, 0.7));
      expect(of(0xFF00FFFF), (0.7, 1, 1));
      expect(of(0xFFFF00FF), (1, 0.7, 1));
      expect(of(0xFF003300), of(0xFF00FF00), reason: 'a dark one is as green');
      expect(of(0xFF406080), (1 - 0.3 * 0.5, 1 - 0.3 * 0.25, 1));
      expect(of(0xFF00FF00, 0.5), (0.85, 1, 0.85));
      for (final none in const [0xFFFFFFFF, 0xFF808080, 0xFF000000]) {
        expect(of(none), (1, 1, 1), reason: none.toRadixString(16));
      }
      expect(of(0xFF00FF00, 0), (1, 1, 1));
    });

    test('begins with no highlight, read as stored, its edge hard and its '
        'colours together', () {
      final effect = LayerEffect.defaults(
        id: const EffectId('lens'),
        kind: EffectKind.cameraLensBlur,
      );
      expect(
        {
          for (final id in [
            'highlightGain',
            'highlightThreshold',
            'highlightSaturation',
            'highlightPreserve',
            'irisSoftness',
            'irisAberration',
            'useLinearWorkingSpace',
          ])
            id: effect.parameters[id]!.value,
        },
        {
          'highlightGain': 0,
          'highlightThreshold': 255,
          'highlightSaturation': 0,
          'highlightPreserve': 0,
          'irisSoftness': 0,
          'irisAberration': 0,
          'useLinearWorkingSpace': 0,
        },
      );
      // How strong its rim is and of what colour are told apart: a lamp's
      // behind what is looked at, once there is one.
      const kind = EffectKind.cameraLensBlur;
      final strength = kind.parameterSpec('irisAberration')!;
      expect((strength.minimum, strength.maximum), (0, 100));
      expect(kind.parameterSpec('irisEdgeColor')!.defaultValue, 0xFF0080FF);
      // And stand one under the other, the iris's own.
      final iris = effectLayoutOf(kind).parts.first.holds;
      expect(
        iris.skipWhile((id) => id != 'irisAberration'),
        ['irisAberration', 'irisEdgeColor'],
      );
    });
  });
}
