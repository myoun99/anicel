import 'dart:ui' show Offset, Size;

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/effect_handle.dart';
import '../../services/effect_handle_places.dart';
import '../widgets/handle_mark.dart';
import 'box_chrome.dart' show boxCrossFootprint;
import 'canvas_viewport_offset.dart';
import 'marks_kept_apart.dart';
import 'row_transform_box.dart' show RowBoxGuide;

/// One mark a value is carried by: what [valuesAt] a point of the canvas its
/// values are. Asked on as the hand goes, so a turn past half goes on round.
typedef EffectMarkCarried = ({
  HandleMarkShape shape,
  CanvasPoint at,
  Offset aside,
  Map<String, double> Function(CanvasPoint onCanvas) valuesAt,
});

/// AN EFFECT'S MARKS AS THE CANVAS SHOWS THEM ([EffectHandlePlaces] on the
/// row's paper, the row laid where it is) — of value [lane] alone, where one
/// is stood on.
class EffectMarksShown {
  EffectMarksShown(
    this._places, {
    required this.lane,
    required this.toCanvas,
    required this.fromCanvas,
  });

  final EffectHandlePlaces _places;
  final String? lane;

  /// A point of the row's paper on the canvas, and back.
  final CanvasPoint Function(CanvasPoint point) toCanvas;
  final CanvasPoint Function(CanvasPoint point) fromCanvas;

  late final List<EffectHandlePlace> _shown = _places.shown(lane: lane);

  /// The point each cross places, by its id.
  List<({String id, CanvasPoint at})> get points => [
    for (final (:handle, :at, from: _, past: _) in _shown)
      if (handle.mark == EffectMark.point)
        (id: handle.value!, at: toCanvas(at!)),
  ];

  /// Where the first of them stands.
  CanvasPoint get first => switch (_shown.firstOrNull?.at) {
    final at? => toCanvas(at),
    null => CanvasPoint(x: 0, y: 0),
  };

  /// The marks that carry lengths and angles, as [viewport] draws them: the
  /// crosses keep their places, and of two that meet the later gives its way
  /// ([marksKeptApart]).
  List<EffectMarkCarried> carried(CanvasViewport viewport) {
    final crosses = [
      for (final (id: _, :at) in points)
        boxCrossFootprint(viewport.canvasToViewportOffset(at)),
    ];
    final marks = [
      for (final place in _shown)
        if (_shapeOf(place.handle.mark) case final shape?)
          (shape: shape, place: place),
    ];
    final aside = marksKeptApart([
      for (final cross in crosses)
        (at: cross.center, size: cross.size, gives: Offset.zero),
      for (final (:shape, :place) in marks)
        _takenOnScreen(shape, place, viewport),
    ]).skip(crosses.length).toList();
    return [
      for (final (index, (:shape, :place)) in marks.indexed)
        (
          shape: shape,
          at: toCanvas(place.at!),
          aside: aside[index],
          valuesAt: _valuesAlong(place.handle),
        ),
    ];
  }

  /// The lines beside them.
  List<RowBoxGuide> get guides => [
    for (final (:line, :closed, :dashed, handle: _) in _places.guides(
      lane: lane,
    ))
      (
        line: [for (final at in line) toCanvas(at)],
        closed: closed,
        dashed: dashed,
      ),
  ];

  ({Offset at, Size size, Offset gives}) _takenOnScreen(
    HandleMarkShape shape,
    EffectHandlePlace place,
    CanvasViewport viewport,
  ) {
    Offset onScreen(CanvasPoint point) =>
        viewport.canvasToViewportOffset(toCanvas(point));
    final at = onScreen(place.at!);
    final step = onScreen(place.past!) - at;
    return (
      at: at,
      size: shape.sizeOf(handleGrabSide),
      gives: step.distance == 0 ? Offset.zero : step / step.distance,
    );
  }

  /// What [handle]'s values are as its mark is carried, a drag's points in
  /// their order.
  Map<String, double> Function(CanvasPoint onCanvas) _valuesAlong(
    EffectHandle handle,
  ) {
    double? turned;
    return (onCanvas) {
      final values = _places.carried(
        handle,
        fromCanvas(onCanvas),
        turned: turned,
      );
      turned = values[handle.turn];
      return values;
    };
  }

  /// What each mark that stands by a way and a distance is drawn as; null
  /// for the rest, which are no handle of the box's.
  static HandleMarkShape? _shapeOf(EffectMark mark) => switch (mark) {
    EffectMark.size => HandleMarkShape.square,
    EffectMark.arm => HandleMarkShape.disc,
    EffectMark.ring => HandleMarkShape.diamond,
    EffectMark.lift => HandleMarkShape.pill,
    EffectMark.corner => HandleMarkShape.dotted,
    EffectMark.point ||
    EffectMark.bar ||
    EffectMark.swatch ||
    EffectMark.pick => null,
  };
}
