import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/the_newest_kept.dart';

/// [TheNewest] — a record of the last few: grown at its end, the oldest let
/// go of as one more is added past its room.
void main() {
  TheNewest<int> kept(int room, Iterable<int> values) =>
      TheNewest<int>(room)..addAll(values);

  test('one added past the room lets the oldest go, one for one', () {
    final record = kept(3, [1, 2, 3])..add(4);
    expect(record, [2, 3, 4]);
    record.add(5);
    expect(record, [3, 4, 5]);
  });

  test('a record at its room keeps it all: the oldest goes only past it', () {
    expect(kept(3, [1, 2]), [1, 2]);
    expect(kept(3, [1, 2, 3]), [1, 2, 3]);
  });

  test('many added at once leave the newest of them', () {
    expect(kept(3, [1, 2, 3, 4, 5, 6, 7]), [5, 6, 7]);
  });

  test('round its end any number of times it reads the oldest first, '
      'forward and back', () {
    final record = TheNewest<int>(4);
    for (var value = 0; value < 23; value += 1) {
      record.add(value);
      final from = value < 4 ? 0 : value - 3;
      final newest = [for (var one = from; one <= value; one += 1) one];
      expect(record, newest);
      expect(record.reversed, newest.reversed);
      expect((record.first, record.last), (newest.first, value));
      expect(List<int>.unmodifiable(record), newest);
    }
  });

  test('the newest is taken off its end, and the next goes there', () {
    final record = kept(3, [1, 2, 3, 4]);
    expect(record.removeLast(), 4);
    expect(record, [2, 3]);
    record.add(9);
    expect(record, [2, 3, 9]);
    record.add(10);
    expect(record, [3, 9, 10]);
  });

  test('cleared it holds none, and is filled again as a new one is', () {
    final record = kept(3, [1, 2, 3, 4])..clear();
    expect(record, isEmpty);
    expect(record.lastOrNull, isNull);
    record.addAll([7, 8]);
    expect(record, [7, 8]);
    record.addAll([9, 10]);
    expect(record, [8, 9, 10]);
  });

  test('what it does not hold is refused, not read from its room', () {
    final record = kept(3, [1]);
    expect(() => record[1], throwsRangeError);
    expect(() => record[-1], throwsRangeError);
    expect(() => record[1] = 5, throwsRangeError);
    expect(() => record.length = 2, throwsRangeError);
    record[0] = 6;
    expect(record, [6]);
  });
}
