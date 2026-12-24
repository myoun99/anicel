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

/// fx Unmult, laid by the engine beside After Effects 2027's own (검증
/// 2026-12-24, on the-fx-list-grows-on-its-laid-floor), 16 bits a channel.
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
  // What each colour comes out as, premultiplied, of 255.
  final told = <(String, Map<String, double>, List<List<double>>)>[
    ('as it is added', {...whole}, [
      [255, 255, 255, 255],
      [204, 77, 51, 204],
      [51, 102, 230, 230],
      [64, 64, 64, 64],
      [150, 150, 150, 150],
      [30, 200, 90, 200],
      [240, 220, 20, 240],
      [140, 90, 170, 170],
    ]),
    ('off white', {...whole, 'unmultGround': 1}, [
      [0, 0, 0, 0],
      [152.98, 25.99, 0, 204],
      [0, 50.98, 178.99, 204],
      [0, 0, 0, 191],
      [0, 0, 0, 105],
      [0, 170, 60, 225],
      [220, 199.99, 0, 235],
      [49.99, 0, 79.99, 165],
    ]),
    ('off a white of a half', {
      ...whole,
      'unmultGround': 1,
      'unmultWhite': 127.5,
    }, [
      [0, 0, 0, 0],
      [76.49, 0, 0, 76.49],
      [0, 12.74, 76.49, 76.49],
      [0, 0, 0, 63.5],
      [0, 0, 0, 0],
      [0, 97.5, 11.24, 97.5],
      [107.5, 107.5, 0, 107.5],
      [31.24, 0, 37.5, 37.5],
    ]),
    ('off white, its matting kept', {
      ...whole,
      'unmultGround': 1,
      'unmultLifts': 0,
    }, [
      [0, 0, 0, 0],
      [163.19, 61.59, 40.8, 204],
      [40.8, 81.59, 183.99, 204],
      [47.93, 47.93, 47.93, 191],
      [61.75, 61.75, 61.75, 105],
      [26.46, 176.46, 79.4, 225],
      [221.17, 202.74, 18.42, 235],
      [90.58, 58.23, 110, 165],
    ]),
    ('off a black of a fifth, twice as soft', {
      ...whole,
      'unmultBlack': 51,
      'unmultSoftness': 510,
    }, [
      [102, 102, 102, 102],
      [76.49, 41.3, 15.3, 76.49],
      [17.89, 68.89, 89.5, 89.5],
      [6.49, 6.49, 6.49, 6.49],
      [49.5, 49.5, 49.5, 49.5],
      [0, 74.49, 53.89, 74.49],
      [94.49, 94.49, 0, 94.49],
      [59.5, 50.89, 59.5, 59.5],
    ]),
  ];

  final picture = aPictureOfFourTiles((x, y) {
    final (r, g, b) = colours[y ~/ 32];
    return [r, g, b, if (x < 128) 255 else 128];
  });

  test('a picture is lifted off its background as After Effects lifts it, '
      'and what was half there is half there', () async {
    for (final (name, values, out) in told) {
      final effect = fx(EffectKind.unmult, values);
      final laid = await aRowLaidOnTheEngine(composite, letters, picture, [
        effect,
      ]);
      for (final (row, colour) in colours.indexed) {
        for (final (x, alpha) in [(40, 255), (200, 128)]) {
          final at = ((row * 32 + 16) * fourTilesSide + x) * 4;
          final made = laid.sublist(at, at + 4);
          final reason = '$name, $colour of $alpha: $made';
          final share = alpha / 255;
          expect(made[3], closeTo(out[row][3] * share, 0.6), reason: reason);
          for (var channel = 0; channel < 3; channel += 1) {
            expect(
              made[channel] * made[3] / 255,
              closeTo(out[row][channel] * share, 0.9),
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
}
