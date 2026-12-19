import 'dart:collection';

import '../../models/camera_instruction.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/timeline_exposure.dart';
import '../../models/timeline_repeat.dart' show ghostFreeTimeline;

/// [row], a direction row, saying [spans] and nothing it said — what a
/// sheet's camerawork column leaves it ([readCameraworks]).
///
/// A block the sheet has as it is stays as it is, and one that moved or
/// changed length takes its drawing along. A new one that says what a
/// drawing of the row says shows that drawing, as one written by hand does
/// ([linkNameOfWriting]). A drawing no block shows any more stays in the
/// bank.
Layer layDirections(
  Layer row,
  SplayTreeMap<int, InstructionEvent> spans, {
  required CameraInstructionDef? Function(String id) defById,
  required FrameId Function() nextFrameId,
}) {
  final there = ghostFreeTimeline(row);
  final kept = {
    for (final MapEntry(key: at, value: span) in spans.entries)
      if (there[at] case final block?
          when block.length == span.length && block.instruction == span.writing)
        at: block,
  };
  if (kept.length == spans.length && kept.length == there.length) {
    return row;
  }
  final moved = [
    for (final MapEntry(key: at, value: block) in there.entries)
      if (!kept.containsKey(at)) block,
  ];
  final frames = [...row.frames];
  TimelineExposure laid(InstructionEvent span) {
    final same = moved.indexWhere((block) => block.instruction == span.writing);
    if (same >= 0) {
      return moved.removeAt(same).copyWith(length: span.length);
    }
    final name = linkNameOfWriting(span.writing, span.defIn(defById));
    final named = name == null
        ? null
        : frames.where((frame) => frame.name == name).firstOrNull;
    final frame = named ?? Frame(id: nextFrameId(), duration: 1, name: name);
    if (named == null) {
      frames.add(frame);
    }
    return TimelineExposure.drawing(
      frame.id,
      length: span.length,
      instruction: span.writing,
    );
  }

  final timeline = {
    for (final MapEntry(key: at, value: span) in spans.entries)
      at: kept[at] ?? laid(span),
  };
  return row.copyWith(timeline: timeline, frames: frames);
}
