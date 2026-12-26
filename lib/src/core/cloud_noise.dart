/// CLOUDS — fx Fractal Noise as one pixel's law: one noise after another
/// ([GradientNoise]), each finer than the one before and fainter, put
/// together the way their kind does.
///
/// 📐Where it is from:
/// - [CloudKind.basic] is the sum of them about the middle — the fractal sum
///   Mandelbrot and Van Ness's fractional Brownian motion is drawn by (1968;
///   Ebert, Musgrave et al., "Texturing & Modeling", ch. 14) —, over the root
///   of what their shares squared come to: as many as there are, they lie as
///   far from the middle, for what is thrown apart adds up so;
/// - [CloudKind.turbulent] that of how far each lies from its middle, light
///   over black (Perlin, "An Image Synthesizer", SIGGRAPH 1985), over what
///   their shares come to;
/// - [CloudKind.ridged] of how near each lies to it, squared, as much of it
///   as twice the one before was bright (Musgrave's ridged multifractal,
///   the same book, ch. 16, his gain of 2).
/// - Each is half as large and half as strong as the one before unless it is
///   told otherwise, as Perlin's are.
/// - What is pressed into black and white goes by x / (1 + x) (Reinhard et
///   al., "Photographic Tone Reproduction for Digital Images", 2002), and
///   what is turned back as a mirrored picture comes round.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `clouds.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same words, and the two give the same number.
library;

import 'dart:math' as math;

import 'double_hexcone.dart' show partOf;
import 'gradient_noise.dart';
import 'plane_map.dart';
import 'turn_trig.dart';
import 'wide_blend.dart';

/// The whole of a channel.
const int _one = 65535;

/// How the noises of a cloud go together.
enum CloudKind { basic, turbulent, ridged }

/// What is past black and white: cut off there, pressed into them, or
/// turned back.
enum CloudOverflow { clip, softClamp, wrapBack }

/// How the noises of one cloud lie: the first [size] of its own, turned
/// clockwise by [degrees] about [offset]; each after it by [each] of the one
/// before.
final class CloudLattices {
  const CloudLattices({
    required this.offset,
    required this.centre,
    required this.size,
    required this.degrees,
    required this.each,
    required this.perspective,
  });

  final (double, double) offset;

  /// The paper's middle, from which a finer noise is moved less where it is
  /// seen in [perspective].
  final (double, double) centre;

  /// Across and down, 1 as it comes.
  final (double, double) size;
  final double degrees;

  /// How large a noise is of the one before, how far it is turned from that,
  /// and how far moved in its own pixels.
  final ({double size, double degrees, (double, double) offset}) each;

  /// Whether they lie one behind another, the finer the farther off: what
  /// moves the first moves each only as far as it is large.
  final bool perspective;

  /// How many pixels a cell of the first is wide: a hundred, so that its size
  /// in hundredths is one of a cell in pixels.
  static const double cell = 100;

  /// The [at]th noise's: a pixel to where it lies on it, in cells.
  PlaneMap cellsOf(int at) {
    final less = perspective ? math.pow(each.size, at).toDouble() : 1.0;
    final (x, y) = (
      centre.$1 + (offset.$1 - centre.$1) * less,
      centre.$2 + (offset.$2 - centre.$2) * less,
    );
    var laid = _sized(
      1 / size.$1,
      1 / size.$2,
    ).after(_turned(-degrees)).after(PlaneMap.move(-x, -y));
    for (var finer = 0; finer < at; finer += 1) {
      laid = PlaneMap.move(-each.offset.$1, -each.offset.$2)
          .after(_sized(1 / each.size, 1 / each.size))
          .after(_turned(-each.degrees))
          .after(laid);
    }
    final (across, down) = _apart(at);
    return PlaneMap.move(
      across,
      down,
    ).after(_sized(1 / cell, 1 / cell)).after(laid);
  }

  /// Where a noise lies by itself: the corners of none on another's, where
  /// each is nothing, however many there are (the plane's own golden ratio —
  /// Roberts, "The Unreasonable Effectiveness of Quasirandom Sequences",
  /// 2018).
  static (double, double) _apart(int at) =>
      (at * .7548776662466927 % 1, at * .5698402909980532 % 1);

