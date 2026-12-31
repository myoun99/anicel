import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show Canvas;

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/guide_transform.dart';
import 'ants_on_texels.dart';
import 'ants_strip.dart';
import 'outline_in_hand.dart';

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
    width: AntsStrip.aPixel,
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

/// The lines a hand is drawing: [outlines] that close already — one alone —
/// or, with none, [openTrails] as far as they have come, each run on to the
/// [cursor] where it stands on the canvas, carried as that trail was
/// ([bandEndOf]).
///
/// None of two outlines or more: a guide's copies have one outline between
/// them, which is no line of any of them (`SelectionAntsPainter`).
List<AntsLine> linesInHand({
  required List<OutlineInHand> outlines,
  required List<List<CanvasPoint>> openTrails,
  required List<GuideTransform> trailCarries,
  required CanvasPoint? cursor,
}) => switch (outlines) {
  [final alone] => [alone.ants],
  [] => [
    for (final (i, trail) in openTrails.indexed)
      if (trail.isNotEmpty)
        AntsLine(
          AntsStrip(trail),
          length: trail.length,
          then: [?bandEndOf(i, cursor: cursor, trailCarries: trailCarries)],
        ),
  ],
  _ => const [],
};

/// Where the rubber band off the open trail numbered [trail] ends: the
/// [cursor] for the hand's own, carried as that trail was for a copy
/// ([trailCarries]) — null with no cursor, or for a trail no carry made.
CanvasPoint? bandEndOf(
  int trail, {
  required CanvasPoint? cursor,
  required List<GuideTransform> trailCarries,
}) => switch (cursor) {
  null => null,
  final end when trail == 0 => end,
  final end when trail < trailCarries.length => trailCarries[trail].apply(end),
  _ => null,
};

/// THE LINE IN THE HAND, WHERE THE CANVAS'S PICTURE HAS IT IN IT: what the
/// selection's hand tells the box of the picture seen beneath the window
/// (`PictureUpView.line`), at each point the hand comes by — in no frame of
/// the app's, as a stroke's step is told.
///
/// 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
/// cursor): 「지금 사실상 브러시보다 선택도구의 개미행렬선택이 더 느리거든?
/// 긋는동안? 벡터니까 이게 더 빨라야하고 이건 거의 커서랑 동일한곳에
/// 있을수준으로 빨라야할거같은데」. ↩️The app drew it over the picture in a
/// frame of its own, which the compositor shows a frame after one of the
/// picture's: 🔬on the Surface, 11 ms behind the pen where a brush's line
/// stood 9 (2027-01-01).
final class LineInHand extends ChangeNotifier {
  /// The lines, none while no hand draws one.
  List<AntsLine> get lines => _lines;
  List<AntsLine> _lines = const [];

  /// How far along their march the ants are.
  double get phase => _phase;
  double _phase = 0;

  /// Whether the lines were told since the march's last step.
  bool _movedSince = false;

  /// The hand's lines are [lines] now.
  void isNow(List<AntsLine> lines) {
    if (listEquals(lines, _lines)) {
      return;
    }
    _lines = lines;
    _movedSince = true;
    notifyListeners();
  }

  /// The ants have marched to [phase].
  ///
  /// ⛔Told to nobody where the hand moved the line since the last step: that
  /// drew it, and the next will march it on. A picture drawn between two of
  /// the hand's is one the second waits behind.
  void marchesTo(double phase) {
    _phase = phase;
    if (_lines.isNotEmpty && !_movedSince) {
      notifyListeners();
    }
    _movedSince = false;
  }
}
