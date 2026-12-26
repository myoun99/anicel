/// A COLOUR SEEN THROUGH A COLOURED GLASS — fx Photo Filter: of the light a
/// colour is, what the glass lets through.
///
/// A glass takes from each light so many times over what it takes the first
/// time, the thicker it is (the law of Bouguer, Lambert and Beer): what it
/// holds back is told as its absorbance, the tenth powers it is weaker by,
/// and a glass of half the density holds half of that. So one laid twice is
/// one twice as dense, and a colour never turns past it.
///
/// ↩️It was twenty glasses' colours as After Effects keeps them, laid
/// straight between clear and whole in light's X, Y and Z, till 2026-12-26
/// (card effects-made-our-own-way, 유저 「공개된식을 기반으로 하면서」).
library;

import 'dart:math' as math;

import 'alike_maths.dart';
import 'light_table.dart';
import 'pixel_law.dart';
import 'wide_blend.dart';

/// The glasses of its menu, in its order — its last, one of the effect's own
/// colour, is none here (`PhotoFilter.of`).
///
/// Six turn one lamp's light to another's; of the rest a plain one holds
/// back nine tenths of the light its colour has none of and lets four
/// through of what it has some of, and a deep one is two of it.
enum PhotoGlass {
  warming85.turns(112),
  warmingLba.turns(80),
  warming81.turns(18),
  cooling80.turns(-131),
  coolingLbb.turns(-80),
  cooling82.turns(-21),
  red(0, 1, 1),
  orange(0, .4, 1),
  yellow(0, 0, 1),
  green(1, 0, 1),
  cyan(1, 0, 0),
  blue(1, 1, 0),
  violet(.4, 1, 0),
  magenta(0, 1, 0),
  sepia(.1, .3, .7),
  deepRed(0, 2, 2),
  deepBlue(2, 2, 0),
  deepEmerald(2, 0, .8),
  deepYellow(0, 0, 2),

  /// Five metres of water, by what a metre of it holds back at the three
  /// lights: 0.264, 0.0565 and 0.0101 of e (Pope and Fry, "Absorption
  /// spectrum (380–700 nm) of pure water", 1997).
  underwater(.264 * _fiveMetres, .0565 * _fiveMetres, .0101 * _fiveMetres);

  /// One that holds back so much of the red, the green and the blue light.
  const PhotoGlass(this._red, this._green, this._blue) : _mired = 0;

  /// One that turns a lamp's light by [_mired], a millionth of a kelvin's
  /// inverse each: as much colder is as much more of a short wave's than of
  /// a long one's, by Wien's law, whatever the lamp. Kodak's Wratten 85 is
  /// one of 112, 81A 18, 80A −131 and 82A −21; a light balancing glass is
  /// sold of 80 either way.
  const PhotoGlass.turns(this._mired)
    : _red = 0,
      _green = 0,
      _blue = 0;

  final double _red;
  final double _green;
  final double _blue;
  final double _mired;

  /// Five of a metre's, told in tenth powers.
  static const double _fiveMetres = 5 / math.ln10;

  /// The waves sRGB's red, green and blue lights look like, in nanometres.
  static const List<double> _waves = [611.4, 549.1, 464.2];

  /// Planck's second constant, in millionths of a kelvin's inverse and
  /// nanometres (14387.77 µm·K), told in tenth powers.
  static const double _planck = 14.38777 / math.ln10;

  /// How much it holds back of the red, the green and the blue light: its
  /// absorbance at each.
  List<double> get holds {
    if (_mired == 0) {
      return [_red, _green, _blue];
    }
    final by = [for (final wave in _waves) _planck * _mired / wave];
    // It lets all of one light through.
    final least = by.reduce(math.min);
    return [for (final one in by) one - least];
  }
}

final class PhotoFilter implements PixelLaw {
  /// [density], 0…1, of what [holds] back so much of each light — and the
  /// colour as bright as it was, where that is kept.
  factory PhotoFilter(
    List<double> holds, {
    required double density,
    required bool keepsBrightness,
  }) => PhotoFilter._([
    for (final by in holds)
      (alikeExp(-by * density * math.ln10) * 65536).round(),
    if (keepsBrightness) 1 else 0,
    ..._light.words,
  ]);

  /// One of the glass that white shows as [argb] through — but that lets a
  /// hundredth of every light through: one that held back all of a light
  /// would hold it at any density.
  factory PhotoFilter.of(
    int argb, {
    required double density,
    required bool keepsBrightness,
  }) => PhotoFilter(
    [
      for (final at in [16, 8, 0])
        -alikeLog(
              math.max(
                _light.lightOf(((argb >> at) & 0xff) * 257) / wholeLight,
                0.01,
              ),
            ) /
            math.ln10,
    ],
    density: density,
    keepsBrightness: keepsBrightness,
  );

  PhotoFilter._(this.words);

  static final LightTable _light = LightTable.srgb;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.glass;

  @override
  WideColour through(int red, int green, int blue) {
    final was = [red, green, blue];
    final made = [
      for (final (at, channel) in was.indexed)
        _light.valueOf(lightPart(_light.lightOf(channel), words[at])),
    ];
    final [r, g, b] = words[3] == 1
        ? withBlendLuminosity(made, blendLuminosity(was))
        : made;
    return (red: r, green: g, blue: b);
  }
}
