import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/halftone.dart';
import 'package:anicel/src/core/pixel_law.dart' show WidePixel;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show PaintedHalftone;

import '../helpers/an_effect_sampled.dart';

/// fx Halftone's screen as its values say it, by where its dots stand and how
/// much of the paper they cover. What a pixel on an edge is, and that the
/// engine makes the same of a picture, is the engine's own test's
/// (`screened_tests.rs`) and
/// `the_engine_throws_a_grain_as_the_eyedropper_reads_it_test`'s.
void main() {
  const paper = Rect.fromLTWH(0, 0, 240, 240);

  Halftone screen(Map<String, double> lanes, [CanvasPoint? offset]) =>
      PaintedHalftone(
        fx(EffectKind.halftone, lanes, points: {'halftoneOffset': offset}),
      ).on(paper);

  WidePixel grey(int of) => (
    red: of * 257,
    green: of * 257,
    blue: of * 257,
    alpha: 65535,
  );

  /// How much of the pixels a [of] grey has is dark, 0…1, over [side] of them
  /// a side.
  double dark(Halftone screen, int of) {
    const side = 240;
    var sum = 0;
    for (var y = 0; y < side; y += 1) {
      for (var x = 0; x < side; x += 1) {
        sum += 65535 - screen.through(grey(of), x, y).red;
      }
    }
    return sum / (side * side * 65535);
  }

  test('as much of a grey is covered as it is dark, by every shape', () {
    for (final shape in HalftoneShape.values) {
      // Turned, a pixel lies anywhere in a cell; straight, at the same places
      // of each.
      for (final (size, turn, close) in const [
        (2.0, 28.0, .001),
        (4.3, 28.0, .001),
        (8.0, 0.0, .015),
        (17.0, 28.0, .003),
      ]) {
        final laid = screen({
          'halftoneShape': shape.index.toDouble(),
          'halftoneSize': size,
          'halftoneAngle': turn,
        });
        for (final of in const [3, 60, 100, 127, 128, 200, 250]) {
          expect(
            dark(laid, of),
            closeTo(1 - of / 255, close),
            reason: '$shape of $of, $size wide',
          );
        }
        expect(dark(laid, 0), 1);
        expect(dark(laid, 255), 0);
      }
    }
  });

  test('a dot stands where Offset is and at every step from there the way '
      'Angle says, and grows as it is dark', () {
    final offset = CanvasPoint(x: 40.5, y: 70.5);
    final laid = screen({'halftoneSize': 25, 'halftoneAngle': 30}, offset);
    bool inked(double x, double y, int of) =>
        laid.through(grey(of), x.floor(), y.floor()).red < 32768;
    for (final (along, across) in const [(0, 0), (3, 0), (0, 2), (4, 1)]) {
      const turn = 30 * math.pi / 180;
      final (x, y) = (
        offset.x + 25 * (along * math.cos(turn) - across * math.sin(turn)),
        offset.y + 25 * (along * math.sin(turn) + across * math.cos(turn)),
      );
      // A tenth of a cell is a circle of 4.46 pixels, four tenths one of 8.9.
      const light = 230;
      const darker = 153;
      final reason = 'at $along, $across';
      expect(inked(x + 3.4, y, light), isTrue, reason: reason);
      expect(inked(x, y - 3.4, light), isTrue, reason: reason);
      expect(inked(x + 5.6, y, light), isFalse, reason: reason);
      expect(inked(x, y + 7.4, darker), isTrue, reason: reason);
      expect(inked(x - 10.8, y, darker), isFalse, reason: reason);
    }
  });

  test('a dark one is all ink but what is left between four dots', () {
    final laid = screen({
      'halftoneSize': 20,
      'halftoneAngle': 0,
    }, CanvasPoint(x: 0, y: 0));
    // A tenth is left, a circle of 3.57 pixels where four meet.
    int at(int x, int y) => laid.through(grey(26), x, y).red;
    expect([at(10, 10), at(11, 10), at(9, 8)], everyElement(65535));
    expect([at(0, 0), at(0, 10), at(10, 0), at(14, 10)], everyElement(0));
  });

  test('lines go the way Angle says', () {
    final laid = screen({
      'halftoneShape': 2,
      'halftoneSize': 20,
      'halftoneAngle': 0,
    }, CanvasPoint(x: 0, y: 100));
    // A quarter dark: 2.5 pixels to either side of the middle.
    int at(int x, int y) => laid.through(grey(191), x, y).red;
    for (final x in const [0, 77, 239]) {
      expect(
        [for (final y in const [96, 98, 101, 103, 118, 121]) at(x, y)],
        [65535, 0, 0, 65535, 0, 0],
        reason: '$x',
      );
    }
  });

  test('its inks: one colour, the picture\'s own, and what each channel '
      'lacks', () {
    WidePixel laid(double ink, (int, int, int) colour, {double ground = 100}) {
      final (red, green, blue) = colour;
      return screen(
        {
          'halftoneInk': ink,
          'dotColor': 4280303808.0, // 0xFF2040C0
          'groundColor': 4293970080.0, // 0xFFF0C8A0
          'groundOpacity': ground,
          'halftoneSize': 40,
        },
        CanvasPoint(x: 100, y: 100),
      ).through(
        (red: red * 257, green: green * 257, blue: blue * 257, alpha: 65535),
        100,
        100,
      );
    }

    const colour = (200, 90, 30);
    WidePixel wide(int red, int green, int blue, [int alpha = 65535]) =>
        (red: red * 257, green: green * 257, blue: blue * 257, alpha: alpha);
    // The middle of a dot is all ink, by the one screen and by all three.
    expect(laid(0, colour), wide(0x20, 0x40, 0xC0));
    expect(laid(1, colour), wide(200, 90, 30));
    expect(laid(2, colour), wide(0, 0, 0));
    // Of a colour that lacks no red there is no cyan.
    expect(laid(2, (255, 90, 30)), wide(255, 0, 0));
    expect(laid(2, (255, 255, 255)), wide(0xF0, 0xC8, 0xA0));
    expect(laid(0, (255, 255, 255)), wide(0xF0, 0xC8, 0xA0));
    final bare = laid(0, (255, 255, 255), ground: 40);
    expect(bare, wide(0xF0, 0xC8, 0xA0, bare.alpha));
    expect(bare.alpha, closeTo(65535 * .4, 1));
    expect(laid(1, (255, 255, 255), ground: 0).alpha, 0);
  });

  test('each channel has a screen turned otherwise', () {
    final laid = screen(
      {'halftoneInk': 2, 'halftoneSize': 25, 'halftoneAngle': 45},
      CanvasPoint(x: 0, y: 0),
    );
    // The third dot of each along its own way: cyan's at 15, magenta's at 75
    // and yellow's at 0.
    for (final (turn, lacks) in const [(15, 0), (75, 1), (0, 2)]) {
      final way = turn * math.pi / 180;
      final (:red, :green, :blue, alpha: _) = laid.through(
        grey(225),
        (75 * math.cos(way)).floor(),
        (75 * math.sin(way)).floor(),
      );
      expect(
        [red, green, blue],
        List.filled(3, 65535)..[lacks] = 0,
        reason: '$turn',
      );
    }
  });
}
