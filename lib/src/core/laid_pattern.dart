/// A PATTERN OF ONE COLOUR BY WHERE ON THE PAPER A PIXEL LIES — fx
/// Checkerboard, Grid and Circle —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/pattern.wgsl).
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list), how opaque each left white: a
/// hard edge within what a byte tells, a soft one within 1 of 255, and a
/// grid's within 7 where two soft lines cross.
///
/// 🚨[LaidPattern.takenAt] RUNS THE SAME STEPS over the one pixel the
/// eyedropper reads, from the same words.
library;

import 'dart:math' as math;

import 'whole_root.dart';

final class LaidPattern {
  LaidPattern._(
    this._what, {
    required (double, double) place,
    required (double, double) sizes,
    (double, double) begins = (0, 0),
    required (double, double) edges,
    required bool turned,
    bool softAcross = false,
    bool softDown = false,
  }) : _geometry = [
         for (final (across, down) in [place, sizes, begins]) ...[
           _parted(across),
           _parted(down),
         ],
         _eachOf(edges.$1),
         _eachOf(edges.$2),
         (turned ? _turned : 0) |
             (softAcross ? _softAcross : 0) |
             (softDown ? _softDown : 0),
       ];

  /// fx Checkerboard: squares of [size] by turns, the one right of [anchor]
  /// and down from it the first, each edge [feather] pixels and one wide.
  LaidPattern.squares(
    (double, double) anchor, {
    required (double, double) size,
    required (double, double) feather,
  }) : this._(
         _squares,
         place: anchor,
         sizes: _wideEnough(size),
         begins: ((feather.$1 + 1) / 2, (feather.$2 + 1) / 2),
         edges: (feather.$1 + 1, feather.$2 + 1),
         turned: false,
         softAcross: feather.$1 > 0,
         softDown: feather.$2 > 0,
       );

  /// fx Grid: lines [border] wide through [anchor] and every [size] from it,
  /// their edges softened inwards over [feather] pixels and one — or, where
  /// [turned], all but those.
  LaidPattern.lines(
    (double, double) anchor, {
    required (double, double) size,
    required double border,
    required (double, double) feather,
    required bool turned,
  }) : this._(
         _lines,
         place: anchor,
         sizes: _wideEnough(size),
         begins: (border / 2, border / 2),
         edges: (feather.$1 + 1, feather.$2 + 1),
         turned: turned,
         softAcross: feather.$1 > 0,
         softDown: feather.$2 > 0,
       );

  /// fx Circle: a disc of [radius] about [centre], a [hole] in it where one
  /// is told, the edge of each softened [feather] pixels either way — or,
  /// where [turned], all but that.
  LaidPattern.disc(
    (double, double) centre, {
    required double radius,
    double? hole,
    ({double outer, double inner}) feather = (outer: 0, inner: 0),
    required bool turned,
  }) : this._(
         _disc,
         place: centre,
         sizes: (radius + feather.outer, hole == null ? -1 : hole + feather.inner),
         edges: (2 * feather.outer + 1.5, 2 * feather.inner + 1.5),
         turned: turned,
       );

  // What pattern.wgsl's head says of its words.
  static const int _squares = 0;
  static const int _lines = 1;
  static const int _disc = 2;
  static const int _turned = 1;
  static const int _softAcross = 2;
  static const int _softDown = 4;
  static const int _parts = 1024;
  static const int _all = 65536;

  /// [pixels] as the kernel counts them, no farther than its sums hold.
  static int _parted(double pixels) =>
      (pixels * _parts).round().clamp(1 - (1 << 26), (1 << 26) - 1);

  /// How much of its whole a pixel of an edge [wide] pixels wide is.
  static int _eachOf(double wide) => math.max(1, ((1 << 24) / wide).round());

  static (double, double) _wideEnough((double, double) size) =>
      (math.max(1, size.$1), math.max(1, size.$2));

  final int _what;

  /// The words from the ninth on.
  final List<int> _geometry;

  /// It as its kernel reads it, on [paper] — its left, top, right and
  /// bottom —: [colour] laid by the engine's [blend], as much of it as
  /// [share] of 65535.
  List<int> words({
    required int blend,
    required int colour,
    required int share,
    required List<int> paper,
  }) => [_what, blend, colour, share, ...paper, ..._geometry];

  /// How much of the pixel at ([x], [y]) it takes, of 65535.
  int takenAt(int x, int y) {
    final [left, top, outer, hole, ..., eachOuter, eachInner, how] = _geometry;
    final way = (x * _parts - left, y * _parts - top);
    int taken;
    if (_what == _disc) {
      final (right, down) = (way.$1 + _parts ~/ 2, way.$2 + _parts ~/ 2);
      final out = wholeRootOf(right * right + down * down);
      taken = _both(
        _edge(outer - out, eachOuter, eased: true),
        _all - _edge(hole - out, eachInner, eased: true),
      );
    } else {
      final soft = how & (_softAcross | _softDown);
      final across = _along(way.$1, 0, eased: soft & _softAcross != 0);
      final down = _along(way.$2, 1, eased: soft & _softDown != 0);
      taken = _what == _squares
          ? math.max(math.min(across, down), _all - math.max(across, down))
          : soft == 0
          ? math.min(across + down, _all)
          : _all - _both(_all - across, _all - down);
    }
    return math.min(how & _turned != 0 ? _all - taken : taken, _all - 1);
  }

  int _along(int way, int axis, {required bool eased}) {
    final [size, begins, each] = [
      for (var at = 2; at < 8; at += 2) _geometry[at + axis],
    ];
    final nearest = (2 * way + size) ~/ (2 * size) -
        ((2 * way + size).remainder(2 * size) < 0 ? 1 : 0);
    final past = way - nearest * size;
    if (_what == _lines) {
      return _edge(begins - past.abs(), each, eased: eased);
    }
    final there = _edge(begins + past, each, eased: eased);
    return nearest.isEven ? there : _all - there;
  }

  /// How much of all is there [far] past where an edge begins.
  static int _edge(int far, int each, {required bool eased}) {
    final part = far <= 0 ? 0 : math.min((far * each) >> 18, _all);
    if (!eased) {
      return part;
    }
    final half = part >> 1;
    return (((half * half) >> 15) * (3 * _all ~/ 2 - 2 * half)) >> 14;
  }

  static int _both(int a, int b) => ((a >> 1) * (b >> 1)) >> 14;
}
