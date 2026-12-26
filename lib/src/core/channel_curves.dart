/// CURVES EACH CHANNEL IS BENT BY ON ITS OWN — After Effects' Exposure,
/// Gamma/Pedestal/Gain, Color Balance and Tritone, each what one channel's
/// value comes out as, 0…1 in and out. `ChannelTables.of` lays them as the
/// tables the engine and the eyedropper read.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, 256 greys or 32,768
/// colours a case, on eleven-colour-effects-join-the-fx-list): within 0.3 of
/// 255 of its Color Balance; its Gamma/Pedestal/Gain rounds to bytes, which
/// is not followed. An Exposure is no reading of it.
library;

import 'alike_maths.dart';
import 'light_table.dart' show srgbLight, srgbValue;

/// What a channel's value comes out as.
typedef ChannelCurve = double Function(double value);

/// After Effects' Tritone over one channel of a grey: from [shadow] through
/// [middle], halfway, to [highlight], straight between them.
final class ToneCurve {
  const ToneCurve({
    required this.shadow,
    required this.middle,
    required this.highlight,
  });

  final double shadow;
  final double middle;
  final double highlight;

  double of(double value) => value < 0.5
      ? shadow + (middle - shadow) * 2 * value
      : middle + (highlight - middle) * (2 * value - 1);
}

/// An exposure over one channel: its light made two to the [exposure] times
/// as much — a photograph's stops —, [offset] more, and bent by [gamma].
///
/// Its light is sRGB's ([srgbLight]), and what is below nothing is nothing.
final class ExposureCurve {
  const ExposureCurve({
    required this.exposure,
    required this.offset,
    required this.gamma,
    required this.inLight,
  });

  final double exposure;
  final double offset;
  final double gamma;

  /// Whether it works on the channel's light, and not the channel as it is
  /// (AE's Bypass Linear Light Conversion).
  final bool inLight;

  double of(double value) {
    final light = inLight ? srgbLight(value) : value;
    final put = light * alikePower(2, exposure) + offset;
    if (put <= 0) {
      return 0;
    }
    final bent = alikePower(put, 1 / gamma);
    return inLight ? srgbValue(bent) : bent;
  }
}

/// After Effects' Gamma/Pedestal/Gain over one channel: from [pedestal] at
/// black to [gain] at white, bent by [gamma] between — and the dark half of
/// what comes of it lifted, [blackStretch] times at black and not at all at
/// the middle.
final class PedestalCurve {
  const PedestalCurve({
    required this.gamma,
    required this.pedestal,
    required this.gain,
    required this.blackStretch,
  });

  final double gamma;
  final double pedestal;
  final double gain;
  final double blackStretch;

  double of(double value) {
    final way = alikePower(value, 1 / gamma);
    final put = (pedestal + way * (gain - pedestal)).clamp(0.0, 1.0);
    if (put >= 0.5) {
      return put;
    }
    final dark = 1 - 2 * put;
    return put * (1 + (blackStretch - 1) * dark * dark);
  }
}


/// After Effects' Color Balance over one channel: what is dark, between and
/// light of it moved by [shadow], [midtone] and [highlight], −1…1 each.
///
/// All of them bend it by one gamma, the shadow's and the highlight's half
/// as much as the midtone's; a shadow taken down cuts the darkest away and a
/// highlight taken up the lightest, 100 of 255 at the most.
final class BalanceCurve {
  factory BalanceCurve({
    required double shadow,
    required double midtone,
    required double highlight,
  }) => BalanceCurve._(
    black: shadow < 0 ? -shadow : 0,
    white: highlight > 0 ? highlight : 0,
    lift: shadow / 2 + midtone + highlight / 2,
  );

  BalanceCurve._({
    required double black,
    required double white,
    required double lift,
  }) : _black = black * _cut,
       _white = 1 - white * _cut,
       _gamma = _GammaWithToe(lift);

  /// The three channels' curves with their light kept (AE's Preserve
  /// Luminosity) — which is no light put back: the values are taken against
  /// each other first. The least dark of the three keeps its black and the
  /// least light its white, the others cut by how far they are from it, and
  /// the midtones alone bend, as far as each is from between the farthest
  /// two.
  static List<BalanceCurve> keepingLight({
    required List<double> shadows,
    required List<double> midtones,
    required List<double> highlights,
  }) {
    final darkest = shadows.reduce(_larger);
    final least = highlights.reduce(_smaller);
    final middle =
        (midtones.reduce(_larger) + midtones.reduce(_smaller)) / 2;
    return [
      for (var channel = 0; channel < 3; channel += 1)
        BalanceCurve._(
          black: darkest - shadows[channel],
          white: highlights[channel] - least,
          lift: midtones[channel] - middle,
        ),
    ];
  }

  static const double _cut = 100 / 255;

  final double _black;
  final double _white;
  final _GammaWithToe _gamma;

  double of(double value) {
    final (past, between) = (value - _black, _white - _black);
    // Cut from both ends past each other, which only a light kept can: from
    // the white on it is white, whatever the black (🔬AE 2027, 2026-12-23,
    // on what-reads-round-a-pixel-joins-the-fx-list).
    if (between <= 0) {
      return value >= _white ? 1 : 0;
    }
    return _gamma.of((past / between).clamp(0.0, 1.0));
  }

  static double _larger(double a, double b) => a > b ? a : b;

  static double _smaller(double a, double b) => a < b ? a : b;
}

/// A gamma of two to the [lift], to the hundredth, whose curve does not leave
/// black straight up: a gamma over 1 does, so below where its own curve goes
/// there is a toe, a cubic from black that meets it along its slope.
///
/// 🔬Where the toe ends and how steep it leaves black were read at six
/// gammas from 1.15 to 4, the two laws below through all of them.
final class _GammaWithToe {
  factory _GammaWithToe(double lift) {
    final gamma = (alikePower(2, lift) * 100).round() / 100;
    if (gamma <= 1) {
      return _GammaWithToe._(gamma, toe: 0, first: 0, second: 0, third: 0);
    }
    final toe = alikePower(2, -(gamma + 1 / (gamma - 1)));
    final first = alikePower(2, gamma - 3);
    final slant = alikePower(toe, 1 / gamma) / toe;
    // The cubic's two last weights: what is left of the slant, and of the
    // slope, where it meets the curve.
    final (left, steeper) = (slant - first, slant / gamma - first);
    return _GammaWithToe._(
      gamma,
      toe: toe,
      first: first,
      second: (3 * left - steeper) / toe,
      third: (steeper - 2 * left) / (toe * toe),
    );
  }

  const _GammaWithToe._(
    this.gamma, {
    required this.toe,
    required this.first,
    required this.second,
    required this.third,
  });

  final double gamma;
  final double toe;
  final double first;
  final double second;
  final double third;

  double of(double value) => value < toe
      ? ((third * value + second) * value + first) * value
      : alikePower(value, 1 / gamma);
}
