import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/the_newest_kept.dart';

/// [keepTheNewest] · [cutToTheNewest] — a record of the last few: grown at
/// its end, the oldest let go first once it holds more than its room.
void main() {
  test('a value kept past the room lets the oldest go, one for one', () {
    final kept = [1, 2, 3];

    keepTheNewest(kept, 4, 3);

    expect(kept, [2, 3, 4]);
  });

  test('a record at its room keeps it all — it is cut only past it', () {
    final kept = [1, 2];

    keepTheNewest(kept, 3, 3);

    expect(kept, [1, 2, 3]);
  });

  test('a record grown by many at once is cut to its newest room', () {
    final kept = [1, 2, 3, 4, 5, 6, 7];

    cutToTheNewest(kept, 3);

    expect(kept, [5, 6, 7]);
  });
}
