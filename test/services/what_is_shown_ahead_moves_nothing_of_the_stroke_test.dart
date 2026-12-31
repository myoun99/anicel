import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_order.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/services/brush_stroke_dabs.dart';
import 'package:anicel/src/services/input/pen_readings.dart';
import 'package:anicel/src/services/takes_back.dart';

/// 🚨THE END OF THE LINE IS SHOWN BEFORE IT IS LAID ([BrushStrokeDabs.ahead]),
/// and what a brush has in hand — where its next dab stands, its dice, its
/// turns, how far its 入り has come, its mixing steps — goes on as if it had
/// not been.
void main() {
  final all = DirtyRegion(
    left: -4096,
    top: -4096,
    rightExclusive: 4096,
    bottomExclusive: 4096,
  );

  PenPoint at(double x, double y, double pressure) => (
    position: CanvasPoint(x: x, y: y),
    readings: (pressure: pressure, speed: 1, lean: null, twist: null),
  );

  /// A line that turns, its points now near and now far apart.
  final line = [
    for (var i = 1; i < 24; i += 1)
      at(
        i * 9.0 + 5 * math.sin(i * 1.7),
        30 * math.sin(i / 3),
        0.3 + 0.6 * (i % 5) / 5,
      ),
  ];

  List<BrushDab> laid(BrushShape shape, {required bool ahead}) {
    final dabs = BrushStrokeDabs(
      BrushEditCanvasInputSettings.fromShape(shape),
      from: (at: CanvasPoint(x: 0, y: 0), dice: 1234, length: null),
      wall: all,
    )..press(at(0, 0, 0.3).readings);
    var shown = 0;
    for (final (index, point) in line.indexed) {
      dabs.goTo(point);
      if (ahead) {
        // Past where the line goes next, and off its way.
        shown += dabs
            .ahead(
              at(
                point.position.x + 40,
                point.position.y + 25.0 * (index % 3),
                1,
              ),
            )
            .length;
      }
    }
    expect(shown, ahead ? greaterThan(8) : 0, reason: '⛔premise');
    return dabs.laid;
  }

  /// What the steps of a mixing brush's chain are, a step a dab.
  List<Object?> mixedBy(List<BrushDab> dabs) => [
    for (final BrushDab(:mix) in dabs)
      if (mix != null)
        (
          mix.step,
          mix.center,
          (mix.radius, mix.color, mix.refill, mix.laid, mix.density),
          (mix.take, mix.share, mix.pick, mix.dry),
        ),
  ];

  List<BrushDab> unmixed(List<BrushDab> dabs) => [
    for (final dab in dabs) dab.copyWith(mix: null),
  ];

  BrushTipMask tip(int seed) => BrushTipMask(
    id: 'tip $seed',
    size: 8,
    alpha: Uint8List.fromList([
      for (var i = 0; i < 64; i += 1) (i * seed) % 256,
    ]),
  );
  final tips = [tip(3), tip(5), tip(7)];
  // More than the line has dabs before its lap is out.
  final many = [for (var seed = 1; seed < 41; seed += 1) tip(seed)];
  const round = BrushShape(size: 12, spacing: 0.4);

  final brushes = <String, BrushShape>{
    'whole stamps a step apart': round,
    'dabs that lay their share': round.copyWith(spacing: 0.02),
    'thrown apart from one another': round.copyWith(
      scatterRadiusRatio: 1,
      scatterCount: 2,
      angleJitter: 0.5,
    ),
    'tips in an order thrown': round.copyWith(
      tips: tips,
      tipOrder: BrushTipOrder.random,
    ),
    'tips a lap shuffled': round.copyWith(
      tips: many,
      tipOrder: BrushTipOrder.shuffledLap,
    ),
    'tips by turns': round.copyWith(
      tips: tips,
      tipOrder: BrushTipOrder.repeat,
    ),
    'a tip that turns with the line': round.copyWith(
      roundness: 0.3,
      rotationMode: BrushTipRotationMode.direction,
    ),
    'a line that comes in': round.copyWith(
      inAndOut: const BrushInAndOut(inLength: 120),
    ),
    'a mixing brush': round.copyWith(paintAmount: 0.4, mixesGroundColor: true),
    'a second tip': round.copyWith(dualMask: tip(11), dualSpacing: 0.3),
  };

  for (final MapEntry(key: name, value: shape) in brushes.entries) {
    test('$name: the stroke is the same, shown ahead or not', () {
      final shown = laid(shape, ahead: true);
      final plain = laid(shape, ahead: false);
      expect(unmixed(shown), unmixed(plain));
      expect(mixedBy(shown), mixedBy(plain));
      expect(shown.length, greaterThan(8), reason: '⛔premise');
    });
  }

  test('what is shown is what would be laid there', () {
    BrushStrokeDabs begun() => BrushStrokeDabs(
      BrushEditCanvasInputSettings.fromShape(
        round.copyWith(scatterRadiusRatio: 1),
      ),
      from: (at: CanvasPoint(x: 0, y: 0), dice: 9, length: null),
      wall: all,
    )..press(at(0, 0, 0.3).readings);
    final (one, other) = (begun(), begun());
    expect(one.ahead(line.first), other.goTo(line.first));
    expect(one.at, CanvasPoint(x: 0, y: 0));
  });

  test('dice taken back throw again what they threw, and then go on', () {
    final dice = DiceThrownAgain(7);
    final plain = DiceThrownAgain(7);
    final expected = [for (var i = 0; i < 9; i += 1) plain.nextDouble()];
    expect(dice.nextDouble(), expected[0]);
    dice.mark()();
    var back = dice.mark();
    expect([dice.nextDouble(), dice.nextDouble()], expected.sublist(1, 3));
    back();
    // Fewer read again than were thrown, and marked there once more.
    expect(dice.nextDouble(), expected[1]);
    back = dice.mark();
    expect(
      [for (var i = 0; i < 3; i += 1) dice.nextDouble()],
      expected.sublist(2, 5),
    );
    back();
    expect(
      [for (var i = 0; i < 7; i += 1) dice.nextDouble()],
      expected.sublist(2),
    );
  });
}
