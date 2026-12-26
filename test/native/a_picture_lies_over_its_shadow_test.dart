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

/// 🚨fx Drop Shadow as its lanes say it: from the values After Effects was
/// given, the pixels After Effects made (2026-12-23, card
/// levels-shadow-and-choker-join-the-fx-list). What the engine makes of a
/// cast's words is pinned there (kernels/chain/shadow_tests.rs); this is
/// that the lanes come to those words, and the ops to one effect.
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

  // As After Effects' sheet has it: a square, and beside it a bar half
  // clear.
  List<int> square(int x, int y) => switch ((x, y)) {
    (_, < 32) || (_, >= 96) => const [0, 0, 0, 0],
    (< 64, _) => const [204, 77, 51, 255],
    (>= 96 && < 112, _) => const [51, 102, 230, 128],
    _ => const [0, 0, 0, 0],
  };

  /// The straight pixel at each place asked of [picture] through a shadow
  /// of [set], standing at [placement].
  Future<List<int> Function(int x, int y)> shadowed(
    Map<String, double> set, {
    GuideTransform? placement,
    List<int> Function(int x, int y)? picture,
  }) async {
    final pixels = Uint8List(side * side * 4);
    for (var y = 0; y < side; y += 1) {
      for (var x = 0; x < side; x += 1) {
        pixels.setAll((y * side + x) * 4, (picture ?? square)(x, y));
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
      [fx(EffectKind.dropShadow, set)],
      placement: placement,
    );
    return (int x, int y) => laid.sublist(
      (y * side + x) * 4,
      (y * side + x) * 4 + 4,
    );
  }

  void isWithin(int by, List<int> got, List<int> want, String said) {
    for (final (c, channel) in got.indexed) {
      expect(
        (channel - want[c]).abs(),
        lessThanOrEqualTo(by),
        reason: '$said: $got, not $want',
      );
    }
  }

  const reddish = 0xFFCC4D33 + 0.0;

  // What After Effects 2027 made of the square, at each edge of what it
  // cast.
  final asAfterEffectsHasIt =
      <String, (Map<String, double>, Map<(int, int), List<int>>)>{
        'as it is added': (
          {},
          {
            (63, 36): [204, 77, 51, 255],
            (64, 36): [0, 0, 0, 128],
            (66, 36): [0, 0, 0, 128],
            (67, 36): [0, 0, 0, 0],
            (64, 34): [0, 0, 0, 0],
            (2, 97): [0, 0, 0, 0],
            (3, 98): [0, 0, 0, 128],
            (3, 99): [0, 0, 0, 0],
            (98, 36): [51, 102, 230, 128],
            (99, 36): [41, 82, 184, 160],
            (114, 36): [0, 0, 0, 64],
            (115, 36): [0, 0, 0, 0],
          },
        ),
        'whole, and its own colour': (
          {
            'shadowColor': reddish,
            'shadowOpacity': 100,
            'shadowDistance': 20,
          },
          {
            (77, 62): [204, 77, 51, 255],
            (78, 62): [0, 0, 0, 0],
            (109, 62): [51, 102, 230, 128],
            (110, 62): [102, 94, 171, 192],
            (125, 62): [204, 77, 51, 128],
            (126, 62): [0, 0, 0, 0],
          },
        ),
        'alone, up and to the right': (
          {
            'shadowColor': reddish,
            'shadowDirection': 30,
            'shadowDistance': 20,
            'shadowOnly': 1,
          },
          {
            (8, 40): [0, 0, 0, 0],
            (9, 15): [204, 77, 51, 128],
            (9, 14): [0, 0, 0, 0],
            (72, 78): [204, 77, 51, 128],
            (72, 79): [0, 0, 0, 0],
            (73, 40): [0, 0, 0, 0],
            (105, 40): [204, 77, 51, 64],
          },
        ),
      };
  for (final MapEntry(key: name, value: (set, wanted))
      in asAfterEffectsHasIt.entries) {
    test('$name: each edge where After Effects has it', () async {
      final at = await shadowed(set);
      for (final MapEntry(key: (x, y), value: want) in wanted.entries) {
        isWithin(1, at(x, y), want, 'at ($x, $y)');
      }
    });
  }

  // Counted by hand: the shadow lies 8 right and 8 down, its sides at 72 and
  // 104, its corner at (72, 104). At a sigma of 10/3 the second pixel in
  // from a side is Φ(0.45) of it, 0.674, and the fourth Φ(1.05), 0.854: the
  // two at (70, 100), and three quarters of them, are 110. The third past a
  // side, at (74, 64), is 1 − Φ(0.75) = 0.226. At (102, 56) the half clear
  // bar lies over a 0.326 of three quarters of a half.
  test('a shadow and its softness together, the picture over them', () async {
    final at = await shadowed({
      'shadowColor': reddish,
      'shadowOpacity': 75,
      'shadowDistance': 12.5,
      'shadowSoftness': 10,
    });
    for (final (x, y, want) in [
      (30, 60, [204, 77, 51, 255]),
      (70, 100, [204, 77, 51, 110]),
      (74, 64, [204, 77, 51, 43]),
      (86, 56, [0, 0, 0, 0]),
      (102, 56, [68, 99, 211, 144]),
      (114, 56, [204, 77, 51, 91]),
    ]) {
      isWithin(1, at(x, y), want, 'at ($x, $y)');
    }
  });

  // The row carried so that what lies past each of its sides shows: a
  // shadow falls as far as it does, no chain's end cutting it — nor what
  // its Gaussian reads of it, where it is softened.
  test('it falls past the picture\'s end, to whichever side', () async {
    List<int> full(int x, int y) => const [10, 200, 30, 255];
    for (final (direction, dx, dy) in [
      (0.0, 0.0, 100.0),
      (90.0, -100.0, 0.0),
      (180.0, 0.0, -100.0),
      (270.0, 100.0, 0.0),
    ]) {
      final placement = GuideTransform(1, 0, 0, 1, dx, dy);
      final at = await shadowed(
        {'shadowDirection': direction, 'shadowDistance': 60},
        placement: placement,
        picture: full,
      );
      final soft = await shadowed(
        {
          'shadowDirection': direction,
          'shadowDistance': 60,
          'shadowSoftness': 10,
        },
        placement: placement,
        picture: full,
      );
      // Along the way it falls, from the shadow's middle to past its end.
      List<int> along(int far, {bool softened = false}) {
        final shown = softened ? soft : at;
        return switch (direction) {
          0 => shown(64, 100 - far),
          90 => shown(27 + far, 64),
          180 => shown(64, 27 + far),
          _ => shown(100 - far, 64),
        };
      }

      expect(along(0), [10, 200, 30, 255], reason: 'the picture, $direction');
      expect(along(2), [0, 0, 0, 128], reason: 'its shadow, $direction');
      expect(along(59), [0, 0, 0, 128], reason: 'to its end, $direction');
      expect(along(62), [0, 0, 0, 0], reason: 'and no more, $direction');
      for (final (far, alpha) in [(2, 128), (30, 128), (50, 128), (70, 0)]) {
        expect(
          along(far, softened: true),
          [0, 0, 0, alpha],
          reason: 'softened, $direction, $far past the end',
        );
      }
    }
  });
}
