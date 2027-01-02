import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:flutter/painting.dart';

/// 🔬HOW AN IPHONE'S FINGER OPENS A STROKE (F-611), made by the numbers
/// measured of one (the card, 2026-12-28) — a hand going round a circle, and
/// what the phone tells of it, a sample every 240th of a second:
///
/// * nothing, till the finger has gone [_ring] from its press;
/// * then two samples that catch up with it;
/// * each axis with [_play] of play either side: one that turns back stands
///   still until the finger has gone the play's width, and goes on with it;
/// * and every place on a whole pixel.
///
/// ⛔MADE, AND NOT A USER'S OWN: what a hand drew stays on the machine it was
/// sent to, and this repository is public.
class MadeFinger {
  /// A finger pressed at [from] degrees round a circle of [radius], [inside]
  /// it, resting there for [rests] samples and then going round at [pace]
  /// pixels a sample — the phone, catching up with it, telling it past the
  /// hand by [passes] of its way from the press, and back a sample later (🔬six
  /// of nineteen, the card, 2026-12-31).
  const MadeFinger({
    required this.from,
    required this.radius,
    required this.pace,
    this.inside = 0,
    this.rests = 0,
    this.passes = 0,
  });

  final double from;
  final double radius;
  final double pace;
  final double inside;
  final int rests;
  final double passes;

  static const double _ring = 18;
  static const double _play = 4;

  /// How many samples the hand goes on for.
  static const int _samples = 40;

  /// A canvas every one of them fits.
  static const CanvasSize canvas = CanvasSize(width: 700, height: 700);
  static const Offset _centre = Offset(350, 350);

  List<Offset> get hand => [for (final (_, where) in _told) where];

  List<Duration> get times => [
    for (final (at, _) in _told)
      Duration(microseconds: (at * 1e6 / 240).round()),
  ];

  /// Where the hand itself is at each sample: it sets off slowly, and comes
  /// from its press onto the circle within seven.
  List<Offset> get _hand => [
    for (var at = -rests; at < _samples - rests; at += 1)
      _set(math.max(0, at)),
  ];

  Offset _set(int off) =>
      _round(pace * off * math.min(1, off / 5 + 0.2)) -
      _outwards * inside * math.max(0, 1 - off / 7);

  Offset get _outwards => Offset.fromDirection(from * math.pi / 180);

  Offset _round(double along) =>
      _centre +
      Offset.fromDirection(from * math.pi / 180 - along / radius) * radius;

  List<(int, Offset)> get _told {
    final hand = _hand;
    final across = _withPlay([for (final at in hand) at.dx]);
    final down = _withPlay([for (final at in hand) at.dy]);
    final heard = hand.indexWhere((at) => (at - hand.first).distance > _ring);
    return [
      (0, _onAPixel(hand.first)),
      for (var at = heard; at < _samples; at += 1)
        (
          at,
          _onAPixel(
            Offset.lerp(
              hand.first,
              Offset(across[at], down[at]),
              switch (at - heard) {
                0 => 0.35,
                1 => 0.8,
                2 => 1 + passes,
                _ => 1,
              },
            )!,
          ),
        ),
    ];
  }

  static List<double> _withPlay(List<double> axis) {
    var told = axis.first;
    return [
      for (final at in axis)
        told = math.min(at + _play, math.max(at - _play, told)),
    ];
  }

  static Offset _onAPixel(Offset at) =>
      Offset(at.dx.roundToDouble(), at.dy.roundToDouble());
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