  static PlaneMap _sized(double across, double down) =>
      PlaneMap([across, 0, 0, 0, down, 0, 0, 0, 1]);

  static PlaneMap _turned(double degrees) {
    final (sine, cosine) = (turnSin(degrees), turnCos(degrees));
    return PlaneMap([cosine, -sine, 0, sine, cosine, 0, 0, 0, 1]);
  }
}

final class CloudNoise {
  /// Clouds of [kind], [deep] noises of them — a last part of one as much of
  /// it —, each [influence] as strong as the one before, drawn by [seed].
  factory CloudNoise(
    CloudKind kind,
    GradientNoise noise, {
    required CloudLattices lattices,
    required double deep,
    required double influence,
    required int seed,
    required double contrast,
    required double brightness,
    required CloudOverflow overflow,
    required bool inverted,
  }) {
    final count = deep.ceil().clamp(1, mostNoises);
    final shares = [
      for (var at = 0; at < count; at += 1)
        math.pow(influence, at) * math.min(1.0, deep - at),
    ];
    final all = kind == CloudKind.basic
        ? math.sqrt(shares.fold(0.0, (sum, share) => sum + share * share))
        : shares.fold(0.0, (sum, share) => sum + share);
    return CloudNoise._(
      noise,
      [
        for (final (at, share) in shares.indexed)
          (
            NoiseLattice.of(
              lattices.cellsOf(at),
              seed: (seed, at),
              // One's own golden ratio, for the same reason as the corners'.
              ahead: at * .6180339887498949 % 1,
            ),
            (share / all * 65536).round(),
          ),
      ],
      [
        kind.index,
        count,
        (contrast * 65536).round(),
        (brightness * _one).round(),
        overflow.index | (inverted ? _turned : 0),
      ],
    );
  }

  const CloudNoise._(this._noise, this._noises, this._how);

  /// The most noises one cloud has.
  static const int mostNoises = 20;

  static const int _turned = 4;

  final GradientNoise _noise;

  /// The lattice of each, and how much of it goes in.
  final List<(NoiseLattice, int)> _noises;

  /// The kernel's words from the third to the seventh.
  final List<int> _how;

  /// It as its kernel reads it: laid by the engine's [blend], as much of it
  /// as [share] of 65535; then its noises, and none where there are fewer.
  List<int> words({required int blend, required int share}) => [
    ..._noise.words,
    ..._how,
    blend,
    share,
    for (final (lattice, part) in _noises) ...[...lattice.words, part],
    for (var at = _noises.length; at < mostNoises; at += 1)
      for (var word = 0; word <= NoiseLattice.count; word += 1) 0,
  ];

  /// The grey of the pixel ([x], [y]), of 65535.
  int greyAt(int x, int y) {
    final [_, _, contrast, brightness, how] = _how;
    final far = partOf(_farAt(x, y), contrast) + brightness;
    final grey = switch (CloudOverflow.values[how & 3]) {
      CloudOverflow.clip => (32768 + far).clamp(0, _one),
      CloudOverflow.softClamp =>
        (32768 + (32768 - _divided(1 << 30, 32768 + far.abs())) * far.sign)
            .clamp(0, _one),
      CloudOverflow.wrapBack => switch ((32768 + far).abs() % (2 * _one)) {
        final there when there > _one => 2 * _one - there,
        final there => there,
      },
    };
    return how & _turned == 0 ? grey : _one - grey;
  }

  /// How far they lie there from the middle, 65536 to all there is.
  int _farAt(int x, int y) {
    final kind = CloudKind.values[_how[0]];
    var (sum, bright) = (0, 65536);
    for (final (lattice, share) in _noises) {
      final far = _noise.at(x, y, lattice).$1;
      final off = math.min(2 * far.abs(), _one);
      final ridge = blendMul(_one - off, _one - off) * (bright >> 1) >> 15;
      bright = math.min(2 * ridge, 65536);
      sum += partOf(switch (kind) {
        CloudKind.basic => far,
        CloudKind.turbulent => off,
        CloudKind.ridged => ridge,
      }, share);
    }
    return kind == CloudKind.basic ? sum : sum - 32768;
  }

  /// [n] over [d], as the engine's `word_divr`.
  static int _divided(int n, int d) {
    final rest = n % d;
    return n ~/ d + (rest >= d - rest ? 1 : 0);
  }
}
