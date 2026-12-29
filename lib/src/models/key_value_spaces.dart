import 'dart:math' as math;

import 'canvas_point.dart';
import 'key_path_walk.dart';
import 'property_track.dart';

// How the values of each kind of lane pass from one key to the next: the
// [KeyValueSpace] a [PropertyTrack] is read in.

double lerpDouble(double a, double b, double t) => a + (b - a) * t;

/// [lerpDouble] undone: where [value] falls from [a] (0) to [b] (1).
double inverseLerpDouble(double a, double b, double value) =>
    a == b ? 0 : (value - a) / (b - a);

/// A number's [KeyValueSpace].
const KeyValueSpace<double> doubleKeySpace = KeyValueSpace(
  lerp: lerpDouble,
  inverseLerp: inverseLerpDouble,
  parts: (apart: _numberApart, together: _numberTogether),
);

List<double> _numberApart(double value) => [value];

double _numberTogether(List<double> parts) => parts.single;

/// A point's [KeyValueSpace] — Scale's two numbers. ↩️Anchor Point's too,
/// until its keys walked a path ([pathKeySpace]).
const KeyValueSpace<CanvasPoint> pointKeySpace = KeyValueSpace(
  lerp: CanvasPoint.lerp,
  inverseLerp: CanvasPoint.inverseLerp,
  parts: (apart: _pointApart, together: _pointTogether),
);

List<double> _pointApart(CanvasPoint value) => [value.x, value.y];

CanvasPoint _pointTogether(List<double> parts) =>
    CanvasPoint(x: parts[0], y: parts[1]);

/// The [KeyValueSpace] of a lane whose keys walk a path —
/// Position's and Anchor Point's: a point's, its segments walking the path
/// in space their keys bend ([keyPathBetween], I-89 ④).
const KeyValueSpace<CanvasPoint> pathKeySpace = KeyValueSpace(
  lerp: CanvasPoint.lerp,
  inverseLerp: CanvasPoint.inverseLerp,
  walk: keyPathBetween,
  parts: (apart: _pointApart, together: _pointTogether),
);

/// An ARGB colour's [KeyValueSpace], channel by channel like [lerpArgb].
const KeyValueSpace<int> argbKeySpace = KeyValueSpace(
  lerp: lerpArgb,
  distance: _argbDistance,
);

/// A boolean's [KeyValueSpace]: it never tweens ([lerpHold]), so no
/// value falls between two keys.
const KeyValueSpace<bool> boolHoldKeySpace = KeyValueSpace(lerp: lerpHold);

/// A menu's [KeyValueSpace]: the number of the word it holds, which never
/// tweens either ([lerpHold]) — 🗣️I-132-Q6 (유저 2026-10-27): 「값이 메뉴,
/// 키프레임은 계단」. In the space, not in the keys' sides, so keys pasted
/// in from a number lane step all the same. An effect's flag, 1 or 0, walks
/// in it too (`EffectParameterUnit.flag`).
const KeyValueSpace<double> menuKeySpace = KeyValueSpace(lerp: lerpHold);

/// ARGB interpolation, channel by channel (R5 #7 — the first colour lanes).
///
/// Straight sRGB, not linear light: these are UI inks picked off a swatch
/// roster, and someone who keys white → red expects the midpoint they see
/// in the picker. Gamma-correct blending is the compositor's business, not
/// the value track's.
int lerpArgb(int a, int b, double t) {
  int channel(int shift) {
    final from = (a >> shift) & 0xFF;
    final to = (b >> shift) & 0xFF;
    return (from + (to - from) * t).round().clamp(0, 255);
  }

  return (channel(24) << 24) |
      (channel(16) << 16) |
      (channel(8) << 8) |
      channel(0);
}

/// A value that never tweens: half a shown line is not a state (R5 #7),
/// and half of a menu's two words is neither (I-132-Q6).
///
/// Written as a lerp rather than special-cased at each call so a flag or a
/// menu lane rides the ordinary [PropertyTrack.resolveAt] path — the value
/// HOLDS until the next key, which is what AE's checkbox and pop-up
/// properties do.
T lerpHold<T>(T a, T b, double t) => a;

/// How far [a] is from [b], their channels together.
double _argbDistance(int a, int b) {
  var squares = 0.0;
  for (final shift in const [24, 16, 8, 0]) {
    final step = ((b >> shift) & 0xFF) - ((a >> shift) & 0xFF);
    squares += step * step;
  }
  return math.sqrt(squares);
}
