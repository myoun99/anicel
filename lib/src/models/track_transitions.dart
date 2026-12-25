/// A track's transitions read off the PROJECT — the spans its transition row
/// carries, what they cost each cut in のりしろ, and where they go when the
/// cuts under them move.
///
/// The session reads the same spans through the row a drag in flight shows;
/// this is the committed project's answer, for the places that hold a
/// project and no session: the repository's write, the timeline controller.
library;

import 'camera_instruction.dart';
import 'cut.dart';
import 'cut_camera.dart' show cameraDrawnFrameFloor;
import 'cut_id.dart';
import 'cut_position.dart' show cutPositionOf;
import 'layer.dart';
import 'project.dart';
import 'storyboard_timeline_layout.dart' show cutSpansOf;
import 'track.dart';
import 'transition_geometry.dart';

/// One transition event as a geometry span, WITH its term's mark as
/// [vocabulary] defines it.
///
/// 🚨The mark is what tells O.L from F.O downstream. Dropping it made
/// `cutOpacityAt` treat every span as a symmetric cross-dissolve, so an F.O
/// faded the next cut IN and behaved as an O.L (user 2026-08-11). An id the
/// vocabulary no longer holds falls back to the bowtie ([transitionMarkOf]).
TransitionSpan transitionSpanOfEvent(
  MapEntry<int, InstructionEvent> entry,
  CameraInstructionSet vocabulary,
) => (
  start: entry.key,
  length: entry.value.length,
  mark: transitionMarkOf(entry.value.defIn(vocabulary.defById)),
);

/// [track]'s transition spans on its global axis.
List<TransitionSpan> trackTransitionSpans(
  Track track,
  CameraInstructionSet vocabulary,
) => transitionRowSpans(track.transitionLayer, vocabulary);

/// The spans of a track's transition [row] — the row as stored, or as a
/// drag in flight shows it (the storyboard's camera row reads a span's
/// edge while it is dragged, I-73 ④).
List<TransitionSpan> transitionRowSpans(
  Layer row,
  CameraInstructionSet vocabulary,
) => [
  for (final entry in row.instructions.entries)
    transitionSpanOfEvent(entry, vocabulary),
];

/// How many frames [cut] is DRAWN for given the のりしろ [handles] it owes:
/// its conte 尺 plus both sides. Its conte 尺 whenever nothing crosses —
/// never less than one frame, the floor the sheet and the image row already
/// read a cut's length with.
///
/// ★The ruler's blue line and the fill of every hold read this one number,
/// so a hold cannot end short of the line it is drawn to (F-227).
int drawnFrameCountOf(Cut cut, CutTransitionHandles handles) =>
    handles.drawnFrames(cut.duration < 1 ? 1 : cut.duration);

/// [drawnFrameCountOf] for [cut] standing at [cutStart] among [spans].
int drawnFramesOfCutAt({
  required Cut cut,
  required int cutStart,
  required Iterable<TransitionSpan> spans,
}) => drawnFrameCountOf(
  cut,
  cutTransitionHandles(
    cutStart: cutStart,
    cutEnd: cutStart + cut.duration,
    spans: spans,
  ),
);

/// Whether [row], as [track]'s transition row, draws no cut for fewer
/// frames than its camera keeps ([cameraDrawnFrameFloor], read off the
/// frames the track's own row draws it for). A cut drawn for as many frames
/// or more passes by construction: the floor never stands past them.
///
/// 🗣️I-73-camera-row-Q7 (유저 2026-10-09 → `floor`): 「컷 길이 줄이기와
/// 똑같이」. A drag that makes a のりしろ shorter pushes the camera keys in
/// as a cut's end does (`cameraFollowingItsEnd`, ↩️F-541: they both stopped
/// short of them), and stops where they have no frames left. What takes a
/// のりしろ away at once is not stopped.
bool transitionRowKeepsCameraKeys(
  Track track,
  Layer row,
  CameraInstructionSet vocabulary,
) {
  final before = trackTransitionSpans(track, vocabulary);
  final after = transitionRowSpans(row, vocabulary);
  for (final placed in cutSpansOf(track)) {
    int drawnAmong(List<TransitionSpan> spans) => drawnFramesOfCutAt(
      cut: placed.cut,
      cutStart: placed.startFrame,
      spans: spans,
    );
    final floor = cameraDrawnFrameFloor(
      placed.cut.camera,
      drawnFrameCount: drawnAmong(before),
    );
    if (drawnAmong(after) < floor) {
      return false;
    }
  }
  return true;
}

