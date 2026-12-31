import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';

import '../../helpers/a_pen_on_the_canvas.dart';

/// F-749 (유저 2026-12-25 · 12-31): a pen's line curved through its points as
/// Clip Studio curves it, where the settings say so — and it ends where the
/// pen is, curved or not.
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

  Future<List<BrushDab>> draw(
    WidgetTester tester, {
    required bool curved,
    BrushInAndOut inAndOut = BrushInAndOut.none,
    double? stabilization,
  }) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      curvesFastStrokes: curved,
    );
    final drawn = await drawWithPen(
      tester,
      hand,
      stabilization: stabilization,
      inAndOut: inAndOut,
      canvas: const CanvasSize(width: 200, height: 200),
    );
    return drawn.committed;
  }

  /// How round the dabs from the first piece's middle to the last's lie: the
  /// farthest from the middle less the nearest.
  double wobble(List<BrushDab> dabs) {
    final reach = [
      for (final dab in dabs)
        if (Offset(dab.center.x, dab.center.y) - middle case final off
            when (off.direction * 180 / math.pi + 360) % 360 > 10 &&
                (off.direction * 180 / math.pi + 360) % 360 < 250)
          off.distance,
    ];
    return reach.reduce(math.max) - reach.reduce(math.min);
  }

  testWidgets('a quick circle is a polygon straight and round curved', (
    tester,
  ) async {
    expect(
      wobble(await draw(tester, curved: false)),
      greaterThan(1),
      reason: '⛔premise',
    );
    expect(wobble(await draw(tester, curved: true)), lessThan(0.05));
  });

  testWidgets('a line steadied is curved as well, by the points it is steadied '
      'to: only a corner it keeps is turned', (tester) async {
    List<Offset> along(List<BrushDab> dabs) => [
      for (final dab in dabs) Offset(dab.center.x, dab.center.y),
    ];
    final straight = along(
      await draw(tester, curved: false, stabilization: 10),
    );
    final curved = along(await draw(tester, curved: true, stabilization: 10));
    double off(Offset at) => [
      for (final other in straight) (at - other).distance,
    ].reduce(math.min);
    // A quarter of the way from a corner of the polygon to the middle between
    // its neighbours' middles: 1.2 px at 28 px a piece and 20° a corner.
    expect(curved.map(off).reduce(math.max), greaterThan(0.8));
  });

  testWidgets('laid again at the lift for its end, it is the curve it was', (
    tester,
  ) async {
    const goesOut = BrushInAndOut(sizeMinimum: 0.5, outLength: 20);
    final shown = await draw(tester, curved: true);
    final landed = await draw(tester, curved: true, inAndOut: goesOut);
    expect(landed.last.size, lessThan(shown.last.size), reason: '⛔premise');
    expect(wobble(landed), lessThan(0.05));
  });

  testWidgets('and it lands to where the pen lifted, curved or not', (
    tester,
  ) async {
    for (final curved in [false, true]) {
      final last = (await draw(tester, curved: curved)).last.center;
      expect(
        (Offset(last.x, last.y) - hand.last).distance,
        lessThan(1),
        reason: 'curved: $curved',
      );
    }
  });
}
