import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/ui/canvas/effect_colour_marks.dart';
import 'package:flutter_test/flutter_test.dart';

/// ⛔A colour taken changes the picture it is taken off: a press reads the
/// one it was pressed on, to its end ([ReadingOfAPress]).
void main() {
  final here = CanvasPoint(x: 1, y: 1);

  test('one press reads the picture it opened, and the next its own', () {
    var opened = 0;
    final took = <int>[];
    final landing = ReadingOfAPress(() {
      final mine = opened += 1;
      return (_, _) => mine;
    }).takenBy(
      (changed: took.add, committed: took.add),
      none: () => fail('there was a colour'),
    );
    landing.changed(here);
    landing.changed(here);
    landing.committed(here);
    expect(took, [1, 1, 1]);
    landing.changed(here);
    expect(took.last, 2);
  });

  test('let go where there is none, it takes the last it was on — and with '
      'none all along, nothing', () {
    int? under;
    final took = <int>[];
    var none = 0;
    final landing = ReadingOfAPress(() => (_, _) => under).takenBy(
      (changed: took.add, committed: took.add),
      none: () => none += 1,
    );
    under = 7;
    landing.changed(here);
    under = null;
    landing.changed(here);
    landing.committed(here);
    expect(took, [7, 7, 7]);
    expect(none, 0);
    landing.changed(here);
    landing.committed(here);
    expect(took, [7, 7, 7]);
    expect(none, 1);
  });
}
