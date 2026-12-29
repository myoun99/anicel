import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/playback/canvas_playback_controller.dart'
    show PlaybackScope;

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';

/// 🚨★★★THE FIRST STROKE AFTER A FRAME IS STEPPED TO, A ZOOM OR A PAN IS
/// SEEN AS THE NEXT ONE IS: the canvas lies beneath the window before the
/// pen comes, and a step waits for no frame of the app's from the first on.
///
/// 🔬검증/서피스 2026-12-27, filmed (card a-stroke-a-tenth-of-a-second-
/// behind-the-frame-key-shows-late), the first ink after the pen touched:
/// 55–107 ms on a frame stepped to, 41–88 after a zoom, 36–103 after a pan
/// — and 11–29 on a canvas a stroke was drawn on already.
void main() {
  opensTheEnginesScreens();

  /// More of the app's frames than a canvas takes to come to rest.
  const rest = 12;

  Future<AppOnTheGlass> aCanvasAtRest(
    WidgetTester tester, {
    bool beneath = true,
  }) async {
    final app = await AppOnTheGlass.open(tester, beneath: beneath);
    app.session.selectFrameIndex(1);
    await tester.pumpAndSettle();
    app.session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    return app;
  }

  for (final (said, moves) in <(String, void Function(AppOnTheGlass app))>[
    ('a frame is stepped to', (app) => app.session.selectFrameIndex(0)),
    (
      'a frame is stepped to and back, its picture up all the while',
      (app) => app.session
        ..selectFrameIndex(0)
        ..selectFrameIndex(1),
    ),
  ]) {
    testWidgets('🎯once $said', (tester) async {
      final app = await aCanvasAtRest(tester);
      moves(app);
      await app.frames(rest);
      expect(app.seesThrough, isTrue);

      final before = app.putBeneath;
      final pen = await app.aLine(const Offset(-200, 0), eachSeen: false);
      expect(
        app.putBeneath,
        greaterThan(before),
        reason: 'in no frame of the app\'s',
      );
      await pen.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('🎯a frame stepped to is drawn once, the canvas beneath till '
      'then', (tester) async {
    final app = await aCanvasAtRest(tester);
    await app.frames(rest);
    expect(app.seesThrough, isTrue, reason: '⛔premise');

    AppOnTheGlass.framesDrawn = 0;
    app.session.selectFrameIndex(0);
    await app.frames(2);
    expect(app.seesThrough, isFalse, reason: '⛔premise');
    expect(AppOnTheGlass.framesDrawn, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a run and a drag of the playhead leave it in the app\'s '
      'frames, however long a frame stands (관제 2026-12-27: 「재생하는 동안과 '
      '손가락으로 넘기는 동안에는 베끼지 않는 것」)', (tester) async {
    final app = await aCanvasAtRest(tester);
    final session = app.session;
    await app.frames(rest);
    expect(app.seesThrough, isTrue, reason: '⛔premise');

    final before = app.putBeneath;
    session.frameScrub.scrubFrameIndex(0);
    await app.frames(rest);
    expect(session.playheadIsCarried, isTrue, reason: '⛔premise');
    expect((app.putBeneath, app.seesThrough), (before, false));
    session.frameScrub.commitFrameScrub();
    await app.frames(rest);
    expect((app.putBeneath, app.seesThrough), (before + 1, true));

    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await app.frames(1);
    expect(session.playheadIsCarried, isTrue, reason: '⛔premise');
    final played = app.putBeneath;
    await app.frames(60);
    expect(app.putBeneath, played);
    playback.stop();
    await app.frames(rest);
    expect(app.putBeneath, greaterThan(played));
    expect(app.seesThrough, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨turned off, nothing is put beneath and the app at rest makes '
      'no frame', (tester) async {
    final app = await aCanvasAtRest(tester, beneath: false);
    app.session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect((app.putBeneath, app.seesThrough), (0, false));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
