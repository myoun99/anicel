import 'package:anicel/src/core/light_table.dart';
import 'package:anicel/src/core/oklab.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/effect_operation.dart';
import 'package:anicel/src/services/glow.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/an_effect_sampled.dart';

/// fx Glow's lanes as the words the engine's two ops take
/// (a-glow-joins-the-fx-list); what the engine makes of them is
/// a_glow_lays_the_light_of_its_picture_test's and glow_tests.rs's.
void main() {
  Glow of(Map<String, double> lanes) => Glow.of(fx(EffectKind.glow, lanes));

  /// Where a colour lies in OKLab, as the light's words have one.
  List<int> placed(int argb) {
    final (:light, :red, :yellow) = oklabOf([
      for (final by in const [16, 8, 0]) (argb >> by & 0xFF) * 257,
    ]);
    return [light, red, yellow];
  }

  test('as it is added: past 60 percent, in its own colours, once over', () {
    final glow = of(const {});
    // 60 percent of 65535, and all that is left to white.
    expect(glow.bright.take(3), [0, 39321, 26214]);
    expect(glow.bright.skip(3), LightTable.srgb.words);
    expect(glow.reach, 10);
    expect(glow.operation, EffectOperation.add);
    expect(glow.light.take(7), [1, 1, 0, 0, 256, 0, 0x8000]);
    expect(glow.light.skip(7).take(6), [
      ...placed(0xFFFFFFFF), ...placed(0xFF000000), //
    ]);
    expect(glow.light.skip(13), oklabWords);
  });

  test('what is asked of a pixel is Glow Based On\'s, whatever Glow Colors '
      'says', () {
    int asked(double basedOn, double colors) =>
        of({'glowBasedOn': basedOn, 'glowColors': colors}).bright.first;
    expect([asked(1, 0), asked(1, 1)], [0, 0], reason: 'how bright it is');
    expect([asked(0, 0), asked(0, 1)], [1, 1], reason: 'how opaque it is');
  });

  test('🚨a glow shines in the colours Glow Colors says, whatever it is '
      'based on', () {
    int cycle(double basedOn, double colors) => of({
      'glowBasedOn': basedOn,
      'glowColors': colors,
    }).light[3];
    expect([cycle(1, 0), cycle(0, 0)], [0, 0], reason: 'its own');
    expect([cycle(1, 1), cycle(0, 1)], [2, 2], reason: 'the two');
  });

  test('a pixel shines from the threshold on, and all of it at white', () {
    List<int> way(double threshold) =>
        of({'glowThreshold': threshold}).bright.sublist(1, 3);
    expect(way(0), [0, 65535]);
    expect(way(25), [16384, 49151]);
    // Nothing is past white; no way is none long.
    expect(way(100), [65535, 1]);
  });

  test('its lanes are the light\'s words', () {
    expect(
      of({
        'compositeOriginal': 2,
        'glowIntensity': 2.5,
        'glowColors': 1,
        'colorLooping': 3,
        'glowColorA': 0xFF112233 + 0.0,
        'glowColorB': 0xFFA0B0C0 + 0.0,
        'colorLoops': 1.5,
        'colorPhase': 30,
        'glowMidpoint': 25,
      }).light.take(13),
      // Half a time more is 32767.5 of 65535, and 30 degrees a twelfth of
      // a turn, however often it goes round.
      [
        ...[2, 2, 32768, 2, 384, 5461, 0x4000],
        ...placed(0xFFA0B0C0),
        ...placed(0xFF112233),
      ],
    );
  });

  test('Color Looping says how the colours go round and which is first', () {
    final a = placed(0xFF112233);
    final b = placed(0xFFA0B0C0);
    List<int> way(double looping) {
      final light = of({
        'glowColors': 1,
        'colorLooping': looping,
        'glowColorA': 0xFF112233 + 0.0,
        'glowColorB': 0xFFA0B0C0 + 0.0,
      }).light;
      return [light[3], ...light.sublist(7, 13)];
    }

    expect(way(0), [1, ...a, ...b], reason: 'Sawtooth A>B');
    expect(way(1), [1, ...b, ...a], reason: 'Sawtooth B>A');
    expect(way(2), [2, ...a, ...b], reason: 'Triangle A>B>A');
    expect(way(3), [2, ...b, ...a], reason: 'Triangle B>A>B');
  });

  test('a phase is where it stands round the turn, whichever way it came',
      () {
    int phase(double degrees) => of({'colorPhase': degrees}).light[5];
    expect(phase(90), 0x4000);
    expect(phase(450), 0x4000);
    expect(phase(-90), 0xC000);
    expect(phase(360), 0);
    expect(phase(359.9999), 0, reason: 'all round is none');
  });

  // After Effects' own menu, in its order.
  test('🚨each word of Glow Operation is its operation, and that After '
      'Effects\' of the same name', () {
    const inAfterEffects = [
      'None', 'Normal', 'Add', 'Multiply', 'Dissolve', 'Screen', //
      'Overlay', 'Soft Light', 'Hard Light', 'Darken', 'Lighten', //
      'Difference', 'Hue', 'Saturation', 'Color', 'Luminosity', //
      'Color Dodge', 'Color Burn', 'Exclusion', 'Stencil Alpha', //
      'Stencil Luma', 'Silhouette Alpha', 'Silhouette Luma', //
      'Luminescent Premul', 'Alpha Add',
    ];
    final words = EffectKind.glow.parameterSpec('glowOperation')!.choices;
    expect(words, hasLength(EffectOperation.values.length));
    for (final (at, word) in words.indexed) {
      final operation = EffectOperation.of(
        fx(EffectKind.glow, {'glowOperation': at.toDouble()}),
        'glowOperation',
      );
      expect(inAfterEffects[operation.inGlow - 1], word.label);
      expect(
        operation.name.toLowerCase(),
        word.label.replaceAll(' ', '').toLowerCase(),
      );
      expect(
        operation.mode?.name,
        switch (operation) {
          EffectOperation.none => null,
          // The app's name for it.
          EffectOperation.color => 'chroma',
          _ => operation.name,
        },
      );
    }
  });
}
