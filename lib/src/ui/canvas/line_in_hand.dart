import '../../models/canvas_point.dart';
import '../../models/guide_transform.dart';
import 'ants_line.dart';
import 'ants_strip.dart';
import 'outline_in_hand.dart';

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
