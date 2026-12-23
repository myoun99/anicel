import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/layer.dart';
import '../sliced_value_listenable_builder.dart';
import 'property_lane_model.dart' show PropertyLaneRow;
import 'timeline_frame_geometry.dart';

/// How far along its axis a row BUILDS what it builds block by block — its
/// writing, its marks, its drop places, its sounds — where the axis ends at
/// [axisEnd]: to where the first block standing past that end starts, or
/// past every end where none does. So what is built holds every block the
/// axis shows, and an end that grows short of the next one builds nothing.
///
/// 🚨A TRACK'S ROW STANDS PAST ITS CUT'S END
/// (a-sound-past-the-first-windows-edge-loses-its-words, 2026-12-22): an S
/// row shows, faint, every sound after the cut's. ↩️Each piece was built to
/// the end the axis had when the row was — and nothing builds a row again
/// for an end that grows (a-live-dock-frame-costs-a-whole-draw-Q8, which
/// held that no row stands past it) — so the blocks a wider window, a zoom
/// out or a drag past the end brought stood with no words, no name and no
/// waveform until the cut was left and come back to.
int timelineRowBuiltTo(Layer layer, int axisEnd) =>
    (layer.kind.bandIsInstructionsOnly
        ? layer.instructions.firstKeyAfter(axisEnd - 1)
        : layer.timeline.firstKeyAfter(axisEnd - 1)) ??
    TimelineFrameGeometry.noEnd;

/// [timelineRowBuiltTo], of a lane's band: to its first key at or past
/// [axisEnd].
int timelineLaneBuiltTo(PropertyLaneRow lane, int axisEnd) => lane.keyMarks.keys
    .where((frame) => frame >= axisEnd)
    .fold(TimelineFrameGeometry.noEnd, math.min);

/// What a row builds block by block or key by key: built again when the
/// axis reaches another of them ([reach], [timelineRowBuiltTo] or
/// [timelineLaneBuiltTo] of what it shows) — and by nothing else of the
/// [geometry] it is laid by, which its pieces follow where they are laid and
/// painted.
class TimelineRowBuiltTo extends StatelessWidget {
  const TimelineRowBuiltTo({
    super.key,
    required this.reach,
    required this.geometry,
    required this.builder,
  });

  /// How far the row builds where the axis ends at the frame given.
  final int Function(int axisEnd) reach;
  final TimelineFrameGeometryHandle geometry;
  final Widget Function(BuildContext context, int builtTo) builder;

  @override
  Widget build(BuildContext context) => SlicedListenableBuilder<int>(
    listenable: geometry,
    slice: () => reach(geometry.value.frameEndIndexExclusive),
    builder: builder,
  );
}
