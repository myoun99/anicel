import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart'
    show debugCheckFrameStanding;

/// 🔬Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
/// (2026-12-03, Surface, the 1500-cut test file): every crossing of the
/// conte playback is a cut switch (I-57 ②), and each let go of every frame
/// the session had read — ~10k keys signed a crossing, 52,129 in 10 s of
/// play — though a frame of any other cut stacks the same tree whichever
/// cut is stood in (`FramePictures.cutStoodIn`).
void main() {
  DemandedPicture at(Cut cut) => (
    cut: cut,
    frameIndex: 0,
    paintPaper: true,
    ghosts: FrameGhosts.none,
  );

  /// A session of three cuts, standing in the first.
  (EditorSessionManager, List<Cut>) threeCuts() {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    session.cutVerbs.createCut();
    session.cutVerbs.createCut();
    final cuts = session.repository.requireProject().tracks.first.cuts;
    session.selectCut(cuts.first.id);
    return (session, cuts);
  }

  testWidgets('🚨a cut switch signs anew the keys of the cut left and the cut '
      'come to, and of no other', (tester) async {
    // The suite signs every key handed back anew to check it
    // (flutter_test_config.dart): this counts the signings themselves.
    final checked = debugCheckFrameStanding;
    debugCheckFrameStanding = false;
    addTearDown(() => debugCheckFrameStanding = checked);
    final (session, cuts) = threeCuts();
    addTearDown(session.dispose);
    final [a, b, c] = cuts;
    final pictures = session.playbackRig.framePictures;
    for (final cut in cuts) {
      pictures.keyOf(at(cut));
    }
    final signed = pictures.keysSigned;

    session.selectCut(b.id);
    pictures.keyOf(at(c));

    expect(pictures.keysSigned, signed, reason: 'neither left nor come to');
    pictures.keyOf(at(a));
    pictures.keyOf(at(b));
    expect(
      pictures.keysSigned,
      signed + 2,
      reason: '⛔CONTROL: the cut left and the cut come to',
    );

    await tester.pumpAndSettle();
  });

  testWidgets('every key handed on across cut switches is the one its tree '
      'stacks — the suite\'s check', (tester) async {
    expect(
      debugCheckFrameStanding,
      isTrue,
      reason: 'flutter_test_config.dart turns it on',
    );
    final (session, cuts) = threeCuts();
    addTearDown(session.dispose);
    final pictures = session.playbackRig.framePictures;

    for (final next in [cuts[1], cuts[2], cuts[0]]) {
      for (final cut in cuts) {
        pictures.keyOf(at(cut));
      }
      session.selectCut(next.id);
    }

    for (final cut in cuts) {
      expect(() => pictures.keyOf(at(cut)), returnsNormally);
    }
    await tester.pumpAndSettle();
  });
}
