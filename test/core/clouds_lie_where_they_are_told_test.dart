import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/drawn_numbers.dart';
import 'package:anicel/src/core/gradient_noise.dart';
import 'package:anicel/src/core/plane_map.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show PaintedClouds;

import '../helpers/an_effect_sampled.dart';

/// fx Fractal Noise's clouds as its parameters say them, worked out here in
/// reals from what they are — one noise over another, each at a place of its
/// own —, against what the app hands the engine and reads itself.
void main() {
  const paper = Rect.fromLTWH(0, 0, 300, 200);

  /// The noise at a place and a time of its lattice, by its papers.
  double noise(double x, double y, double time, int? comesRound) {
    double faded(double t) => t * t * t * (t * (t * 6 - 15) + 10);
    double between(double way, double a, double b) => a + (b - a) * way;
    final node = [for (final side in [x, y, time]) side.floor()];
    final part = [x - node[0], y - node[1], time - node[2]];
    double corner(int i, int j, int k) {
      final at = node[2] + k;
      final (number, _, _) = drawnNumbers(
        node[0] + i,
        node[1] + j,
        comesRound == null ? at % 65536 : at % comesRound,
      );
      final p = (number >> 19) / 8192;
      double way(int by) => number >> by & 1 == 0 ? 1.25 : -1.25;
      return way(16) * (1 - p * p) * (part[0] - i) +
          way(17) * (2 * p - p * p) * (part[1] - j) +
          way(18) * 9 / 16 * (part[2] - k);
    }

    double row(int j, int k) =>
        between(faded(part[0]), corner(0, j, k), corner(1, j, k));
    double plane(int k) => between(faded(part[1]), row(0, k), row(1, k));
    return between(faded(part[2]), plane(0), plane(1));
  }

  double fraction(double of) => of - of.floorToDouble();

  /// The grey, 0…1, of the clouds that [lanes] say at the pixel ([x], [y]).
  double cloud(
    Map<String, double> lanes,
    double x,
    double y, {
    (double, double) offset = (150, 100),
    (double, double) further = (0, 0),
  }) {
    double lane(String id) =>
        lanes[id] ??
        EffectKind.fractalNoise.parameters
            .firstWhere((parameter) => parameter.id == id)
            .defaultValue;
    final deep = lane('complexity');
    final (gain, finer) = (lane('subInfluence') / 100, lane('subScaling') / 100);
    final uniform = lane('noiseUniformScaling') != 0;
    final size = uniform
        ? (lane('noiseScale'), lane('noiseScale'))
        : (lane('noiseScaleWidth'), lane('noiseScaleHeight'));
    final comesRound = lane('cycleEvolution') == 0
        ? null
        : (lane('cycle') * 4).round();
    (double, double) turned(double x, double y, double degrees) {
      final way = degrees * math.pi / 180;
      return (
        x * math.cos(way) + y * math.sin(way),
        y * math.cos(way) - x * math.sin(way),
      );
    }

    var (sum, squares, shares, bright) = (0.0, 0.0, 0.0, 1.0);
    for (var at = 0; at < deep.ceil(); at += 1) {
      final share = math.pow(gain, at) * math.min(1.0, deep - at);
      final less = lane('perspectiveOffset') == 0 ? 1.0 : math.pow(finer, at);
      // From the point they are laid by, across and down the noise, in its
      // own size; then each finer one by the one before.
      var (across, down) = turned(
        x + .5 - (paper.center.dx + (offset.$1 - paper.center.dx) * less),
        y + .5 - (paper.center.dy + (offset.$2 - paper.center.dy) * less),
        lane('noiseRotation'),
      );
      (across, down) = (across / size.$1 * 100, down / size.$2 * 100);
      for (var step = 0; step < at; step += 1) {
        (across, down) = turned(across, down, lane('subRotation'));
        (across, down) = (
          across / finer - further.$1,
          down / finer - further.$2,
        );
      }
      final (right, below, _) = drawnNumbers(lane('randomSeed').round(), at, 0);
      final far = noise(
        across / 100 + fraction(at * .7548776662466927) + right,
        down / 100 + fraction(at * .5698402909980532) + below,
        lane('evolution') / 90 + fraction(at * .6180339887498949),
        comesRound,
      );
      final off = math.min(1.0, 2 * far.abs());
      final ridge = (1 - off) * (1 - off) * bright;
      bright = math.min(1.0, 2 * ridge);
      sum += share * [far, off, ridge][lane('fractalType').round()];
      squares += share * share;
      shares += share;
    }
    final far = lane('fractalType') == 0
        ? sum / math.sqrt(squares)
        : sum / shares - .5;
    return .5 +
        far * lane('noiseContrast') / 100 +
        lane('noiseBrightness') / 100;
  }

  /// The clouds of [lanes] are [cloud]'s, all over the paper.
  void stand(
    Map<String, double> lanes, {
    (double, double)? offset,
    (double, double) further = (0, 0),
  }) {
    final made = PaintedClouds(
      fx(
        EffectKind.fractalNoise,
        lanes,
        points: {
          if (offset case (final x, final y)?)
            'turbulenceOffset': CanvasPoint(x: x, y: y),
          'subOffset': CanvasPoint(x: further.$1, y: further.$2),
        },
      ),
    ).on(paper);
    var (least, most) = (1.0, 0.0);
    for (var y = -40; y < 240; y += 13) {
      for (var x = -50; x < 350; x += 17) {
        final said = cloud(
          lanes,
          x.toDouble(),
          y.toDouble(),
          offset: offset ?? (150, 100),
          further: further,
        );
        final read = made.greyAt(x, y) / 65535;
        expect(
          read,
          closeTo(said.clamp(0, 1), .003),
          reason: '$lanes at ($x, $y)',
        );
        (least, most) = (math.min(least, read), math.max(most, read));
      }
    }
    expect(most - least, greaterThan(.3), reason: '⛔premise: $lanes');
  }

  test('clouds are what they are made of, by every kind', () {
    for (var type = 0.0; type < 3; type += 1) {
      stand({'fractalType': type});
      stand({'fractalType': type, 'complexity': 1});
      stand({'fractalType': type, 'complexity': 3.25, 'subInfluence': 110});
    }
    stand(const {'complexity': 20, 'subScaling': 90});
  });

  test('they lie as large, as far and as turned as they are told', () {
    stand(const {'noiseScale': 30}, offset: (20, 170));
    stand(const {
      'noiseUniformScaling': 0,
      'noiseScale': 900,
      'noiseScaleWidth': 250,
      'noiseScaleHeight': 25,
      'noiseRotation': 25,
    });
    stand(
      const {'subRotation': 40, 'subScaling': 70, 'complexity': 3},
      further: (31, -17),
    );
    stand(const {'perspectiveOffset': 1}, offset: (-400, 900));
  });

  test('they go on as they evolve, and come round where they are told to', () {
    stand(const {'evolution': 37});
    stand(const {'evolution': -500, 'randomSeed': 8});
    stand(const {'evolution': 300, 'cycleEvolution': 1, 'cycle': 1});
    stand(const {'evolution': 1000, 'cycleEvolution': 1, 'cycle': 2});
    int at(double evolution, double cycle) => PaintedClouds(
      fx(EffectKind.fractalNoise, {
        'evolution': evolution,
        'cycleEvolution': 1,
        'cycle': cycle,
      }),
    ).on(paper).greyAt(71, 43);
    expect(at(360 * 3, 3), at(0, 3));
    expect(at(360 * 2, 3), isNot(at(0, 3)));
    expect(at(-360, 1), at(0, 1));
  });

  test('they are as strong and as bright as they are told, and end at black '
      'and white', () {
    stand(const {'noiseContrast': 60, 'noiseBrightness': 15});
    int grey(Map<String, double> lanes) =>
        PaintedClouds(fx(EffectKind.fractalNoise, lanes)).on(paper).greyAt(9, 9);
    // One and a half, as bright as white and half of that again.
    const still = {'noiseContrast': 0.0, 'noiseBrightness': 100.0};
    expect(grey({...still, 'noiseOverflow': 0}), 65535);
    // Twice a half past the middle: two thirds of the way to white.
    expect(grey({...still, 'noiseOverflow': 1}), closeTo(65535 * 5 / 6, 1));
    expect(grey({...still, 'noiseOverflow': 2}), closeTo(65535 / 2, 1));
    expect(
      grey({...still, 'noiseBrightness': 20, 'noiseInverted': 1}),
      closeTo(65535 * .3, 1),
    );
  });

  // ⛔The twelve slopes of 2002 were .249 off at a corner of time and .287
  // between two.
  test('a noise is as strong at any moment as at another, and nothing at '
      'every corner of its lattice', () {
    final lattice = NoiseLattice.of(
      // Eleven pixels to three cells, a corner at none of their middles.
      const PlaneMap([3 / 11, 0, 0, 0, 3 / 11, 0, 0, 0, 1]),
      seed: (0, 0),
    );
    for (final turns in [0.0, 1 / 32, 1 / 16, 3 / 32, 1 / 8, 5.0]) {
      final still = GradientNoise(turns: turns);
      var (squares, sum, count) = (0.0, 0.0, 0);
      for (var y = 0; y < 240; y += 1) {
        for (var x = 0; x < 240; x += 1) {
          final (one, other) = still.at(x, y, lattice);
          for (final far in [one / 65536, other / 65536]) {
            squares += far * far;
            sum += far;
            count += 1;
          }
        }
      }
      expect(math.sqrt(squares / count), closeTo(.281, .008), reason: '$turns');
      expect(sum / count, closeTo(0, .01), reason: '$turns');
    }
    final noise = GradientNoise(turns: 0);
    for (final (x, y) in [(0, 0), (5, 9), (-3, 70000)]) {
      expect(noise.atPlace((x << 32, y << 32)), (0, 0), reason: '($x, $y)');
    }
  });
}
