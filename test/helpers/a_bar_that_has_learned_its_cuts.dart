import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/services/playback/cut_composite_structure.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// The frames a cut's structure is learned over here — past any cut a test
/// makes, whose tail past its drawings is known without learning.
const int _framesLearned = 4096;

/// [cut]'s structure learned — what a ready bar has done a few frames after
/// it first asks of the cut, between them.
///
/// 🗣️opening-a-cut-holds-the-ui-before-the-band-starts-Q1 = later (유저
/// 2026-12-18): a bar's ask lays no tree; it learns the structure it did not
/// find a turn's work at a time, between frames. A test of what the bar says once
/// it knows the cut — readiness, a hand on, a cel that will not read —
/// stands it so first. Its learning is pinned where it is the subject
/// (`a_ready_bar_learns_a_cut_between_frames_test.dart`).
void learnTheStructureOf(Cut cut) {
  while (learnCompositeStructureIn(cut, start: 0, end: _framesLearned) !=
      StructureLearning.nothingLeft) {}
}

/// [learnTheStructureOf] for every cut of [session]'s project as it stands.
void learnEveryCutOf(EditorSessionManager session) {
  for (final track in session.repository.requireProject().tracks) {
    track.cuts.forEach(learnTheStructureOf);
  }
}
