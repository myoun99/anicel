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

/// fx Tritone and Luma Key, laid by the engine beside After Effects 2027's
/// own (검증 2026-12-23 and 24, on
/// what-moves-the-pixels-joins-the-fx-list), 16 bits a channel.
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

  /// Highlights 1, 0.9, 0.3, midtones 0.5, 0.3, 0.2 and shadows 0.1, 0, 0.2
  /// in After Effects; the nearest bytes here.
  ResolvedLayerEffect tones({double blend = 0}) => fx(EffectKind.tritone, {
    'toneHighlights': 0xFFFFE64D + 0.0,
    'toneMidtones': 0xFF804D33 + 0.0,
    'toneShadows': 0xFF1A0033 + 0.0,
    'toneBlend': blend,
  });
  // A colour, and what became of it: all of it, and 40 kept.
  const toned = <((int, int, int), List<double>, List<double>)>[
    ((0, 132, 25), [89.76, 48.20, 51], [53.86, 81.72, 40.60]),
    ((82, 25, 33), [59.86, 25.77, 51], [68.72, 25.46, 43.80]),
    ((156, 115, 66), [122.84, 73, 51], [136.10, 89.80, 57]),
    ((255, 197, 255), [220.95, 188.64, 69.68], [234.57, 191.99, 143.81]),
    ((181, 189, 214), [189.46, 150.85, 63.39], [186.07, 166.11, 123.63]),
    ((123, 0, 140), [67.68, 31.64, 51], [89.81, 18.98, 86.60]),
    ((0, 0, 0), [25.5, 0, 51], [15.3, 0, 30.6]),
    ((127, 127, 127), [127.1, 76.2, 51], [127.06, 96.52, 81.4]),
    ((128, 128, 128), [128, 77.09, 51.09], [128, 97.45, 81.85]),
    ((255, 255, 255), [255, 229.5, 76.49], [255, 239.7, 147.9]),
  ];
  final colours = aPictureOfFourTiles((x, y) {
    final ((r, g, b), _, _) = toned[y ~/ 16 % toned.length];
    return [r, g, b, 255 - x];
  });

  test('a tritone colours by how bright a pixel is, as After Effects does, '
      'and keeps how opaque it is', () async {
    final whole = await laid(tones(), colours);
    final kept = await laid(tones(blend: 40), colours);
    for (final (at, (_, all, some)) in toned.indexed) {
      for (final (out, told) in [(whole, all), (kept, some)]) {
        for (var channel = 0; channel < 3; channel += 1) {
          expect(
            out(0, at * 16)[channel],
            closeTo(told[channel], 1.1),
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
  test('each key type leaves the greys After Effects leaves', () async {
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

  // A flat colour of a light of 122, a dark pixel and a dark line of three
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

  test('its edge is thinned as After Effects thins it', () async {
    final hard = await laid(key(), marks);
    final thin = await laid(key(thin: 2), marks);
    final thick = await laid(key(thin: -2), marks);
    for (var y = 14; y < 27; y += 1) {
      for (var x = 182; x < 195; x += 1) {
        final far = [(x - 188).abs(), (y - 20).abs()].reduce(
          (a, b) => a > b ? a : b,
        );
        expect(hard(x, y)[3], far == 0 ? 0 : 255);
        expect(thin(x, y)[3], far <= 2 ? 0 : 255, reason: '($x, $y)');
        expect(thick(x, y)[3], 255);
      }
    }
    expect([246, 247, 253, 254].map((x) => thin(x, 60)[3]), [255, 0, 0, 255]);
    expect([20, 40, 41, 61].map((x) => thin(x, 220)[3]), [0, 0, 0, 0]);
    expect([20, 40, 41, 61].map((x) => thick(x, 220)[3]), everyElement(255));
    expect(thick(188, 20).take(3), [0, 0, 0], reason: 'the pixel comes back');
  });

  // Light from the middle on.
  final step = aPictureOfFourTiles(
    (x, y) => x < 128 ? [40, 40, 40, 255] : [200, 200, 200, 255],
  );
  // 🔬After Effects' own numbers, off the pictures it made (2026-12-24, on
  // the-fx-list-grows-on-its-laid-floor), from the edge into what stays.
  test('its edge is feathered as After Effects feathers it', () async {
    for (final MapEntry(key: feather, value: left) in const {
      1: [190.9, 255.0, 255.0],
      2: [169.3, 230.7, 254.8, 255.0],
      3: [158.8, 210.8, 242.8, 254.8, 255.0],
      10: [138.8, 160.2, 181.3, 200.3, 216.2, 229.1, 239.0, 246.3, 251.1],
      20: [133.4, 144.4, 156.5, 167.9, 178.7, 188.8, 198.4, 207.3, 215.2],
    }.entries) {
      final out = await laid(key(feather: feather.toDouble()), step);
      for (final (at, much) in left.indexed) {
        expect(
          out(128 + at, 90)[3],
          closeTo(much, 1.4),
          reason: 'feathered by $feather, $at in',
        );
        expect(out(127 - at, 90)[3], closeTo(255 - much, 1.4));
      }
    }
    final soft = await laid(key(feather: 5), marks);
    // Up to the line's middle: past it After Effects' layer ends.
    const across = [
      255, 255, 255, 255, 250.4, 238.8, 217.8, 191.4, 164.4, 144, 136.3, //
    ];
    for (final (at, left) in across.indexed) {
      expect(soft(240 + at, 60)[3], closeTo(left, 1), reason: '${240 + at}');
    }
    for (final (x, y, left) in [
      (188, 20, 248), (186, 20, 250), (188, 16, 253), (20, 220, 41), //
      (40, 220, 80), (41, 220, 80), (60, 220, 111), (61, 220, 119), //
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
