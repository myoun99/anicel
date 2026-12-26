import 'dart:math' as math;

import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// fx Unmult, laid by the engine and counted in doubles from what it is: the
/// least there could be over a black or a white that shows as the pixel does
/// (Smith and Blinn, "Blue screen matting", 1996). ↩️Held to After Effects'
/// own till 2026-12-26 (card effects-made-our-own-way), which came to the
/// same.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  const colours = [
    (255, 255, 255),
    (204, 77, 51),
    (51, 102, 230),
    (64, 64, 64),
    (150, 150, 150),
    (30, 200, 90),
    (240, 220, 20),
    (140, 90, 170),
  ];
  final whole = {'unmultLifts': 1.0, 'unmultWhite': 255.0};
  final told = <String, Map<String, double>>{
    'as it is added': {...whole},
    'off white': {...whole, 'unmultGround': 1},
    'off a white of a half': {
      ...whole,
      'unmultGround': 1,
      'unmultWhite': 127.5,
    },
    'off white, its matting kept': {
      ...whole,
      'unmultGround': 1,
      'unmultLifts': 0,
    },
    'off a black of a fifth, twice as soft': {
      ...whole,
      'unmultBlack': 51,
      'unmultSoftness': 510,
    },
  };

  /// What [colour] comes out as by [set], premultiplied, of 255.
  List<double> lifted((int, int, int) colour, Map<String, double> set) {
    final (r, g, b) = colour;
    final white = set['unmultGround'] == 1;
    final level = white ? set['unmultWhite']! : set['unmultBlack'] ?? 0;
    final past = white
        ? level - math.min(r, math.min(g, b))
        : math.max(r, math.max(g, b)) - level;
    final kept = (past / (set['unmultSoftness'] ?? 255)).clamp(0.0, 1.0);
    return [
      for (final channel in [r, g, b])
        if (set['unmultLifts'] == 1)
          (channel - level * (1 - kept)).clamp(0, 255 * kept)
        else
          channel * kept,
      255 * kept,
    ];
  }

  final picture = aPictureOfFourTiles((x, y) {
    final (r, g, b) = colours[y ~/ 32];
    return [r, g, b, if (x < 128) 255 else 128];
  });

  test('a picture is lifted off its background, and what was half there is '
      'half there', () async {
    for (final MapEntry(key: name, value: values) in told.entries) {
      final effect = fx(EffectKind.unmult, values);
      final laid = await aRowLaidOnTheEngine(composite, letters, picture, [
        effect,
      ]);
      for (final (row, colour) in colours.indexed) {
        final out = lifted(colour, values);
        for (final (x, alpha) in [(40, 255), (200, 128)]) {
          final at = ((row * 32 + 16) * fourTilesSide + x) * 4;
          final made = laid.sublist(at, at + 4);
          final reason = '$name, $colour of $alpha: $made';
          final share = alpha / 255;
          expect(made[3], closeTo(out[3] * share, 0.6), reason: reason);
          for (var channel = 0; channel < 3; channel += 1) {
            expect(
              made[channel] * made[3] / 255,
              closeTo(out[channel] * share, 0.9),
              reason: reason,
            );
          }
          // The eyedropper reads what is laid.
          final (:red, :green, :blue, alpha: read) = pixelThroughChain(
            [effect],
            red: colour.$1,
            green: colour.$2,
            blue: colour.$3,
            alpha: alpha,
            on: (paper: picture.canvasSize, x: x, y: row * 32 + 16),
          );
          expect(read, made[3], reason: reason);
          if (read != 0) {
            expect(red, closeTo(made[0], 0.51), reason: reason);
            expect(green, closeTo(made[1], 0.51), reason: reason);
            expect(blue, closeTo(made[2], 0.51), reason: reason);
          }
        }
      }
    }
  });

  // By hand: a red of (204, 77, 51) is 0.8 of its own strongest channel, and
  // off white it is 0.2 short of its weakest.
  test('laid back over what it was lifted off it is what it was', () {
    expect(lifted((204, 77, 51), told['as it is added']!), [204, 77, 51, 204]);
    final offWhite = lifted((204, 77, 51), told['off white']!);
    for (final (at, by) in const [153.0, 26.0, 0.0, 204.0].indexed) {
      expect(offWhite[at], closeTo(by, 1e-9));
    }
    for (final (ground, name) in [(0, 'as it is added'), (255, 'off white')]) {
      for (final colour in colours) {
        final [r, g, b, a] = lifted(colour, told[name]!);
        for (final (over, was) in [(r, colour.$1), (g, colour.$2), (b, colour.$3)]) {
          expect(over + ground * (1 - a / 255), closeTo(was, 1e-9));
        }
      }
    }
  });
}
