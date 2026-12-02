import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/the_longest.dart';

/// 🗣️관제 2026-12-01 (card the-first-stroke-on-a-cel-just-moved-to-stalls-
/// a-fifth-of-a-second): 「릴리스 · 창 없이 가를 숫자」 — what an instrument
/// keeps of the frames till it is read: the few longest, each with what
/// was read of it as it was told.
void main() {
  test('the few longest are kept, the longest first — one as long as a '
      'kept one behind it', () {
    final longest = TheLongest<String>(3);

    for (final (micros, what) in [
      (40, 'a'),
      (212, 'b'),
      (9, 'c'),
      (100, 'd'),
      (100, 'e'),
      (3, 'f'),
    ]) {
      longest.tell(micros, () => what);
    }

    expect(longest.all, [
      (micros: 212, what: 'b'),
      (micros: 100, what: 'd'),
      (micros: 100, what: 'e'),
    ]);
  });

  test('what one was is asked only where it is kept', () {
    final longest = TheLongest<int>(2);
    final asked = <int>[];
    int what(int of) {
      asked.add(of);
      return of;
    }

    longest
      ..tell(50, () => what(50))
      ..tell(70, () => what(70))
      ..tell(60, () => what(60))
      ..tell(60, () => what(-60))
      ..tell(10, () => what(10));

    expect(asked, [50, 70, 60], reason: 'as long as the last kept, or less');
    expect(longest.all.map((one) => one.micros), [70, 60]);
  });

  test('forgotten, none is kept and the next told is', () {
    final longest = TheLongest<String>(2)
      ..tell(500, () => 'a')
      ..tell(400, () => 'b')
      ..forget();

    expect(longest.all, isEmpty);

    longest.tell(1, () => 'c');

    expect(longest.all, [(micros: 1, what: 'c')]);
  });
}
