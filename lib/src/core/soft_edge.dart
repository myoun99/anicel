/// WHAT A SOFTNESS MAKES OF AN EDGE, and that told as a table the engine's
/// kernels read (rust/src/kernels/effects/soft.wgsl): a pattern's and a
/// magnifier's shape under a feather, with no blur run for it.
///
/// An edge with none takes as much of a pixel as lies past it; under a
/// softness the app's Gaussian blur lies over that — the same sum it makes
/// of a straight edge, so a circle's feather, a wipe's and a blur of one
/// number look alike (every_softness_is_one_test).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'alike_maths.dart';

/// How much a blur RADIUS parameter spreads, as a Gaussian sigma. A radius
/// is the visible reach of the blur; three sigma covers it, so a radius of
/// 3 canvas px reads as sigma 1 — the convention Photoshop's radius slider
/// follows closely enough that a number typed from muscle memory lands
/// where the artist expects.
///
/// 🚨EVERY SOFTNESS IS THIS ONE — a glow's radius, a shadow's softness, a
/// wipe's, a key's, a pattern's and a mask's feather: what a number of any
/// of them spreads, the same number of any other does ([SoftEdge],
/// `GaussianBlur.soft`).
/// 🗣️effects-made-our-own-way (유저 2026-12-26): 「공개된식을 기반으로」.
/// ↩️Each had a width of its own, read off what After Effects draws of the
/// number: 0.392 of a glow's radius, three boxes of 0.369 of a shadow's
/// softness or a wipe's feather, a bell of 2.385 for a luma key's, and
/// round a pattern a pixel and a half, or a corner's place, of its own.
const double blurSigmaPerRadius = 1 / 3;

/// A straight edge under a softness.
final class SoftEdge {
  /// Under [softness] pixels of it, or none.
  SoftEdge(double softness)
    : sigma = math.max(0, softness) * blurSigmaPerRadius,
      _to = _sumsOf(math.max(0, softness));

  /// Its Gaussian's.
  final double sigma;

  /// How much of what a pixel is made of lies in it or before it, from the
  /// farthest one out on.
  final Float64List _to;

  /// How far either side of the edge a pixel's middle lies that is neither
  /// all in nor all out of it, at the most: half a pixel of one with no
  /// softness.
  double get reach => _to.length / 2;

  static Float64List _sumsOf(double softness) {
    final by = softness.ceil();
    final sigma = softness * blurSigmaPerRadius;
    final sums = Float64List(2 * by + 1);
    var sum = 0.0;
    for (var at = -by; at <= by; at += 1) {
      sum += at == 0 ? 1 : alikeExp(-at * at / (2 * sigma * sigma));
      sums[at + by] = sum;
    }
    for (var at = 0; at < sums.length; at += 1) {
      sums[at] /= sum;
    }
    return sums;
  }

  /// How much of a pixel is in, 0…1, whose middle lies [far] in from it —
  /// out of it, below 0.
  double past(double far) {
    final at = far + reach;
    if (at <= 0) {
      return 0;
    }
    if (at >= _to.length) {
      return 1;
    }
    final whole = at.floor();
    final before = whole == 0 ? 0.0 : _to[whole - 1];
    return before + (_to[whole] - before) * (at - whole);
  }

  /// How much of one lies between two edges, [half] either side of a middle
  /// it lies [far] from.
  double within(double half, double far) =>
      past(half - far) - past(-half - far);
}

/// How much of a pixel a shape takes by how far from its middle that lies,
/// told [_steps] times across what its edge takes and read between.
final class EdgeTable {
  /// What [taken] is from [from] pixels out to [to], past either end what it
  /// is there: as many times a pixel as go in whole, so that an edge's own
  /// corners, a pixel apart, are told as they are.
  factory EdgeTable._(
    double from,
    double to,
    double Function(double far) taken,
  ) {
    final perPixel = to - from > _steps
        ? _steps / (to - from)
        : (_steps ~/ (to - from).ceil()).toDouble();
    return EdgeTable._told(
      (from * _parts).round().clamp(-_farthest, _farthest),
      (perPixel * _once).round(),
      List.unmodifiable([
        for (var at = 0; at <= _steps; at += 1)
          (taken(from + at / perPixel) * all).round().clamp(0, all),
      ]),
    );
  }

