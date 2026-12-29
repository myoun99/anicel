import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

typedef _Picture = List<int> Function(int x, int y);

/// The effects another row tells, laid by the engine and counted by hand.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  const map = LayerId('map');
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  /// What [kind] by [lanes] makes of [picture] as [told] tells it, at a
  /// pixel.
  Future<_Picture> laid(
    EffectKind kind,
    Map<String, double> lanes,
    _Picture picture,
    _Picture told,
  ) async {
    final row = kind.parameters.firstWhere(
      (parameter) => parameter.unit == EffectParameterUnit.layer,
    );
    final out = await aRowLaidOnTheEngine(
      composite,
      letters,
      aPictureOfFourTiles(picture),
      [
        fx(kind, lanes, layers: {row.id: map}),
      ],
      reads: {map: aPictureOfFourTiles(told)},
    );
    List<int> at(int x, int y) =>
        out.sublist((y * side + x) * 4, (y * side + x) * 4 + 4);
    return at;
  }

  List<int> where(int x, int y) => [x, y, 128, 255];

  // A byte b moves a pixel by 2b/255 − 1 of the most: 204 by 0.6 of it, 51 by
  // as much back, and 128 by a 255th.
  test('a displacement moves a pixel by the row\'s number less a half, of '
      'twice the most, as much as the row is opaque', () async {
    for (final (row, across, down) in const [
      ([204, 51, 0, 255], 12.0, -6.0),
      ([255, 0, 0, 255], 20.0, -10.0),
      ([128, 128, 0, 255], 0.08, 0.04),
      ([204, 51, 0, 51], 2.4, -1.2),
      ([204, 51, 0, 0], 0.0, 0.0),
    ]) {
      final at = await laid(
        EffectKind.displacementMap,
        {'mostAcross': 20, 'mostDown': 10},
        where,
        (_, _) => row,
      );
      for (final (x, y) in const [(40, 60), (127, 128), (200, 190)]) {
        final [r, g, b, a] = at(x, y);
        expect(r, closeTo(x + across, 0.6), reason: '$row at ($x, $y)');
        expect(g, closeTo(y + down, 0.6), reason: '$row at ($x, $y)');
        expect((b, a), (128, 255));
      }
    }
  });

  test('all there is of a row displaces as far as the most, drawn or not, '
      'and a half and none not at all', () async {
    for (final (by, across) in const [(8.0, 20), (9.0, 0), (10.0, 0)]) {
      final at = await laid(
        EffectKind.displacementMap,
        {'displacedAcrossBy': by, 'mostAcross': 20, 'mostDown': 0},
        where,
        (x, _) => x < 128 ? const [9, 9, 9, 255] : const [0, 0, 0, 0],
      );
      for (final x in [40, 200]) {
        expect(at(x, 60), [x + across, 60, 128, 255], reason: '$by at $x');
      }
    }
  });

  // 200 100 50: as opaque as can be, 117.65 bright of 255, 20 degrees round,
  // 250 of 510 light and 150 of the 250 there is room for apart.
  test('each of the numbers of a row by its place in the menu', () async {
    for (final (by, share) in const [
      200 / 255, 100 / 255, 50 / 255, 1.0, //
      117.65 / 255, 20 / 360, 250 / 510, 150 / 250,
    ].indexed) {
      final at = await laid(
        EffectKind.displacementMap,
        {'displacedAcrossBy': by + 0.0, 'mostAcross': 20, 'mostDown': 0},
        where,
        (_, _) => const [200, 100, 50, 255],
      );
      expect(at(60, 60)[0], closeTo(60 + 20 * (2 * share - 1), 0.6));
    }
  });

  // By Rec. 709 200 100 50 is 117.65 bright of 255.
  test('a matte leaves as much of the picture as the row\'s number is, or '
      'stands for how much there is', () async {
    List<int> ink(int x, int y) => x < 128
        ? const [204, 77, 51, 255]
        : x < 200
        ? const [30, 200, 90, 128]
        : const [0, 0, 0, 0];
    Future<List<List<int>>> matted(Map<String, double> lanes) async {
      final at = await laid(EffectKind.setMatte, {
        'mattedBy': 4,
        ...lanes,
      }, ink, (_, _) => const [200, 100, 50, 255]);
      return [at(60, 60), at(160, 60), at(230, 60)];
    }

    void drawn(List<List<int>> made, List<int> alphas) {
      expect([for (final [_, _, _, a] in made) a], alphas);
      for (final (nth, colour) in const [
        [204, 77, 51],
        [30, 200, 90],
        [0, 0, 0],
      ].indexed) {
        for (var c = 0; c < 3; c += 1) {
          final reason = 'the ${nth}th of $alphas';
          expect(made[nth][c], closeTo(colour[c], 2.5), reason: reason);
        }
      }
    }

    drawn(await matted({}), [118, 59, 0]);
    drawn(await matted({'invertMatte': 1}), [137, 69, 0]);
    drawn(await matted({'matteCutsTheOriginal': 0}), [118, 118, 118]);
  });

  // A step from 100 to 200 of 255 up to the right, three pixels high from
  // black to white, rises 3 · 100/255 · 4/8 = 0.588 a pixel at its foot and at
  // its head, and is lit 1.416, 0.584 and 1 times over sqrt(1 + 0.588²) as
  // the light goes away from it, against it and along it; twice as high, by
  // 90 degrees, 2.176 over 1.544, and not at all by 270.
  test('a texture lights the picture as a surface as high as the row is '
      'bright', () async {
    for (final (light, contrast, lit) in const [
      (135.0, 1.0, [140.3, 70.8, 218.5]),
      (315.0, 1.0, [92.7, 44.6, 146.8]),
      (0.0, 1.0, [119.5, 59.3, 187.2]),
      (90.0, 2.0, [149.8, 76.0, 232.9]),
      (270.0, 2.0, [0.0, 0.0, 0.0]),
    ]) {
      final at = await laid(
        EffectKind.texturize,
        {'lightDirection': light, 'textureContrast': contrast},
        (_, _) => const [128, 64, 200, 255],
        (x, _) => x < 128 ? const [100, 100, 100, 255] : const [200, 200, 200, 255],
      );
      for (final x in [127, 128]) {
        final made = at(x, 60);
        for (final (channel, value) in lit.indexed) {
          final reason = '$light, $contrast at $x: $made';
          expect(made[channel], closeTo(value, 0.6), reason: reason);
        }
        expect(made[3], 255);
      }
      for (final x in [0, 126, 129, 255]) {
        expect(at(x, 60), [128, 64, 200, 255], reason: 'flat at $x');
      }
    }
  });

  // A line of white a pixel wide, blurred by 12: a Gaussian of 4 pixels has a
  // tenth of it at its middle, 25.4 of 255, and e^(-1/2) of that 4 pixels
  // off; one of 2 — by a grey of a half — twice as much, 50.9, and e^(-2) of
  // that there.
  test('a compound blur lays each pixel by a Gaussian as wide as the row is '
      'bright there', () async {
    for (final (row, inverts, middle, off) in const [
      ([255, 255, 255, 255], 0.0, 25.4, 15.4),
      ([255, 255, 255, 128], 0.0, 50.8, 6.9),
      ([128, 128, 128, 255], 0.0, 50.8, 6.9),
      ([127, 127, 127, 255], 1.0, 50.8, 6.9),
      ([0, 0, 0, 255], 0.0, 255.0, 0.0),
      ([255, 255, 255, 255], 1.0, 255.0, 0.0),
    ]) {
      final at = await laid(
        EffectKind.compoundBlur,
        {'maximumBlur': 12, 'invertBlur': inverts},
        (x, _) => x == 101 ? const [255, 255, 255, 255] : const [0, 0, 0, 0],
        (_, _) => row,
      );
      for (final (x, value) in [(101, middle), (97, off), (105, off)]) {
        final made = at(x, 100)[3];
        expect(made, closeTo(value, 1.6), reason: '$row, $inverts at $x');
      }
    }
  });

  // The row is a grey of a level more a pixel: a wipe half through is gone
  // up to the middle of it, and one softened by a fifth from 102 to 153, as
  // 3x² − 2x³: at 115 0.2549 of the way, and 0.1618 of it left.
  test('a gradient wipe is gone where the row is dark first, over as much of '
      'its brightness as it is soft', () async {
    List<int> ink(int x, int y) => const [204, 77, 51, 255];
    Future<int Function(int x)> wiped(Map<String, double> lanes) async {
      final at = await laid(EffectKind.gradientWipe, {
        'wipeCompletion': 50,
        ...lanes,
      }, ink, (x, _) => [x, x, x, 255]);
      return (x) => at(x, 60)[3];
    }

    final hard = await wiped({});
    expect([0, 126, 127, 128, 129, 255].map(hard), [0, 0, 0, 255, 255, 255]);
    final soft = await wiped({'wipeSoftness': 20});
    expect([90, 102, 115, 140, 153, 200].map(soft), [0, 0, 41, 214, 255, 255]);
    final turned = await wiped({'wipeSoftness': 20, 'invertGradient': 1});
    expect([55, 102, 115, 140, 153].map(turned), [255, 255, 214, 41, 0]);
    // From none at 24.6 of 255 to all at 25.6: 25 is 0.4 of the way, and
    // 0.353 of what is there is left.
    final begun = await wiped({'wipeCompletion': 10});
    expect([24, 25, 26].map(begun), [0, 90, 255]);
  });
}
