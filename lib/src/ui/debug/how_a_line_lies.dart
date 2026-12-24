import 'dart:math' as math;
import 'dart:ui' show Offset;

/// How the places a pen was read at lie, in the screen's pixels: how many of
/// them are on whole pixels, both ways ([whole], of [points]), and how far
/// they stray from the curve they were drawn along ([strays], root mean
/// square) — null for a line too short to say.
typedef LineLies = ({int points, int whole, double? strays});

/// 🗣️유저 2026-12-24 (F-749): 「그 그릴때 제대로된 픽셀 안읽는문제는 다른
/// 플랫폼등에서도 있을거같으니 전플랫폼 통일적으로 근본적으로 해결하는거
/// 잊지말고」 — one measure for whichever reader told [places], so a device
/// nobody here has says for itself whether its pen comes cut to the pixel.
///
/// 🔬Eleven curves drawn on the main PC, a pen of 200 Hz: cut to the pixel
/// they strayed by 0.37 and all lay on whole ones; read past it, by 0.10.
LineLies howALineLies(List<Offset> places) {
  var whole = 0;
  for (final place in places) {
    if (_isWhole(place.dx) && _isWhole(place.dy)) {
      whole += 1;
    }
  }
  return (points: places.length, whole: whole, strays: _strays(places));
}

/// Whether [at] is on a whole pixel — but for what a pixel loses on its way
/// through logical ones and back.
bool _isWhole(double at) => (at - at.roundToDouble()).abs() < 1e-3;

/// What each place and the four on either side of it weigh, by how far they
/// are from it, in where the parabola closest to all nine passes in the
/// middle (Savitzky and Golay's weights for it, of 231).
const List<int> _weights = [59, 54, 39, 14, -21];

double? _strays(List<Offset> places) {
  const reach = 4;
  final measured = places.length - 2 * reach;
  if (measured < 1) {
    return null;
  }
  var squares = 0.0;
  for (var at = reach; at < places.length - reach; at += 1) {
    var curve = places[at] * _weights[0].toDouble();
    for (var off = 1; off <= reach; off += 1) {
      curve += (places[at - off] + places[at + off]) * _weights[off].toDouble();
    }
    squares += (places[at] - curve / 231).distanceSquared;
  }
  return math.sqrt(squares / measured);
}
