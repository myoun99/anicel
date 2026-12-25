/// A COLOUR MADE STRONGER WHERE IT IS WEAK — After Effects' Vibrance, and
/// the Saturation it has beside it, laid after.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, 32,768 colours a case, on
/// eleven-colour-effects-join-the-fx-list), its figures what those came to:
/// in light, a skin's hues are moved less, and a colour the less the
/// stronger or the darker it is.
library;

import 'double_hexcone.dart';
import 'light_table.dart';
import 'pixel_law.dart';

final class Vibrance implements PixelLaw {
  /// Each −1…1.
  factory Vibrance({required double vibrance, required double saturation}) =>
      Vibrance._([
        (vibrance * wholeShare).round(),
        (saturation * wholeShare).round(),
        ..._light.words,
      ]);

  Vibrance._(this.words);

  static final LightTable _light = LightTable.srgb;

  /// Whether it is no change.
  bool get changesNothing => words[0] == 0 && words[1] == 0;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.vibrance;

  @override
  WideColour through(int red, int green, int blue) {
    final [r, g, b] = _saturated(
      _vibrant([
        for (final channel in [red, green, blue]) _light.lightOf(channel),
      ], words[0]),
      words[1],
    );
    return (
      red: _light.valueOf(r),
      green: _light.valueOf(g),
      blue: _light.valueOf(b),
    );
  }
}

List<int> _vibrant(List<int> light, int by) {
  final most = light.reduce((a, b) => a > b ? a : b);
  final least = light.reduce((a, b) => a < b ? a : b);
  if (by == 0 || most == least) {
    return light;
  }
  final strong = shareOf(most - least, most);
  final weak = wholeShare - strong;
  // What there is to do by how light it is: none at black, all from a
  // sixteenth of the light on.
  final lit = most >> 4 < wholeShare ? most >> 4 : wholeShare;
  final deep = partOf(lit, 2 * wholeShare - lit);
  final spread = wholeShare - partOf(strong, weak);
  final bends = partOf(
    partOf(wholeShare - (most >> 8), wholeShare - partOf(spread, spread)),
    deep,
  );
  final int saturation;
  final int brighter;
  if (by < 0) {
    final held = partOf(deep, partOf(strong, wholeShare + strong) >> 1);
    saturation = partOf(
      partOf(strong, wholeShare - (-by >> 2)),
      wholeShare - partOf(-by, wholeShare - held),
    );
    brighter = -partOf(bends, -by);
  } else {
    final skin = partOf(
      _skin(hlsOf(light).hue),
      wholeShare - partOf(strong, strong),
    );
    final way = partOf(by, wholeShare - partOf(skin, wholeShare - by));
    final room = partOf(
      partOf(partOf(way, _fiveSixths), partOf(weak, wholeShare - (least >> 8))),
      partOf(deep, wholeShare - partOf(skin, _skinHolds)),
    );
    final whole = wholeShare - room;
    saturation = shareOf(strong < whole ? strong : whole, whole);
    brighter = partOf(bends, way) >> 2;
  }
  final top = lightPart(most, wholeShare + brighter);
  return [
    for (final channel in light)
      lightPart(
        top,
        wholeShare - partOf(shareOf(most - channel, most - least), saturation),
      ),
  ];
}

/// 5/6 of 2^16, and .485.
const int _fiveSixths = 54613;
const int _skinHolds = 31785;

/// How much of a skin's [hue] is: whole from red to 30 degrees, none from 45
/// on, and from 300 on more again.
int _skin(int hue) => hue <= 1 << 15
    ? wholeShare
    : hue < 3 << 14
    ? ((3 << 14) - hue) << 2
    : hue <= 5 << 16
    ? 0
    : hue - (5 << 16);

List<int> _saturated(List<int> light, int by) {
  final grey = lightPart(light[0], 18874) + lightPart(light[1], 46662);
  return [
    for (final channel in light)
      _noLess(
        channel < grey
            ? grey - lightPart(grey - channel, wholeShare + by)
            : grey + lightPart(channel - grey, wholeShare + by),
      ),
  ];
}

int _noLess(int light) => light < 0 ? 0 : light;
