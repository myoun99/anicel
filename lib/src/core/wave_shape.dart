import 'dart:math' as math;

import 'drawn_numbers.dart';
import 'turn_trig.dart';

/// How a wave of fx Wave Warp goes over one turn: from −1 to 1 and round
/// again, in the order its menu has them — each in step with the sine, at its
/// crest a quarter on and in its trough three, or rising through nought with
/// it, so one changed for another does not slide.
///
/// ↩️From where After Effects 2027's were read to begin (2026-12-23), and the
/// two noises as rough and as smooth as its, till 2026-12-26 (card
/// effects-made-our-own-way).
enum WaveShape {
  sine,
  square,
  triangle,
  sawtooth,
  circle,
  semicircle,
  uncircle,
  noise,
  smoothNoise;

  /// The wave [turn] of its way on, 0…1 — a turn on is its beginning.
  double at(double turn) {
    final on = turn - turn.floorToDouble();
    // How far a half turn's middle is, 1 at either end of it, and that the
    // other half goes back.
    final off = (4 * on - (on < 0.5 ? 1 : 3)).abs();
    final up = on < 0.5 ? 1 : -1;
    return switch (this) {
      sine => turnSin(360 * on),
      square => up.toDouble(),
      triangle => up * (1 - off),
      sawtooth => 2 * on - (on < 0.5 ? 0 : 2),
      circle => up * _round(off),
      // One half circle a turn, from crest to crest.
      semicircle => 1 - 2 * _round(2 * on + (on < 0.25 ? 0.5 : -1.5)),
      uncircle => up * (1 - _round(1 - off)),
      noise => _thrown[(on * _throws).floor()],
      smoothNoise => _perlin(on * _slopes),
    };
  }

  /// How high a half circle stands so far [across] it, −1…1.
  static double _round(double across) =>
      math.sqrt(math.max(0, 1 - across * across));

  /// The steps a turn of noise goes by, each as high as it is thrown.
  static const int _throws = 128;

  static final List<double> _thrown = [
    for (var at = 0; at < _throws; at += 1)
      drawnNumbers(at, 0, 0).$1 / 0xFFFFFFFF * 2 - 1,
  ];

  /// How often a turn of smooth noise is nought, a slope thrown for each.
  static const int _slopes = 16;

  /// Perlin's noise along a line ("Improving noise", 2002): nought at each
  /// whole step, up or down as steep as thrown there, one step's slope to the
  /// next's by 6t⁵ − 15t⁴ + 10t³ — the highest a turn of it goes, 1.
  static double _perlin(double at) => _between(at) / _highest;

  static double _between(double at) {
    final step = at.floor() % _slopes;
    final on = at - at.floorToDouble();
    final (up, down) = (
      _thrown[step] * on,
      _thrown[(step + 1) % _slopes] * (on - 1),
    );
    return up + (down - up) * on * on * on * (on * (on * 6 - 15) + 10);
  }

  static final double _highest = [
    for (var at = 0; at < 64 * _slopes; at += 1) _between(at / 64).abs(),
  ].reduce(math.max);
}

/// What holds a wave still, in the order fx Wave Warp's menu has them.
enum WavePins {
  none,
  allEdges(left: true, top: true, right: true, bottom: true),
  center,
  leftEdge(left: true),
  topEdge(top: true),
  rightEdge(right: true),
  bottomEdge(bottom: true),
  horizontalEdges(top: true, bottom: true),
  verticalEdges(left: true, right: true);

  const WavePins({
    this.left = false,
    this.top = false,
    this.right = false,
    this.bottom = false,
  });

  final bool left;
  final bool top;
  final bool right;
  final bool bottom;
}
