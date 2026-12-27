/// WHAT STAYS OF A PICTURE BY HOW BRIGHT IT IS — fx Luma Key's: a pixel all
/// there or gone, by whether its light lies from one level up to another.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Read off After Effects 2027 (검증
/// 2026-12-24, on what-moves-the-pixels-joins-the-fx-list): of 32,768 colours
/// at a level of 100 the darkest kept lay at 100.01 of 255 and the brightest
/// gone at 100.00, and of 256 greys each of the four key types left what this
/// does.」 How bright a colour is is Rec. 709's since, and no more 0.3, 0.59
/// and 0.11 (card effects-made-our-own-way).
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH ITS KERNEL (rust/src/kernels/
/// effects/blur/band.wgsl), from the same words: the eyedropper reads the
/// pixels the picture shows.
library;

import 'color_matrix.dart' show lumaSumOf, lumaWhole;

/// What a luma key keys out, in the order After Effects lists them.
enum LumaKeyType { brighter, darker, similar, dissimilar }

final class LightBand {
  const LightBand._(this._from, this._past, {required bool outside})
    : _outside = outside;

  /// What fx Luma Key leaves, its [threshold] and [tolerance] of 255.
  factory LightBand.key(
    LumaKeyType type, {
    required double threshold,
    required double tolerance,
  }) {
    final (under, over) = switch (type) {
      LumaKeyType.brighter || LumaKeyType.darker => (threshold, threshold),
      LumaKeyType.similar ||
      LumaKeyType.dissimilar => (threshold - tolerance, threshold + tolerance),
    };
    return switch (type) {
      LumaKeyType.brighter => LightBand._(0, _over(over), outside: false),
      LumaKeyType.darker => LightBand._(0, _over(over), outside: true),
      LumaKeyType.similar => LightBand._(
        _over(under),
        _over(over),
        outside: true,
      ),
      LumaKeyType.dissimilar => LightBand._(
        _over(under),
        _over(over),
        outside: false,
      ),
    };
  }

  /// How bright one of 255 is, as a light is told: a ten-thousandth of the
  /// engine's 16-bit scale's one ([lumaSumOf]).
  static const int _perLevel = 257 * lumaWhole;
  static const int _most = 255 * _perLevel;

  /// The least light over [level] of 255.
  static int _over(double level) =>
      ((level * _perLevel).floor() + 1).clamp(0, _most + 1);

  final int _from;
  final int _past;
  final bool _outside;

  /// The words of its kernel after the paper's four and what it puts.
  List<int> get words => [_from, _past, if (_outside) 1 else 0];

  /// Whether a pixel of this colour stays, each channel 0…65535.
  bool keeps(int red, int green, int blue) {
    final light = lumaSumOf(red, green, blue);
    return (light >= _from && light < _past) != _outside;
  }
}
