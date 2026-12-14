import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/input/pen_readings.dart';
import 'package:anicel/src/services/stroke_stabilizer.dart';

const PenReadings _rest = (pressure: 0.5, lean: null, twist: null, speed: 0.0);

/// 🚨A STEADIED LINE MOVES ONLY AS FAR AS ITS TIME ALLOWS (card
/// a-stabilizer-at-zero-kinks-the-stroke, 유저 2026-12-14 「켜고 값0이면
/// 이렇게 선이 튕기는 부분이 발생해」): a sample that comes no time after
/// the one before moves the line next to nothing, at every setting — the
/// points a mouse hands over together come so. 🔬↩️At 0 the line went
/// along the pen's way at once (2026-10-31 → 12-14), whatever the time:
/// it slid along the way the pen had been going and came across after,
/// a step where the way turned and where points came together.
void main() {
  for (final stabilization in <double>[0, 1, 6, 100]) {
    test('at $stabilization, a sample 10 µs after the one before moves '
        'the line under a hundredth of the way to the pen', () {
      final line = StrokeStabilizer.of(
        BrushCorrection(stabilization: stabilization),
        start: (position: CanvasPoint(x: 0, y: 0), readings: _rest),
        at: Duration.zero,
      )!;
      var at = Duration.zero;
      for (var i = 1; i <= 60; i += 1) {
        at = _sample * i;
        line.follow(CanvasPoint(x: 2000 * at.inMicroseconds / 1e6, y: 0),
            _rest, at: at);
      }
      final from = line.brush.position;
      final pen = CanvasPoint(x: 2000 * at.inMicroseconds / 1e6 + 8, y: 0);
      line.follow(pen, _rest, at: at + const Duration(microseconds: 10));

      final moved = line.brush.position.distanceTo(from);
      expect(moved, lessThan(from.distanceTo(pen) / 100));
    });
  }

  // 🗣️F-536 (유저 2026-11-01: 「꺾이는 부분에서 곡선이 아니라 선이 휘어짐.
  // 보정을 끄면 괜찮은데 보정키고 0에서 심하고, 6에서 괜찮아짐」): 🔬a U-turn
  // of 6–15 px at 1500–5000 px/s, 240 Hz, turned 191–232° through two
  // changes of side at 0 and 1 while the line went along the way at once.
  group('a quick turn is turned once, at 0 and 1 (F-536)', () {
    for (final stabilization in <double>[0, 1]) {
      for (final (speed, radius) in [
        (1500.0, 6.0),
        (3000.0, 6.0),
        (3000.0, 15.0),
        (5000.0, 6.0),
        (5000.0, 15.0),
      ]) {
        test('at $stabilization, $speed px/s round $radius px', () {
          final line = StrokeStabilizer.of(
            BrushCorrection(stabilization: stabilization),
            start: (position: CanvasPoint(x: 0, y: 0), readings: _rest),
            at: Duration.zero,
          )!;
          final turn = _roundTheTurn(line, speed, radius: radius);

          expect(turn.changes, 0, reason: '⛔it swings out and back');
          expect(turn.degrees, closeTo(180, 5));
        });
      }
    }
  });
}

const _sample = Duration(microseconds: 4167);

/// The pen [distance] px along a run of 600 px, half a circle of [radius],
/// and the same way back.
CanvasPoint _uTurn(double distance, double radius) {
  const run = 600.0;
  final arc = math.pi * radius;
  if (distance <= run) {
    return CanvasPoint(x: distance, y: 0);
  }
  if (distance <= run + arc) {
    final turned = (distance - run) / radius;
    return CanvasPoint(
      x: run + radius * math.sin(turned),
      y: radius - radius * math.cos(turned),
    );
  }
  return CanvasPoint(x: run - (distance - run - arc), y: 2 * radius);
}

/// How a line turned on the way round a U-turn taken at [speed] px/s:
/// through how many degrees all told, and how often it changed side.
({double degrees, int changes}) _roundTheTurn(
  StrokeStabilizer line,
  double speed, {
  required double radius,
}) {
  final seconds = _sample.inMicroseconds / 1e6;
  final way = [
    for (var i = 1; i * speed * seconds < 1200 + math.pi * radius; i += 1)
      ...line
          .follow(_uTurn(i * speed * seconds, radius), _rest, at: _sample * i)
          .map((point) => point.position),
  ].where((point) => point.x > 480).toList();
  var degrees = 0.0;
  var changes = 0;
  var side = 0.0;
  for (var i = 1; i + 1 < way.length; i += 1) {
    final (a, b, c) = (way[i - 1], way[i], way[i + 1]);
    final (ux, uy) = (b.x - a.x, b.y - a.y);
    final (vx, vy) = (c.x - b.x, c.y - b.y);
    final turn =
        math.atan2(ux * vy - uy * vx, ux * vx + uy * vy) * 180 / math.pi;
    degrees += turn.abs();
    if (turn.abs() > 2) {
      changes += side * turn < 0 ? 1 : 0;
      side = turn;
    }
  }
  return (degrees: degrees, changes: changes);
}
