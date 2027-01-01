import 'dart:math' as math;
import 'dart:typed_data';

/// The grid every drawing is made on: 24 units a side, as Material's are.
const int drawnOn = 24;

/// One mark of a drawing, flattened to lines: filled between them, or drawn
/// along them with a round pen [width] wide.
class Mark {
  Mark.filled(this.lines, {this.evenOdd = false}) : width = null;
  Mark.stroked(this.lines, double this.width) : evenOdd = false;

  final List<List<math.Point<double>>> lines;
  final double? width;
  final bool evenOdd;
}

/// What some marks cover, as how far each point of a fine grid over the
/// drawing lies from their edge — less than nothing inside.
///
/// ★WHY NOT THE OUTLINES THEMSELVES. A font wants the outline of the whole,
/// and strokes that cross, rings, and one shape cut out of another each need
/// their outlines joined. Distances join by taking the lesser of two and cut
/// by taking the greater, and the line where they come to nothing is the
/// outline of whatever came of it.
class Shape {
  Shape()
    : _far = Float64List(_across * _across)
        ..fillRange(0, _across * _across, _reach);

  /// How many steps of the grid a unit of the drawing is.
  static const int _steps = 40;

  /// The grid goes a unit past the drawing's box on every side.
  static const int _across = (drawnOn + 2) * _steps + 1;

  /// Farther than this from every edge is all the same.
  static const double _reach = 1;

  final Float64List _far;

  bool get isEmpty => _far.every((far) => far > 0);

  /// Whether the point ([x], [y]) of the drawing is covered.
  bool holds(double x, double y) =>
      _far[_stepAt(y, (at) => at.round()) * _across +
          _stepAt(x, (at) => at.round())] <
      0;

  void add(Mark mark) {
    final marked = _farFrom(mark);
    for (var i = 0; i < _far.length; i += 1) {
      _far[i] = math.min(_far[i], marked[i]);
    }
  }

  void cut(Mark mark) => _cut(_farFrom(mark));

  void cutBy(Shape other) => _cut(other._far);

  void _cut(Float64List away) {
    for (var i = 0; i < _far.length; i += 1) {
      _far[i] = math.max(_far[i], -away[i]);
    }
  }

  static double _at(int step) => step / _steps - 1;
  static int _stepAt(double at, int Function(double) round) =>
      round((at + 1) * _steps).clamp(0, _across - 1);

  static Float64List _farFrom(Mark mark) {
    final pen = (mark.width ?? 0) / 2;
    final far = Float64List(_across * _across)
      ..fillRange(0, _across * _across, pen + _reach);
    for (final line in mark.lines) {
      if (line.length == 1) {
        _nearer(far, line.single, line.single, pen + _reach);
      }
      for (var i = 1; i < line.length; i += 1) {
        _nearer(far, line[i - 1], line[i], pen + _reach);
      }
    }
    final filled = mark.width == null;
    for (var y = 0; y < _across; y += 1) {
      final crossings = filled ? _crossings(mark, _at(y)) : const <(double, int)>[];
      var next = 0;
      var winding = 0;
      for (var x = 0; x < _across; x += 1) {
        while (next < crossings.length && crossings[next].$1 <= _at(x)) {
          winding += mark.evenOdd ? 1 : crossings[next].$2;
          next += 1;
        }
        final inside = mark.evenOdd ? winding.isOdd : winding != 0;
        final i = y * _across + x;
        far[i] = filled ? (inside ? -far[i] : far[i]) : far[i] - pen;
      }
    }
    return far;
  }

  static void _nearer(
    Float64List far,
    math.Point<double> from,
    math.Point<double> to,
    double reach,
  ) {
    final way = to - from;
    final long = way.x * way.x + way.y * way.y;
    final right = _stepAt(math.max(from.x, to.x) + reach, (at) => at.ceil());
    final foot = _stepAt(math.max(from.y, to.y) + reach, (at) => at.ceil());
    for (
      var y = _stepAt(math.min(from.y, to.y) - reach, (at) => at.floor());
      y <= foot;
      y += 1
    ) {
      for (
        var x = _stepAt(math.min(from.x, to.x) - reach, (at) => at.floor());
        x <= right;
        x += 1
      ) {
        final dx = _at(x) - from.x;
        final dy = _at(y) - from.y;
        final along = long == 0
            ? 0.0
            : ((dx * way.x + dy * way.y) / long).clamp(0.0, 1.0);
        final offX = dx - along * way.x;
        final offY = dy - along * way.y;
        final i = y * _across + x;
        far[i] = math.min(far[i], math.sqrt(offX * offX + offY * offY));
      }
    }
  }

