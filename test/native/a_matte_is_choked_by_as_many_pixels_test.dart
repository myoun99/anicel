import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/guide_geometry.dart' show GuideTransform;

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// 🚨fx Simple Choker as its lane says it: so many pixels (card
/// effects-made-our-own-way). What the engine makes of one disc is pinned
/// there (kernels/chain/disc_tests.rs), and which discs a number is in
/// disc_spread_test; this is that the lane comes to them, and the ops to one
/// effect.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  const ink = [204, 77, 51];

  // Opaque to the middle, and past it
  // nothing — or, in the lower half, half of it.
  List<int> edge(int x, int y) => switch ((x, y)) {
    (< 64, _) => const [...ink, 255],
    (_, < 64) => const [0, 0, 0, 0],
    _ => const [...ink, 128],
  };

  Future<List<int> Function(int x, int y)> choked(
    double matte, {
    GuideTransform? placement,
    List<int> Function(int x, int y)? picture,
  }) async {
    final pixels = Uint8List(side * side * 4);
    for (var y = 0; y < side; y += 1) {
      for (var x = 0; x < side; x += 1) {
        pixels.setAll((y * side + x) * 4, (picture ?? edge)(x, y));
      }
    }
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      BitmapSurface(
        canvasSize: const CanvasSize(width: side, height: side),
        tileSize: side,
        tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
      ),
      [
        fx(EffectKind.simpleChoker, {'chokeMatte': matte}),
      ],
      placement: placement,
    );
    return (int x, int y) => laid.sublist(
      (y * side + x) * 4,
      (y * side + x) * 4 + 4,
    );
  }

  // The first pixel each is of, and its alphas from it on: all before are
  // opaque, and all after as the last. A half of a pixel is a half of it.
  final hard = {
    0.25: (63, [191, 0]),
    0.5: (63, [128, 0]),
    1.0: (63, [0]),
    2.0: (62, [0]),
    2.75: (61, [64, 0]),
    5.0: (59, [0]),
    8.5: (55, [128, 0]),
    12.0: (52, [0]),
    -0.25: (64, [64, 0]),
    -0.5: (64, [128, 0]),
    -1.0: (65, [0]),
    -2.0: (66, [0]),
    -5.0: (69, [0]),
    -8.5: (72, [128, 0]),
    -20.0: (84, [0]),
  };

  // What is half clear stays so, up to the ink as much farther or nearer.
  test('an edge goes as many pixels as it is choked by, and what is half '
      'clear is as clear', () async {
    for (final MapEntry(key: matte, value: (from, alphas)) in hard.entries) {
      final at = await choked(matte);
      for (var x = 20; x < 88; x += 1) {
        final n = x - from;
        final ofInk = n < 0
            ? 255
            : alphas[n < alphas.length ? n : alphas.length - 1];
        expect(at(x, 40).last, ofInk, reason: '$matte at $x');
        expect(
          at(x, 96).last,
          closeTo(128 + ofInk * 127 / 255, 0.51),
          reason: '$matte at $x, beside the half of it',
        );
      }
    }
  });

  // ↩️What it grew was black, as After Effects has it, till 2026-12-26 (card
  // effects-made-our-own-way).
  test('what is left keeps its colour, and what it grows is of the ink it '
      'grows from', () async {
    final shrunk = await choked(5);
    expect(shrunk(40, 32), [...ink, 255]);
    final grown = await choked(-20);
    for (final (x, y) in [(63, 32), (66, 32), (83, 32), (70, 96)]) {
      expect(grown(x, y), [...ink, 255], reason: '($x, $y)');
    }
    expect(grown(100, 96), [...ink, 128], reason: 'the half of it, a half');
  });

  // Ink one pixel wide, and one of two: 1 keeps neither, a half of a pixel
  // a half of the wide one's two.
  test('a line is as much thinner, and is gone where it is no wider', () async {
    List<int> lines(int x, int y) =>
        x == 30 || x == 50 || x == 51 ? const [...ink, 255] : const [0, 0, 0, 0];
    final half = await choked(0.5, picture: lines);
    expect([30, 50, 51].map((x) => half(x, 60).last), [128, 128, 128]);
    final one = await choked(1, picture: lines);
    expect([30, 50, 51].map((x) => one(x, 60).last), [0, 0, 0]);
    final wider = await choked(-1, picture: lines);
    expect(
      [28, 29, 30, 31, 32, 48, 49, 52, 53].map((x) => wider(x, 60).last),
      [0, 255, 255, 255, 0, 0, 255, 255, 0],
    );
  });

  // The row carried so that what lies past each of its sides shows.
  test('it grows past the picture\'s end, whichever side', () async {
    List<int> full(int x, int y) => const [...ink, 255];
    for (final (dx, dy, x, y) in [
      (100.0, 0.0, 100, 64),
      (-100.0, 0.0, 27, 64),
      (0.0, 100.0, 64, 100),
      (0.0, -100.0, 64, 27),
    ]) {
      final at = await choked(
        -20,
        placement: GuideTransform(1, 0, 0, 1, dx, dy),
        picture: full,
      );
      List<int> past(int far) =>
          at(x - (dx.sign * far).toInt(), y - (dy.sign * far).toInt());
      expect(past(0), [...ink, 255], reason: 'its last pixel');
      expect(past(20), [...ink, 255], reason: 'grown, ($dx, $dy)');
      expect(past(21), [0, 0, 0, 0], reason: 'and no more, ($dx, $dy)');
    }
  });
}
