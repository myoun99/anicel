import 'package:flutter/widgets.dart';

import '../../models/canvas_point.dart';
import 'interactive_brush_edit_canvas_view.dart'
    show FillGradientInHand, GradientLine;

/// The gradient in hand of a canvas panel, over content that hosts views of
/// its own — a sheet's windows: what a fill there runs to, and the panel's
/// one line it is dragged along ([line], in the panel's canvas), with the
/// way between that canvas and the screen.
class ContentGradientScope extends InheritedWidget {
  const ContentGradientScope({
    super.key,
    required this.inHand,
    required this.line,
    required this.canvasAt,
    required this.globalAt,
    required super.child,
  });

  final ValueGetter<FillGradientInHand>? inHand;
  final GradientLine line;
  final CanvasPoint Function(Offset global) canvasAt;
  final Offset Function(CanvasPoint point) globalAt;

  static ContentGradientScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ContentGradientScope>();

  /// Told of a colour to run to coming or going alone: the rest is asked as
  /// it is used.
  @override
  bool updateShouldNotify(ContentGradientScope oldWidget) =>
      (inHand == null) != (oldWidget.inHand == null) ||
      !identical(line, oldWidget.line);
}

/// [ContentGradientScope]'s line as a view of the content drags it: its
/// ends on the cel that view draws, [global] and [onTheCel] the way there.
final class ContentGradientLine implements GradientLine {
  const ContentGradientLine(
    this._scope, {
    required this.global,
    required this.onTheCel,
  });

  final ContentGradientScope _scope;
  final Offset Function(CanvasPoint point) global;
  final CanvasPoint? Function(Offset global) onTheCel;

  CanvasPoint _onTheCanvas(CanvasPoint point) =>
      _scope.canvasAt(global(point));

  @override
  CanvasPoint endOf(
    CanvasPoint from,
    CanvasPoint hand, {
    required int pointer,
  }) =>
      onTheCel(
        _scope.globalAt(
          _scope.line.endOf(
            _onTheCanvas(from),
            _onTheCanvas(hand),
            pointer: pointer,
          ),
        ),
      ) ??
      hand;

  @override
  void show(({CanvasPoint from, CanvasPoint to})? drag) => _scope.line.show(
    drag == null
        ? null
        : (from: _onTheCanvas(drag.from), to: _onTheCanvas(drag.to)),
  );
}
