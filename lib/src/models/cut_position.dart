import 'cut.dart';
import 'cut_id.dart';
import 'project.dart';
import 'storyboard_timeline_layout.dart' show cutSpansOf;
import 'track.dart';
import 'track_id.dart';

/// Where a cut lives: the track holding it, its INDEX in that track, and
/// the frame its block starts on that track's axis.
///
/// Everything else a caller asks about a cut's place is a projection of
/// these — the track id, the cut itself, how many cuts the track has.
/// Reorder needs the index, delete needs the index and the neighbour, the
/// のりしろ a cut owes needs where it stands, every other caller needs the
/// track or the cut, and they are all one find.
class CutPosition {
  const CutPosition({
    required this.track,
    required this.cutIndex,
    required this.startFrame,
  });

  final Track track;
  final int cutIndex;

  /// Where the cut's block starts on its track's axis ([cutSpansOf]).
  final int startFrame;

  TrackId get trackId => track.id;
  Cut get cut => track.cuts[cutIndex];
  CutId get cutId => cut.id;
  int get cutCount => track.cuts.length;
}

/// Where the cut with [cutId] lives, or null when no track holds it.
///
/// THE ONE WALK. The cut, its track, its index and its place are
/// projections of the same find, not several finds: a caller that needs
/// some takes them from one answer.
///
/// 🔬Walked once a project, and read off what it found from then on
/// ([_cutPositions]): a project is never changed, only made anew — its
/// timelines, their tracks and their cuts are frozen lists — so what one
/// walk found of it stays true for as long as it lives. ↩️Each ask walked
/// every cut: a run of the storyboard over the Surface's 1500-cut test file
/// asked it per row of every picture it weighed, and 10 s of play took
/// 231 s, the UI thread on it all the while (card conte-view-playback-costs-
/// three-times-the-cpu-on-a-1500-cut-file, 2026-12-03).
///
/// ⚠️Here, among the models, and not beside the services' lookups: the
/// のりしろ a cut owes (`track_transitions.dart`) finds its cut by this walk
/// too, and a model cannot import a service. ↩️It walked every cut for
/// itself, the conte playback's SE name tags asking it per frame
/// (2026-12-03).
CutPosition? cutPositionOf(Project project, CutId cutId) =>
    (_cutPositions[project] ??= _cutPositionsIn(
      project.tracksOfEveryTimeline,
    ))[cutId];

/// [cutPositionOf] on the project's current timeline alone
/// ([Project.tracks]) — a cut of another timeline is none here: the cut the
/// session stands in, the one a controller writes to. The same walk, once a
/// project, over the one timeline.
///
/// ↩️Each of those askers walked the timeline's cuts for itself — the
/// session's cut stood in (`EditorSessionManager.activeCutOrNull`), the
/// layer and timeline controllers' cut, the storyboard legend's rows — and
/// the first is asked of every frame a run signs, to tell whether the frame
/// is of the cut stood in (`EditingCanvas.playedStackAt`): over the
/// Surface's 1500-cut test file the first walk of a conte run signed
/// ~10,400 frames (2026-12-03, card conte-view-playback-costs-three-times-
/// the-cpu-on-a-1500-cut-file).
CutPosition? cutPositionOnCurrentTimeline(Project project, CutId cutId) =>
    (_currentTimelineCutPositions[project] ??= _cutPositionsIn(
      project.tracks,
    ))[cutId];

/// [cutPositionOf]'s walk of each project instance, held weakly — it goes
/// when the project does.
final Expando<Map<CutId, CutPosition>> _cutPositions = Expando(
  'cut positions',
);

/// [cutPositionOnCurrentTimeline]'s walk of each project instance, held
/// weakly as [_cutPositions] is.
final Expando<Map<CutId, CutPosition>> _currentTimelineCutPositions = Expando(
  'cut positions on the current timeline',
);

/// Every cut of [tracks] where the walk meets it first: the first track,
/// the first index — a cut id held twice is found where it was found
/// before.
Map<CutId, CutPosition> _cutPositionsIn(Iterable<Track> tracks) {
  final positions = <CutId, CutPosition>{};
  for (final track in tracks) {
    var cutIndex = 0;
    for (final placed in cutSpansOf(track)) {
      positions.putIfAbsent(
        placed.cut.id,
        () => CutPosition(
          track: track,
          cutIndex: cutIndex,
          startFrame: placed.startFrame,
        ),
      );
      cutIndex += 1;
    }
  }
  return positions;
}
