import 'dart:collection' show SplayTreeMap;
import 'dart:math' as math;

import '../conte_group.dart' show contePanelsOf;
import '../cut_id.dart';
import '../frame_id.dart';
import '../layer.dart';
import '../project.dart';
import '../storyboard_timeline_layout.dart' show cutSpansOf;
import '../timeline_coverage.dart';
import '../timeline_exposure.dart';
import '../timeline_repeat.dart' show ghostFreeTimeline;
import '../track.dart';

/// THE LINES OF DIALOGUE RIDE WHAT THE CONTE'S PAPER EDITS.
///
/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper-Q5):
/// 「대사는 추천대로 같이가고」 — a panel or a cut moved, added or made
/// longer on the paper takes the lines its cells write along. ⛔On the
/// timeline and the storyboard they stay at their frames, as before
/// (conte-v-row-band-moves-cuts-alone-Q1, 유저 2026-10-27 「지금대로 — 잡은
/// 행 종류만」).
///
/// The rows of [before] whose lines stand elsewhere once its panels lie as
/// in [after], each as it is in [after] and as it should be. A line is of
/// the panel it starts in — of its cut, where that has no conte — and goes
/// the frames that panel goes; one between cuts is of none, and stays.
///
/// ⚖️Mine: the rows that print on the paper ([layerPrintsSheetLines]), the
/// ones it shows; and a line ridden onto the end of the one before it is
/// pushed past it, as a comma pushes the block after it.
List<({Layer before, Layer after})> conteLinesRidden(
  Project before,
  Project after,
) => [
  for (final track in before.tracks)
    if (after.tracks.where((it) => it.id == track.id).firstOrNull
        case final now? when !identical(now.cuts, track.cuts))
      ..._riddenOn(track, now),
];

/// [project] with the lines of [from] ridden on it ([conteLinesRidden]) —
/// how a drag in flight shows what its release leaves.
Project projectWithLinesRidden(Project from, Project project) {
  final ridden = {
    for (final (:before, :after) in conteLinesRidden(from, project))
      before.id: after,
  };
  return ridden.isEmpty
      ? project
      : project.copyWith(
          tracks: [
            for (final track in project.tracks)
              track.copyWith(
                seLayers: [
                  for (final row in track.seLayers) ridden[row.id] ?? row,
                ],
              ),
          ],
        );
}

Iterable<({Layer before, Layer after})> _riddenOn(Track was, Track now) sync* {
  final places = _placesOn(was);
  final starts = {
    for (final place in _placesOn(now)) ...{
      place.cut: place.cutStart,
      place.of: place.start,
    },
  };

  /// How far what holds [frame] of the track went.
  int gone(int frame) {
    final place = places.where((place) => place.holds(frame)).firstOrNull;
    return switch (place) {
      null => 0,
      _ when starts.containsKey(place.of) =>
        starts[place.of]! - place.start,
      _ => (starts[place.cut] ?? place.cutStart) - place.cutStart,
    };
  }

  for (final row in now.seLayers.where(layerPrintsSheetLines)) {
    final lines = [
      for (final block in drawingBlocks(ghostFreeTimeline(row)))
        (start: block.startIndex + gone(block.startIndex), block: block),
    ];
    if (lines.every((line) => line.start == line.block.startIndex)) {
      continue;
    }
    lines.sort((a, b) => a.start.compareTo(b.start));
    final timeline = SplayTreeMap<int, TimelineExposure>();
    var free = 0;
    for (final (:start, :block) in lines) {
      final at = math.max(start, free);
      timeline[at] = block.entry;
      free = at + block.length;
    }
    yield (before: row, after: row.copyWith(timeline: timeline));
  }
}

/// A panel of a track's conte ([contePanelsOf]) and where it plays on the
/// track. [of] is what it is known by once it moved: its cel — it takes that
/// into the cut it joins — and which of the panels showing it it is; its
/// cut, where nothing is drawn in it.
class _Place {
  const _Place({
    required this.of,
    required this.cut,
    required this.cutStart,
    required this.start,
    required this.end,
  });

  final Object of;
  final CutId cut;
  final int cutStart;
  final int start;
  final int end;

  bool holds(int frame) => start <= frame && frame < end;
}

List<_Place> _placesOn(Track track) {
  final shown = <FrameId, int>{};
  Object known(CutId cut, FrameId? cel) => cel == null
      ? cut
      : (cel, shown.update(cel, (n) => n + 1, ifAbsent: () => 0));
  return [
    for (final (:cut, :startFrame, endFrame: _) in cutSpansOf(track))
      for (final panel in contePanelsOf(cut))
        _Place(
          of: known(cut.id, panel.frameId),
          cut: cut.id,
          cutStart: startFrame,
          start: startFrame + panel.startIndex,
          end: startFrame + panel.endIndexExclusive,
        ),
  ];
}
