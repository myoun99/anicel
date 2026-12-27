/// A PICTURE LAID BETWEEN FOUR CORNERS NO ONE MAP LAYS IT BETWEEN — fx Corner
/// Pin where they cross, or one lies in among the others —: a row at a time,
/// as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/rows.wgsl).
///
/// Where in the picture a pixel is read from is told by the mean value
/// coordinates of its middle (Hormann and Floater, "Mean value coordinates
/// for arbitrary planar polygons", 2006, who warp pictures by them): how much
/// each corner counts for one inside the shape, however that is dented or
/// crossed. Along a side they run evenly from its one corner to its other, so
/// two pictures pinned to one side meet along all of it, however either's
/// other corners lie; within they have no crease, and a shape turned round is
/// drawn as it was, turned.
///
/// ↩️Each row evenly from the side it begins at to the one it ends at till
/// 2026-12-28, as a polygon is scan converted: the same corners turned a
/// quarter round were drawn otherwise. Till the 26th it said here: 「🔬Read
/// off After Effects 2027 (검증 2026-12-24, on what-moves-the-pixels-joins-
/// the-fx-list): a row of canvas pixels is drawn from one side of the shape
/// to the next, and from the third to the fourth; each side runs evenly from
/// its one corner of the picture to its other, and the row evenly from side
/// to side.」 (🗣️유저 12-28, card effects-made-our-own-way-Q1: each such spot
/// anew.)
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'place_law.dart';
import 'point_bounds.dart';

/// Where a row meets a side of the shape: how far across, and where in the
/// picture that is, from its corner.
typedef _Meets = ({double x, double u, double v});

final class PictureByRows implements PlaceLaw {
  /// [paper]'s picture between [corners], round from its upper left.
  PictureByRows(this.paper, List<(double, double)> corners)
    : lays = somethingOf(
        wholePixelsOver(
          pointsBounds([for (final (x, y) in corners) Offset(x, y)]),
        ).intersect(widestPasteboardOf(paper)),
        paper,
      ),
      _shape = _Shape(paper, corners);

  /// Whether one map lays a picture between [corners]: the shape turns the
  /// same way at each.
  static bool oneMapLays(List<(double, double)> corners) {
    final turns = [
      for (var at = 0; at < 4; at += 1)
        _turnAt(corners[at], corners[(at + 1) % 4], corners[(at + 2) % 4]),
    ];
    return turns.every((turn) => turn > 0) || turns.every((turn) => turn < 0);
  }

  static double _turnAt(
    (double, double) from,
    (double, double) at,
    (double, double) to,
  ) =>
      (at.$1 - from.$1) * (to.$2 - at.$2) - (at.$2 - from.$2) * (to.$1 - at.$1);

  /// The paper, on whole pixels.
  final Rect paper;

  /// The pixels it lays, whole ones; every other is nothing.
  final Rect lays;

  final _Shape _shape;

  @override
  PlaceLawKind get kind => PlaceLawKind.rows;

  @override
  late final Uint32List words = _laid();

  Uint32List _laid() {
    final halved = _halvings();
    final taps = 1 << halved;
    final spans = _spans();
    return Uint32List.fromList([
      ...sidesOf(paper),
      halved,
      spans,
      ...sidesOf(lays),
      for (var row = 0; row < lays.height.round() * taps; row += 1)
        ..._shape.runsAt(lays.top + (row + 0.5) / taps, lays, 1 << spans),
    ]);
  }

  /// How often a run is halved into the spans it is told by: as long as
  /// four pixels of the widest, or a 64th of it.
  ///
  /// 🔬Two hundred shapes of four corners anywhere on a paper of 1920 by
  /// 1080, read between the ends of 64 spans a run (2026-12-28): a hundredth
  /// of a canvas pixel off in the mean, and over one only next to a corner a
  /// run all but touches.
  int _spans() {
    var spans = 0;
    while (spans < 6 && lays.width > 4 << spans) {
      spans += 1;
    }
    return spans;
  }

  /// How often a pixel is halved, by how much smaller the picture is laid —
  /// once a pixel takes in one and a half of the picture's, across and down
  /// — as the one map's kernel does by the pixel (placed.wgsl).
  int _halvings() {
    var laid = 0.0;
    for (var y = lays.top; y < lays.bottom; y += 1) {
      laid += _shape.widthAt(y + 0.5);
    }
    final wide = math.sqrt(paper.width * paper.height / math.max(laid, 1));
    return [1.5, 3, 6].where((most) => wide > most).length;
  }

  /// A pixel of the paper may show anywhere in the shape.
  @override
  Rect past(Rect drawn) =>
      drawn.overlaps(paper) ? boxRound(drawn, lays) : drawn;

  /// And one of that is of any of the paper's.
  @override
  Rect takes(Rect shows) =>
      shows.overlaps(lays) ? boxRound(shows, paper) : shows;
}

/// The four sides, each from one corner of the picture to the next.
final class _Shape {
  _Shape(this._paper, this._corners)
    : _read = [
        (0, 0),
        (_paper.width, 0),
        (_paper.width, _paper.height),
        (0, _paper.height),
      ];

