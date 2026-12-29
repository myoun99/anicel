import 'dart:math' as math;

import 'package:anicel/src/core/unmult.dart';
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
/// (Smith and Blinn, "Blue screen matting", 1996), and how gently it comes in
/// by Schlick's bias of that (1994). ↩️Held to After Effects' own till
/// 2026-12-26, and to its level and its straight way till the 28th (card
/// effects-made-our-own-way).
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
    'off a black of a fifth': {...whole, 'unmultBlack': 51},
    'off a black of a fifth, twice as soft': {
      ...whole,
      'unmultBlack': 51,
      'unmultSoftness': 510,
    },
    'off a white of a half, with no softness': {
      ...whole,
      'unmultGround': 1,
      'unmultWhite': 127.5,
      'unmultSoftness': 0,
    },
  };

  /// What [colour] comes out as by [set], premultiplied, of 255.
  List<double> lifted((int, int, int) colour, Map<String, double> set) {
    final (r, g, b) = colour;
    final white = set['unmultGround'] == 1;
    final level = white ? set['unmultWhite']! : set['unmultBlack'] ?? 0;
    final off = math.max(
      0.0,
      white
          ? level - math.min(r, math.min(g, b))
          : math.max(r, math.max(g, b)) - level,
    );
    final left = (white ? level : 255 - level) - off;
    final softness = (set['unmultSoftness'] ?? 255) / 255;
    final kept = off == 0 ? 0.0 : off / (off + softness * left);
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

  test('is told once at the softness it is added with, whole', () {
    for (final (softness, times) in [(0.0, 0), (255.0, 4096), (1020.0, 16384)]) {
      final unmult = Unmult(
        white: false,
        level: 0,
        softness: softness,
        lifted: true,
      );
      expect(unmult.words, [0, 0, times, 1]);
    }
  });

  test('with no softness, what is a step off its background is all there', () {
    final unmult = Unmult(
      white: false,
      level: 128 - 1 / 257,
      softness: 0,
      lifted: true,
    );
    int kept(int light) => unmult.through((
      red: light,
      green: 0,
      blue: 0,
      alpha: 65535,
    )).alpha;
    expect([kept(128 * 257 - 1), kept(128 * 257)], [0, 65535]);
  });

  // By hand: a red of (204, 77, 51) is 0.8 of its own strongest channel, and
  // off white it is 0.2 short of its weakest.
  test('laid back over what it was lifted off it is what it was', () {
    expect(lifted((204, 77, 51), told['as it is added']!), [204, 77, 51, 204]);
    final offWhite = lifted((204, 77, 51), told['off white']!);
    for (final (at, by) in const [153.0, 26.0, 0.0, 204.0].indexed) {
      expect(offWhite[at], closeTo(by, 1e-9));
    }
    // And off a black of a fifth, where nothing is darker than what shows of
    // that.
    for (final (ground, name) in [
      (0, 'as it is added'),
      (255, 'off white'),
      (51, 'off a black of a fifth'),
    ]) {
      for (final colour in colours) {
        final [r, g, b, a] = lifted(colour, told[name]!);
        for (final (over, was) in [
          (r, colour.$1),
          (g, colour.$2),
          (b, colour.$3),
        ]) {
          final shows = ground * (1 - a / 255);
          expect(
            over + shows,
            closeTo(ground == 51 ? math.max(was, shows) : was, 1e-9),
            reason: '$name: $colour',
          );
        }
      }
    }
  });
}
