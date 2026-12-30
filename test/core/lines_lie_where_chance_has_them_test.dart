import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/speed_lines.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show PaintedLines;

import '../helpers/an_effect_sampled.dart';

/// What of fx Focus Lines and Speed Lines is left to chance, by their own
/// values. Where they lie with none of it so is told by hand, and what the
/// engine makes of it held to this, in
/// `what_a_generator_lays_draws_by_its_formula_test`.
void main() {
  const paper = Rect.fromLTWH(-30, 20, 400, 300);

  SpeedLines lines(
    EffectKind kind,
    Map<String, double> lanes, [
    CanvasPoint? offset,
  ]) => PaintedLines(
    fx(kind, lanes, points: {'linesOffset': offset}),
  ).on(paper);

  /// How wide the lines are that a row of pixels crosses, in pixels.
  List<double> crossed(int Function(int at) taken, int count) {
    final widths = <double>[];
    var on = false;
    for (var at = 0; at < count; at += 1) {
      final part = taken(at) / 65535;
      if (part > 0) {
        on ? widths.last += part : widths.add(part);
      }
      on = part > 0;
    }
    return widths;
  }

  double spread(List<double> of) => of.reduce(math.max) - of.reduce(math.min);

  test('along a way every line has its place, and chance how wide each is '
      'and where in it', () {
    List<double> widths(double randomness) {
      final laid = lines(EffectKind.speedLines, {
        'linesLength': 30000,
        'linesSpacing': 40,
        'lineTaper': 0,
        'lineRandomness': randomness,
        // A corner of a place at the row's first pixel, the paper's top being
        // twenty under it.
      }, CanvasPoint(x: -15000, y: -20));
      return crossed((at) => laid.takenAt(100, at), 4000);
    }

    // Forty hundredths of forty.
    final still = widths(0);
    expect(still, hasLength(100));
    expect(still, everyElement(closeTo(16, .1)));
    for (final randomness in const [30.0, 70.0]) {
      final thrown = widths(randomness);
      expect(thrown, everyElement(lessThan(16.1 * 2)));
      expect(
        spread(thrown),
        inInclusiveRange(16 * randomness / 120, 32),
        reason: '$randomness',
      );
      // Half of what chance may take of each, one with another.
      expect(
        thrown.fold(0.0, (sum, width) => sum + width) / 100,
        closeTo(16 * (1 - randomness / 200), 1),
      );
    }
  });

  test('along a way that falls they lie one after another down it, and one '
      'beside another across it', () {
    // Three across to four down: a place on is thirty and forty pixels, the
    // next one's twenty back and fifteen down.
    final laid = lines(EffectKind.speedLines, {
      'linesAngle': math.atan2(4, 3) * 180 / math.pi,
      'linesLength': 50,
      'linesSpacing': 25,
      'lineTaper': 30,
      'lineRandomness': 0,
    });
    var some = 0;
    for (var y = 100; y < 150; y += 1) {
      for (var x = 100; x < 150; x += 1) {
        final taken = laid.takenAt(x, y);
        some += taken > 0 ? 1 : 0;
        for (final (across, down) in const [(30, 40), (-20, 15)]) {
          expect(
            laid.takenAt(x + across, y + down),
            closeTo(taken, 200),
            reason: '($x, $y) by ($across, $down)',
          );
        }
      }
    }
    expect(some, inInclusiveRange(700, 1500));
  });

  test('round a middle no line begins nearer than its ellipse, and by chance '
      'half as far off again at the most', () {
    // Half of the paper each way: 100 across from the middle and 75 down.
    for (final (randomness, chance) in const [(0.0, 0), (100.0, 1)]) {
      final laid = lines(EffectKind.focusLines, {
        'lineRandomness': randomness,
        'linesCount': 90,
        'lineTaper': 0,
        'lineThickness': 100,
      });
      // How much of the way round is covered, [out] of the ellipse's own size.
      double covered(double out) {
        var sum = 0;
        for (var turn = 0; turn < 720; turn += 1) {
          final way = turn * math.pi / 360;
          sum += laid.takenAt(
            (170 + 100 * out * math.cos(way)).floor(),
            (170 + 75 * out * math.sin(way)).floor(),
          );
        }
        return sum / 720 / 65535;
      }

      expect(covered(.97), 0, reason: '$randomness');
      final begun = [for (final out in const [1.03, 1.25, 1.53, 1.9]) covered(out)];
      if (chance == 0) {
        expect(begun, everyElement(closeTo(1, .001)));
      } else {
        expect(begun.first, lessThan(.1));
        expect(begun[1], inInclusiveRange(begun.last * .3, begun.last * .7));
        expect(begun[2], closeTo(begun.last, .03));
      }
    }
  });

  test('its seed draws others, its evolution goes on by them, and where that '
      'comes round they are as they were', () {
    for (final kind in const [EffectKind.focusLines, EffectKind.speedLines]) {
      List<int> taken(Map<String, double> lanes) {
        final laid = lines(kind, lanes);
        return [
          for (var y = 20; y < 320; y += 7)
            for (var x = -30; x < 370; x += 11) laid.takenAt(x, y),
        ];
      }

      final some = taken({});
      expect(some.toSet().length, greaterThan(20), reason: '⛔premise');
      expect(taken({'randomSeed': 1}), isNot(some), reason: '$kind');
      // A little on, every line is a little off where it was; a quarter of a
      // turn on, another.
      expect(taken({'evolution': 3}), isNot(some), reason: '$kind');
      const round = {'cycleEvolution': 1.0, 'cycle': 1.0};
      expect(taken({...round, 'evolution': 360}), taken(round));
      expect(taken({...round, 'evolution': 180}), isNot(taken(round)));
      expect(taken({'evolution': 360}), isNot(some), reason: '$kind');
    }
  });

  test('Offset carries the lines along with it', () {
    final some = lines(EffectKind.speedLines, {'linesAngle': 30});
    final on = lines(
      EffectKind.speedLines,
      {'linesAngle': 30},
      // From where it rests, the middle of the paper.
      CanvasPoint(x: 200 + 17, y: 150 - 9),
    );
    for (var y = 40; y < 300; y += 13) {
      for (var x = 0; x < 340; x += 7) {
        expect(on.takenAt(x + 17, y - 9), closeTo(some.takenAt(x, y), 200));
      }
    }
  });
}
