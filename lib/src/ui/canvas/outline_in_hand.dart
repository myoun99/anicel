import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/rendering.dart';

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/guide_transform.dart';
import '../../services/canvas_selection_shape.dart';
import 'ants_strip.dart';
import 'canvas_viewport_offset.dart';

/// A CLOSED OUTLINE UNDER THE HAND, as far as it has come: what the release
/// lands, cut at the pasteboard's wall by the same law (I-23,
/// [OutlineAtAWall]) — the box shapes' made whole at each move ([of]), the
/// lasso's grown by the points it has come by ([OutlineGrowing]).
@immutable
final class OutlineInHand {
  const OutlineInHand._(this._line, this._length, this._back, this._strip);

  /// [shape] cut at [wall] — null where nothing of it is left inside.
  static OutlineInHand? of(CanvasSelectionShape shape, Rect wall) {
    final cut = shape.clippedTo(wall)?.points;
    return cut == null
        ? null
        : OutlineInHand._(cut, cut.length, const [], AntsStrip());
  }

  /// The points it goes through from where it began: the first [_length]
  /// of [_line], which may have grown since, and [_back] to there.
  final List<CanvasPoint> _line;
  final int _length;
  final List<CanvasPoint> _back;

  /// [_line], laid.
  final AntsStrip _strip;

  /// Its corners, in order.
  List<CanvasPoint> get points => [..._line.take(_length), ..._back];

  /// Draws its ants as [view] shows it, [phase] along their march.
  void paint(
    Canvas canvas, {
    required CanvasViewport view,
    required double phase,
    double width = 1,
  }) => _strip.paint(
    canvas,
    line: _line,
    length: _length,
    on: [
      for (final point in _back) view.canvasToViewportOffset(point),
      view.canvasToViewportOffset(_line.first),
    ],
    closed: true,
    view: view,
    phase: phase,
    width: width,
  );

  /// Its inside as [view] shows it, by the even-odd rule a selection's is
  /// read by ([CanvasSelectionShape.containsPoint]).
  Path inside(CanvasViewport view) => Path()
    ..fillType = PathFillType.evenOdd
    ..addPolygon([
      for (final point in points) view.canvasToViewportOffset(point),
    ], true);

  @override
  bool operator ==(Object other) =>
      other is OutlineInHand &&
      other._length == _length &&
      listEquals(other._back, _back) &&
      listEquals(other._line, _line);

  @override
  int get hashCode => Object.hash(_length, Object.hashAll(_back));
}

/// THE OUTLINE A LASSO DRAWS, AS IT GROWS — one copy of it, carried as a
/// symmetry guide carries it.
///
/// A point the lasso comes by costs what one point costs: it is carried,
/// cut at the wall and laid for the ants, and what stood before it stands.
/// ↩️Every move made the copies, the cut and the ants of the whole trail
/// again.
final class OutlineGrowing {
  OutlineGrowing({required this.carry, required this.wall})
    : _cut = OutlineAtAWall(wall);

  final GuideTransform carry;
  final Rect wall;

  final OutlineAtAWall _cut;
  final AntsStrip _strip = AntsStrip();

  /// How many of the trail's points have been taken in.
  int _taken = 0;

  /// The outline of [trail] — the one it was handed before, grown — or null
  /// where nothing of it is inside the wall.
  OutlineInHand? grownTo(List<CanvasPoint> trail) {
    for (; _taken < trail.length; _taken += 1) {
      _cut.add(carry.apply(trail[_taken]));
    }
    final line = _cut.kept;
    final back = _cut.wayBack();
    return back == null
        ? null
        : OutlineInHand._(line, line.length, back, _strip);
  }
}