  final Rect _paper;
  final List<(double, double)> _corners;
  final List<(double, double)> _read;

  /// What the kernel counts a pixel, and a span of a run.
  static const int _parts = 1024;
  static const int _span = 0x800000000;

  /// Where the row at [y] meets the sides, left to right: two and two.
  List<_Meets> _meetsAt(double y) => [
    for (var at = 0; at < 4; at += 1)
      if (_crosses(at, y)) _meet(at, y),
  ]..sort((one, other) => one.x.compareTo(other.x));

  bool _crosses(int at, double y) {
    final (from, to) = (_corners[at].$2, _corners[(at + 1) % 4].$2);
    return (from <= y) != (to <= y);
  }

  _Meets _meet(int at, double y) {
    final next = (at + 1) % 4;
    final (from, to) = (_corners[at], _corners[next]);
    final part = (y - from.$2) / (to.$2 - from.$2);
    final (u, v) = _between(at, part);
    return (x: from.$1 + (to.$1 - from.$1) * part, u: u, v: v);
  }

  /// How much of the row at [y] is drawn, in pixels.
  double widthAt(double y) {
    final meets = _meetsAt(y);
    return [
      for (var at = 0; at < meets.length; at += 2)
        meets[at + 1].x - meets[at].x,
    ].fold(0, (all, wide) => all + wide);
  }

  /// The two runs the row at [y] is drawn in, no more of either than [lays]
  /// holds, each told by so many [spans]: the kernel's words.
  List<int> runsAt(double y, Rect lays, int spans) {
    final meets = _meetsAt(y);
    return [
      for (var at = 0; at < 4; at += 2)
        ...at < meets.length
            ? _run(meets[at], meets[at + 1], y, lays, spans)
            : _none(spans),
    ];
  }

  /// No run of so many [spans].
  static List<int> _none(int spans) => List.filled(3 + 2 * (spans + 1), 0);

  List<int> _run(_Meets from, _Meets to, double y, Rect lays, int spans) {
    final begins = (math.max(from.x, lays.left) * _parts).round();
    final ends = (math.min(to.x, lays.right) * _parts).round();
    if (ends <= begins) {
      return _none(spans);
    }
    // Spans less than a pixel in all are more than the kernel counts.
    final wide = math.max(ends - begins, _parts);
    return [
      begins,
      ends,
      (spans * _span / wide).round(),
      for (var at = 0; at <= spans; at += 1)
        ..._place(from, to, begins / _parts + at * wide / spans / _parts, y),
    ];
  }

  /// Where ([x], [y]), on the row from side to side, is read from as the
  /// kernel counts it — a pixel by its corner: the side's own place at one
  /// and past it.
  List<int> _place(_Meets from, _Meets to, double x, double y) {
    final (u, v) = x <= from.x
        ? (from.u, from.v)
        : x >= to.x
        ? (to.u, to.v)
        : _inside(x, y);
    return [
      ((u - 0.5) * _parts).round(),
      ((v - 0.5) * _parts).round(),
    ];
  }

  /// Where in the picture ([x], [y]) inside the shape is, by the mean value
  /// coordinates of it: each corner counts by the tangents of half the angles
  /// it makes with the one before it and the one after, over how far off it
  /// lies.
  (double, double) _inside(double x, double y) {
    for (var at = 0; at < 4; at += 1) {
      final (across, down) = (_corners[at].$1 - x, _corners[at].$2 - y);
      _across[at] = across;
      _down[at] = down;
      _off[at] = math.sqrt(across * across + down * down);
      if (_off[at] == 0) {
        return _read[at];
      }
    }
    for (var at = 0; at < 4; at += 1) {
      final next = (at + 1) & 3;
      final cross = _across[at] * _down[next] - _down[at] * _across[next];
      final along = _across[at] * _across[next] + _down[at] * _down[next];
      final both = _off[at] * _off[next];
      if (cross == 0 && along < 0) {
        return _between(at, _off[at] / (_off[at] + _off[next]));
      }
      // The one of its two forms that loses nothing at such an angle.
      _half[at] = along > 0 ? cross / (both + along) : (both - along) / cross;
    }
    var (all, u, v) = (0.0, 0.0, 0.0);
    for (var at = 0; at < 4; at += 1) {
      final counts = (_half[(at + 3) & 3] + _half[at]) / _off[at];
      all += counts;
      u += counts * _read[at].$1;
      v += counts * _read[at].$2;
    }
    return (
      (u / all).clamp(0.0, _paper.width),
      (v / all).clamp(0.0, _paper.height),
    );
  }

  /// What [_inside] works in, by the corner: how far off it lies, across,
  /// down and straight, and the tangent of half the angle to the next.
  final Float64List _across = Float64List(4);
  final Float64List _down = Float64List(4);
  final Float64List _off = Float64List(4);
  final Float64List _half = Float64List(4);

  /// Where the picture is [part] of the way along the side from corner [at].
  (double, double) _between(int at, double part) {
    final (from, to) = (_read[at], _read[(at + 1) & 3]);
    return (
      from.$1 + (to.$1 - from.$1) * part,
      from.$2 + (to.$2 - from.$2) * part,
    );
  }
}
