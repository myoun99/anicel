import 'dart:typed_data';
import 'dart:ui' as ui;

/// THE STRIP ALONG A LINE, TURN BY TURN, as it is laid: at each place the
/// line turns a corner either side of it, [half] away, and how far along the
/// line that is — what the ants of a line under the hand are drawn in, by the
/// app ([vertices]) and by the engine beneath its window ([floats], a turn as
/// `GpuLines` takes it).
final class StripTurns {
  StripTurns(this.half);

  /// How sharp a turn may be and be joined in a point, as a stroke joins
  /// its own (`Paint.strokeMiterLimit`): past it the turn is cut across.
  static const double miterLimit = 4;

  /// The floats of a turn: the corners' places, x and y each, and the way
  /// along.
  static const int _aTurn = 5;

  final double half;

  Float32List _laid = Float32List(32 * _aTurn);
  int _filled = 0;

  /// How many turns are laid.
  int get length => _filled ~/ _aTurn;

  /// Back to the first [turns] of them.
  void cutTo(int turns) => _filled = turns * _aTurn;

  /// Lays the strip along [points], [from] along the line where they begin,
  /// and says how far along they end — joined to the points [before] and
  /// [beyond] them where there are any.
  double lay(
    List<ui.Offset> points, {
    required ui.Offset? before,
    required ui.Offset? beyond,
    required double from,
  }) {
    var along = from;
    var came = before == null ? null : _wayOf(points.first - before);
    for (var i = 0; i < points.length; i += 1) {
      final at = points[i];
      final next = i + 1 < points.length ? points[i + 1] : beyond;
      final goes = next == null ? null : _wayOf(next - at);
      _turn(at, came ?? goes, goes ?? came, along);
      if (i + 1 < points.length) {
        along += (points[i + 1] - at).distance;
      }
      came = goes ?? came;
    }
    return along;
  }

  /// The way [by] goes, one long — null where it goes nowhere: a point
  /// that stands where the one before it does.
  static ui.Offset? _wayOf(ui.Offset by) {
    final long = by.distance;
    return long == 0 ? null : by / long;
  }

  /// The line turns at [at] from the way it [came] to the way it [goes] —
  /// neither known where it is one point alone, which has no strip.
  void _turn(ui.Offset at, ui.Offset? came, ui.Offset? goes, double along) {
    if (came == null || goes == null) {
      return;
    }
    final side = ui.Offset(-came.dy, came.dx);
    final sideOn = ui.Offset(-goes.dy, goes.dx);
    // The corner stands as far from either side of the turn as the strip
    // is wide: c·side = c·sideOn = 1.
    final both = 1 + side.dx * sideOn.dx + side.dy * sideOn.dy;
    if (both * miterLimit * miterLimit >= 2) {
      _pair(at, (side + sideOn) / both, along);
    } else {
      _pair(at, side, along);
      _pair(at, sideOn, along);
    }
  }

  void _pair(ui.Offset at, ui.Offset aside, double along) {
    final off = aside * half;
    pair(at + off, at - off, along);
  }

  /// Lays a turn: its corner on the [one] side and on the [other], [along]
  /// the line.
  void pair(ui.Offset one, ui.Offset other, double along) {
    if (_filled == _laid.length) {
      _laid = Float32List(_filled * 2)..setAll(0, _laid);
    }
    _laid
      ..[_filled] = one.dx
      ..[_filled + 1] = one.dy
      ..[_filled + 2] = other.dx
      ..[_filled + 3] = other.dy
      ..[_filled + 4] = along;
    _filled += _aTurn;
  }

  /// Goes from the turn laid last to another line's first, whose corner on
  /// the one side is [one], and draws nothing on the way: a turn with no
  /// width at either end of it.
  void leapTo(ui.Offset one) {
    final last = ui.Offset(_laid[_filled - 3], _laid[_filled - 2]);
    pair(last, last, 0);
    pair(one, one, 0);
  }

  /// What is laid, five floats a turn. ⛔Read before more is laid: it is no
  /// copy.
  Float32List get floats => Float32List.sublistView(_laid, 0, _filled);

  /// What is laid as triangles for the app's canvas, the way along the first
  /// axis of what it is drawn with.
  ui.Vertices vertices() {
    final places = Float32List(length * 4);
    final along = Float32List(length * 4);
    for (var turn = 0; turn < length; turn += 1) {
      final (from, to) = (turn * _aTurn, turn * 4);
      places.setRange(to, to + 4, _laid, from);
      along
        ..[to] = _laid[from + 4]
        ..[to + 1] = 0.5
        ..[to + 2] = _laid[from + 4]
        ..[to + 3] = 0.5;
    }
    return ui.Vertices.raw(
      ui.VertexMode.triangleStrip,
      places,
      textureCoordinates: along,
    );
  }
}
