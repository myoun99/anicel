/// CURVES EACH CHANNEL IS BENT BY ON ITS OWN — fx Exposure,
/// Gamma/Pedestal/Gain, Color Balance and Tritone, each what one channel's
/// value comes out as, 0…1 in and out. `ChannelTables.of` lays them as the
/// tables the engine and the eyedropper read.
library;

import 'alike_maths.dart';
import 'color_matrix.dart' show luminanceOf;
import 'light_table.dart' show srgbLight, srgbValue;

/// What a channel's value comes out as.
typedef ChannelCurve = double Function(double value);

/// fx Tritone over one channel of a grey: from [shadow] through [middle],
/// halfway, to [highlight], straight between them.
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
///
/// ↩️Till 2026-12-26 its light was the 2.4th power, 「🔬Read off After Effects
/// 2027 (검증 2026-12-23, 256 greys or 32,768 colours a case, on eleven-colour-
/// effects-join-the-fx-list): within 0.03 of 255」. ⚠️That the offset goes on
/// before the gamma bends is as it was read then, and no source is told for it.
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

/// fx Gamma/Pedestal/Gain over one channel: from [pedestal] at black to
/// [gain] at white, bent by [gamma] between — and what comes of it lifted,
/// [blackStretch] times next to black, less and less toward white and none
/// there. It rises all the way up to a stretch of four.
///
/// ↩️Only the half next to black was lifted, as After Effects 2027 was read
/// to do (2026-12-23), till 2026-12-26 (유저: our own, on published formulas
/// — card effects-made-our-own-way).
/// ⚠️That the gamma bends before the two ends are laid is as it was read
/// then, and no source is told for it.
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
    final dark = 1 - put;
    return put * (1 + (blackStretch - 1) * dark * dark);
  }
}

/// fx Color Balance over one channel: a gain, an offset and a power, in that
/// order — the American Society of Cinematographers' Color Decision List —,
/// told by where they leave black, the middle and white.
///
/// Each −1…1: [shadow] moves black and [highlight] white, a quarter of the
/// way from the one to the other at the most, and what lies between the less
/// the farther it is; [midtone] bends the way between them by a power of
/// two at the most, and leaves the ends.
///
/// ↩️One gamma bent by all three, its toe a cubic, and the ends cut, as After
/// Effects 2027 was read to do (2026-12-23), till 2026-12-26 (유저: our own,
/// on published formulas — card effects-made-our-own-way).
final class BalanceCurve {
  BalanceCurve({
    required double shadow,
    required double midtone,
    required double highlight,
  }) : _offset = shadow * _most,
       _slope = 1 + (highlight - shadow) * _most,
       _power = alikePower(2, -midtone);

  static const double _most = 0.25;

  final double _slope;
  final double _offset;
  final double _power;

  double of(double value) =>
      alikePower((value * _slope + _offset).clamp(0.0, 1.0), _power);
}

/// A balance of red, green and blue without what of it makes a grey lighter
/// or darker (Preserve Luminosity): each less what the three are together,
/// as bright as Rec. 709 has them.
List<double> balanceOfNoLight(List<double> three) {
  final light = luminanceOf(three[0], three[1], three[2]);
  return [for (final each in three) each - light];
}
