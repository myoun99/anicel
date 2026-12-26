import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// 🚨fx Gradient Ramp is written twice — the engine's `gradient.wgsl` over a
/// picture, `ColorGradient.through` over the one pixel the eyedropper reads
/// — in integers, from the same words: the byte the one lays is the byte the
/// other reads, wherever its two ends stand and whichever way it goes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const canvas = CanvasSize(width: side, height: side);
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  /// Ink of every colour, whole, a third there and none.
  final was = Uint8List(side * side * 4);
  for (var i = 0; i < side * side; i += 1) {
    was.setAll(i * 4, switch (i % 5) {
      3 => [i & 255, (i >> 5) & 255, i * 131 & 255, 85],
      4 => [0, 0, 0, 0],
      _ => [i * 7 & 255, i * 53 & 255, i * 131 & 255, 255],
    });
  }

  final gradients = <String, (Map<String, double>, Map<String, CanvasPoint?>)>{
    'as it is added': (const {}, const {}),
    'slanted, between two pixels': (
      const {},
      {
        'rampStart': CanvasPoint(x: 100.3, y: 90.1),
        'rampEnd': CanvasPoint(x: 20.7, y: 12.4),
      },
    ),
    'half over the picture\'s own': (
      const {'rampBlend': 50},
      {'rampEnd': CanvasPoint(x: -30, y: 60)},
    ),
    'round': (
      const {'rampShape': 1},
      {
        'rampStart': CanvasPoint(x: 40.9, y: 70.6),
        'rampEnd': CanvasPoint(x: 90.2, y: 64),
      },
    ),
    'thrown a pixel or so': (const {'rampScatter': 3}, const {}),
    'thrown as far as it goes, round': (
      const {'rampShape': 1, 'rampScatter': 512},
      {
        'rampStart': CanvasPoint(x: 40.9, y: 70.6),
        'rampEnd': CanvasPoint(x: 90.2, y: 64),
      },
    ),
    'round, from off the paper': (
      const {'rampShape': 1, 'rampBlend': 20},
      {
        'rampStart': CanvasPoint(x: -500, y: 900),
        'rampEnd': CanvasPoint(x: 60, y: 60),
      },
    ),
  };

  for (final MapEntry(key: name, value: (lanes, points)) in gradients.entries) {
    test('$name: what the engine lays is what the eyedropper reads', () async {
      final cel = BitmapSurface(
        canvasSize: canvas,
        tileSize: side,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: side,
            pixels: Uint8List.fromList(was),
          ),
        },
      );
      for (final share in [100.0, 40.0]) {
        final effect = fx(EffectKind.gradientRamp, {
          'rampStartColor': 0xFFCC4D33 + 0.0,
          'rampEndColor': 0xFF1040E6 + 0.0,
          ...lanes,
          'effectOpacity': share,
        }, points: points);
        final laid = await aRowLaidOnTheEngine(composite, letters, cel, [
          effect,
        ]);
        final colours = <int>{};
        for (var at = 0; at < laid.length; at += 4) {
          final (x, y) = (at ~/ 4 % side, at ~/ 4 ~/ side);
          final read = pixelThroughChain(
            [effect],
            on: (paper: canvas, x: x, y: y),
            red: was[at],
            green: was[at + 1],
            blue: was[at + 2],
            alpha: was[at + 3],
          );
          final said =
              '($x, $y) ${was.sublist(at, at + 4)} at $share laid '
              '${laid.sublist(at, at + 4)}, read $read';
          expect(laid[at + 3], was[at + 3], reason: said);
          if (was[at + 3] == 0) {
            continue;
          }
          // A mix is rounded once more, and a pixel a third there holds a
          // colour to a byte and a half.
          final off = was[at + 3] == 255 ? (share == 100 ? 0 : 1) : 2;
          for (final (c, channel) in [
            read.red,
            read.green,
            read.blue,
          ].indexed) {
            expect(
              (laid[at + c] - channel.round()).abs(),
              lessThanOrEqualTo(off),
              reason: said,
            );
          }
          colours.add(laid[at] << 8 | laid[at + 2]);
        }
        expect(colours.length, greaterThan(20), reason: '⛔premise: a gradient');
      }
    });
  }

  test('on a paper that begins elsewhere it stands on that paper', () async {
    final cel = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: side,
          pixels: Uint8List(side * side * 4)..fillRange(0, side * side * 4, 255),
        ),
      },
    );
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      [fx(EffectKind.gradientRamp, const {})],
      paper: const Rect.fromLTWH(20, 14, 60, 100),
    );
    int greyAt(int x, int y) => laid[(y * side + x) * 4];
    // A pixel's middle is half a hundredth on, 1.275 of 255.
    for (final (y, grey) in const [
      (0, 0.0),
      (14, 1.275),
      (34, 52.275),
      (64, 128.775),
      (114, 255.0),
    ]) {
      expect(greyAt(3, y), closeTo(grey, 1), reason: 'at $y');
      expect(greyAt(100, y), closeTo(grey, 1), reason: 'at $y');
    }
  });
}
