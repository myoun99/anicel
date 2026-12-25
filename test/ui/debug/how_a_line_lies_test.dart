import 'dart:math' as math;

import 'package:anicel/src/ui/debug/how_a_line_lies.dart';
import 'package:flutter_test/flutter_test.dart';

/// F-749: a pen read at the screen's whole pixels strays from the line it
/// drew by a third of one, whatever device it is — what a copy of a stroke,
/// and the inspector's strip, say in two numbers.
void main() {
  /// A pen of 200 Hz round a circle of 300 pixels at 600 of them a second.
  final drawn = [
    for (var n = 0; n < 400; n += 1)
      Offset(
        500 + 300 * math.cos(n * 0.01),
        500 + 300 * math.sin(n * 0.01),
      ),
  ];
  List<Offset> cutTo(double step) => [
    for (final at in drawn)
      Offset((at.dx / step).floor() * step, (at.dy / step).floor() * step),
  ];

  test('a curve read as it was drawn strays nowhere', () {
    final lies = howALineLies(drawn);
    expect(lies.points, 400);
    expect(lies.whole, lessThan(3));
    expect(lies.strays, lessThan(0.001));
  });

  test('cut to the pixel it strays by a third of one, every place whole — '
      'and by as much less as it is read finer', () {
    final cut = howALineLies(cutTo(1));
    expect(cut.whole, 400);
    expect(cut.strays, closeTo(0.36, 0.05));
    final quarter = howALineLies(cutTo(0.25));
    expect(quarter.whole, lessThan(60));
    expect(quarter.strays, closeTo(0.09, 0.02));
  });

  test('a place is on a whole pixel both ways or on none, a logical '
      "pixel's rounding aside", () {
    final lies = howALineLies(const [
      Offset(3, 4),
      Offset(3.5, 4),
      Offset(3, 4.5),
      Offset(2.9999999, 7.0000001),
    ]);
    expect(lies.whole, 2);
  });

  test('a line with no nine places in a row says nothing of straying', () {
    expect(howALineLies(drawn.take(8).toList()).strays, isNull);
    expect(howALineLies(drawn.take(9).toList()).strays, isNotNull);
    expect(howALineLies(const []), (points: 0, whole: 0, strays: null));
  });
}
