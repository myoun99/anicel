/// THE SHAPES fx WARP BENDS A PICTURE TO: each a net of sixteen places the
/// paper is drawn to, four across by four down, and all of it between them as
/// Bernstein has it — one bicubic Bézier patch.
///
/// 📐Each is told by its four edges, and what lies within them by Coons'
/// patch ("Surfaces for Computer-Aided Design of Space Forms", 1967): as far
/// amid one pair of edges, and amid the other, as it lies on the paper. An
/// edge bowed is the cubic nearest an arc of a circle, its handles 4/3 of the
/// tangent of a quarter of its turn (Goldapp, "Approximation of circular arcs
/// by cubic polynomials", 1991). The names are the ones other tools have.
///
/// ⛔NO BEND TURNS ANY OF THE PICTURE OVER, whichever way and on whichever
/// paper: a whole one goes as far as two edges, or two lines of the picture,
/// come to touch, or an edge is half a circle, and no farther
/// (warp_style_test.dart).
library;

import 'dart:math' as math;

import 'turn_trig.dart';

/// The shapes, in the order the fx list has them.
enum WarpStyle {
  arc,
  arcLower,
  arcUpper,
  arch,
  bulge,
  shellLower,
  shellUpper,
  flag,
  wave,
  fish,
  rise,
  fisheye,
  inflate,
  twist,
  squeeze;

  /// The net a paper [width] by [height] is drawn to in this shape, [bend] of
  /// it, −1…1, from the paper's corner — or, [onItsSide], what the paper
  /// lying so would be, set up again.
  WarpNet net(
    double bend, {
    required double width,
    required double height,
    bool onItsSide = false,
  }) => onItsSide
      ? [
          for (final (across, down) in _crosswise(
            _Sheet(height, width).bent(this, bend),
          ))
            (down, across),
        ]
      : _Sheet(width, height).bent(this, bend);
}

typedef WarpPlace = (double x, double y);

/// Sixteen places, four across by four down, a row after another.
typedef WarpNet = List<WarpPlace>;

/// An edge of one: a cubic's four.
typedef _Edge = List<WarpPlace>;

/// [net]'s columns for its rows.
WarpNet _crosswise(WarpNet net) => [
  for (var at = 0; at < 16; at += 1) net[at % 4 * 4 + at ~/ 4],
];

/// [net] tapered: its columns longer or shorter by how far [across] they lie
/// — the last by all of it longer, the first by as much shorter —, each about
/// its own middle, and then its rows by how far [down]: each −1…1.
///
/// 📐Barr's taper ("Global and Local Deformations of Solid Primitives",
/// 1984), of the net and not of what it draws (Sederberg & Parry, "Free-Form
/// Deformation of Solid Geometric Models", 1986).
WarpNet taperedNet(WarpNet net, {required double across, required double down}) {
  final columns = _crosswise(_longerRows(_crosswise(net), across));
  return _longerRows(columns, down);
}

WarpNet _longerRows(WarpNet net, double by) => [
  for (final (at, place) in net.indexed)
    _amid(
      _amid(net[at - at % 4], net[at - at % 4 + 3], 1 / 2),
      place,
      1 + by * (2 * (at ~/ 4) / 3 - 1),
    ),
];

/// As far as [share] of the way from [from] to [to].
WarpPlace _amid(WarpPlace from, WarpPlace to, double share) => (
  from.$1 + (to.$1 - from.$1) * share,
  from.$2 + (to.$2 - from.$2) * share,
);

WarpPlace _off(WarpPlace place, WarpPlace way, double times) =>
    (place.$1 + way.$1 * times, place.$2 + way.$2 * times);

_Edge _straight(WarpPlace from, WarpPlace to) => [
  for (var at = 0; at < 4; at += 1) _amid(from, to, at / 3),
];

/// An arc from [from] to [to], its middle half of [by] of [out] off the
/// straight line: at 1, where [out] is as long as that and stands on it, half
/// a circle.
///
/// 📐[by] is the tangent of a quarter of its turn, which its middle goes by
/// evenly, so no edge asks for a sine.
_Edge _bowed(WarpPlace from, WarpPlace to, WarpPlace out, double by) {
  final along = (1 - by * by) / 3;
  return [
    from,
    _off(_amid(from, to, along), out, 2 / 3 * by),
    _off(_amid(to, from, along), out, 2 / 3 * by),
    to,
  ];
}

