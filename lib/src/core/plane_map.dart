import 'dart:ui' show Offset, Rect;

import 'matrix3.dart';
import 'point_bounds.dart';

/// A map of the plane onto itself that keeps lines straight: its nine
/// numbers row after row, the last row what a point is divided by.
///
/// 🚨IEEE'S OWN OPERATIONS ALONE — the engine is handed these: a sine is
/// `turn_trig.dart`'s.
final class PlaneMap {
  const PlaneMap(this.entries);

  /// Moved so far across and down.
  PlaneMap.move(double across, double down)
    : entries = [1, 0, across, 0, 1, down, 0, 0, 1];

  final List<double> entries;

  /// Through [first], then this.
  PlaneMap after(PlaneMap first) =>
      PlaneMap(multiplied3(entries, first.entries));

  /// What the point ([x], [y]) is divided by: over 0 in front of the
  /// horizon.
  double depthAt(double x, double y) =>
      entries[6] * x + entries[7] * y + entries[8];

  Offset at(double x, double y) {
    final [across, down, depth] = applied3(entries, [x, y, 1]);
    return Offset(across / depth, down / depth);
  }

  /// The box [rect] lands in; null where a corner of it lies on the horizon
  /// or behind it, so it lands without end.
  Rect? landing(Rect rect) {
    final corners = [
      for (final x in [rect.left, rect.right])
        for (final y in [rect.top, rect.bottom]) (x, y),
    ];
    if (corners.any((corner) => !(depthAt(corner.$1, corner.$2) > 0))) {
      return null;
    }
    return pointsBounds([for (final (x, y) in corners) at(x, y)]);
  }
}
