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

/// 🚨fx Simple Choker and Matte Choker as their lanes say it: so many pixels
/// (card effects-made-our-own-way). What the engine makes of one disc is
/// pinned there (kernels/chain/disc_tests.rs), and which discs a number is in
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

  Future<List<int> Function(int x, int y)> through(
    ResolvedLayerEffect effect, {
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
      [effect],
      placement: placement,
    );
    return (int x, int y) => laid.sublist(
      (y * side + x) * 4,
      (y * side + x) * 4 + 4,
    );
  }

  Future<List<int> Function(int x, int y)> choked(
    double matte, {
    GuideTransform? placement,
    List<int> Function(int x, int y)? picture,
  }) => through(
    fx(EffectKind.simpleChoker, {'chokeMatte': matte}),
    placement: placement,
    picture: picture,
  );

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

  // A square of forty, a hole of five in it and a speck of three beside it.
  List<int> square(int x, int y) {
    bool within(int left, int top, int wide) =>
        x >= left && x < left + wide && y >= top && y < top + wide;
    return within(30, 30, 40) && !within(48, 48, 5) || within(90, 48, 3)
        ? const [...ink, 255]
        : const [0, 0, 0, 0];
  }

  ResolvedLayerEffect matteChoker(Map<String, double> lanes) =>
      fx(EffectKind.matteChoker, {
        'geometricSoftness1': 0,
        'choke1': 0,
        'greyLevelSoftness1': 0,
        ...lanes,
      });

  test('a Matte Choker is as many pixels too, by the one and then by the '
      'other, as often as it is told', () async {
    for (final (lanes, from, left) in const [
      ({'choke1': 5.0}, 59, 0),
      ({'choke2': 5.0}, 59, 0),
      ({'choke1': 5.0, 'choke2': 2.5}, 56, 128),
      ({'choke1': 2.0, 'iterations': 3.0}, 58, 0),
      ({'choke1': -5.0}, 69, 0),
    ]) {
      final at = await through(matteChoker(lanes));
      expect(at(from - 1, 32), [...ink, 255], reason: '$lanes');
      expect(at(from, 32).last, left, reason: '$lanes');
      expect(at(from + 1, 32), [0, 0, 0, 0], reason: '$lanes');
    }
  });

  // By hand: a corner half of a Gaussian's of sigma s stands where the two
  // ways' shares multiply to a half, on its diagonal 0.545 s in from each
  // side - a softness of 9 is a sigma of 3, and 1.6 pixels.
  test('its Geometric Softness rounds corners, closes a hole and loses a '
      'speck, and leaves an edge where it was', () async {
    final at = await through(
      matteChoker({'geometricSoftness1': 9}),
      picture: square,
    );
    expect(at(29, 40), [0, 0, 0, 0]);
    expect(at(30, 40), [...ink, 255]);
    expect(at(69, 40), [...ink, 255]);
    expect(at(70, 40), [0, 0, 0, 0]);
    for (final (x, y) in [(30, 30), (69, 30), (30, 69), (69, 69)]) {
      expect(at(x, y).last, 0, reason: 'the corner ($x, $y)');
    }
    expect(at(32, 32), [...ink, 255]);
    expect(at(50, 50).last, 255, reason: 'the hole');
    expect(at(91, 49), [0, 0, 0, 0], reason: 'the speck');
  });

  test('its Gray Level Softness is how much of the blur\'s its edge keeps: '
      'all of it cuts nothing, and a half goes twice as fast about the same '
      'middle', () async {
    final alphas = <double, List<int>>{};
    for (final grey in const [100.0, 50.0]) {
      final at = await through(
        matteChoker({'geometricSoftness1': 9, 'greyLevelSoftness1': grey}),
      );
      alphas[grey] = [for (var x = 40; x < 88; x += 1) at(x, 32).last];
    }
    for (final (n, all) in alphas[100]!.indexed) {
      expect(
        alphas[50]![n],
        closeTo(((all / 255 - 0.25) * 2).clamp(0, 1) * 255, 1.01),
        reason: '${40 + n}',
      );
    }
    // Where it is opaque to the middle of the 64th, by sigma 3: a sixth of
    // it off is 0.4338 of it, a half off 0.3085 of it.
    expect(alphas[100]![24], closeTo(0.4338 * 255, 1.5));
    expect(alphas[100]![25], closeTo(0.3085 * 255, 1.5));
  });
}
