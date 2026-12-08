import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/input/pen_path_tally.dart';

/// The `path` line: how many points a contact took, how soon after the
/// press its first move's came and how far it reached, and the longest wait
/// between two — in its opening ([PenPathTally.opening]) and in all of it
/// (F-611).
void main() {
  Duration ms(int milliseconds) => Duration(milliseconds: milliseconds);
  const here = Offset.zero;

  test('a wait is the opening\'s while the point that ends it is', () {
    final tally = PenPathTally()..press(ms(0), here);
    for (final at in [8, 16, 150, 158, 400]) {
      tally.take(ms(at), here);
    }
    expect(tally.said(), 'path pts=6 1st=8ms/0pt open=134ms max=242ms');
  });

  test('a contact said is let go of: the next is counted alone', () {
    final tally = PenPathTally()
      ..press(ms(0), here)
      ..take(ms(100), here);
    expect(tally.said(), 'path pts=2 1st=100ms/0pt open=100ms max=100ms');
    expect(tally.said(), isNull);

    tally
      ..press(ms(500), const Offset(10, 10))
      ..take(ms(504), const Offset(13, 14));
    expect(tally.said(), 'path pts=2 1st=4ms/5pt open=4ms max=4ms');
  });

  // 🗣️F-611 (12-03): the first step's reach, from the press to the first
  // move's point — the later moves' are not it.
  test('the first step reaches from the press to the first move alone', () {
    final tally = PenPathTally()
      ..press(ms(0), const Offset(100, 100))
      ..take(ms(21), const Offset(130, 140))
      ..take(ms(25), const Offset(400, 100));
    expect(tally.said(), 'path pts=3 1st=21ms/50pt open=21ms max=21ms');
  });

  test('a press alone says no move', () {
    final tally = PenPathTally()..press(ms(0), here);
    expect(tally.said(), 'path pts=1 1st=- open=0ms max=0ms');
  });

  test('a point with no press before it counts nothing', () {
    final tally = PenPathTally()
      ..take(ms(30), here)
      ..take(ms(38), here);
    expect(tally.said(), isNull);
  });
}