/// [by], bowed in over a [chord] with [room] to where it would touch: at 1,
/// as far as that, or as half a circle where there is more of it.
double _inward(double by, double chord, double room) =>
    by * math.min(1, 2 * room / chord);

/// What lies within four edges, each from the left or from above, its sides
/// straight where none are told.
WarpNet _within({
  required _Edge upper,
  required _Edge lower,
  _Edge? left,
  _Edge? right,
}) {
  final first = left ?? _straight(upper.first, lower.first);
  final last = right ?? _straight(upper.last, lower.last);
  return [
    for (var at = 0; at < 16; at += 1)
      _coons(at % 4, at ~/ 4, (upper, lower), (first, last)),
  ];
}

WarpPlace _coons(
  int across,
  int down,
  (_Edge, _Edge) levels,
  (_Edge, _Edge) sides,
) {
  final (upper, lower) = levels;
  final (left, right) = sides;
  final (u, v) = (across / 3, down / 3);
  final between = _amid(upper[across], lower[across], v);
  final aside = _amid(left[down], right[down], u);
  final corners = _amid(
    _amid(upper.first, upper.last, u),
    _amid(lower.first, lower.last, u),
    v,
  );
  return _off(_off(between, aside, 1), corners, -1);
}

/// A paper to bend.
final class _Sheet {
  const _Sheet(this.width, this.height);

  final double width;
  final double height;

  WarpPlace get _upperLeft => (0, 0);
  WarpPlace get _upperRight => (width, 0);
  WarpPlace get _lowerLeft => (0, height);
  WarpPlace get _lowerRight => (width, height);

  WarpNet bent(WarpStyle style, double bend) => switch (style) {
    WarpStyle.arc =>
      bend < 0 ? _overturned(_arc(-bend)) : _arc(bend),
    WarpStyle.arcLower => _within(upper: _upper(0), lower: _lower(bend)),
    WarpStyle.arcUpper => _within(upper: _upper(bend), lower: _lower(0)),
    WarpStyle.arch => _within(
      upper: _upper(bend, room: double.infinity),
      lower: _lower(-bend, room: double.infinity),
    ),
    WarpStyle.bulge => _within(
      upper: _upper(bend, room: height / 2),
      lower: _lower(bend, room: height / 2),
    ),
    WarpStyle.shellLower => _overturned(_shell(bend)),
    WarpStyle.shellUpper => _shell(bend),
    WarpStyle.flag => _waved((_) => height / 2 * bend),
    // As far as its lines come to touch the edges, which stay.
    WarpStyle.wave => _waved((row) => row % 3 == 0 ? 0 : height / 3 * bend),
    WarpStyle.fish => _waved((row) => (2 * row / 3 - 1) * height / 2 * bend),
    WarpStyle.rise => _moved(
      (across, _) => (0, (across < 2 ? height : -height) / 2 * bend),
    ),
    WarpStyle.fisheye => _drawnAtItsMiddle(1 + bend / 2, 0),
    WarpStyle.inflate => _blown(bend, aside: 1),
    WarpStyle.twist => _drawnAtItsMiddle(
      turnCos(90 * bend),
      turnSin(90 * bend),
    ),
    WarpStyle.squeeze => _blown(bend, aside: -1),
  };

  /// The upper edge bowed [by] up, or down, as far as the [room] there is to
  /// where it would touch — the lower one, where none is told.
  _Edge _upper(double by, {double? room}) => _bowed(
    _upperLeft,
    _upperRight,
    (0, -width),
    by < 0 ? _inward(by, width, room ?? height) : by,
  );

  /// The lower one bowed down, or up.
  _Edge _lower(double by, {double? room}) => _bowed(
    _lowerLeft,
    _lowerRight,
    (0, width),
    by < 0 ? _inward(by, width, room ?? height) : by,
  );

  /// The paper bent round a middle under it: its lower edge an arc over its
  /// own width, and its upper one the arc a [height] farther out.
  WarpNet _arc(double bend) =>
      _within(upper: _fannedOut(bend), lower: _lower(-bend, room: width));

