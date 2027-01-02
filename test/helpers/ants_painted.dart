import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';

/// Where [painter] draws the ants of its selection: the box round every
/// outline it lays a strip along, as the strip stands on the screen.
///
/// ⚠️The strip itself tells no place of its own, so where it lies is asked of
/// what is up (`Ants.laid`), and how far it is moved of the canvas.
List<Rect> antsPainted(SelectionAntsPainter painter) {
  final canvas = TestRecordingCanvas();
  painter.paint(canvas, const Size(1700, 900));
  final round = <Rect>[];
  var by = Offset.zero;
  final kept = <Offset>[];
  for (final call in canvas.invocations.map((call) => call.invocation)) {
    switch (call.memberName) {
      case #save:
        kept.add(by);
      case #restore:
        by = kept.removeLast();
      case #translate:
        final [x, y] = call.positionalArguments.cast<double>();
        by += Offset(x, y);
      case #drawVertices:
        round.add(_boxOfWhatIsUpIn(painter).shift(by));
    }
  }
  return round;
}

Rect _boxOfWhatIsUpIn(SelectionAntsPainter painter) {
  final (:shape, :told) = painter.committed!;
  final (:turns, squares: _) = told.upOf(shape)!.ants.laid(
    on: (
      view: painter.viewport.copyWith(panX: 0, panY: 0),
      scale: 1,
      corner: (0, 0),
      size: (1700, 900),
    ),
  );
  // A turn is five floats: a place either side of a corner of the outline,
  // as far from it each, and the way along.
  final corners = [
    for (var i = 0; i < turns.length; i += 5)
      Offset(turns[i] + turns[i + 2], turns[i + 1] + turns[i + 3]) / 2,
  ];
  return corners
      .map((at) => Rect.fromPoints(at, at))
      .reduce((one, other) => one.expandToInclude(other));
}

/// [rect], but for what a float loses of it.
Matcher near(Rect rect) => rectMoreOrLessEquals(rect, epsilon: 0.01);