  /// Where [mark]'s lines cross the level [y], and which way each goes.
  static List<(double, int)> _crossings(Mark mark, double y) => [
    for (final line in mark.lines)
      for (var i = 0; i < line.length; i += 1)
        if ((line[i], line[(i + 1) % line.length]) case (final a, final b)
            when (a.y <= y) != (b.y <= y))
          (a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x), a.y < b.y ? 1 : -1),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  /// The outlines, what is inside always on the same hand of them — so a
  /// hole goes the other way round than what it is in.
  List<List<math.Point<double>>> outlines() {
    // Each cell's piece of the outline, by the grid's edge it enters at.
    final onward = <int, int>{};
    final where = <int, math.Point<double>>{};
    int across(int x, int y) => 2 * (y * _across + x);
    int down(int x, int y) => across(x, y) + 1;
    for (var y = 0; y + 1 < _across; y += 1) {
      for (var x = 0; x + 1 < _across; x += 1) {
        final i = y * _across + x;
        final corners = [
          _far[i],
          _far[i + 1],
          _far[i + _across + 1],
          _far[i + _across],
        ];
        final inside = [for (final far in corners) far < 0];
        if (inside.every((it) => it) || !inside.contains(true)) {
          continue;
        }
        // The cell's sides, clockwise from the top, each with the corner it
        // starts from: the outline comes in where the inside ends and goes
        // out where it begins, going round.
        final sides = [
          across(x, y),
          down(x + 1, y),
          across(x, y + 1),
          down(x, y),
        ];
        const starts = [(0, 0), (1, 0), (1, 1), (0, 1)];
        const ways = [(1, 0), (0, 1), (-1, 0), (0, -1)];
        for (var side = 0; side < 4; side += 1) {
          final next = (side + 1) % 4;
          if (inside[side] == inside[next]) {
            continue;
          }
          final share = corners[side] / (corners[side] - corners[next]);
          where[sides[side]] = math.Point(
            _at(x) + (starts[side].$1 + ways[side].$1 * share) / _steps,
            _at(y) + (starts[side].$2 + ways[side].$2 * share) / _steps,
          );
          if (inside[side]) {
            // Out of the inside here: the piece goes to the nearest way back
            // in — which keeps two that touch at a corner apart.
            var back = next;
            while (inside[back] || !inside[(back + 1) % 4]) {
              back = (back + 1) % 4;
            }
            onward[sides[side]] = sides[back];
          }
        }
      }
    }
    final lines = <List<math.Point<double>>>[];
    while (onward.isNotEmpty) {
      final line = <math.Point<double>>[];
      for (
        int? at = onward.keys.first;
        at != null && onward.containsKey(at);
        at = onward.remove(at)
      ) {
        line.add(where[at]!);
      }
      lines.add(_fewer(line));
    }
    return [
      for (final line in lines)
        if (line.length > 2) line,
    ];
  }

  /// How far a dropped point may lie from the line that is left: a hundredth
  /// of a pixel on an icon 40 wide.
  static const double _slack = 0.006;

  static List<math.Point<double>> _fewer(List<math.Point<double>> ring) {
    // Two points far apart part the ring; each half is thinned as a line.
    var far = 0;
    for (var i = 1; i < ring.length; i += 1) {
      if (ring[i].squaredDistanceTo(ring.first) >
          ring[far].squaredDistanceTo(ring.first)) {
        far = i;
      }
    }
    final kept = <int>{0, far};
    void thin(int from, int to) {
      var most = _slack;
      int? at;
      final a = ring[from];
      final b = ring[to % ring.length];
      final way = b - a;
      final long = way.magnitude;
      for (var i = from + 1; i < to; i += 1) {
        final gone = ring[i] - a;
        final off = long == 0
            ? gone.magnitude
            : (gone.x * way.y - gone.y * way.x).abs() / long;
        if (off > most) {
          most = off;
          at = i;
        }
      }
      if (at != null) {
        kept.add(at);
        thin(from, at);
        thin(at, to);
      }
    }

    thin(0, far);
    thin(far, ring.length);
    return [for (final i in kept.toList()..sort()) ring[i]];
  }
}
