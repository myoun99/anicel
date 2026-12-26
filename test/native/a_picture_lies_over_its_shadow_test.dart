import 'dart:math' as math;
import 'dart:typed_data';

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
import 'package:anicel/src/services/guide_geometry.dart' show GuideTransform;

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// 🚨fx Drop Shadow and Radial Shadow as their lanes say them, each edge
/// counted by hand: one colour as far off as it is told, or as large as its
/// light throws it, what falls between two pixels on both, and the picture
/// over it (Porter and Duff's). What the engine makes of a cast's words is
/// pinned there (kernels/chain/shadow_tests.rs); this is that the lanes come
/// to those words, and the ops to one effect.
/// ↩️After Effects' own pixels till 2026-12-26 (card
/// effects-made-our-own-way).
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

  // A square, and beside it a bar half clear.
  List<int> square(int x, int y) => switch ((x, y)) {
    (_, < 32) || (_, >= 96) => const [0, 0, 0, 0],
    (< 64, _) => const [204, 77, 51, 255],
    (>= 96 && < 112, _) => const [51, 102, 230, 128],
    _ => const [0, 0, 0, 0],
  };

  /// The straight pixel at each place asked of [picture] through [effect],
  /// standing at [placement].
  Future<List<int> Function(int x, int y)> through(
    ResolvedLayerEffect effect, {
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
      [effect],
      placement: placement,
    );
    return (int x, int y) => laid.sublist(
      (y * side + x) * 4,
      (y * side + x) * 4 + 4,
    );
  }

  Future<List<int> Function(int x, int y)> shadowed(
    Map<String, double> set, {
    GuideTransform? placement,
    List<int> Function(int x, int y)? picture,
  }) => through(
    fx(EffectKind.dropShadow, set),
    placement: placement,
    picture: picture,
  );

  // As much as shows of a colour.
  void isWithin(int by, List<int> got, List<num> want, String said) {
    for (final (c, channel) in got.indexed) {
      final (shows, was) = c == 3
          ? (channel, want[3])
          : (channel * got[3] / 255, want[c] * want[3] / 255);
      expect(
        (shows - was).abs(),
        lessThanOrEqualTo(by),
        reason: '$said: $got, not $want',
      );
    }
  }

  const reddish = 0xFFCC4D33 + 0.0;

  final counted =
      <String, (Map<String, double>, Map<(int, int), List<num>>)>{
        // Five along a diagonal is 3.5355 each way: the last column it lies
        // on holds 0.5355 of it, the first 0.4645, and so its rows.
        'as it is added': (
          {},
          {
            (63, 40): [204, 77, 51, 255],
            (64, 40): [0, 0, 0, 128],
            (67, 40): [0, 0, 0, 68.5],
            (68, 40): [0, 0, 0, 0],
            (64, 34): [0, 0, 0, 0],
            (64, 35): [0, 0, 0, 59.5],
            (2, 97): [0, 0, 0, 0],
            (3, 97): [0, 0, 0, 59.5],
            (4, 99): [0, 0, 0, 68.5],
            (4, 100): [0, 0, 0, 0],
            (98, 40): [51, 102, 230, 128],
            (100, 40): [40.8, 81.7, 184.1, 159.9],
            (112, 40): [0, 0, 0, 64],
            (115, 40): [0, 0, 0, 34.3],
            (116, 40): [0, 0, 0, 0],
          },
        ),
        // 14.1421 each way.
        'whole, and its own colour': (
          {
            'shadowColor': reddish,
            'shadowOpacity': 100,
            'shadowDistance': 20,
          },
          {
            (77, 62): [204, 77, 51, 255],
            (78, 62): [204, 77, 51, 36.2],
            (79, 62): [0, 0, 0, 0],
            (109, 62): [51, 102, 230, 128],
            (111, 62): [101.9, 93.7, 170.5, 191.7],
            (125, 62): [204, 77, 51, 128],
            (126, 62): [204, 77, 51, 18.2],
            (127, 62): [0, 0, 0, 0],
          },
        ),
        // Ten to the right and 17.3205 up.
        'alone, up and to the right': (
          {
            'shadowColor': reddish,
            'shadowDirection': 30,
            'shadowDistance': 20,
            'shadowOnly': 1,
          },
          {
            (9, 40): [0, 0, 0, 0],
            (10, 20): [204, 77, 51, 128],
            (10, 14): [204, 77, 51, 41],
            (10, 13): [0, 0, 0, 0],
            (72, 78): [204, 77, 51, 87],
            (72, 79): [0, 0, 0, 0],
            (73, 40): [204, 77, 51, 128],
            (74, 40): [0, 0, 0, 0],
            (105, 40): [0, 0, 0, 0],
            (106, 40): [204, 77, 51, 64],
          },
        ),
      };
  for (final MapEntry(key: name, value: (set, wanted))
      in counted.entries) {
    test('$name: each edge where its lanes put it', () async {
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
      'shadowDistance': 8 * math.sqrt2,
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

  // A light half as far again from what its shadow falls on as the picture
  // is throws it twice as large as it lies from it: the square from (40, 40)
  // to (48, 48) lies from (16, 36) to (32, 52), what falls between two of its
  // pixels on both, and the half clear bar beside it from 80 to 96.
  group('a radial shadow from a light at (64, 44)', () {
    List<int> inks(int x, int y) => switch ((x, y)) {
      (_, < 40) || (_, >= 48) => const [0, 0, 0, 0],
      (>= 40 && < 48, _) => const [204, 77, 51, 255],
      (>= 72 && < 80, _) => const [51, 102, 230, 128],
      _ => const [0, 0, 0, 0],
    };
    Future<List<int> Function(int x, int y)> thrown(
      Map<String, double> set, [
      GuideTransform? placement,
    ]) => through(
      fx(
        EffectKind.radialShadow,
        {'projectionDistance': 50, 'shadowOpacity': 100, ...set},
        points: {'lightSource': CanvasPoint(x: 64, y: 44)},
      ),
      placement: placement,
      picture: inks,
    );

    test('is as large as that throws it, the picture over it', () async {
      final at = await thrown(const {});
      for (final (x, y, want) in [
        (14, 44, [0, 0, 0, 0]),
        (15, 44, [0, 0, 0, 63.75]),
        (16, 44, [0, 0, 0, 191.25]),
        (17, 44, [0, 0, 0, 255]),
        (30, 44, [0, 0, 0, 255]),
        (31, 44, [0, 0, 0, 191.25]),
        (32, 44, [0, 0, 0, 63.75]),
        (33, 44, [0, 0, 0, 0]),
        (24, 34, [0, 0, 0, 0]),
        (24, 35, [0, 0, 0, 63.75]),
        (24, 36, [0, 0, 0, 191.25]),
        (24, 51, [0, 0, 0, 191.25]),
        (24, 52, [0, 0, 0, 63.75]),
        (24, 53, [0, 0, 0, 0]),
        (44, 44, [204, 77, 51, 255]),
        (76, 44, [51, 102, 230, 128]),
        (88, 44, [0, 0, 0, 128]),
      ]) {
        isWithin(1, at(x, y), want, 'at ($x, $y)');
      }
    });

    // As much of its own as the light goes through it, 127 of 255: of 200
    // and of 0 in the shadow's.
    test('is stained by what is half clear where it is a Glass Edge, by as '
        'much as Color Influence says', () async {
      const set = {'shadowColor': reddish, 'shadowOnly': 1.0};
      final regular = await thrown({...set, 'colorInfluence': 200});
      final glass = await thrown({...set, 'shadowRender': 1});
      final twice = await thrown({
        ...set,
        'shadowRender': 1,
        'colorInfluence': 200,
      });
      isWithin(1, regular(88, 44), [204, 77, 51, 128], 'regular');
      isWithin(1, glass(88, 44), [127.8, 89.5, 140.1, 128], 'glass');
      isWithin(1, twice(88, 44), [51.6, 101.9, 229.3, 128], 'twice');
      for (final at in [regular, glass, twice]) {
        expect(at(24, 44), [204, 77, 51, 255], reason: 'an opaque pixel');
        expect(at(76, 44), [0, 0, 0, 0], reason: 'the shadow alone');
      }
    });

    // Softness of 6 is a sigma of 2, and with the third of a pixel that lies
    // between two of twice as large 2.0817: half a pixel past its side is
    // 1 − Φ(0.2402) = 0.4051 of it, two and a half 1 − Φ(1.2009) = 0.1149.
    test('is softened where it lies, as much at whichever side', () async {
      final at = await thrown(const {'shadowSoftness': 6});
      for (final (x, y) in [(32, 44), (15, 44), (24, 35), (24, 52)]) {
        isWithin(2, at(x, y), [0, 0, 0, 103.3], 'at ($x, $y)');
      }
      for (final (x, y) in [(34, 44), (13, 44), (24, 33), (24, 54)]) {
        isWithin(2, at(x, y), [0, 0, 0, 29.3], 'at ($x, $y)');
      }
    });

    // Carried 100 to the right, and four times as large: from 64 − 4 · 24 =
    // −32 to 0 of the paper, its sides over two pixels more each way.
    test('falls past the paper', () async {
      final at = await thrown(
        const {'projectionDistance': 75},
        const GuideTransform(1, 0, 0, 1, 100, 0),
      );
      expect(at(65, 44).last, 0);
      expect(at(70, 44), [0, 0, 0, 255]);
      expect(at(97, 44), [0, 0, 0, 255]);
      expect(at(102, 44).last, 0);
    });
  });
}
