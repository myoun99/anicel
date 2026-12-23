import 'dart:collection';

import '../core/mapped_or_same.dart';
import 'frame.dart';
import 'layer.dart';
import 'timeline_exposure.dart';

/// [layer] with [block] applied to every entry of its timeline and
/// [drawing] to every drawing of its bank — [layer] ITSELF, the same
/// instance, where neither changes one, as a write-time pass owes a row it
/// has nothing to say to ([mappedOrSame], whose contract this is).
///
/// Three passes put something down on a row's blocks and drawings — the
/// marks a row takes none of, the spans that ride no blocks, what a
/// direction row's drawings say — and ask it here.
Layer layerRewritten(
  Layer layer, {
  TimelineExposure Function(TimelineExposure entry)? block,
  Frame Function(Frame frame)? drawing,
}) {
  SplayTreeMap<int, TimelineExposure>? timeline;
  if (block != null) {
    for (final MapEntry(key: start, value: entry) in layer.timeline.entries) {
      final next = block(entry);
      if (!identical(next, entry)) {
        (timeline ??= SplayTreeMap.of(layer.timeline))[start] = next;
      }
    }
  }
  final frames = drawing == null
      ? layer.frames
      : mappedOrSame(layer.frames, drawing);
  return timeline == null && identical(frames, layer.frames)
      ? layer
      : layer.copyWith(timeline: timeline, frames: frames);
}
