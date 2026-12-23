import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/channel_curves.dart';
import 'package:anicel/src/core/channel_tables.dart';

/// What the curves of `channel_curves.dart` are where no render of After
/// Effects says it alone; what it drew is held in
/// the_colour_effects_draw_what_after_effects_drew_test.dart.
void main() {
  List<int> wordsOf(ChannelCurve curve) =>
      ChannelTables.of([curve, (value) => value, (value) => value]).words
          .sublist(0, 128);
  final asItIs = wordsOf((value) => value);

  test('a channel nothing is set of comes out as it went in, to the last '
      'step the engine has, beside one that is', () {
    for (final inLight in [true, false]) {
      expect(
        wordsOf(
          ExposureCurve(exposure: 0, offset: 0, gamma: 1, inLight: inLight).of,
        ),
        asItIs,
      );
    }
    expect(
      wordsOf(
        const PedestalCurve(gamma: 1, pedestal: 0, gain: 1, blackStretch: 1).of,
      ),
      asItIs,
    );
    expect(
      wordsOf(BalanceCurve(shadow: 0, midtone: 0, highlight: 0).of),
      asItIs,
    );
    final (one, none) = ([0.5, 0.5, 0.5], [0.0, 0.0, 0.0]);
    for (final curve in [
      ...BalanceCurve.keepingLight(shadows: one, midtones: one, highlights: one),
      ...BalanceCurve.keepingLight(
        shadows: none,
        midtones: none,
        highlights: none,
      ),
    ]) {
      expect(wordsOf(curve.of), asItIs, reason: 'three alike keep the light');
    }
  });

  test('a balance goes up all the way from black to white, its toe with it',
      () {
    for (final midtone in [0.05, 0.3, 0.7, 1.0]) {
      final curve = BalanceCurve(shadow: 0, midtone: midtone, highlight: 0);
      var last = 0.0;
      for (var at = 1; at <= 4096; at += 1) {
        final value = curve.of(at / 4096);
        expect(value, greaterThan(last), reason: '$midtone at $at');
        last = value;
      }
      expect(curve.of(0), 0);
      expect(curve.of(1), 1);
    }
  });

  test('a light kept that cuts a channel from both ends past each other '
      'leaves it black and white, cut where its white is', () {
    final red = BalanceCurve.keepingLight(
      shadows: [-1, 1, 1],
      midtones: [0, 0, 0],
      highlights: [1, -1, -1],
    ).first;
    expect(
      [for (final value in [0.0, 0.21, 0.22, 0.5, 1.0]) red.of(value)],
      [0, 0, 1, 1, 1],
    );
  });
}
