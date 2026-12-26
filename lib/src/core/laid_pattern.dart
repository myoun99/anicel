/// A PATTERN OF ONE COLOUR BY WHERE ON THE PAPER A PIXEL LIES — fx
/// Checkerboard, Grid and Circle —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/pattern.wgsl).
///
/// A pixel is as much of the colour as of it the shape covers, by where its
/// middle lies, and a feather is the app's one softness ([EdgeTable]). Bars
/// across and bars down make both of the first two: a grid is where either
/// lies, a checkerboard where both do or neither — which under a Gaussian,
/// one way after the other, is what it makes of the whole.
///
/// ↩️Read off After Effects 2027 (2026-12-23) till 2026-12-26 (card
/// effects-made-our-own-way): a square and a line stood by a pixel's corner,
/// a circle's edge was a pixel and a half wide, and a feather went a width
/// of its own in each of the three.
///
/// 🚨[LaidPattern.takenAt] RUNS THE SAME STEPS over the one pixel the
/// eyedropper reads, from the same words.
library;

import 'dart:math' as math;

import 'soft_edge.dart';
import 'whole_root.dart';

final class LaidPattern {
  LaidPattern._(
    this._what, {
    required (double, double) place,
    (double, double) apart = (1, 1),
    required (EdgeTable, EdgeTable) edges,
    bool turned = false,
  }) : _edges = [edges.$1, edges.$2],
       _geometry = [
         for (final (across, down) in [place, apart]) ...[
           _parted(across),
           _parted(down),
         ],
         edges.$1.begins,
         edges.$2.begins,
         edges.$1.each,
         edges.$2.each,
         if (turned) 1 else 0,
       ];

  /// fx Checkerboard: squares of [size] by turns, the one right of [anchor]
  /// and down from it the first.
  factory LaidPattern.squares(
    (double, double) anchor, {
    required (double, double) size,
    required (double, double) feather,
  }) {
    final (wide, high) = _wideEnough(size);
    return LaidPattern._(
      _squares,
      place: (anchor.$1 + wide / 2, anchor.$2 + high / 2),
      apart: (2 * wide, 2 * high),
      edges: (
        EdgeTable.bars(wide, apart: 2 * wide, softness: feather.$1),
        EdgeTable.bars(high, apart: 2 * high, softness: feather.$2),
      ),
    );
  }

  /// fx Grid: lines [border] wide through [anchor] and every [size] from it
  /// — or, where [turned], all but those.
  factory LaidPattern.lines(
    (double, double) anchor, {
    required (double, double) size,
    required double border,
    required (double, double) feather,
    required bool turned,
  }) {
    final (wide, high) = _wideEnough(size);
    return LaidPattern._(
      _lines,
      place: anchor,
      apart: (wide, high),
      edges: (
        EdgeTable.bars(border, apart: wide, softness: feather.$1),
        EdgeTable.bars(border, apart: high, softness: feather.$2),
      ),
      turned: turned,
    );
  }

  /// fx Circle: a disc of [radius] about [centre], less one of [hole] where
  /// that is told, each under its own [feather] — or, where [turned], all
  /// but that.
  LaidPattern.disc(
    (double, double) centre, {
    required double radius,
    double? hole,
    ({double outer, double inner}) feather = (outer: 0, inner: 0),
    required bool turned,
  }) : this._(
         _disc,
         place: centre,
         edges: (
           EdgeTable.disc(radius, softness: feather.outer),
           hole == null
               ? EdgeTable.none
               : EdgeTable.disc(hole, softness: feather.inner),
         ),
         turned: turned,
       );

  // What pattern.wgsl's head says of its words.
  static const int _squares = 0;
  static const int _lines = 1;
  static const int _disc = 2;
  static const int _parts = 1024;

  /// [pixels] as the kernel counts them, no farther than its sums hold.
  static int _parted(double pixels) =>
      (pixels * _parts).round().clamp(1 - (1 << 26), (1 << 26) - 1);

  static (double, double) _wideEnough((double, double) size) =>
      (math.max(1, size.$1), math.max(1, size.$2));

  final int _what;

  /// The words from the ninth on.
  final List<int> _geometry;

  /// How much of a pixel the bars across take and those down, or the disc
  /// and its hole.
  final List<EdgeTable> _edges;

  /// It as its kernel reads it, on [paper] — its left, top, right and
  /// bottom —: [colour] laid by the engine's [blend], as much of it as
  /// [share] of 65535.
  List<int> words({
    required int blend,
    required int colour,
    required int share,
    required List<int> paper,
  }) => [
    _what,
    blend,
    colour,
    share,
    ...paper,
    ..._geometry,
    for (final edge in _edges) ...edge.taken,
  ];

  static const int _all = EdgeTable.all;

  /// How much of the pixel at ([x], [y]) it takes, of 65535.
  int takenAt(int x, int y) {
    final [left, top, wide, high, _, _, _, _, turned] = _geometry;
    final (across, down) = (
      x * _parts + _parts ~/ 2 - left,
      y * _parts + _parts ~/ 2 - top,
    );
    final int taken;
    if (_what == _disc) {
      final out = wholeRootOf(across * across + down * down);
      final [disc, hole] = [for (final edge in _edges) edge.at(out)];
      taken = disc - math.min(disc, hole);
    } else {
      final a = _edges.first.at(_fromNearest(across, wide));
      final b = _edges.last.at(_fromNearest(down, high));
      final neither = _both(_all - a, _all - b);
      taken = _what == _lines
          ? _all - neither
          : math.min(_both(a, b) + neither, _all);
    }
    return turned == 0 ? taken : _all - taken;
  }

  /// How far [way] lies from the nearest of bars [apart].
  static int _fromNearest(int way, int apart) {
    final past = way % apart;
    return math.min(past, apart - past);
  }

  /// As much of [a] as [b] of 65535 is, as the engine's `blend_mul`.
  static int _both(int a, int b) {
    final t = a * b + 0x8000;
    return (t + (t >> 16)) >> 16;
  }
}
