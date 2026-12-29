import 'dart:ui';

import 'package:anicel/src/ui/canvas/marks_kept_apart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(16, 16);
  const right = Offset(1, 0);
  const down = Offset(0, 1);

  test('marks that do not meet stand where they are', () {
    expect(
      marksKeptApart(const [
        (at: Offset(10, 10), size: size, gives: right),
        (at: Offset(26, 10), size: size, gives: right),
        (at: Offset(10, 26), size: size, gives: down),
      ]),
      everyElement(Offset.zero),
    );
  });

  test('🚨of those that do, the later gives its own way until it is clear', () {
    final aside = marksKeptApart(const [
      (at: Offset(50, 50), size: size, gives: Offset.zero),
      (at: Offset(52, 50), size: size, gives: right),
      (at: Offset(50, 53), size: size, gives: down),
    ]);
    // 16 apart, by threes: 52 + 15 = 67 and 53 + 15 = 68.
    expect(aside, const [Offset.zero, Offset(15, 0), Offset(0, 15)]);
  });

  test('🚨one that gave is met where it is drawn, not where it stood', () {
    final aside = marksKeptApart(const [
      (at: Offset(50, 50), size: size, gives: Offset.zero),
      (at: Offset(50, 50), size: size, gives: right),
      (at: Offset(50, 50), size: size, gives: right),
    ]);
    // Each 16 clear of the last, by threes.
    expect(aside, const [Offset.zero, Offset(18, 0), Offset(36, 0)]);
  });

  test('a mark with no way to give keeps its place, met or not', () {
    expect(
      marksKeptApart(const [
        (at: Offset(50, 50), size: size, gives: right),
        (at: Offset(50, 50), size: size, gives: Offset.zero),
      ]),
      const [Offset.zero, Offset.zero],
    );
  });

  test('one gives no further than sixty strides, however long the row', () {
    final row = [
      for (var i = 0; i < 40; i += 1)
        (at: Offset(8.0 * i, 0), size: size, gives: Offset.zero),
      (at: Offset.zero, size: size, gives: right),
    ];
    expect(marksKeptApart(row).last, const Offset(180, 0));
  });

  test('wide marks are kept apart by their own width', () {
    final [_, by] = marksKeptApart(const [
      (at: Offset.zero, size: Size(28, 12), gives: Offset.zero),
      (at: Offset.zero, size: Size(28, 12), gives: Offset(0, -1)),
    ]);
    expect(by, const Offset(0, -12));
  });
}