  /// The arc a [height] out of the one that stands [bend] bowed on the
  /// paper's lower edge, both of one middle.
  _Edge _fannedOut(double bend) {
    final (:sin, :cos) = _endOf(bend);
    final (left, right) = (
      (-height * sin, height - height * cos),
      (width + height * sin, height - height * cos),
    );
    return _bowed(left, right, (0, left.$1 - right.$1), bend);
  }

  /// How far an edge bowed [by] turns to its end, as that end's sine and
  /// cosine.
  static ({double sin, double cos}) _endOf(double by) =>
      (sin: 2 * by / (1 + by * by), cos: (1 - by * by) / (1 + by * by));

  /// A shell that stands on the paper's lower edge: its upper one fanned out
  /// as an arc's is — or, bent back, drawn in to as little as half its width
  /// and bowed down —, and each corner as square as it was.
  WarpNet _shell(double bend) {
    final by = bend < 0
        ? _inward(bend / 2, width * (1 + bend / 2), height)
        : bend;
    final upper = bend < 0
        ? _bowed(
            (-width / 4 * bend, 0),
            (width + width / 4 * bend, 0),
            (0, -width * (1 + bend / 2)),
            by,
          )
        : _fannedOut(bend);
    final (:sin, :cos) = _endOf(by);
    final reach = height / 3;
    _Edge side(WarpPlace top, WarpPlace foot, double way) => [
      top,
      _off(top, (way * sin, cos), reach),
      _off(foot, (0, -1), reach),
      foot,
    ];
    return _within(
      upper: upper,
      lower: _lower(0),
      left: side(upper.first, _lowerLeft, 1),
      right: side(upper.last, _lowerRight, -1),
    );
  }

  /// Every edge the arc of the oval through the paper's four corners at a
  /// whole [bend], the ones at its sides bowed out by [aside] of what the
  /// other two are.
  WarpNet _blown(double bend, {required double aside}) {
    // The tangent of a quarter of a right angle.
    final by = bend * (math.sqrt2 - 1);
    return _within(
      upper: _bowed(_upperLeft, _upperRight, (0, -height), by),
      lower: _bowed(_lowerLeft, _lowerRight, (0, height), by),
      left: _bowed(_upperLeft, _lowerLeft, (-width, 0), by * aside),
      right: _bowed(_upperRight, _lowerRight, (width, 0), by * aside),
    );
  }

  /// Each row of the net a wave, its first crest [crest] down and its second
  /// as far up.
  WarpNet _waved(double Function(int row) crest) {
    // Of two handles as far one way as the other: 1 / (2 · √3).
    const own = 0.28867513459481287;
    return _moved(
      (across, down) =>
          (0, const [0, 1, -1, 0][across] * crest(down) / own),
    );
  }

  /// The edges as they are, and the picture at its middle [along] as large
  /// and turned by [aside]: a turn's cosine and sine, times how large.
  WarpNet _drawnAtItsMiddle(double along, double aside) {
    // The net's inner four are 3 sixteenths of how the patch goes at its
    // middle, and the twelve round them the rest.
    final (own, turned) = ((along - 13 / 16) * 16 / 3, aside * 16 / 3);
    return _moved((across, down) {
      if (across % 3 == 0 || down % 3 == 0) {
        return (0, 0);
      }
      final (x, y) = (across / 3 - 1 / 2, down / 3 - 1 / 2);
      return (
        ((own - 1) * x - turned * y) * width,
        ((own - 1) * y + turned * x) * height,
      );
    });
  }

  /// The paper as it is, each of the sixteen moved [by] so much.
  WarpNet _moved(WarpPlace Function(int across, int down) by) => [
    for (var at = 0; at < 16; at += 1)
      _off(
        (at % 4 / 3 * width, at ~/ 4 / 3 * height),
        by(at % 4, at ~/ 4),
        1,
      ),
  ];

  /// [net] upside down on the paper.
  WarpNet _overturned(WarpNet net) => [
    for (var at = 0; at < 16; at += 1)
      switch (net[(3 - at ~/ 4) * 4 + at % 4]) {
        (final x, final y) => (x, height - y),
      },
  ];
}
