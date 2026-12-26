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

  test('as it is added: past 60 percent, in its own colours, once over', () {
    final glow = of(const {});
    // 153 of 255 and sixteen either way.
    expect(glow.bright, [0, 137 * 257, 32 * 257]);
    expect(glow.reach, closeTo(11.76, 1e-9));
    expect(glow.operation, EffectOperation.add);
    expect(glow.light, [1, 1, 0, 0, 0xFFFFFF, 0, 256, 0, 0x8000]);
  });

  test('what is asked of a pixel is Glow Based On\'s and Glow Colors\'', () {
    int asked(double basedOn, double colors) =>
        of({'glowBasedOn': basedOn, 'glowColors': colors}).bright.first;
    expect(asked(1, 0), 0, reason: 'each channel');
    expect(asked(1, 1), 1, reason: 'how light the pixel is');
    expect(asked(0, 1), 2, reason: 'how opaque it is');
    expect(asked(0, 0), 2, reason: 'the alpha has no colour of its own');
  });

  test('a glow based on the alpha is in two colours, whatever Glow Colors '
      'says', () {
    int cycle(double basedOn, double colors) => of({
      'glowBasedOn': basedOn,
      'glowColors': colors,
    }).light[3];
    expect(cycle(1, 0), 0);
    expect([cycle(1, 1), cycle(0, 0), cycle(0, 1)], [2, 2, 2]);
  });

  test('a threshold within sixteen of an end fades in up to that end', () {
    expect(of({'glowThreshold': 0}).bright.skip(1), [0, 16 * 257]);
    expect(of({'glowThreshold': 100}).bright.skip(1), [239 * 257, 16 * 257]);
    // 5.1 of 255.
    expect(of({'glowThreshold': 2}).bright.skip(1), [0, 5423]);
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
      }).light,
      // Half a time more is 32767.5 of 65535, and 30 degrees a twelfth of
      // a turn, however often it goes round.
      [2, 2, 32768, 2, 0xC0B0A0, 0x332211, 384, 5461, 0x4000],
    );
  });

  test('Color Looping says how the colours go round and which is first', () {
    const a = 0x332211;
    const b = 0xC0B0A0;
    List<int> way(double looping) => of({
      'glowColors': 1,
      'colorLooping': looping,
      'glowColorA': 0xFF112233 + 0.0,
      'glowColorB': 0xFFA0B0C0 + 0.0,
    }).light.sublist(3, 6);
    expect(way(0), [1, a, b], reason: 'Sawtooth A>B');
    expect(way(1), [1, b, a], reason: 'Sawtooth B>A');
    expect(way(2), [2, a, b], reason: 'Triangle A>B>A');
    expect(way(3), [2, b, a], reason: 'Triangle B>A>B');
  });

  test('a phase is where it stands round the turn, whichever way it came',
      () {
    int phase(double degrees) => of({'colorPhase': degrees}).light[7];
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
