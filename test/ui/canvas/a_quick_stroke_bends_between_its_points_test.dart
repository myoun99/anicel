import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';

import '../../helpers/a_pen_on_the_canvas.dart';

/// F-749 (유저 2026-12-25): a pen's line bent between points far apart,
/// where the settings say so (-Q1, 12-26) — and it ends where the pen is,
/// bent or not.
void main() {
  setUp(CanvasTouchContacts.reset);
  tearDown(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  const middle = Offset(100, 100);
  const radius = 80.0;

  /// A quick circle: a point every 20°, 28 px apart.
  final hand = [
    for (var i = 0; i < 14; i += 1)
      middle + Offset.fromDirection(i * 20 * math.pi / 180, radius),
  ];

  void bends(bool bent) => AppInput.settings.value = AppInput.settings.value
      .copyWith(curvesFastStrokes: bent);

  Future<({List<BrushDab> beforeLift, List<BrushDab> committed})> draw(
    WidgetTester tester, {
    required bool bent,
    double? stabilization,
  }) {
    bends(bent);
    return drawWithPen(
      tester,
      hand,
      stabilization: stabilization,
      canvas: const CanvasSize(width: 200, height: 200),
    );
  }

  /// How far the dabs past the fourth point stray off the circle at most.
  double strays(List<BrushDab> dabs) => dabs
      .map((dab) => Offset(dab.center.x, dab.center.y) - middle)
      .where((off) {
        final degrees = off.direction * 180 / math.pi;
        return (degrees + 360) % 360 > 60;
      })
      .map((off) => (off.distance - radius).abs())
      .reduce(math.max);

  testWidgets('a quick circle is a polygon straight and a circle bent', (
    tester,
  ) async {
    final straight = await draw(tester, bent: false);
    final bent = await draw(tester, bent: true);
    expect(strays(straight.committed), greaterThan(1), reason: '⛔premise');
    expect(strays(bent.committed), lessThan(0.1));
  });

  // The screen says how far apart the points stand: at a fifth of its size
  // the same circle's are 5.6 px apart there.
  testWidgets('seen small, the same circle is of points near one another', (
    tester,
  ) async {
    bends(true);
    final small = await drawWithPen(
      tester,
      hand,
      stabilization: null,
      zoom: 0.2,
      canvas: const CanvasSize(width: 200, height: 200),
    );
    expect(strays(small.committed), greaterThan(1));
  });

  testWidgets('and the line is at the pen before the lift, bent or not', (
    tester,
  ) async {
    for (final bent in [false, true]) {
      final drawn = await draw(tester, bent: bent);
      final last = drawn.beforeLift.last.center;
      expect(
        (Offset(last.x, last.y) - hand.last).distance,
        lessThan(2),
        reason: 'bent: $bent — nothing waits for a point more',
      );
      expect(
        drawn.committed.length,
        drawn.beforeLift.length,
        reason: 'and the lift lays nothing more',
      );
    }
  });
}
