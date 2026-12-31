import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show Canvas;

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import 'ants_on_texels.dart';
import 'ants_strip.dart';

/// A LINE'S ANTS AS FAR AS IT HAS COME: the first [length] points of
/// [strip]'s — which may have grown since — and [then], the way on from them
/// that is not the line's for good: back to where an outline began, or to
/// the cursor. [closed] where that ends at the line's first point.
@immutable
final class AntsLine {
  const AntsLine(
    this.strip, {
    required this.length,
    this.then = const [],
    this.closed = false,
  });

  final AntsStrip strip;
  final int length;
  final List<CanvasPoint> then;
  final bool closed;

  /// Drawn as [view] shows it on the app's canvas, [phase] along the march.
  void paint(
    Canvas canvas, {
    required CanvasViewport view,
    required double phase,
    double width = AntsStrip.aPixel,
  }) => strip.paint(
    canvas,
    length: length,
    then: then,
    closed: closed,
    view: view,
    phase: phase,
    width: width,
  );

  /// Laid as it lies [on] a target of the engine's.
  LaidOnTexels laid({required OnTheTarget on}) => strip.onTexels.laid(
    length: length,
    then: then,
    closed: closed,
    on: on,
  );

  @override
  bool operator ==(Object other) =>
      other is AntsLine &&
      other.length == length &&
      other.closed == closed &&
      listEquals(other.then, then) &&
      listEquals(other.strip.line, strip.line);

  @override
  int get hashCode => Object.hash(length, closed, Object.hashAll(then));
}
