import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../core/neighbour_pairs.dart';
import 'canvas_point.dart';
import 'property_track.dart';

/// A stretch the line between a row's keys runs over, from its key on
/// [first] to its key on [last], both drawn on.
typedef KeyLineStretch = ({int first, int last});

/// WHERE THE LINE BETWEEN [track]'s KEYS RUNS: over each stretch its value
/// moves along, the stretches that meet as one run ([keyLineRuns]) — and
/// over none it stands still along. Read off its keys alone, the way
/// `keyMarksOf` reads its marks, so every lane drawn from a track draws its
/// line from the same track.
///
/// 🗣️유저 2026-12-01: 「멈춘구간은 선 안긋도록」 · 「타임라인행도 끊도록
/// 통일하자」 — the camera's; 2026-12-02 (Q1 「키 행 전부」): 「이걸 fx의
/// 기본 규칙으로」 — every row a key moves. ↩️Every row's line ran from its
/// first key to its last (I-73), whether its value moved between them.
///
/// ⚠️Mine, as the camera's moves are read (`cameraMoves`): a key that holds
/// ([KeyExit.hold]) stands still to the next; so does a key whose next one
/// holds its own value, and one whose next is on the very next frame,
/// which it jumps to rather than moves. Two keys of one place on a path
/// move only where a handle the hand placed reaches out of one of them
/// ([_leavesItsPlace]). A lane whose values step — a menu's, a flag's, a
/// boolean's — keys a hold (`EffectParameterSpec.keyExit`, the name tag's
/// flags), so it draws none: it never moves between its keys, it jumps at
/// them. A key pasted in with another side draws, as its mark wears that
/// side (`keyMarksOf`).
List<KeyLineStretch> keyLineStretchesOf(PropertyTrack<Object?> track) =>
    keyLineRuns([
      for (final (from, to) in neighbourPairs(track.keys.keys.toList()))
        if (_moves(track.keys[from]!, track.keys[to]!, frames: to - from))
          (first: from, last: to),
    ]);

/// Whether the value moves from key [from] to key [to], [frames] on.
bool _moves(
  PropertyKey<Object?> from,
  PropertyKey<Object?> to, {
  required int frames,
}) =>
    frames > 1 &&
    from.outgoing != KeyExit.hold &&
    (from.value != to.value || _leavesItsPlace(from, to));

/// Whether the path between two keys standing on one place leaves it: a
/// handle reaching out of [from] ahead or out of [to] behind
/// ([KeyPath.reach]). An auto key's reaches a third of the way to the
/// key on that side ([KeyPath.auto]) — here, none: a place keyed twice, as
/// a copied key keys it, stands still.
bool _leavesItsPlace(PropertyKey<Object?> from, PropertyKey<Object?> to) {
  final at = from.value;
  return at is CanvasPoint &&
      (from.path.reach(ahead: true, at: at, after: at) != Offset.zero ||
          to.path.reach(ahead: false, at: at, before: at) != Offset.zero);
}

/// A GROUP's line from its members' ([lanes]): wherever any of them moves.
/// The ONE line every group header draws, as `unionKeyMarks` is its marks.
List<KeyLineStretch> unionKeyLineStretches(
  Iterable<List<KeyLineStretch>> lanes,
) => keyLineRuns(lanes.expand((lane) => lane));

/// [stretches] in order, the ones that meet or overlap joined: one line
/// along a row that keeps moving, as it ran before a stop broke it.
List<KeyLineStretch> keyLineRuns(Iterable<KeyLineStretch> stretches) {
  final sorted = stretches.toList()
    ..sort((a, b) => a.first.compareTo(b.first));
  final runs = <KeyLineStretch>[];
  for (final stretch in sorted) {
    if (runs.lastOrNull case (:final first, :final last)
        when stretch.first <= last) {
      runs.last = (first: first, last: math.max(last, stretch.last));
    } else {
      runs.add(stretch);
    }
  }
  return runs;
}
