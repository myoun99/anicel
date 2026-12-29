/// LINES OF ONE COLOUR, A PLACE FOR EACH — fx Focus Lines, round a middle,
/// each from a point near an ellipse outward and as wide a share of the way
/// round however far —, and fx Speed Lines, along one way, each pointed at
/// both ends. How far one lies off the middle of its place, how wide it is
/// and how long, chance says, and as far as it is told to; and in time each
/// goes on from what was drawn to the next ([wanderedNumbers]).
///
/// A pixel is as much of the colour as of it the lines cover, measured across
/// them and along: between two that lie nearer than a pixel, as much as they
/// come to.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `streaks.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same words, and the two give the same number.
library;

import 'dart:math' as math;

import 'double_hexcone.dart' show partOf;
import 'gradient_noise.dart';
import 'plane_map.dart';
import 'turn_trig.dart';
import 'wandered_numbers.dart';
import 'whole_root.dart';

/// How a line is drawn, each a share of all there is of it.
typedef DrawnLine = ({
  /// How much of its place it takes where it is widest.
  double thickness,

  /// How much of where it lies, how wide it is and how long is left to
  /// chance.
  double randomness,

  /// How far it goes from its point to that width: round a middle, of the
  /// ellipse's own size; along a way, of half a line.
  double taper,
});

final class SpeedLines {
  /// [count] of them round [middle], from an ellipse [half] so wide and so
  /// high outward.
  factory SpeedLines.round(
    (double, double) middle, {
    required (double, double) half,
    required int count,
    required DrawnLine line,
    required GradientNoise time,
    required int seed,
  }) {
    int parted(double pixels) => (pixels * _parts).round();
    // No ellipse is smaller than this: what is told a share of it is one of
    // something.
    int each(double half) => 4194304 ~/ math.max(half, 8);
    return SpeedLines._(
      _round,
      line,
      time,
      taperMost: (1 << 19) - 1,
      placed: [
        parted(middle.$1) & _word,
        parted(middle.$2) & _word,
        each(half.$1),
        each(half.$2),
        count,
        (2 * math.pi / count * (1 << 28)).round(),
      ],
      lattice: NoiseLattice.of(
        const PlaneMap([1, 0, 0, 0, 1, 0, 0, 0, 1]),
        seed: seed,
      ),
    );
  }

  /// Along the way [degrees] clockwise from the right, [apart] pixels from
  /// one to the next and [long] of them from where one begins to where the
  /// next in its row does, a corner of the first's place at [from].
  factory SpeedLines.along(
    (double, double) from, {
    required double degrees,
    required double long,
    required double apart,
    required DrawnLine line,
    required GradientNoise time,
    required int seed,
  }) {
    final (sine, cosine) = (turnSin(degrees), turnCos(degrees));
    return SpeedLines._(
      _along,
      line,
      time,
      taperMost: 1 << 16,
      placed: [
        (apart * _parts).round(),
        // How much of a place along them a pixel is.
        ((1 << 19) / long).round().clamp(1, 1 << 19),
        ...[0, 0, 0, 0],
      ],
      lattice: NoiseLattice.of(
        PlaneMap([
          ...[cosine / long, sine / long, 0],
          ...[-sine / apart, cosine / apart, 0],
          ...[0, 0, 1],
        ]).after(PlaneMap.move(-from.$1, -from.$2)),
        seed: seed,
      ),
    );
  }

  SpeedLines._(
    this._which,
    DrawnLine line,
    this._time, {
    required int taperMost,
    required List<int> placed,
    required NoiseLattice lattice,
  }) : _placed = placed,
       _lattice = lattice,
       _half = (line.thickness * 32768).round(),
       _chance = (line.randomness * _whole).round(),
       _over = (line.taper * _whole).round().clamp(
         _which == _round ? 1 : 0,
         taperMost,
       );

  static const int _round = 0;
  static const int _along = 1;

  static const int _word = 0xFFFFFFFF;
  static const int _whole = 1 << 16;

  /// How many of these a pixel is.
  static const int _parts = 1024;

  /// Which of the two they are, and what that kernel's words say of where
  /// they lie.
  final int _which;
  final List<int> _placed;
  final NoiseLattice _lattice;
  final GradientNoise _time;

  /// How wide half a line is where it is widest, 65536 to its place, how much
  /// is left to chance, and how far it goes to that width.
  final int _half;
  final int _chance;
  final int _over;

  /// Them as their kernel reads them: laid by the engine's [blend] in
  /// [colour], as much of it as [share] of 65535, on [paper].
  List<int> words({
    required int blend,
    required int colour,
    required int share,
    required List<int> paper,
  }) => [
    _which,
    blend,
    colour,
    share,
    ...paper,
    ..._time.words,
    _half,
    _chance,
    _over,
    ..._placed,
    ..._lattice.words,
  ];

  /// How much of the pixel at ([x], [y]) they take, of 65535.
  int takenAt(int x, int y) {
    final taken = _which == _round ? _roundAt(x, y) : _alongAt(x, y);
    return math.min(taken, _parts) * 65535 + 512 >> 10;
  }

