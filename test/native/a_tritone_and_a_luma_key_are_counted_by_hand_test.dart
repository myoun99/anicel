import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// fx Tritone and Luma Key, laid by the engine beside what is counted by
/// hand: how bright a colour is by Rec. 709, the straight way between two
/// tones, and what lies in a band.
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

  Future<List<int> Function(int x, int y)> laid(
    ResolvedLayerEffect effect,
    BitmapSurface of, {
    Rect? paper,
  }) async {
    final out = await aRowLaidOnTheEngine(
      composite,
      letters,
      of,
      [effect],
      paper: paper,
    );
    List<int> read(int x, int y) =>
        out.sublist((y * side + x) * 4, (y * side + x) * 4 + 4);
    return read;
  }

  /// From (26, 0, 51) through (128, 77, 51) to (255, 230, 77).
  ResolvedLayerEffect tones({double blend = 0}) => fx(EffectKind.tritone, {
    'toneHighlights': 0xFFFFE64D + 0.0,
    'toneMidtones': 0xFF804D33 + 0.0,
    'toneShadows': 0xFF1A0033 + 0.0,
    'toneBlend': blend,
  });
  // A colour, and what became of it: all of it, and 40 kept. The first is as
  // bright as 96.21 of 255, and so 0.7546 of the way to the midtone.
  const toned = <((int, int, int), List<double>, List<double>)>[
    ((0, 132, 25), [102.97, 58.10, 51], [61.78, 87.66, 40.60]),
    ((82, 25, 33), [56.16, 22.77, 51], [66.49, 23.66, 43.80]),
    ((156, 115, 66), [122.14, 72.58, 51], [135.69, 89.55, 57]),
    ((255, 197, 255), [213.68, 180.22, 68.54], [230.21, 186.93, 143.12]),
    ((181, 189, 214), [189.36, 150.93, 63.56], [186.02, 166.16, 123.74]),
    ((123, 0, 140), [55.01, 21.90, 51], [82.20, 13.14, 86.60]),
    ((0, 0, 0), [26, 0, 51], [15.6, 0, 30.6]),
    ((127, 127, 127), [127.60, 76.70, 51], [127.36, 96.82, 81.4]),
    ((128, 128, 128), [128.50, 77.60, 51.10], [128.30, 97.76, 81.86]),
    ((255, 255, 255), [255, 230, 77], [255, 240, 148.2]),
  ];
  final colours = aPictureOfFourTiles((x, y) {
    final ((r, g, b), _, _) = toned[y ~/ 16 % toned.length];
    return [r, g, b, 255 - x];
  });

  test('a tritone colours by how bright a pixel is, and keeps how opaque it '
      'is', () async {
    final whole = await laid(tones(), colours);
    final kept = await laid(tones(blend: 40), colours);
    for (final (at, (_, all, some)) in toned.indexed) {
      for (final (out, told) in [(whole, all), (kept, some)]) {
        for (var channel = 0; channel < 3; channel += 1) {
          expect(
            out(0, at * 16)[channel],
            closeTo(told[channel], 0.7),
            reason: '${toned[at].$1}: ${out(0, at * 16)}',
          );
        }
        expect(out(100, at * 16)[3], 155);
      }
    }
  });

  final ramp = aPictureOfFourTiles(
    (x, y) => [x, x, x, if (y < 128) 255 else 90],
  );
  test('each key type leaves the greys of its band', () async {
    const stays = <int, List<(int, int)>>{
      0: [(0, 100)],
      1: [(101, 255)],
      2: [(0, 70), (131, 255)],
      3: [(71, 130)],
    };
    for (final MapEntry(key: type, value: bands) in stays.entries) {
      final out = await laid(
        fx(EffectKind.lumaKey, {
          'lumaKeyType': type.toDouble(),
          'lumaThreshold': 100,
          'lumaTolerance': 30,
        }),
        ramp,
      );
      for (var x = 0; x < side; x += 1) {
        final kept = bands.any((band) => x >= band.$1 && x <= band.$2);
        expect(out(x, 9), kept ? [x, x, x, 255] : [0, 0, 0, 0], reason: '$x');
        expect(out(x, 200)[3], kept ? 90 : 0, reason: '$type at $x');
      }
    }
  });

  // A flat colour of a light of 123.5, a dark pixel and a dark line of three
  // on it; under those light lines of one, two and three on nothing.
  final marks = aPictureOfFourTiles(
    (x, y) => switch ((x, y)) {
      (188, 20) || (>= 249 && <= 251, < 128) => [0, 0, 0, 255],
      (_, < 128) => [96, 128, 160, 255],
      (20 || 40 || 41 || >= 60 && < 63, >= 204 && < 248) => [30, 200, 90, 255],
      _ => [0, 0, 0, 0],
    },
  );
  ResolvedLayerEffect key({double thin = 0, double feather = 0}) =>
      fx(EffectKind.lumaKey, {
        'lumaThreshold': 120,
        'lumaThin': thin,
        'lumaFeather': feather,
      });

  test('its edge is thinned by as many pixels as it says', () async {
    final hard = await laid(key(), marks);
    final thin = await laid(key(thin: 2), marks);
    final thick = await laid(key(thin: -2), marks);
    for (var y = 14; y < 27; y += 1) {
      for (var x = 182; x < 195; x += 1) {
        final far = (x - 188) * (x - 188) + (y - 20) * (y - 20);
        expect(hard(x, y)[3], far == 0 ? 0 : 255);
        // A pixel √5 away is within .764 of the radii from 2 to 3, and one
        // √8 away within .172.
        expect(thin(x, y)[3], switch (far) {
          <= 4 => 0,
          5 => 60,
          8 => 211,
          _ => 255,
        }, reason: '($x, $y)');
        expect(thick(x, y)[3], 255);
      }
    }
    expect([246, 247, 253, 254].map((x) => thin(x, 60)[3]), [255, 0, 0, 255]);
    expect([20, 40, 41, 61].map((x) => thin(x, 220)[3]), [0, 0, 0, 0]);
    expect([20, 40, 41, 61].map((x) => thick(x, 220)[3]), everyElement(255));
    expect(thick(188, 20).take(3), [0, 0, 0], reason: 'the pixel comes back');
  });

  // Counted by hand off a sigma of 2, the weights 13086 · 11548 · 7937 ·
  // 4249 · 1771 · 575 · 145 of 65536 (every_softness_is_one_test): the
  // middle of the dark line of three is without 13086 + 2 · 11548 of them,
  // the dark pixel without 13086 of 13086, and a light line of one keeps
  // 13086.
  test('feathered, a thin line fades by what it is of the feather', () async {
    final soft = await laid(key(feather: 6), marks);
    const across = [
      255, 255, 255, 254.4, 252.2, 245.3, 229.3, 200.7, 162.7, 128.3, 114.2, //
    ];
    for (final (at, left) in across.indexed) {
      expect(soft(240 + at, 60)[3], closeTo(left, 1), reason: '${240 + at}');
    }
    for (final (x, y, left) in [
      (188, 20, 244.8), (186, 20, 248.8), (188, 16, 253.6), (20, 220, 50.9), //
      (40, 220, 95.9), (41, 220, 95.9), (60, 220, 126.7), (61, 220, 140.8), //
    ]) {
      expect(soft(x, y)[3], closeTo(left, 1), reason: '($x, $y)');
    }
    expect(soft(19, 220)[3], 0, reason: 'it cuts, and draws nothing more');
  });

  test('🚨a picture that ends with its paper does not fade along it, and what '
      'is drawn past the paper is keyed by its own light', () async {
    for (final paper in const [
      Rect.fromLTWH(0, 0, 256, 256),
      Rect.fromLTWH(60, 60, 90, 80),
    ]) {
      final bright = aPictureOfFourTiles((x, y) => [200, 200, 200, 255]);
      final out = await laid(key(thin: 3, feather: 40), bright, paper: paper);
      for (final (x, y) in [(0, 0), (255, 255), (60, 60), (149, 100), (2, 90)]) {
        // The picture's own colour, gone through both the thinning and the
        // feather.
        expect(out(x, y), [200, 200, 200, 255], reason: '($x, $y) on $paper');
      }
    }
    final beside = aPictureOfFourTiles(
      (x, y) => x < 160 ? [200, 200, 200, 255] : [10, 10, 10, 255],
    );
    final out = await laid(
      key(feather: 10),
      beside,
      paper: const Rect.fromLTWH(0, 0, 100, 256),
    );
    expect(out(155, 90)[3], inInclusiveRange(100, 254));
    expect(out(161, 90)[3], inInclusiveRange(1, 127));
    expect(out(180, 90)[3], 0);
  });

  test('🚨the eyedropper reads a pixel as each leaves it', () async {
    final some = aPictureOfFourTiles(
      (x, y) => [x, y, (x * 3 + y * 7) & 255, if (x.isEven) 255 else 130],
    );
    for (final effect in [
      tones(),
      tones(blend: 40),
      for (var type = 0; type < 4; type += 1)
        fx(EffectKind.lumaKey, {
          'lumaKeyType': type.toDouble(),
          'lumaThreshold': 100,
          'lumaTolerance': 30.5,
        }),
    ]) {
      final out = await laid(effect, some);
      for (var at = 0; at < side * side; at += 379) {
        final (x, y) = (at % side, at ~/ side);
        final (:red, :green, :blue, :alpha) = pixelThroughChain(
          [effect],
          red: x,
          green: y,
          blue: (x * 3 + y * 7) & 255,
          alpha: x.isEven ? 255 : 130,
          on: (paper: some.canvasSize, x: x, y: y),
        );
        final shown = out(x, y);
        expect(alpha, shown[3], reason: '${effect.kind} at ($x, $y)');
        if (alpha > 0) {
          for (final (channel, was) in [red, green, blue].indexed) {
            expect(was, closeTo(shown[channel], 1), reason: '($x, $y)');
          }
        }
      }
    }
  });
}
