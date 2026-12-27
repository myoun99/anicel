import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/lit_rim.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// 🚨fx Bevel Alpha and Bevel Edges as their lanes say them, counted in
/// doubles by what each says of itself (card effects-made-our-own-way). What
/// the engine makes of their words is pinned there
/// (kernels/chain/bevel_tests.rs, rim_tests.rs); this is that the lanes come
/// to those words, and the ops to one effect.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  Future<List<int> Function(int x, int y)> through(
    ResolvedLayerEffect effect,
    List<int> Function(int x, int y) picture, {
    Rect? paper,
  }) async {
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      aPictureOfFourTiles(picture),
      [effect],
      paper: paper,
    );
    return (int x, int y) => laid.sublist(
      (y * side + x) * 4,
      (y * side + x) * 4 + 4,
    );
  }

  const grey = [100, 100, 100, 255];
  const clear = [0, 0, 0, 0];

  /// How far a light at [degrees], up at 0 and clockwise, is faced by what
  /// faces ([right], [down]).
  double faced(double degrees, double right, double down) {
    final way = degrees * math.pi / 180;
    return right * math.sin(way) - down * math.cos(way);
  }

  group('Bevel Alpha', () {
    /// An edge's light [deep] pixels in from its first, of the first's: what
    /// a Gaussian that reaches [thickness] rises by between the two beside
    /// it.
    double falls(int deep, double thickness) {
      final sigma = math.max(thickness, 1) / 3;
      double weighs(int far) => math.exp(-far * far / (2 * sigma * sigma));
      return (weighs(deep) + weighs(deep + 1)) / (weighs(0) + weighs(1));
    }

    test('an edge is lit by how squarely it faces the light, all of it at '
        'its first pixel and none past its thickness', () async {
      for (final (thickness, degrees, alpha) in const [
        (9.0, 90.0, 255),
        (9.0, 60.0, 255),
        (9.0, -90.0, 255),
        (2.0, 90.0, 255),
        (36.0, 90.0, 255),
        (0.5, 90.0, 255),
        (9.0, 90.0, 128),
      ]) {
        final at = await through(
          fx(EffectKind.bevelAlpha, {
            'edgeThickness': thickness,
            'lightAngle': degrees,
            'lightIntensity': 0.5,
          }),
          (x, y) => x < 128 ? [100, 100, 100, alpha] : clear,
        );
        final said = '$thickness from $degrees, of $alpha';
        for (var deep = 0; deep < 50; deep += 1) {
          final light =
              faced(degrees, 1, 0) *
              math.min(thickness, 1) *
              (deep > thickness ? 0 : falls(deep, thickness)) *
              alpha /
              255;
          final got = at(127 - deep, 128);
          expect(got.last, alpha);
          expect(
            got.take(3),
            everyElement(closeTo((100 + light * 127.5).clamp(0, 255), 1.6)),
            reason: '$said, $deep in',
          );
        }
        expect(at(128, 128), clear, reason: said);
        // What it ends at below is not faced by what comes from its side.
        expect(at(60, 128), [100, 100, 100, alpha], reason: said);
      }
    });

    // Round a disc every way is faced once: a light of 0.4 from 60 degrees
    // left of straight up, a third as far in as it goes. What a disc curves
    // away from a straight edge by is within the eight.
    test('a round is lit as evenly as it turns', () async {
      const middle = 128;
      const radius = 90.0;
      final at = await through(
        fx(EffectKind.bevelAlpha, const {'edgeThickness': 21}),
        (x, y) => math.sqrt(
                  math.pow(x - middle, 2) + math.pow(y - middle, 2),
                ) <=
                radius
            ? grey
            : clear,
      );
      for (var turn = 0; turn < 360; turn += 5) {
        final way = turn * math.pi / 180;
        final (right, down) = (math.cos(way), math.sin(way));
        const deep = 7;
        final got = at(
          (middle + (radius - deep) * right).round(),
          (middle + (radius - deep) * down).round(),
        );
        final light = 0.4 * faced(-60, right, down) * math.exp(-0.5);
        expect(got.first, closeTo(100 + 255 * light, 8), reason: '$turn');
      }
    });

    test('its light has a colour', () async {
      final at = await through(
        fx(EffectKind.bevelAlpha, const {
          'edgeThickness': 9,
          'lightAngle': 90,
          'lightColor': 0xFFFF8000 + 0.0,
          'lightIntensity': 0.5,
        }),
        (x, y) => x < 128 ? grey : clear,
      );
      final [red, green, blue, _] = at(127, 128);
      expect(red, closeTo(227.5, 1));
      expect(green, closeTo(164, 1));
      expect(blue, 100);
    });
  });

  group('Bevel Edges', () {
    // Half a pixel deep, all of a light of all there is from the right: a
    // half of it is 32767.5 of 65535.
    test('what a slope lights is rounded to the nearest', () {
      final rim = LitRim.of(
        const Rect.fromLTWH(0, 0, 100, 100),
        share: 0.005,
        degrees: 90,
        argb: 0xFFFFFFFF,
        intensity: 1,
      );
      final (:red, :green, :blue) = rim.through(0, 7, 65535, (x: 99, y: 50));
      expect((red, green, blue), (32768, 32775, 65535));
    });

    /// The light of the pixel at ([x], [y]) of a paper [width] by [height]
    /// whose slopes go [deep] in: the mean of 32 places a side of it, each
    /// on the slope of the side nearest to it.
    double lit(
      int x,
      int y, {
      required int width,
      required int height,
      required double deep,
      required double degrees,
    }) {
      const places = 32;
      var light = 0.0;
      for (var at = 0; at < places * places; at += 1) {
        final right = x + (at % places + 0.5) / places;
        final down = y + (at ~/ places + 0.5) / places;
        final sides = [
          (right, -1.0, 0.0),
          (width - right, 1.0, 0.0),
          (down, 0.0, -1.0),
          (height - down, 0.0, 1.0),
        ];
        final least = sides.map((side) => side.$1).reduce(math.min);
        if (least < deep) {
          final nearest = sides.where((side) => side.$1 == least);
          light +=
              nearest
                  .map((side) => faced(degrees, side.$2, side.$3))
                  .reduce((a, b) => a + b) /
              nearest.length;
        }
      }
      return light / (places * places);
    }

    for (final (lanes, width, height) in const [
      (<String, double>{}, side, side),
      (<String, double>{'edgeThickness': 0.13, 'lightAngle': 200}, side, 101),
      (<String, double>{'edgeThickness': 0.5, 'lightAngle': 75}, 61, 121),
      (<String, double>{'edgeThickness': 0.5, 'lightAngle': 135}, 200, 97),
    ]) {
      test('$lanes on $width by $height is what each slope covers of a pixel, '
          'as the eyedropper reads it', () async {
        final effect = fx(EffectKind.bevelEdges, lanes);
        final paper = CanvasSize(width: width, height: height);
        final at = await through(
          effect,
          (x, y) => grey,
          paper: paper.canvasRect,
        );
        final deep =
            (lanes['edgeThickness'] ?? 0.1) * math.min(width, height);
        for (var y = 0; y < side; y += 1) {
          for (var x = 0; x < side; x += 1) {
            final got = at(x, y);
            // Every pixel of the first few, and the others now and then.
            if (x < width && y < height && (y < 24 || (x + 3 * y) % 7 == 0)) {
              final light = lit(
                x,
                y,
                width: width,
                height: height,
                deep: deep,
                degrees: lanes['lightAngle'] ?? -60,
              );
              expect(
                got.take(3),
                everyElement(closeTo(100 + 255 * 0.4 * light, 1.6)),
                reason: '($x, $y)',
              );
              final read = pixelThroughChain(
                [effect],
                on: (paper: paper, x: x, y: y),
                red: 100,
                green: 100,
                blue: 100,
                alpha: 255,
              );
              expect(read.red, closeTo(got.first, 0.51), reason: '($x, $y)');
            } else if (x >= width || y >= height) {
              expect(got, grey, reason: 'past the paper, ($x, $y)');
            }
          }
        }
      });
    }
  });
}
