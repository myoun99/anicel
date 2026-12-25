import 'dart:math' as math;

import 'alike_maths.dart';
import 'drawn_numbers.dart';
import 'turn_trig.dart';

/// How a wave of fx Wave Warp goes over one turn: from −1 to 1 and round
/// again, in the order its menu has them.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list), whose places a wave's stand
/// within its own rounding of a quarter of a pixel. The two noises are this
/// app's own numbers, as rough and as smooth as its.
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
    // A half turn's own way, −1 to 1, and that the other half goes back.
    final half = 4 * on - (on < 0.5 ? 1 : 3);
    final up = on < 0.5 ? 1 : -1;
    return switch (this) {
      sine => turnSin(360 * on),
      square => up.toDouble(),
      triangle => up * half,
      sawtooth => 2 * on - 1,
      circle => up * _round(half),
      semicircle => 1 - 2 * _round(2 * on - 1),
      uncircle => up * (1 - _round(half)),
      noise => _thrown[(on * _throws).floor()],
      smoothNoise => _between(_smoothed, on * _throws),
    };
  }

  /// How high a half circle stands so far [across] it, −1…1.
  static double _round(double across) =>
      math.sqrt(math.max(0, 1 - across * across));

  /// The numbers a turn of noise goes over: as many as After Effects' has
  /// pixels where its waves are 60 wide.
  static const int _throws = 120;

  static final List<double> _thrown = [
    for (var at = 0; at < _throws; at += 1)
      (drawnNumbers(at, 0, 0).$1 / 0xFFFFFFFF * 2 - 1) * 0.8,
  ];

  /// Those, each what lies round it — a turn begins where it ends —, as far
  /// round as After Effects' own are alike.
  static final List<double> _smoothed = () {
    const spread = 2.16;
    const reach = 8;
    final shares = [
      for (var by = -reach; by <= reach; by += 1)
        alikeExp(-by * by / (2 * spread * spread)),
    ];
    final all = shares.reduce((sum, share) => sum + share);
    return [
      for (var at = 0; at < _throws; at += 1)
        shares.indexed.fold(0.0, (sum, each) {
              final (by, share) = each;
              return sum + share * _thrown[(at + by - reach) % _throws];
            }) /
            all,
    ];
  }();

  static double _between(List<double> each, double at) {
    final first = at.floor();
    final here = each[first % each.length];
    return here + (each[(first + 1) % each.length] - here) * (at - first);
  }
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
