import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart' show TimelineBlockEdge;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart' show FrameOnCanvas;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/playhead_cursors.dart';

import '../../helpers/a_canvas_whose_frame_is_told.dart';

/// 🚨★★★THE PLAYHEAD IS DRAWN FOR THE FRAME THE CANVAS SHOWS
/// ([PlayheadCursors], [FrameOnCanvas]).
///
/// 🗣️D7-2-Q4 (유저 2026-12-19): 「눈금자가 캔버스를 따라간다」 — 🔬a ruler
/// scrub 1 → 6 stood on 6 over the picture of 1 for a frame, 11 times of 16
/// (Surface Pro 11, 검증 12-19): a canvas frame is up a frame of the app's
/// after the one that asked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const a = CutId('a');
  const b = CutId('b');

  /// Cuts a [0, 24) and b [24, 48), stood on a's frame 0.
  EditorSessionManager aSession() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'p',
        createdAt: DateTime.utc(2026, 12, 19),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V1',
            cuts: [
              for (final id in const [a, b])
                Cut(
                  id: id,
                  name: id.value,
                  duration: 24,
                  canvasSize: const CanvasSize(width: 640, height: 360),
                  layers: [
                    Layer(
                      id: LayerId('cel-${id.value}'),
                      name: 'A',
                      frames: const [],
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session..selectCut(a);
  }


  void goes(EditorSessionManager session, int frame) =>
      session.frameScrub.scrubFrameIndex(frame);

  /// The app's next frame, the canvas [handed] where the playhead stands by
  /// then and drawing for it — or, not [drawing], showing it already.
  Future<void> aFrame(
    WidgetTester tester,
    EditorSessionManager session,
    AScreenToldOf screen, {
    bool handed = true,
    bool drawing = true,
  }) async {
    if (handed) {
      screen
        ..standHanded = session.playheadCursors.stand
        ..isOnItsWay = drawing;
    }
    tester.binding.scheduleFrame();
    await tester.pump();
  }

  /// The canvas's frame drawn for [stand] goes up — the one asked for last,
  /// or with another still [toCome].
  void up(
    EditorSessionManager session,
    AScreenToldOf screen,
    PlayheadStand stand, {
    bool toCome = false,
  }) {
    screen
      ..standUp = stand
      ..isOnItsWay = toCome;
    session.playheadCursors.canvas.moved();
  }

  testWidgets('with no canvas on the screen it goes at once', (tester) async {
    final session = aSession();

    goes(session, 5);

    expect(session.playheadCursors.cutFrame.value, 5);
    expect(session.playheadCursors.trackFrame.value, 5);
    expect(session.playheadCursors.waitsForThePicture.value, isFalse);
  });

  testWidgets('so it does with a canvas that shows no frame', (tester) async {
    final session = aSession();
    aCanvasToldOf(session).standUp = null;

    goes(session, 5);

    expect(session.playheadCursors.cutFrame.value, 5);
  });

  testWidgets('🚨it goes as the picture of the frame goes up — on every '
      'axis, and what lies over the canvas with it', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);
    final cursors = session.playheadCursors;

    goes(session, 5);
    expect(session.currentFrameIndex, 5, reason: '⛔premise: it stands there');
    expect(cursors.cutFrame.value, 0);
    expect(cursors.trackFrame.value, 0);
    expect(cursors.waitsForThePicture.value, isTrue);
    expect(
      (cursors.cutFrameNow(), cursors.trackFrameNow()),
      (5, 5),
      reason: 'a verb asks where it stands',
    );

    await aFrame(tester, session, screen);
    await aFrame(tester, session, screen);
    expect(cursors.cutFrame.value, 0, reason: 'however long the GPU takes');

    up(session, screen, cursors.stand);
    expect(cursors.cutFrame.value, 5);
    expect(cursors.trackFrame.value, 5);
    expect(cursors.waitsForThePicture.value, isFalse);
  });

  testWidgets('🚨under a hand that never stops it is drawn for each picture '
      'that comes up, one behind', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);
    final cursors = session.playheadCursors;
    final drawn = <int>[];

    goes(session, 1);
    await aFrame(tester, session, screen);
    var asked = cursors.stand;
    for (final frame in [2, 3, 4]) {
      goes(session, frame);
      up(session, screen, asked, toCome: true);
      drawn.add(cursors.cutFrame.value);
      await aFrame(tester, session, screen);
      asked = cursors.stand;
    }

    expect(drawn, [1, 2, 3]);
    expect(cursors.waitsForThePicture.value, isTrue);
  });

  testWidgets('a frame passed over, its picture never up, is waited for no '
      'more once one after it is', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);
    final cursors = session.playheadCursors;

    goes(session, 1);
    await aFrame(tester, session, screen);
    goes(session, 2);
    await aFrame(tester, session, screen);
    up(session, screen, cursors.stand);

    expect(cursors.cutFrame.value, 2);
    expect(cursors.waitsForThePicture.value, isFalse);
  });

  testWidgets('back on the frame that is up with another on its way, it '
      'goes with each as it comes', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);
    final cursors = session.playheadCursors;

    goes(session, 5);
    await aFrame(tester, session, screen);
    final five = cursors.stand;
    goes(session, 0);
    await aFrame(tester, session, screen);
    expect(cursors.cutFrame.value, 0);

    up(session, screen, five, toCome: true);
    expect(cursors.cutFrame.value, 5, reason: 'the picture of 5 is up');
    up(session, screen, cursors.stand);
    expect(cursors.cutFrame.value, 0);
  });

  testWidgets('a frame the canvas draws nothing for, its picture the one '
      'up, is gone to once the canvas has been handed it', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);

    goes(session, 5);
    await aFrame(tester, session, screen, drawing: false);

    expect(session.playheadCursors.cutFrame.value, 5);
  });

  testWidgets('⛔a canvas that goes nowhere holds nothing past the frame it '
      'was not handed', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);

    goes(session, 5);
    await aFrame(tester, session, screen, handed: false);

    expect(session.playheadCursors.cutFrame.value, 5);
  });

  testWidgets('a film that stands till the frame asked for is whole holds it '
      'there', (tester) async {
    final session = aSession();
    final screen = aCanvasToldOf(session);
    final cursors = session.playheadCursors;

    goes(session, 5);
    session.playheadCursors.canvas.awaitsTheFilm = true;
    await aFrame(tester, session, screen, handed: false);
    expect(cursors.cutFrame.value, 0);

    session.playheadCursors.canvas.awaitsTheFilm = false;
    expect(cursors.cutFrame.value, 5);
  });

  testWidgets('the screen gone, it goes at once; one gone after another has '
      'taken its place says nothing', (tester) async {
    final session = aSession();
    final first = aCanvasToldOf(session);
    final cursors = session.playheadCursors;
    final second = AScreenToldOf()
      ..standHanded = cursors.stand
      ..standUp = cursors.stand;

    session.playheadCursors.canvas.shownOn(second);
    goes(session, 5);
    session.playheadCursors.canvas.letGoOf(first);
    expect(cursors.cutFrame.value, 0);

    session.playheadCursors.canvas.letGoOf(second);
    expect(cursors.cutFrame.value, 5);
  });

  testWidgets("into another cut the cut's frame goes with the cut — the "
      "timeline's rows are its already — and the track's with the picture", (
    tester,
  ) async {
    final session = aSession();
    goes(session, 7);
    final screen = aCanvasToldOf(session);
    final cursors = session.playheadCursors;

    session.selectCut(b);
    expect(session.activeCutId, b, reason: '⛔premise: no picture to wait for');
    final frame = cursors.cutFrameNow();
    expect(frame, isNot(7), reason: '⛔premise');
    expect(cursors.cutFrame.value, frame);
    expect(cursors.trackFrame.value, 7);
    expect(cursors.waitsForThePicture.value, isTrue);

    await aFrame(tester, session, screen);
    up(session, screen, cursors.stand);
    expect(cursors.trackFrame.value, 24 + frame);
    expect(cursors.waitsForThePicture.value, isFalse);
  });

  testWidgets('an edit that moves the cut under a playhead that stays on its '
      'frame moves it at once', (tester) async {
    final session = aSession()..selectCut(b);
    goes(session, 3);
    aCanvasToldOf(session);
    expect(session.playheadCursors.trackFrame.value, 27, reason: '⛔premise');

    session.edgeDrag
      ..beginCutEdgeDrag(cutId: a, edge: TimelineBlockEdge.end)
      ..updateCutEdgeDrag(6)
      ..endCutEdgeDrag();

    expect(session.playheadCursors.trackFrame.value, 33);
    expect(session.playheadCursors.waitsForThePicture.value, isFalse);
  });
}
