import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/channel_curves.dart';
import 'package:anicel/src/core/channel_tables.dart';
import 'package:anicel/src/core/color_matrix.dart' show luminanceOf;

/// What the curves of `channel_curves.dart` are, by hand; what comes of a
/// colour by them, in
/// the_colour_effects_draw_by_their_formulas_test.dart.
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
  });

  /// That [curve] goes up all the way, or [flat]s out at an end alone.
  void rises(ChannelCurve curve, {bool flat = false, required String of}) {
    var last = curve(0);
    for (var at = 1; at <= 4096; at += 1) {
      final value = curve(at / 4096);
      expect(
        value,
        flat && (last == 0 || last == 1)
            ? greaterThanOrEqualTo(last)
            : greaterThan(last),
        reason: '$of at $at',
      );
      last = value;
    }
  }

  test('a balance moves black and white a quarter of the way at the most, '
      'and bends the middle by a power of two', () {
    List<double> ends({double dark = 0, double middle = 0, double light = 0}) {
      final curve = BalanceCurve(
        shadow: dark,
        midtone: middle,
        highlight: light,
      );
      return [for (final value in [0.0, 0.5, 1.0]) curve.of(value)];
    }

    expect(ends(dark: 1), [0.25, 0.625, 1]);
    expect(ends(dark: -1), [0, 0.375, 1]);
    expect(ends(light: -1), [0, 0.375, 0.75]);
    expect(ends(light: 1), [0, 0.625, 1]);
    expect(ends(middle: 1), [0, closeTo(0.70711, 1e-5), 1]);
    expect(ends(middle: -1), [0, closeTo(0.25, 1e-9), 1]);
    for (final dark in [-1.0, 0.3, 1.0]) {
      for (final middle in [-1.0, 0.0, 0.7]) {
        for (final light in [-1.0, 0.4, 1.0]) {
          rises(
            BalanceCurve(shadow: dark, midtone: middle, highlight: light).of,
            flat: true,
            of: '$dark $middle $light',
          );
        }
      }
    }
  });

  test('a balance that keeps the light makes no grey lighter or darker', () {
    for (final three in [
      [1.0, 0.0, 0.0],
      [-0.4, 0.2, 1.0],
      [0.5, 0.5, 0.5],
    ]) {
      final kept = balanceOfNoLight(three);
      expect(luminanceOf(kept[0], kept[1], kept[2]), closeTo(0, 1e-12));
      expect(kept[0] - kept[1], closeTo(three[0] - three[1], 1e-12));
      expect(kept[2] - kept[1], closeTo(three[2] - three[1], 1e-12));
    }
  });

  test('a stretch lifts the darkest so many times, and white not at all', () {
    for (final stretch in [1.0, 2.5, 4.0]) {
      final curve = PedestalCurve(
        gamma: 1,
        pedestal: 0,
        gain: 1,
        blackStretch: stretch,
      ).of;
      expect(curve(1e-6) / 1e-6, closeTo(stretch, 1e-4));
      expect(curve(0.5), 0.5 * (1 + (stretch - 1) / 4));
      expect(curve(1), 1);
      rises(curve, of: '$stretch');
    }
  });
}
