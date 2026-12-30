import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';

import '../../helpers/a_pen_on_the_canvas.dart';

/// On the real canvas, what `a_stamp_stands_a_whole_step_from_the_last_test`
/// holds of the walk (card a-stamps-gap-follows-the-pens-pace): a pen that
/// goes a line slowly and one that flies along it land the same stamps.
void main() {
  setUp(CanvasTouchContacts.reset);
  tearDown(CanvasTouchContacts.reset);

  testWidgets('🚨a line drawn slowly and one drawn in a flick land the same '
      'stamps, a step of the spacing apart', (tester) async {
    for (final pace in [1.0, 5.0, 7.0, 35.0, 140.0]) {
      final drawn = await drawWithPen(
        tester,
        [for (var x = 0.0; x <= 140; x += pace) Offset(10 + x, 20)],
        stabilization: null,
        // Three of a 4 px brush's sizes.
        spacing: 3,
      );
      final stands = [for (final dab in drawn.committed) dab.center.x];
      expect(stands, hasLength(12), reason: 'told every $pace');
      for (final (i, x) in stands.indexed) {
        expect(x, closeTo(10 + i * 12, 1e-3), reason: 'told every $pace');
      }
    }
  });

  testWidgets('a line that goes off the pasteboard and comes back in '
      'elsewhere opens anew there: nothing stands between', (tester) async {
    const size = CanvasSize(width: 200, height: 40);
    final wall = BitmapSurface(canvasSize: size, tileSize: 128).pasteboard;
    final right = wall.rect.right;
    final drawn = await drawWithPen(
      tester,
      [
        const Offset(10, 5),
        Offset(right + 50, 5),
        Offset(right + 50, 35),
        const Offset(10, 35),
      ],
      stabilization: null,
      spacing: 1,
    );
    final stands = [for (final dab in drawn.committed) dab.center];
    expect({for (final at in stands) at.y}, {5.0, 35.0});
    final back = stands.where((at) => at.y == 35).toList();
    expect(back.first.x, closeTo(right, 0.01), reason: 'where it came in');
    expect(back, hasLength(1 + (right - 10) ~/ 4));
  });
}
