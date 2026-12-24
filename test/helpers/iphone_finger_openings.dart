import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:flutter/painting.dart';

/// 🔬HOW AN IPHONE'S FINGER OPENS A STROKE (F-611): the user's own, off the
/// four photos they sent — the canvas's pixels, a sample every 240th of a
/// second from the press.
///
/// The phone gives a sample on a whole pixel, so each can be read back off
/// the line it was drawn as (the card, 2026-12-23). How surely:
/// * 1109 drew every sample but the first few as it came: exact.
/// * 1114 drew its opening along curves of its own. The press and
///   everything past 25 ms are exact; the points between are those that, laid
///   by that build's law, come nearest the photo.
/// * 1105's photo is half as large again as the canvas: each within a third of
///   a pixel, set along the line at the stroke's own pace.
class IphoneOpening {
  const IphoneOpening(this.build, this._samples);

  /// The build it was drawn with, and which of its strokes.
  final String build;
  final List<(int, double, double)> _samples;

  /// The canvas all four fit.
  static const CanvasSize canvas = CanvasSize(width: 280, height: 160);

  List<Offset> get hand => [for (final (_, x, y) in _samples) Offset(x, y)];

  List<Duration> get times => [
    for (final (at, _, _) in _samples)
      Duration(microseconds: (at * 1e6 / 240).round()),
  ];

  static const List<IphoneOpening> all = [
    IphoneOpening('1105', [
      (0, 153.5, 21.5), (7, 79, 20.5), (8, 71.5, 22.5), (9, 65, 26),
      (10, 58.5, 30), (11, 51.5, 34.5), (12, 46.5, 39), (13, 40.5, 44.5),
      (14, 36, 49.5), (15, 31, 55.5), (16, 26.5, 62), (17, 23.5, 68.5),
      (18, 21, 76),
    ]),
    IphoneOpening('1109', [
      (0, 252.5, 32.5), (1, 245.5, 28.5), (2, 236.5, 22), (3, 229.5, 20.5),
      (4, 210.5, 20.5), (5, 192, 21), (6, 173, 21), (7, 154.5, 21),
      (8, 139.5, 23.5), (9, 121.5, 27), (10, 106, 33), (11, 88, 40),
      (12, 70, 49.5), (13, 51.5, 59), (14, 36, 67.5), (15, 21, 77.5),
    ]),
    IphoneOpening('1114, the left circle', [
      (0, 167.5, 30.5), (1, 165.5, 41.5), (2, 160.5, 40.5), (3, 153.5, 34.5),
      (4, 147.5, 27.5), (5, 140.5, 21.5), (6, 129.5, 20.5), (7, 119.5, 21.5),
      (8, 104.5, 21.5), (9, 90.5, 26.5), (10, 79.5, 32.5), (11, 67.5, 41.5),
      (12, 55.5, 51.5), (13, 42.5, 64.5), (14, 30.5, 78.5), (15, 20.5, 92.5),
    ]),
    IphoneOpening('1114, the right circle', [
      (0, 186.5, 20.5), (1, 177.5, 20.5), (2, 166.5, 21), (3, 155.5, 21),
      (4, 144.5, 21.5), (5, 127.5, 27.5), (6, 117.5, 32.5), (7, 106.5, 40.5),
      (8, 94.5, 50.5), (9, 82.5, 60.5), (10, 70.5, 71.5), (11, 58.5, 83.5),
      (12, 47.5, 96.5), (13, 37.5, 110.5), (14, 28.5, 125.5), (15, 20.5, 141.5),
    ]),
  ];
}

/// How a line looks where it opens: the longest stretch of it that lies
/// within half a pixel of its own chord, and its sharpest bend — the way 6 px
/// on against the way 6 px back, in degrees —, over its first [within]
/// pixels.
({double straight, double bend}) openingShape(
  List<CanvasPoint> line, {
  int within = 120,
}) {
  final points = _aPixelApart(line).take(within).toList();
  var straight = 0;
  for (var from = 0; from < points.length; from += 1) {
    for (var to = from + straight + 1; to < points.length; to += 1) {
      final flat = points
          .sublist(from + 1, to)
          .every((at) => at.distanceToSegment(points[from], points[to]) <= 0.5);
      if (!flat) {
        break;
      }
      straight = to - from;
    }
  }
  var bend = 0.0;
  for (var at = 6; at + 6 < points.length; at += 1) {
    final back = _way(points[at - 6], points[at]);
    final on = _way(points[at], points[at + 6]);
    final turn = math.atan2(
      back.dx * on.dy - back.dy * on.dx,
      back.dx * on.dx + back.dy * on.dy,
    );
    bend = math.max(bend, turn.abs() * 180 / math.pi);
  }
  return (straight: straight.toDouble(), bend: bend);
}

Offset _way(CanvasPoint from, CanvasPoint to) =>
    Offset(to.x - from.x, to.y - from.y);

List<CanvasPoint> _aPixelApart(List<CanvasPoint> line) {
  final points = [line.first];
  var left = 1.0;
  for (var i = 1; i < line.length; i += 1) {
    var from = line[i - 1];
    final to = line[i];
    var length = from.distanceTo(to);
    while (length >= left) {
      from = CanvasPoint.lerp(from, to, left / length);
      points.add(from);
      length -= left;
      left = 1;
    }
    left -= length;
  }
  return points;
}
