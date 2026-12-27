/// LIGHT, AS FAR AS A CHANNEL'S VALUE STANDS FOR IT: a curve kept as a table
/// the laws of one pixel go into light by and come back out of it.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `linear.wgsl`: a table's
/// 257 places are of the 16-bit scale, its light 2^24 at one, and between
/// two of them it is a line — so coming back is the same line read the
/// other way, on every device.
library;

import 'dart:typed_data';

import 'alike_maths.dart';

/// All the light there is.
const int wholeLight = 1 << 24;

final class LightTable {
  LightTable._(double Function(double value) of)
    : words = Uint32List.fromList([
        for (var at = 0; at <= _places; at += 1)
          (of(at / _places) * wholeLight).round(),
      ]);

  /// sRGB's own.
  ///
  /// 🚨A CHANNEL'S LIGHT IS THIS CURVE'S, whoever works in light. ↩️A photo
  /// filter and an exposure took its 2.4th power, as After Effects was seen
  /// to (2026-12-23): one law since 2026-12-26 (card
  /// effects-made-our-own-way).
  static final LightTable srgb = LightTable._(srgbLight);

  /// A value's cube, whose way back is its cube root: what OKLab's cones
  /// answer a light with (`oklab.dart`).
  static final LightTable cube = LightTable._((value) => value * value * value);

  static const int _places = 256;

  /// The table as `linear.wgsl` reads it.
  final Uint32List words;

  /// The light a channel of [value], 0…65535, stands for.
  int lightOf(int value) {
    // 65535 to 65536, so that white falls on the last place.
    final on = value + (value >> 15);
    final (at, past) = (on >> 8, on & 255);
    return past == 0
        ? words[at]
        : words[at] + (((words[at + 1] - words[at]) * past + 128) >> 8);
  }

  /// The last place but white's whose light is no more than [light].
  int placeOf(int light) {
    var at = 0;
    for (var step = _places >> 1; step > 0; step >>= 1) {
      at += words[at + step] <= light ? step : 0;
    }
    return at;
  }

  /// The value [light] is shown by — white where it is all there is or more.
  int valueOf(int light) {
    if (light >= words[_places]) {
      return 65535;
    }
    final at = placeOf(light);
    final gap = words[at + 1] - words[at];
    final on = (at << 8) + (((light - words[at]) << 8) + (gap >> 1)) ~/ gap;
    return on > 32768 ? on - 1 : on;
  }
}

/// The light a channel of [value], 0…1, stands for by sRGB's own curve,
/// straight near black (IEC 61966-2-1).
double srgbLight(double value) => value <= 0.04045
    ? value / 12.92
    : alikePower((value + 0.055) / 1.055, 2.4);

/// What a channel shows [light], none or more, by: [srgbLight] back.
double srgbValue(double light) => light <= 0.0031308
    ? light * 12.92
    : 1.055 * alikePower(light, 1 / 2.4) - 0.055;

/// As much of [light] as [share] of 2^16 is — [light] below 2^26, its high
/// bits and its low twelve apart, as they fit a word in the engine.
int lightPart(int light, int share) =>
    ((light >> 12) * share + (((light & 4095) * share) >> 12) + 8) >> 4;
