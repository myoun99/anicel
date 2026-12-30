import 'package:anicel/src/core/drawn_numbers.dart';

/// THE NOISE at a place and a time of its lattice, in cells, worked out in
/// reals from the papers it is from (Perlin 1985 and 2002) — the two of them
/// —, for what the app and its engine make of it to be held against
/// (`core/gradient_noise.dart`, which has the slopes at its corners).
(double, double) noiseByItsPapers(
  double x,
  double y,
  double time, {
  int? comesRound,
}) {
  double faded(double t) => t * t * t * (t * (t * 6 - 15) + 10);
  double between(double way, double a, double b) => a + (b - a) * way;
  final node = [for (final side in [x, y, time]) side.floor()];
  final part = [x - node[0], y - node[1], time - node[2]];
  double risen(int number, int i, int j, int k) {
    final p = (number >> 19) / 8192;
    double way(int by) => number >> by & 1 == 0 ? 1.25 : -1.25;
    return way(16) * (1 - p * p) * (part[0] - i) +
        way(17) * (2 * p - p * p) * (part[1] - j) +
        way(18) * 9 / 16 * (part[2] - k);
  }

  double noise(int Function((int, int, int) drawn) which) {
    double corner(int i, int j, int k) {
      final at = node[2] + k;
      final drawn = drawnNumbers(
        node[0] + i,
        node[1] + j,
        comesRound == null ? at % 65536 : at % comesRound,
      );
      return risen(which(drawn), i, j, k);
    }

    double row(int j, int k) =>
        between(faded(part[0]), corner(0, j, k), corner(1, j, k));
    double plane(int k) => between(faded(part[1]), row(0, k), row(1, k));
    return between(faded(part[2]), plane(0), plane(1));
  }

  return (noise((drawn) => drawn.$1), noise((drawn) => drawn.$2));
}

/// Where the [at]th of the noises that go together and are drawn by [seed]
/// lies by itself, in cells, and how far on in time.
(double, double, double) apartByItsPapers(int seed, int at) {
  final (right, below, _) = drawnNumbers(seed, at, 0);
  return (
    at * .7548776662466927 % 1 + right,
    at * .5698402909980532 % 1 + below,
    at * .6180339887498949 % 1,
  );
}
