import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_noise_by_its_papers.dart';
import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// fx Turbulent Displace as its parameters say it, laid by the engine over a
/// picture whose red is how far across a pixel lies and whose green how far
/// down — against where each is read from by the papers it is from, worked
/// out here in reals (card effects-made-our-own-way, 2026-12-27).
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

  final where = aPictureOfFourTiles((x, y) => [x, y, 128, 255]);

  /// How much of its move is left, [away] pixels from what holds it, where
  /// it is whole again [over] from there: with no crease at either end.
  double eased(double away, double over) {
    final part = (away / over).clamp(0.0, 1.0);
    return part * part * (3 - 2 * part);
  }

  /// How far from itself [lanes] have the pixel ([x], [y]) read.
  (double, double) moved(
    Map<String, double> lanes,
    int x,
    int y,
    (double, double) offset,
  ) {
    double lane(String id) =>
        lanes[id] ??
        EffectKind.turbulentDisplace.parameters
            .firstWhere((parameter) => parameter.id == id)
            .defaultValue;
    final kind = lane('displacement');
    final isASlope = kind == 1 || kind == 2;
    final deep = lane('complexity');
    final far = lane('displaceAmount') / 100 * lane('displaceSize');
    var (across, down, most) = (0.0, 0.0, 0.0);
    for (var at = 0; at < deep.ceil(); at += 1) {
      final share = math.pow(.5, at) * math.min(1.0, deep - at);
      final size = lane('displaceSize') * math.pow(.5, at);
      final (right, below, on) = apartByItsPapers(
        lane('randomSeed').round(),
        at,
      );
      (double, double) noise(double toRight, double toBelow) =>
          noiseByItsPapers(
            (x + .5 - offset.$1) / size + right + toRight,
            (y + .5 - offset.$2) / size + below + toBelow,
            lane('evolution') / 90 + on,
            comesRound: lane('cycleEvolution') == 0
                ? null
                : (lane('cycle') * 4).round(),
          );
      final (one, other) = noise(0, 0);
      // How much more of it there is a little farther.
      const step = 1e-5;
      final risesAcross = (noise(step, 0).$1 - noise(-step, 0).$1) / step / 2;
      final risesDown = (noise(0, step).$1 - noise(0, -step).$1) / step / 2;
      final (told, toldDown) = switch (kind) {
        0 => (one, other),
        1 => (risesAcross * 3 / 8, risesDown * 3 / 8),
        2 => (-risesDown * 3 / 8, risesAcross * 3 / 8),
        3 => (0.0, other),
        _ => (one, 0.0),
      };
      across += share * told * far;
      down += share * toldDown * far;
      most += share * far.abs() * (isASlope ? 4.02 * 3 / 8 : 1.29);
    }
    final (left, top) = (x + .5, y + .5);
    final over = math.min(side / 2, math.max(1.0, most * 9 / 8));
    final kept = switch (lane('displacePinning')) {
      0 => 1.0,
      2 => eased(
        math.sqrt(
          math.pow(left - side / 2, 2) + math.pow(top - side / 2, 2),
        ),
        over,
      ),
      final pins => eased(
        [
          if (const {1, 3, 8}.contains(pins)) left,
          if (const {1, 4, 7}.contains(pins)) top,
          if (const {1, 5, 8}.contains(pins)) side - left,
          if (const {1, 6, 7}.contains(pins)) side - top,
        ].reduce(math.min),
        over,
      ),
    };
    return (across * kept, down * kept);
  }

  /// Each pixel [lanes] have read from inside the picture is read from
  /// there, some from as far off as [least].
  Future<void> stands(
    Map<String, double> lanes, {
    (double, double)? offset,
    required double least,
  }) async {
    final out = await aRowLaidOnTheEngine(composite, letters, where, [
      fx(
        EffectKind.turbulentDisplace,
        lanes,
        points: {
          if (offset case (final x, final y)?)
            'turbulenceOffset': CanvasPoint(x: x, y: y),
        },
      ),
    ]);
    var (farthest, seen) = (0.0, 0);
    for (var y = 0; y < side; y += 5) {
      for (var x = 0; x < side; x += 5) {
        final (across, down) = moved(
          lanes,
          x,
          y,
          offset ?? (side / 2, side / 2),
        );
        final (red, green) = (x + across, y + down);
        const last = side - 1.1;
        if (red < .1 || green < .1 || red > last || green > last) {
          continue;
        }
        final at = (y * side + x) * 4;
        final reason = '$lanes at ($x, $y)';
        expect(out[at], closeTo(red, .6), reason: reason);
        expect(out[at + 1], closeTo(green, .6), reason: reason);
        expect(out.sublist(at + 2, at + 4), [128, 255], reason: reason);
        seen += 1;
        farthest = math.max(farthest, math.max(across.abs(), down.abs()));
      }
    }
    expect(seen, greaterThan(1500), reason: '⛔premise: $lanes');
    expect(farthest, greaterThan(least), reason: '⛔premise: $lanes');
  }

  test('a picture is stirred as each Displacement says', () async {
    for (var kind = 0.0; kind < 5; kind += 1) {
      await stands({'displacement': kind}, least: 8);
      await stands({
        'displacement': kind,
        'displacePinning': 0,
        'displaceSize': 40,
      }, least: 8);
    }
  });

  test('as far, as large, as finely and from where it is told', () async {
    await stands(const {
      'displaceAmount': -80,
      'displaceSize': 30,
      'complexity': 2.5,
      'randomSeed': 7,
    }, offset: (17, 240), least: 8);
    await stands(const {
      'displacement': 2,
      'displaceSize': 150,
      'displaceAmount': 20,
      'complexity': 10,
    }, least: 8);
  });

  test('it goes on as it evolves, and comes round where it is told', () async {
    await stands(const {'evolution': 130}, least: 8);
    await stands(const {
      'evolution': -500,
      'cycleEvolution': 1,
      'cycle': 1,
    }, least: 8);
  });

  test('what it is pinned at holds the picture still', () async {
    for (var pins = 0.0; pins < 9; pins += 1) {
      await stands({
        'displacePinning': pins,
        'displaceSize': 60,
      }, least: 8);
    }
  });

  test('nothing shows of past the sides it is pinned at, till it is stirred '
      'as far as its middle', () async {
    for (final (kind, amount) in [(0.0, 250.0), (1.0, -210.0), (2.0, 215.0)]) {
      final out = await aRowLaidOnTheEngine(composite, letters, where, [
        fx(EffectKind.turbulentDisplace, {
          'displacement': kind,
          'displaceAmount': amount,
          'displaceSize': 20,
          'complexity': 3,
        }),
      ]);
      var clear = 0;
      for (var at = 3; at < out.length; at += 4) {
        clear += out[at] == 255 ? 0 : 1;
      }
      expect(clear, 0, reason: '$kind by $amount');
    }
  });
}
