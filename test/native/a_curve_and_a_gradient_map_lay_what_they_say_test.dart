import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/color_strip.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tone_curve.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// fx Curves and Gradient Map, laid by the engine beside what their points
/// and their stops say, and beside what the eyedropper reads.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() => composite.free());

  Future<List<int> Function(int x, int y)> laid(
    ResolvedLayerEffect effect,
    BitmapSurface of,
  ) async {
    final out = await aRowLaidOnTheEngine(composite, letters, of, [effect]);
    List<int> read(int x, int y) =>
        out.sublist((y * side + x) * 4, (y * side + x) * 4 + 4);
    return read;
  }

  ToneCurve curve(List<(double, double)> points) =>
      ToneCurve([for (final (x, y) in points) BrushCurvePoint(x, y)]);

  // Every grey across; down, clearer by quarters.
  final greys = aPictureOfFourTiles((x, y) => [x, x, x, 255 - y]);

  test('a curve puts each value where its points say, the whole\'s first', () async {
    final out = await laid(
      fx(
        EffectKind.curves,
        const {},
        handDrawn: {
          'rgbCurve': curve(const [(0, 0), (0.2, 0.4), (1, 1)]),
          'redCurve': curve(const [(0, 0), (0.4, 0.8), (1, 1)]),
          'greenCurve': curve(const [(0, 1), (1, 0)]),
        },
      ),
      greys,
    );
    expect(out(51, 0), [204, 153, 102, 255], reason: 'a point of each');
    expect(out(0, 0), [0, 255, 0, 255]);
    expect(out(255, 0), [255, 0, 255, 255]);
  });

  test('the alpha\'s curve moves how opaque it is, and no colour', () async {
    final out = await laid(
      fx(
        EffectKind.curves,
        const {},
        handDrawn: {
          'alphaCurve': curve(const [(0, 0), (0.6, 0.2), (1, 1)]),
        },
      ),
      greys,
    );
    expect(out(255, 102), [255, 255, 255, 51]);
    expect(out(90, 0), [90, 90, 90, 255]);
  });

  test('a gradient map gives each pixel the colour as far along as it is '
      'bright, and keeps how opaque it is', () async {
    const strip = ColorStrip([
      (at: 0, color: 0xFF200040),
      (at: 0.4, color: 0xFF00FF00),
      (at: 0.4, color: 0xFFFF0000),
      (at: 1, color: 0xFFFFFFC8),
    ]);
    for (final kept in const [0.0, 25.0]) {
      final out = await laid(
        fx(
          EffectKind.gradientMap,
          {'mapGradientBlend': kept},
          handDrawn: {'mapGradient': strip},
        ),
        greys,
      );
      for (var grey = 0; grey < 256; grey += 5) {
        final color = strip.colorAt(grey / 255);
        final made = out(grey, 0);
        for (final (at, shift) in const [16, 8, 0].indexed) {
          final want = (color >> shift & 255) * (1 - kept / 100) +
              grey * kept / 100;
          expect(made[at], closeTo(want, 1.01), reason: '$grey, kept $kept');
        }
        expect(out(grey, 200)[3], 55);
      }
    }
  });

  test('from black to white a grey is the grey it was', () async {
    final out = await laid(fx(EffectKind.gradientMap, const {}), greys);
    for (var grey = 0; grey < 256; grey += 1) {
      expect(out(grey, 0), [grey, grey, grey, 255]);
    }
  });

  final colours = aPictureOfFourTiles(
    (x, y) => [x, (x * 53 + y) & 255, (x * 131 + (y >> 2)) & 255, 255 - y ~/ 2],
  );
  const warm = ColorStrip([
    (at: 0.1, color: 0xFF102080),
    (at: 0.5, color: 0xFFE06020),
    (at: 0.9, color: 0xFFFFF0D0),
  ]);
  final cases =
      <String, (EffectKind, Map<String, double>, Map<String, Object>)>{
    'curves': (EffectKind.curves, const {}, {
      'rgbCurve': curve(const [(0, 0.1), (0.3, 0.2), (0.7, 0.9), (1, 1)]),
      'blueCurve': curve(const [(0, 1), (0.5, 0.2), (1, 0.6)]),
      'alphaCurve': curve(const [(0, 0), (0.7, 0.4), (1, 1)]),
    }),
    'a gradient map': (EffectKind.gradientMap, const {}, {
      'mapGradient': warm,
    }),
    'a gradient map, some of the picture kept': (
      EffectKind.gradientMap,
      const {'mapGradientBlend': 60},
      {'mapGradient': warm},
    ),
  };
  for (final MapEntry(key: name, value: (kind, lanes, drawn))
      in cases.entries) {
    test('$name: what the engine lays is what the eyedropper reads', () async {
      final effect = fx(kind, lanes, handDrawn: drawn.cast());
      final out = await laid(effect, colours);
      final was = await laid(fx(EffectKind.curves, const {}), colours);
      for (var y = 0; y < side; y += 7) {
        for (var x = 0; x < side; x += 3) {
          final [red, green, blue, alpha] = was(x, y);
          final read = pixelThroughChain(
            [effect],
            on: (
              paper: const CanvasSize(width: side, height: side),
              x: x,
              y: y,
            ),
            red: red,
            green: green,
            blue: blue,
            alpha: alpha,
          );
          final made = out(x, y);
          final said = '${was(x, y)} laid $made, read $read';
          expect(made[3], read.alpha, reason: said);
          for (final (at, channel) in [
            read.red,
            read.green,
            read.blue,
          ].indexed) {
            expect(
              (made[at] - channel).abs(),
              lessThanOrEqualTo(256 / (read.alpha + 1) + 1),
              reason: said,
            );
          }
        }
      }
    });
  }
}
