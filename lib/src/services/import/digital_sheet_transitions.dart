import 'dart:collection';
import 'dart:math' as math;

import '../../models/camera_instruction.dart';
import '../../models/track_transitions.dart' show transitionSpanOfEvent;
import '../../models/transition_geometry.dart';

/// Where a cut stands on its track with a sheet on it ([cutUnderSheet]).
typedef CutUnderSheet = ({
  /// How long it is — its conte 尺.
  int length,

  /// The のりしろ before its conte: how much before the cut's own place on
  /// the track the sheet's first frame is.
  int head,
});

/// How long a cut is whose sheet runs [duration] frames, [transitions] (the
/// sheet's, on its own frames) with it, and where on the track its sheet
/// begins. [handles] are the のりしろ the cut draws now; [cutStart] is its
/// place.
///
/// A sheet runs every frame its cut is DRAWN for — the のりしろ an O.L asks
/// of either side with its conte (`SheetSources.drawnFrameCount`) — and a
/// cut is as long as its sheet says once those the sheet itself writes an
/// O.L over are taken off: laid on the cut it was written of, it changes no
/// length. One that writes none is the cut's length as it stands (🗣️판단 =
/// 관제, 유저가 맡김 2026-12-20: 「O.L 이 없는 시트는 적힌 길이 그대로」).
///
/// A sheet that writes no screen change says nothing of the cut's: they
/// stay, and their のりしろ. One that writes any writes all of them. A new
/// O.L stands over its cuts' boundary by its middle, as the conte counts
/// one ([CutTransitionHandles]); one as long as the one there is the one
/// there.
CutUnderSheet cutUnderSheet({
  required int duration,
  required SplayTreeMap<int, InstructionEvent> transitions,
  required CutTransitionHandles handles,
  required int cutStart,
  required CameraInstructionSet vocabulary,
  required Map<int, InstructionEvent> row,
  required int cutEnd,
}) {
  if (transitions.isEmpty) {
    return (length: math.max(1, duration), head: handles.head);
  }
  int? lengthOver(int boundary) => _spansOf(row, vocabulary)
      .where(
        (span) =>
            transitionSidesOf(span.mark) == TransitionSides.both &&
            span.start < boundary &&
            span.start + span.length > boundary,
      )
      .firstOrNull
      ?.length;
  bool crosses(InstructionEvent event) =>
      event.defIn(vocabulary.defById)?.markType == CameraInstructionMarkType.ol;

  final first = transitions[0];
  final head = first == null || !crosses(first)
      ? 0
      : first.length == lengthOver(cutStart)
      ? handles.head
      : math.min(first.length ~/ 2, cutStart);
  final last = transitions.entries.last;
  final tail =
      !crosses(last.value) || last.key + last.value.length != duration
      ? 0
      : last.value.length == lengthOver(cutEnd)
      ? handles.tail
      : last.value.length - last.value.length ~/ 2;
  return (length: math.max(1, duration - head - tail), head: head);
}

/// [row], a track's transitions, with a sheet's [transitions] as the ones of
/// the cut standing from [cutStart] to [cutEnd] — the sheet's first frame
/// [head] before it — and every other cut's as they were. A span that is
/// there already is let be, its markers with it.
SplayTreeMap<int, InstructionEvent> rowWithSheetTransitions(
  Map<int, InstructionEvent> row,
  SplayTreeMap<int, InstructionEvent> transitions, {
  required int cutStart,
  required int cutEnd,
  required int head,
  required CameraInstructionSet vocabulary,
}) {
  final laid = SplayTreeMap<int, InstructionEvent>.of(row);
  if (transitions.isEmpty) {
    return laid;
  }
  final said = {
    for (final MapEntry(key: at, value: event) in transitions.entries)
      cutStart - head + at: event,
  };
  bool ofTheCut(TransitionSpan span) =>
      transitionSidesOf(span.mark) == TransitionSides.both
      ? transitionSpanFires(span: span, cutStart: cutStart, cutEnd: cutEnd)
      : oneSidedSpanOwnsCut(span: span, cutStart: cutStart, cutEnd: cutEnd);
  laid.removeWhere((at, event) {
    final end = at + event.length;
    return ofTheCut(transitionSpanOfEvent(MapEntry(at, event), vocabulary)) ||
        said.entries.any(
          (one) => one.key < end && one.key + one.value.length > at,
        );
  });
  for (final MapEntry(key: at, value: event) in said.entries) {
    final there = row[at];
    laid[at] =
        there != null &&
            there.length == event.length &&
            there.writing == event.writing
        ? there
        : event;
  }
  return laid;
}

Iterable<TransitionSpan> _spansOf(
  Map<int, InstructionEvent> row,
  CameraInstructionSet vocabulary,
) => row.entries.map((entry) => transitionSpanOfEvent(entry, vocabulary));
