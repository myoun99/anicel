import 'dart:typed_data' show Float32List;
import 'dart:ui' show Offset;

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import 'canvas_viewport_offset.dart';
import 'squares_met.dart';
import 'strip_turns.dart';

/// Where a target of the engine's shows the canvas: through [view], at
/// [scale] texels a logical pixel, the view's corner on its texel [corner],
/// on [size] texels.
typedef OnTheTarget = ({
  CanvasViewport view,
  double scale,
  (int, int) corner,
  (int, int) size,
});

/// A line's strip on a target, its turns as `GpuLines` takes them — ⛔read
/// before the line is laid again — and the squares it lies on.
typedef LaidOnTexels = ({Float32List turns, List<SquaresMet> squares});

/// THE ANTS OF A LINE UNDER THE HAND ON THE ENGINE'S TEXELS, LAID ONCE WHERE
/// THE LINE HAS BEEN, as `AntsStrip` lays them for the app's canvas: a point
/// that has another after it stands, and what is past the last of those is
/// laid at each show.
final class AntsOnTexels {
  AntsOnTexels(this.line, {required this.width});

  /// How many points have been laid on texels, by every line.
  static int debugLaid = 0;

  /// The line, which may have grown since it was laid.
  final List<CanvasPoint> line;

  /// How wide its strip is, in logical pixels.
  final double width;

  OnTheTarget? _on;
  late StripTurns _strip;

  /// What stands: how many of the line's points and of the strip's turns, the
  /// place of the last of the points and how far along it is, and where they
  /// lie.
  int _points = 0;
  int _turns = 0;
  Offset _last = Offset.zero;
  double _along = 0;
  late SquaresMet _squares;

  /// Half of a strip [width] logical pixels wide on the engine's texels,
  /// [scale] of them to one: half a texel past its edge, for the edge to
  /// cover a texel in part.
  static double halfOf(double width, double scale) => width * scale / 2 + 0.5;

  /// How far a strip [half] wide reaches off its line: to the point of the
  /// sharpest turn joined in one.
  static double _reachOf(double half) => StripTurns.miterLimit * half + 1;

  /// The first [length] points of the line and [then], the way on from them,
  /// as the strip of them lies [on] a target — [closed] where that ends at
  /// the line's first point.
  LaidOnTexels laid({
    required int length,
    required List<CanvasPoint> then,
    required bool closed,
    required OnTheTarget on,
  }) {
    final half = halfOf(width, on.scale);
    if (on != _on || half != _strip.half || length <= _points) {
      _on = on;
      _strip = StripTurns(half);
      _squares = SquaresMet(on.size);
      _points = _turns = 0;
      _along = 0;
    }
    Offset place(CanvasPoint point) {
      final at = on.view.canvasToViewportOffset(point) * on.scale;
      return at.translate(on.corner.$1.toDouble(), on.corner.$2.toDouble());
    }

    _strip.cutTo(_turns);
    final reach = _reachOf(half);
    if (_points < length - 1) {
      final points = [
        for (var at = _points; at < length - 1; at += 1) place(line[at]),
      ];
      _lay(points, beyond: place(line[length - 1]));
      _meet(_squares, [if (_points > 0) _last, ...points], reach);
      _points = length - 1;
      _turns = _strip.length;
      _last = points.last;
    }
    final end = [for (final point in line.getRange(_points, length)) place(point)];
    final past = [...end, for (final point in then) place(point)];
    final squares = SquaresMet(on.size);
    if (past.isNotEmpty) {
      final along = _along;
      _lay(past, beyond: closed ? place(line[1]) : null);
      _along = along;
      _meet(squares, [if (_points > 0) _last, ...past], reach);
    }
    return (turns: _strip.floats, squares: [_squares, squares]);
  }

  /// Lays [points], which come after the last that stands, and goes along to
  /// the last of them.
  void _lay(List<Offset> points, {required Offset? beyond}) {
    debugLaid += points.length;
    final before = _points == 0 ? null : _last;
    _along = _strip.lay(
      points,
      before: before,
      beyond: beyond,
      from: before == null ? 0 : _along + (points.first - before).distance,
    );
  }

  static void _meet(SquaresMet squares, List<Offset> places, double reach) {
    for (var at = 1; at < places.length; at += 1) {
      squares.meet(places[at - 1], places[at], reach);
    }
  }
}
