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

/// 🚨fx Simple Choker as its lane says it: from the chokes After Effects
/// was given, the edges After Effects made (2026-12-23, card
/// levels-shadow-and-choker-join-the-fx-list). What the engine makes of two
/// levels is pinned there (kernels/chain/choke_tests.rs); this is that the
/// lane comes to them, and the ops to one effect.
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

  // As After Effects' sheet has it: opaque to the middle, and past it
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

  // The first pixel each is of, and After Effects 2027's alphas from it on:
  // all before are opaque, and all after as the last.
  final hard = {
    0.5: (62, [252, 203, 17, 0]),
    1.0: (62, [239, 122, 0]),
    2.0: (62, [204, 0]),
    5.0: (61, [184, 0]),
    10.0: (59, [252, 46, 0]),
    20.0: (57, [20, 0]),
    -0.5: (63, [238, 52, 3, 0]),
    -1.0: (64, [133, 16, 0]),
    -2.0: (65, [51, 0]),
    -5.0: (66, [77, 0]),
    -10.0: (67, [222, 16, 0]),
    -20.0: (71, [14, 0]),
  };
  final intoHalf = {
    0.5: (62, [253, 229, 137, 112, 110]),
    1.0: (62, [247, 189, 68, 10, 2]),
    2.0: (62, [229, 128, 0]),
    5.0: (62, [160, 10, 0]),
    10.0: (61, [169, 1, 0]),
    20.0: (59, [219, 28, 0]),
    -0.5: (64, [172, 147, 146]),
    -1.0: (64, [255]),
    -20.0: (64, [255]),
  };
  // How far of 255 a pixel of an edge may lie from After Effects': its
  // blurs are not the Gaussian every blur here is, only as wide.
  int within(double matte) => switch (matte.abs()) {
    <= 5 => 13,
    <= 10 => 16,
    _ => 36,
  };

  for (final (name, y, edges) in [
    ('against nothing', 32, hard),
    ('against half of it', 96, intoHalf),
  ]) {
    test('$name an edge stands where After Effects\' does', () async {
      for (final MapEntry(key: matte, value: (from, alphas))
          in edges.entries) {
        final at = await choked(matte);
        for (var x = 40; x < 88; x += 1) {
          final n = x - from;
          final want = n < 0
              ? 255
              : alphas[n < alphas.length ? n : alphas.length - 1];
          expect(
            at(x, y).last,
            closeTo(want, within(matte)),
            reason: '$matte at $x',
          );
        }
      }
    });
  }

  // ↩️What it grew was black, as After Effects has it, till 2026-12-26 (card
  // effects-made-our-own-way).
  test('what is left keeps its colour, and what it grows is of the ink it '
      'grows from', () async {
    final shrunk = await choked(5);
    expect(shrunk(40, 32), [...ink, 255]);
    final grown = await choked(-20);
    expect(grown(63, 32), [...ink, 255]);
    expect(grown(66, 32), [...ink, 255]);
    expect(grown(100, 96), [...ink, 255], reason: 'the half of it, whole');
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
      expect(past(5), [...ink, 255], reason: 'grown, ($dx, $dy)');
      expect(past(10), [0, 0, 0, 0], reason: 'and no more, ($dx, $dy)');
    }
  });
}