/// Every cut of [project] with the のりしろ its own track's transitions ask
/// of it — before its conte (an O.L arriving) and after it (an O.L leaving).
Map<CutId, CutTransitionHandles> transitionHandlesByCut(Project project) {
  final handles = <CutId, CutTransitionHandles>{};
  for (final track in project.tracks) {
    final spans = trackTransitionSpans(track, project.cameraInstructions);
    for (final placed in cutSpansOf(track)) {
      handles[placed.cut.id] = cutTransitionHandles(
        cutStart: placed.startFrame,
        cutEnd: placed.endFrame,
        spans: spans,
      );
    }
  }
  return handles;
}

/// Every cut of [project] with how many frames it is drawn for
/// ([drawnFrameCountOf]), each measured on its own track.
Map<CutId, int> drawnFrameCountsOf(Project project) {
  final handles = transitionHandlesByCut(project);
  return {
    for (final track in project.tracks)
      for (final cut in track.cuts)
        cut.id: drawnFrameCountOf(cut, handles[cut.id]!),
  };
}

/// [drawnFrameCountOf] for the one cut [cutId] of [project], or null when
/// no track holds it.
int? cutDrawnFrameCount(Project project, CutId cutId) {
  final found = _handlesOfOne(project, cutId);
  return found == null ? null : drawnFrameCountOf(found.cut, found.handles);
}

/// 🗣️유저 2026-08-10 (메모리 `cut-ol-design.md`): 「그냥 글로벌로 두고 행동은
/// 해당 범위의 양 컷을 ol시키는거. 움직일때만 앵커로서 앞 컷에 앵커. 앞 컷이
/// 없으면 현재 컷에 앵커.」
///
/// 🗣️유저 2026-09-30 (F-227-ol-trim-Q1): 「경계를 따라간다」 — 「컷 경계가
/// 움직이면 그 경계를 걸친 O.L. 이 같은 만큼 움직인다 … 여백은 12+12 그대로.
/// 앞 컷이 통째로 움직이는 경우도 같은 법으로 답한다」. How an O.L divides
/// between its two cuts changes only by dragging the span's own edges, never
/// by a trim.
///
/// [after]'s transition row carried to where the cuts under it went since
/// [before]. The anchor is not stored: it is found in [before], the layout
/// the edit started from. A span that CROSSES a boundary — an O.L — rides the
/// first cut END inside it and moves by as much as that end did, whether the
/// front cut was trimmed or moved whole. A span that crosses none keeps the
/// 08-10 anchor: the cut its first frame lies in, else (a span that starts
/// in a gap) the first cut it reaches, by as much as that cut's START moved.
/// A cut the edit removed anchors nothing — the span goes to the next cut it
/// reaches (the 08-09 table: 「앞 컷 삭제 → 새 앞 컷과 맺어진다」); a span
/// that reaches no surviving cut stays. A span carried before the track's
/// first frame keeps its end and starts at 0.
///
/// [after]'s own row comes back when nothing moves.
Layer transitionRowFollowingItsCuts({
  required Track before,
  required Track after,
}) {
  final row = after.transitionLayer;
  if (row.instructions.isEmpty) {
    return row;
  }
  final now = {for (final placed in cutSpansOf(after)) placed.cut.id: placed};
  final was = [
    for (final placed in cutSpansOf(before))
      if (now.containsKey(placed.cut.id)) placed,
  ];
  final carried = <int, InstructionEvent>{};
  var changed = false;
  for (final MapEntry(key: start, value: event) in row.instructions.entries) {
    final end = start + event.length;
    final delta = _spanCarry(was, now, start: start, end: end);
    if (delta == 0) {
      carried[start] = event;
      continue;
    }
    changed = true;
    final movedStart = start + delta;
    // Carried past the axis's start, it loses its head there — its
    // markers kept to its end, as a block's head cut off keeps them.
    carried[movedStart < 0 ? 0 : movedStart] = movedStart < 0
        ? event.atLengthKeepingCellsToItsEnd(end + delta)
        : event;
  }
  return changed ? row.copyWith(instructions: carried) : row;
}

