import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/services/brush_stroke_dabs.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// A line that goes out past the wall and comes back in elsewhere is laid
/// where the hand was seen, and nowhere on the straight way between — a hand
/// that goes over into the next box and back does so all the time (F-756).
void main() {
  const readings = (pressure: 1.0, lean: null, twist: null, speed: 0.0);

  test('🎯out at the top and back in at the bottom: nothing between', () {
    final line = BrushStrokeDabs(
      BrushToolState.defaults
          .copyWith(size: 10, opacity: 1, flow: 1, hardness: 1)
          .toInputSettings(),
      from: (at: CanvasPoint(x: 50, y: 20), dice: 1, length: null),
      wall: DirtyRegion(
        left: 0,
        top: 0,
        rightExclusive: 100,
        bottomExclusive: 100,
      ),
    )..press(readings);
    for (final (x, y) in [(150.0, 20.0), (150.0, 80.0), (50.0, 80.0)]) {
      line.goTo((position: CanvasPoint(x: x, y: y), readings: readings));
    }

    final downs = [for (final dab in line.laid) dab.center.y];
    expect(downs.where((y) => (y - 20).abs() < 1), hasLength(greaterThan(5)));
    expect(downs.where((y) => (y - 80).abs() < 1), hasLength(greaterThan(5)));
    expect(
      downs.where((y) => y > 21 && y < 79),
      isEmpty,
      reason: 'the line is not joined from where it went out',
    );
  });
}
