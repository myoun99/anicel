/// A PICTURE LAID BETWEEN FOUR CORNERS NO ONE MAP LAYS IT BETWEEN — fx Corner
/// Pin where they cross, or one lies in among the others —: a row at a time,
/// as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/rows.wgsl).
///
/// As a drawn polygon is scan converted (Heckbert, "Fundamentals of Texture
/// Mapping", 1989): a row of canvas pixels is drawn from one side of the
/// shape to the next, and from the third to the fourth; each side runs evenly
/// from its one corner of the picture to its other, and the row evenly from
/// side to side. So two pictures pinned to one side meet along all of it,
/// however either's other corners lie.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Read off After Effects 2027 (검증
/// 2026-12-24, on what-moves-the-pixels-joins-the-fx-list): a row of canvas
/// pixels is drawn from one side of the shape to the next, and from the third
/// to the fourth; each side runs evenly from its one corner of the picture to
/// its other, and the row evenly from side to side.」 It draws so still — a
/// pixel told by its middle now, by its corner then —; what it stands on is
/// told anew since (유저: our own, on published formulas — card
/// effects-made-our-own-way). ⚠️The source has polygons drawn so, and does not
/// say that a shape whose sides cross is best drawn so.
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
    return Uint32List.fromList([
      ...sidesOf(paper),
      halved,
      ...sidesOf(lays),
      for (var row = 0; row < lays.height.round() * taps; row += 1)
        ..._shape.runsAt(lays.top + (row + 0.5) / taps, lays),
    ]);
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
  _Shape(Rect paper, this._corners)
    : _read = [
        (0, 0),
        (paper.width, 0),
        (paper.width, paper.height),
        (0, paper.height),
      ];

  final List<(double, double)> _corners;
  final List<(double, double)> _read;

  /// What the kernel counts a pixel, and one on from another in the picture;
  /// and how many of its pixels it steps at the most from one to the next.
  static const int _parts = 1024;
  static const int _step = 65536;
  static const double _steepest = 16384;

  /// No run: the kernel's six words of one.
  static const List<int> _none = [0, 0, 0, 0, 0, 0];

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
    final (read, last) = (_read[at], _read[next]);
    final part = (y - from.$2) / (to.$2 - from.$2);
    return (
      x: from.$1 + (to.$1 - from.$1) * part,
      u: read.$1 + (last.$1 - read.$1) * part,
      v: read.$2 + (last.$2 - read.$2) * part,
    );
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
  /// holds: the kernel's words.
  List<int> runsAt(double y, Rect lays) {
    final meets = _meetsAt(y);
    return [
      for (var at = 0; at < 4; at += 2)
        ...at < meets.length ? _run(meets[at], meets[at + 1], lays) : _none,
    ];
  }

  static List<int> _run(_Meets from, _Meets to, Rect lays) {
    final begins = math.max(from.x, lays.left);
    final ends = math.min(to.x, lays.right);
    if (ends <= begins) {
      return _none;
    }
    double step(double all) =>
        (all / (to.x - from.x)).clamp(-_steepest, _steepest);
    final (across, down) = (step(to.u - from.u), step(to.v - from.v));
    // Read from where the kernel counts it to begin: a step may be long. It
    // counts a pixel from its corner, there and in the picture: half a pixel
    // off, each way.
    final told = (begins * _parts).round();
    final before = told / _parts - from.x + 0.5;
    return [
      told,
      (ends * _parts).round(),
      ((from.u + across * before - 0.5) * _parts).round(),
      ((from.v + down * before - 0.5) * _parts).round(),
      (across * _step).round(),
      (down * _step).round(),
    ];
  }
}