  const EdgeTable._told(this.begins, this.each, this.taken);

  /// Nothing, however far.
  static final EdgeTable none = EdgeTable._(0, 1, (_) => 0);

  /// A straight edge under [softness]: by how far in from it, below 0 out of
  /// it.
  factory EdgeTable.straight(double softness) {
    final soft = SoftEdge(softness);
    return EdgeTable._(-soft.reach, soft.reach, soft.past);
  }

  /// Bars [wide] pixels, [apart] from middle to middle — or one alone —,
  /// under [softness]: by how far from the nearest one's middle.
  factory EdgeTable.bars(double wide, {required double softness, double? apart}) {
    // Under a softness twice as far as they lie apart hardly a thousandth of
    // them is left but their mean.
    final soft = SoftEdge(
      apart == null ? softness : math.min(softness, 2 * apart),
    );
    final half = (apart == null ? wide : math.min(wide, apart)) / 2;
    final reach = half + soft.reach;
    final from = math.max(0.0, half - soft.reach);
    if (apart == null) {
      return EdgeTable._(from, reach, (far) => soft.within(half, far));
    }
    final others = (reach / apart).ceil();
    return EdgeTable._(from, math.min(apart / 2, reach), (far) {
      var sum = 0.0;
      for (var one = -others; one <= others; one += 1) {
        sum += soft.within(half, far - one * apart);
      }
      return sum;
    });
  }

  /// A disc of [radius] under [softness]: by how far from its middle.
  ///
  /// Its edge bends, so that more lies out of it than in. How far from the
  /// middle the Gaussian throws a pixel that lies so far out of it is Rice's
  /// ("Mathematical analysis of random noise", 1945): twice the sigma's
  /// square more, squared and in the mean, and less spread the nearer. A
  /// bell of that mean and that spread is within a two hundredth of what the
  /// blur itself makes while it reaches no farther than the radius, and
  /// within a thirtieth at twice that.
  factory EdgeTable.disc(double radius, {required double softness}) {
    final soft = SoftEdge(softness);
    final spread = soft.sigma * soft.sigma;
    return EdgeTable._(
      math.max(0, radius - soft.reach - soft.sigma),
      radius + soft.reach,
      (out) {
        if (spread == 0) {
          return soft.within(radius, out);
        }
        final squared = out * out;
        final varies = spread * (1 - spread / (2 * (squared + spread)));
        final times = math.sqrt(spread / varies);
        final mean = math.sqrt(squared + 2 * spread - varies);
        return soft.within(radius * times, mean * times);
      },
    );
  }

  static const int _steps = 64;

  /// What the kernels count a pixel, and a step of the table, as.
  static const int _parts = 1024;
  static const int _once = 1 << 24;
  static const int _farthest = (1 << 26) - 1;

  /// All of a pixel.
  static const int all = 65535;

  /// How many numbers [taken] is.
  static const int words = _steps + 1;

  /// How far from the middle the first of them is, 1024 to the pixel.
  final int begins;

  /// How many of them a pixel is, 2^24 to one.
  final int each;

  /// How much of a pixel is taken, of [all], there and on.
  final List<int> taken;

  /// How much of a pixel is [far] from the middle, 1024 to the pixel — step
  /// for step as soft.wgsl's `soft_taken`.
  int at(int far) {
    final past = math.max(0, far - begins);
    final steps = math.min((past * each) >> 18, _steps << 16);
    final first = math.min(steps >> 16, _steps - 1);
    final on = (steps - (first << 16)) >> 2;
    final low = taken[first];
    return low + (((taken[first + 1] - low) * on + 8192) >> 14);
  }
}