/// How far the span `[start, end)` moves: by the boundary it crosses, else
/// by the cut it starts in — [transitionRowFollowingItsCuts]'s two anchors.
/// [was] holds only the cuts that survive into [now].
int _spanCarry(
  List<({Cut cut, int startFrame, int endFrame})> was,
  Map<CutId, ({Cut cut, int startFrame, int endFrame})> now, {
  required int start,
  required int end,
}) {
  for (final placed in was) {
    if (placed.endFrame > start && placed.endFrame < end) {
      return now[placed.cut.id]!.endFrame - placed.endFrame;
    }
  }
  for (final placed in was) {
    if (placed.endFrame > start && placed.startFrame < end) {
      return now[placed.cut.id]!.startFrame - placed.startFrame;
    }
  }
  return 0;
}

/// The のりしろ the one cut [cutId] of [project] owes, or
/// [CutTransitionHandles.none] when no track holds it.
CutTransitionHandles cutTransitionHandlesIn(Project project, CutId cutId) =>
    _handlesOfOne(project, cutId)?.handles ?? CutTransitionHandles.none;

/// The track frame [cutId]'s OWN frame 0 shows: its conte start, less the
/// のりしろ an O.L arriving into it asks. The arriving cut's material starts
/// that much early — 08-09's settled form, and 08-11's 「`localFrameIndex =
/// global − media.start` 는 그 규약의 정확한 구현이다」 (메모리
/// `cut-ol-design.md`) — so a frame of the cut's own is this plus its index.
/// Null when no track holds [cutId].
int? cutMediaStartFrame(Project project, CutId cutId) {
  final found = _handlesOfOne(project, cutId);
  return found == null ? null : found.start - found.handles.head;
}

/// The frames the block [cutIds] — cuts of one track, in its order, as the
/// hand holds them (`CutVerbs.cutsInHand`) — is played over on [track]:
/// from its first cut's media start to its last cut's media end
/// ([cutMediaRange]), the のりしろ an O.L arriving into the first asks
/// ([head]) and the one leaving the last owes. Null when no track holds
/// either end.
///
/// 🗣️I-227-Q4 = a (유저 2026-12-16: 「만약 앞에 ol이 붙어있다면, ol만큼 빈
/// 공간 만들도록」) — the head; the tail by the same law (타임라인/콘티
/// 2026-12-16, card I-227: 「꼬리도 같은 법으로」).
({Track track, int start, int end, int head})? blockMediaRangeIn(
  Project project,
  List<CutId> cutIds,
) {
  if (cutIds.isEmpty) {
    return null;
  }
  final first = _handlesOfOne(project, cutIds.first);
  final last = _handlesOfOne(project, cutIds.last);
  if (first == null || last == null) {
    return null;
  }
  return (
    track: first.track,
    start: _mediaOf(first).start,
    end: _mediaOf(last).end,
    head: first.handles.head,
  );
}

/// [one]'s [cutMediaRange].
({int start, int end}) _mediaOf(
  ({Cut cut, int start, CutTransitionHandles handles, Track track}) one,
) => cutMediaRange(
  cutStart: one.start,
  cutEnd: one.start + one.cut.duration,
  handles: one.handles,
);

/// [cutId] as its own track places it, in whichever timeline holds it: a
/// step mirrors a linked row into a 동기컷's member in another timeline
/// (I-150-Q3), and that member is drawn for as long as ITS track asks.
///
/// Found by the project's one walk ([cutPositionOf]). ↩️It walked every cut
/// of every timeline for itself — the same find, first match and all — and
/// the conte playback's SE name tags asked it per frame: 1,433 of the UI
/// isolate's 20,070 sampled ms over the Surface's 1500-cut test file
/// (2026-12-03, card conte-view-playback-costs-three-times-the-cpu-on-a-
/// 1500-cut-file).
({Cut cut, int start, CutTransitionHandles handles, Track track})?
_handlesOfOne(Project project, CutId cutId) {
  final position = cutPositionOf(project, cutId);
  if (position == null) {
    return null;
  }
  final cut = position.cut;
  final start = position.startFrame;
  return (
    cut: cut,
    start: start,
    track: position.track,
    handles: cutTransitionHandles(
      cutStart: start,
      cutEnd: start + cut.duration,
      spans: trackTransitionSpans(position.track, project.cameraInstructions),
    ),
  );
}
