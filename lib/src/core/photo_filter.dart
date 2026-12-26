/// A COLOUR SEEN THROUGH A COLOURED GLASS — After Effects' Photo Filter: of
/// the light a colour is, what the glass lets through.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, its twenty filters and one
/// of its own, on eleven-colour-effects-join-the-fx-list): a value's 2.4th
/// power is its light, and a glass takes from light's X, Y and Z by what it
/// lets through of white's. Where one leaves a channel past white, it is cut
/// there before the brightness is kept (four of them so, 2026-12-23, on
/// what-reads-round-a-pixel-joins-the-fx-list).
library;

import 'dart:math' as math;

import 'light_table.dart';
import 'pixel_law.dart';
import 'wide_blend.dart';
import 'matrix3.dart';
import 'xyz_light.dart';

/// What AE's Photo Filter is of, in its menu's order — its last, one of the
/// effect's own colour, is no glass here (`PhotoFilter.of`).
enum PhotoGlass {
  warming85.lab(67.06, 32, 120),
  warmingLba.lab(71.36, 32, 120),
  warming81.shown(0xebb113),
  cooling80.lab(45, 18, -123),
  coolingLbb.lab(48.22, 48, -122),
  cooling82.lab(61, -59, -119),
  red.shown(0xea1a1a),
  orange.shown(0xf38417),
  yellow.lab(90, -5, 85),
  green.shown(0x19c919),
  cyan.shown(0x1dcbea),
  blue.shown(0x1d35ea),
  violet.shown(0x9b1dea),
  magenta.shown(0xe317e3),
  sepia.shown(0xac7a33),
  deepRed.lab(51.36, 115, 120),
  deepBlue.lab(14.07, 32, -110),
  deepEmerald.lab(46.25, -107, 120),
  deepYellow.lab(87, 3, 120),
  underwater.lab(70, -47, -4);

  /// One AE keeps as L*a*b*.
  const PhotoGlass.lab(this._first, this._second, this._third) : _shown = null;

  /// One AE keeps as a colour a screen shows, red first.
  const PhotoGlass.shown(int this._shown)
    : _first = 0,
      _second = 0,
      _third = 0;

  final double _first;
  final double _second;
  final double _third;
  final int? _shown;

  /// How much it lets through of white's X, Y and Z.
  List<double> get through {
    if (_shown case final shown?) {
      return _ofWhite([
        for (final at in [16, 8, 0]) srgbLight(((shown >> at) & 0xff) / 255),
      ]);
    }
    final y = (_first + 16) / 116;
    return [
      for (final on in [y + _second / 500, y, y - _third / 200])
        math.max(
          0,
          on > 6 / 29 ? on * on * on : (on - 16 / 116) * 27 * 116 / 24389,
        ),
    ];
  }
}

final class PhotoFilter implements PixelLaw {
  /// [density], 0…1, of what lets [through] so much of white's X, Y and Z —
  /// and the colour as bright as it was, where that is kept.
  factory PhotoFilter(
    List<double> through, {
    required double density,
    required bool keepsBrightness,
  }) {
    final left = [for (final part in through) 1 - density + density * part];
    final of = multiplied3(
      xyzD50ToSrgb,
      multiplied3(diagonal3(left), srgbToXyzD50),
    );
    return PhotoFilter._([
      for (final share in of) (share * 65536).round(),
      if (keepsBrightness) 1 else 0,
      ..._light.words,
    ]);
  }

  /// One of the glass a screen shows as [argb].
  factory PhotoFilter.of(
    int argb, {
    required double density,
    required bool keepsBrightness,
  }) => PhotoFilter(
    _ofWhite([
      for (final at in [16, 8, 0])
        _light.lightOf(((argb >> at) & 0xff) * 257) / wholeLight,
    ]),
    density: density,
    keepsBrightness: keepsBrightness,
  );

  PhotoFilter._(this.words);

  static final LightTable _light = LightTable.power;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.glass;

  @override
  WideColour through(int red, int green, int blue) {
    final was = [red, green, blue];
    final light = [for (final channel in was) _light.lightOf(channel)];
    int left(int to) {
      var made = 0;
      for (var from = 0; from < 3; from += 1) {
        final share = words[to * 3 + from];
        final part = lightPart(light[from], share.abs());
        made += share < 0 ? -part : part;
      }
      return _light.valueOf(made < 0 ? 0 : made);
    }

    final made = [left(0), left(1), left(2)];
    final [r, g, b] = words[9] == 1
        ? withBlendLuminosity(made, blendLuminosity(was))
        : made;
    return (red: r, green: g, blue: b);
  }
}

/// How much of white's X, Y and Z is in the [light] of a red, green and
/// blue.
List<double> _ofWhite(List<double> light) {
  final white = applied3(srgbToXyzD50, const [1, 1, 1]);
  return [
    for (final (at, part) in applied3(srgbToXyzD50, light).indexed)
      part / white[at],
  ];
}
