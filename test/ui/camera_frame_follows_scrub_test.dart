import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/camera/camera_frame_overlay.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/camera.dart';

/// ㊲ — the camera frame follows the SCRUB.
///
/// ↩️A global scrub crossed cut boundaries QUIETLY: switching the active cut
/// per move rebuilt every panel, so the crossing parked instead, and the
/// camera overlay read `cameraPoseAtCurrentFrame` through that — the cut
/// being LEFT — so a T.U that ended zoomed kept framing the next cut's
/// pictures at the size the last cut finished on. Since I-57 ② the scrub
/// crosses INTO the cut under it (`scrubGlobalFrame`), so the cut it frames
/// is the active cut; a gap is the one place it still parks, and there is
/// nothing to frame there.
///
/// Two kinds of test, because this is a law AND a wiring: the session tests
/// pin which cut answers, and the widget tests pin that the overlay turns
/// over at a crossing that leaves the cursor's number where it was, and
/// leaves with the picture in a gap.
void main() {
  /// cut ONE zoomed 2× by a T.U · a 4-frame gap · cut TWO animating 1× → 3×,
  /// so "which cut" and "where inside it" both read off a single number.
  (EditorSessionManager, int, int) scrubSession() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.cutVerbs.createCut();
    final track = s.repository.requireProject().tracks.first;
    final second = track.cuts[1].id;
    s.repository.updateCutLeadingGap(cutId: second, leadingGapFrames: 4);

    s.selectCut(second);
    s.selectFrameIndex(0);
    cameraOf(s).setCameraKeyframeAtCurrentFrame(
      cameraOf(s).cameraPoseAtCurrentFrame.copyWith(scale: 1),
    );
    s.selectFrameIndex(5);
    cameraOf(s).setCameraKeyframeAtCurrentFrame(
      cameraOf(s).cameraPoseAtCurrentFrame.copyWith(scale: 3),
    );

    s.selectCut(track.cuts[0].id);
    s.selectFrameIndex(0);
    cameraOf(s).setCameraKeyframeAtCurrentFrame(
      cameraOf(s).cameraPoseAtCurrentFrame.copyWith(scale: 0.5),
    );

    final layout = s.projectSettings.projectLayout();
    final secondStart = layout
        .firstWhere((entry) => entry.cutId == second)
        .startFrame;
    final gapFrame = track.cuts[0].duration + 1;
    return (s, secondStart, gapFrame);
  }

  /// A drag is a press and a move: the press alone engages nothing (the
  /// no-flash rule: a plain tap must not flash the scrub's display).
  void dragTo(EditorSessionManager s, int from, int to) {
    s.frameScrub.scrubGlobalFrame(from);
    s.frameScrub.scrubGlobalFrame(to);
  }

  Future<void> drainWarming(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  Future<void> pumpArea(WidgetTester tester, EditorSessionManager s) async {
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(true);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: s,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
  }

  test(
    'scrubbing over the NEXT cut frames THAT cut, not the one being left — '
    'the crossing made it the active cut',
    () {
      final (s, secondStart, _) = scrubSession();
      addTearDown(s.dispose);
      final second = s.repository.requireProject().tracks.first.cuts[1].id;

      expect(cameraOf(s).cameraPoseAtCurrentFrame.scale, 0.5, reason: 'cut one is the T.U');

      dragTo(s, secondStart, secondStart + 5);

      expect(s.frameScrub.active.value, isTrue);
      expect(s.activeCutId, second, reason: 'the scrub crossed into it');
      expect(cameraOf(s).cameraPoseAtCurrentFrame.scale, closeTo(3, 1e-6));
      expect(
        cameraOf(s).displayedCameraPose!.scale,
        closeTo(3, 1e-6),
        reason: 'the DISPLAY frames the cut under the cursor',
      );
    },
  );

  test('scrubbing over a GAP frames nothing — there is no cut to frame', () {
    final (s, _, gapFrame) = scrubSession();
    addTearDown(s.dispose);

    dragTo(s, gapFrame, gapFrame + 1);

    expect(s.frameScrub.active.value, isTrue);
    expect(cameraOf(s).displayedCameraPose, isNull);
  });

  test('the release lands what the drag was showing — commit and preview '
      'answer with the same cut', () {
    final (s, secondStart, _) = scrubSession();
    addTearDown(s.dispose);

    dragTo(s, secondStart, secondStart + 5);
    final shownDuringDrag = cameraOf(s).displayedCameraPose!.scale;
    s.frameScrub.commitFrameScrub();

    expect(s.frameScrub.active.value, isFalse);
    expect(s.currentFrameIndex, 5);
    expect(cameraOf(s).cameraPoseAtCurrentFrame.scale, closeTo(shownDuringDrag, 1e-6));
    expect(cameraOf(s).displayedCameraPose!.scale, closeTo(shownDuringDrag, 1e-6));
  });

  test('a committed parking frames nothing even where a cut covers it — only '
      'a LIVE scrub asks the parked question', () {
    final (s, _, gapFrame) = scrubSession();
    addTearDown(s.dispose);

    // The V-row eye's hidden-picture state parks ON a covered frame; it means
    // "no cut here", so there is nothing to frame.
    s.parkGlobalFrame(gapFrame);

    expect(s.frameScrub.active.value, isFalse);
    expect(cameraOf(s).displayedCameraPose, isNull);
  });

  testWidgets('the overlay turns over at a crossing that leaves the cursor\'s '
      'number where it was, and rides the new cut\'s curve as the drag '
      'moves', (tester) async {
    final (s, secondStart, _) = scrubSession();
    addTearDown(s.dispose);
    await pumpArea(tester, s);

    double overlayScale() => tester
        .widget<CameraFrameOverlay>(find.byType(CameraFrameOverlay))
        .pose
        .scale;

    expect(overlayScale(), 0.5, reason: 'standing in cut one, on its T.U');
    expect(s.currentFrameIndex, 0);

    // Onto cut two's FIRST frame: the cursor reads 0 before and after, so
    // only the crossing itself can turn the overlay over.
    s.frameScrub.scrubGlobalFrame(secondStart);
    await tester.pump();
    expect(s.currentFrameIndex, 0);
    expect(overlayScale(), closeTo(1, 1e-6), reason: 'cut two starts at 1×');

    s.frameScrub.scrubGlobalFrame(secondStart + 5);
    await tester.pump();
    expect(
      overlayScale(),
      closeTo(3, 1e-6),
      reason: 'the frame rides cut two\'s own curve as the drag moves',
    );

    await drainWarming(tester);
  });

  testWidgets('scrubbing into a gap takes the frame away, and coming back '
      'brings it — the overlay never draws a cut that is not there', (
    tester,
  ) async {
    final (s, secondStart, gapFrame) = scrubSession();
    addTearDown(s.dispose);
    await pumpArea(tester, s);

    expect(find.byType(CameraFrameOverlay), findsOneWidget);

    dragTo(s, gapFrame, gapFrame + 1);
    await tester.pump();
    expect(find.byType(CameraFrameOverlay), findsNothing);

    s.frameScrub.scrubGlobalFrame(secondStart + 5);
    await tester.pump();
    expect(find.byType(CameraFrameOverlay), findsOneWidget);

    await drainWarming(tester);
  });
}

/// The collaborator that owns the laws above, under its OWN name.
///
/// 🚨`tool/mutation_run.dart` picks the tests that will witness a mutation by
/// asking which tests IMPORT the file. Round 8 carved ~50 collaborators out of
/// `EditorSessionManager` and every pin still arrived through the session, so
/// 63 of the 71 files under `lib/src/ui/session/` reported UNNAMED and the
/// campaign skipped exactly the code that round wrote. ⛔Widening the runner to
/// transitive reachability was tried and reverted (one small file drew 390
/// namers); a collaborator that holds a law gets a test that names it instead.
Camera cameraOf(EditorSessionManager session) => session.camera;