  /// As much of [most] as chance has a line lose, by one of its [number]s.
  int _lost(int number, int most) =>
      partOf(partOf(number + 32768, most), _chance);

  /// How wide half a line is in a pixel whose middle lies [past] its point,
  /// one being so long as [pixel]: it goes to that evenly over [over], and is
  /// what it is in the middle of the part it is in.
  int _halfAt(int number, int past, int over, int pixel) {
    final mean = math.max(past, past + (pixel >> 1) >> 1);
    final grown = (mean.clamp(0, over) << 13) ~/ over << 3;
    return partOf(_half - _lost(number, _half), grown);
  }

  /// How much of a pixel, of [_parts], lies past a line's end, [past] it being
  /// the pixel's middle: one is so long as [pixel].
  static int _aheadOf(int past, int pixel) =>
      (_parts ~/ 2 + past.clamp(-pixel, pixel) * _parts ~/ pixel).clamp(
        0,
        _parts,
      );

  /// How much of it a line takes that is half as wide as [half], its middle
  /// [off] from the pixel's, both 65536 to a place that is [place] wide,
  /// [ahead] of the pixel being past its end.
  static int _covered(int half, int off, int place, int ahead) {
    final (wide, far) = (half * place >> 16, off * place >> 16);
    final to = math.min(wide, far + _parts ~/ 2);
    final from = math.max(-wide, far - _parts ~/ 2);
    return math.max(to - from, 0) * ahead + _parts ~/ 2 >> 10;
  }

  /// Which way ([x], [y]) lies from the middle, 2^32 to a turn, clockwise from
  /// the right: evenly to a hundredth, by z (1/8 + 0.0435 (1 − z)) in an
  /// eighth of one (Rajan et al., "Efficient Approximations for the Arctangent
  /// Function", 2006). ⛔Not a library's: no two of those are one.
  static int _turnOf(int x, int y) {
    final (across, down) = (x.abs(), y.abs());
    final most = math.max(across, down);
    final over = math.max(most.bitLength - 20, 0);
    final z =
        (math.min(across, down) >> over << 24) ~/ math.max(most >> over, 1);
    final eighth = z * ((1 << 24) + (((1 << 24) - z) * 5831680 >> 24)) >> 19;
    final quarter = down > across ? (1 << 30) - eighth : eighth;
    final half = x < 0 ? (1 << 31) - quarter : quarter;
    return y < 0 ? -half & _word : half;
  }

  int _roundAt(int x, int y) {
    final [left, top, wide, high, count, each] = _placed;
    int way(int at, int middle) =>
        at * _parts + _parts ~/ 2 - middle.toSigned(32);
    final (across, down) = (way(x, left), way(y, top));
    final far = wholeRootOf(across * across + down * down);
    final (wider, higher) = (across * wide >> 16, down * high >> 16);
    // 65536 on the ellipse.
    final out = math.min(
      wholeRootOf(wider * wider + higher * higher),
      1 << 30,
    );
    // Where its lattice begins, which is what the seed says.
    final drawnBy = _lattice.words[5];
    final along = _turnOf(across, down) * count;
    final part = along >> 16 & 0xFFFF;
    // How much farther out the next pixel is, the way this one lies.
    final pixel = out < 1 << 21
        ? (out << 10) ~/ math.max(far, 1)
        : out ~/ math.max(far >> 10, 1);
    final place = math.max(far * each >> 28, _parts);
    var taken = 0;
    for (var beside = -1; beside <= 1; beside += 1) {
      final line = ((along >> 32) + count + beside) % count;
      final ((aside, width, start), _) = wanderedNumbers(_time, line, drawnBy);
      // Half as far off again by chance at the most.
      final past = out - _whole - _lost(start, 32768);
      taken += _covered(
        _halfAt(width, past, _over, pixel),
        (beside * _whole + 32768 + partOf(aside, _chance) - part).abs(),
        place,
        _aheadOf(past, math.max(pixel, 1)),
      );
    }
    return taken;
  }

  int _alongAt(int x, int y) {
    final [apart, pixel, ...] = _placed;
    final (along, across) = _lattice.placeOf(x, y);
    int middle(int cells, int number) =>
        cells * _whole + 32768 + partOf(number, _chance);
    var taken = 0;
    for (var beside = -1; beside <= 1; beside += 1) {
      for (var on = -1; on <= 1; on += 1) {
        final ((aside, width, length), (ahead, _, _)) = wanderedNumbers(
          _time,
          (along >> 32) + on & _word,
          (across >> 32) + beside & _word,
        );
        // Three quarters shorter by chance at the most.
        final long = 32768 - _lost(length, 24576);
        // How far along one the pixel lies is told in 2^19ths of its place:
        // the longest is 30000 pixels.
        final past =
            (long << 3) -
            ((middle(on, ahead) << 3) - (along >> 13 & 0x7FFFF)).abs();
        taken += _covered(
          _halfAt(
            width,
            past,
            math.max(partOf(long, _over) << 3, 1),
            pixel,
          ),
          (middle(beside, aside) - (across >> 16 & 0xFFFF)).abs(),
          apart,
          _aheadOf(past, pixel),
        );
      }
    }
    return taken;
  }
}
