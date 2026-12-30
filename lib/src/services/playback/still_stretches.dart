import 'dart:collection';

import '../../core/the_last_at_or_before.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart' show effectsAsTheyAct;
import '../../models/movie_cel.dart';
import '../../models/timeline_coverage.dart';

/// The STRETCHES of frames over which [rows] draw one thing — a cut's rows
/// over its picture, a track's SE rows over its name tags — kept as long as
/// the list is, which an edit makes anew.
///
/// 🚨SAID OF THE ROWS, WITH NO FRAME LAID: rows that draw alike at every
/// frame of a block ([_drawsAlike]) change what they show where a block of
/// one of them starts or ends, and nowhere else. ⛔Never a second telling of
/// what a frame shows: any row that could move by itself — keyed at all, a
/// movie, under an effect that goes by the frame — leaves every frame a
/// stretch of its own, and the
/// suite lays every frame of a stretch and throws where one is not the
/// first of it (`debugCheckFilmRowsKept`, `debugCheckFrameStanding`).
///
/// 🔬Why it is asked (card a-long-films-conte-play-stands-still-as-the-
/// window-is-let-go-past, 검증/서피스 2026-12-24): the conte of a 1500-cut
/// file played from its head, each frame of the film ahead was laid by
/// itself to be told from the one before it, its cel held a cut long —
/// 3,672 of the UI thread's samples in ten seconds, 113 for its first 20
/// cuts.
StillStretches stillStretchesOf(List<Layer> rows) =>
    _stretches[rows] ??= StillStretches._(_startsOf(rows));

final Expando<StillStretches> _stretches = Expando('still stretches');

final class StillStretches {
  const StillStretches._(this._starts);

  /// The frames a stretch starts at, soonest first, the first frame among
  /// them — null where each frame is one.
  final List<int>? _starts;

  /// The first frame of the stretch [frame] lies in.
  int startAt(int frame) => switch (_starts) {
    final starts? when frame >= 0 => starts[lastAtOrBefore(starts, frame)],
    _ => frame,
  };

  /// Where the stretch [frame] lies in ends — null where none starts after.
  int? endAt(int frame) => switch (_starts) {
    final starts? => starts.elementAtOrNull(lastAtOrBefore(starts, frame) + 1),
    null => frame + 1,
  };
}

List<int>? _startsOf(List<Layer> rows) {
  if (!rows.every(_drawsAlike)) {
    return null;
  }
  final starts = SplayTreeSet<int>()..add(0);
  for (final row in rows) {
    for (final MapEntry(key: start, value: entry) in row.timeline.entries) {
      final block = TimelineDrawingBlock(startIndex: start, entry: entry);
      starts
        ..add(start)
        ..add(block.endIndexExclusive);
    }
  }
  return List.unmodifiable(starts);
}

/// Whether [row] draws alike at every frame it shows one cel at: nothing of
/// it is keyed, no effect of its chain moves by itself
/// ([LayerEffect.drawsAlike]), and its cel is no movie's, which shows
/// another picture at every frame of its block.
bool _drawsAlike(Layer row) =>
    row.transformTrack.isEmpty &&
    effectsAsTheyAct(row.effects).every((effect) => effect.drawsAlike) &&
    (row.mediaReference?.fx.isEmpty ?? true) &&
    (row.seNameTag?.track?.isEmpty ?? true) &&
    !isMovieReference(row);
