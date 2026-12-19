import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/timeline_coverage.dart' show TimelineBlockEdge;
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show standingPicturesOf;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/shown_with_the_picture.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show debugOpenEngineScreen;
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/playback_clock_mount.dart';
import 'package:anicel/src/ui/session/playhead_cursors.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens, theFrameIsShown;
import '../../helpers/a_move_lands.dart';
import '../../helpers/a_shown_surface.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/settle_async.dart';

/// 🚨THE EDITOR'S OWN CANVAS SAYS WHOSE PICTURE IS UP, AND THE PLAYHEAD IS
/// DRAWN THERE — standing, scrubbed, and under a run of the cut or of the
/// film (`FrameOnCanvas`, `PlayheadCursors`; D7-2-Q4, 유저 2026-12-19:
/// 「눈금자가 캔버스를 따라간다」).
///
/// The test is the canvas's GPU: a frame drawn is not up till it lets go.
void main() {
  opensTheEnginesScreens();

  /// What the GPU is held by: null while it finishes what it is handed.
  Completer<void>? held;

  late final opener = debugOpenEngineScreen;

  setUp(() {
    held = null;
    final openedBefore = opener;
    addTearDown(() => debugOpenEngineScreen = openedBefore);
    // Three surfaces in turn, as the app's screens have.
    debugOpenEngineScreen = (_, width, height) async {
      final first = shownScreens.length + 1;
      final surfaces = {
        for (var i = 0; i < 3; i += 1)
          first + i: shownSurfaceOf(width, height),
      };
      shownScreens.addAll(surfaces);
      return ScreenTexture.debugInTurn(
        surfaces,
        done: () async {
          await held?.future;
          return null;
        },
      );
    };
  });

  void holdTheGpu() => held = Completer<void>();
  void letItGo() {
    final was = held!;
    held = null;
    was.complete();
  }

  /// The canvas on a cut with a drawing over frames 0–4 and another over
  /// the rest, both pictures made, standing on 0 with its frame up.
  ///
  /// Off the screen while [away] says so, as a canvas is whose tab is not
  /// the one in front.
  Future<EditorSessionManager> aCanvas(
    WidgetTester tester, {
    ValueListenable<bool>? away,
  }) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    for (final (frame, held) in [(0, 4), (5, 18)]) {
      session.selectFrameIndex(frame);
      drawOnCurrentFrame(session);
      session.edgeDrag
        ..beginExposureEdgeDrag(
          layerId: session.activeLayerId!,
          blockStartIndex: frame,
          edge: TimelineBlockEdge.end,
        )
        ..updateExposureEdgeDrag(held)
        ..endExposureEdgeDrag();
    }
    final tool = ValueNotifier(BrushToolState.defaults);
    final camera = ValueNotifier(false);
    final dim = ValueNotifier(0.5);
    addTearDown(tool.dispose);
    addTearDown(camera.dispose);
    addTearDown(dim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaybackClockMount(
            controller: session.playbackRig.playback,
            child: ValueListenableBuilder<bool>(
              valueListenable: away ?? const AlwaysStoppedAnimation(false),
              builder: (context, away, canvas) =>
                  Offstage(offstage: away, child: canvas),
              child: EditorCanvasArea(
                session: session,
                brushToolState: tool,
                cameraViewEnabled: camera,
                cameraDimOpacity: dim,
              ),
            ),
          ),
        ),
      ),
    );
    for (final frame in [5, 0]) {
      session.frameScrub.scrubFrameIndex(frame);
      await theMoveLands(tester, session);
      await theFrameIsShown(tester);
    }
    final cursors = session.playheadCursors;
    expect(
      await settleAsync(
        tester,
        () =>
            identical(cursors.canvas.screen?.standUp, cursors.stand) &&
            !cursors.waitsForThePicture.value,
      ),
      isTrue,
      reason: '⛔premise: the canvas stands on frame 0, its frame up',
    );
    bool made(int frame) => session.playbackRig.framePictures.has(
      standingPicturesOf(
        session.activeCutOrNull!,
        frame,
        session.onionSkin.settings.value.placement,
      ).frame,
    );
    expect(
      [for (var frame = 0; frame < 24; frame += 1) made(frame)],
      everyElement(isTrue),
      reason: '⛔premise: two pictures, over every frame of the cut',
    );
    return session;
  }

  /// The warmer's debounced timers cannot be cancelled by a dispose.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('🚨scrubbed to a frame, it stays till the GPU has finished its '
      'picture, and goes in the frame that shows it', (tester) async {
    final session = await aCanvas(tester);
    final cursors = session.playheadCursors;

    holdTheGpu();
    session.frameScrub.scrubFrameIndex(5);
    expect(session.currentFrameIndex, 5, reason: '⛔premise: it waits for no '
        'picture to be made');
    for (var frame = 0; frame < 4; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(cursors.cutFrame.value, 0);
      expect(cursors.waitsForThePicture.value, isTrue);
    }

    letItGo();
    await tester.pump(const Duration(milliseconds: 16));
    expect(cursors.canvas.screen?.standUp, same(cursors.stand));
    expect(cursors.cutFrame.value, 5);
    expect(cursors.waitsForThePicture.value, isFalse);
    await drain(tester);
  });

  testWidgets('what Flutter lays over the canvas waits with it: what lies on '
      'the canvas, and the row\'s box over the tools', (tester) async {
    final session = await aCanvas(tester);

    expect(
      [
        for (final over in tester.widgetList<ShownWithThePicture>(
          find.byType(ShownWithThePicture),
        ))
          over.waits,
      ],
      List.filled(2, same(session.playheadCursors.waitsForThePicture)),
    );
    await drain(tester);
  });

  testWidgets('a canvas off the screen, which no paint comes to, holds '
      'nothing', (tester) async {
    final away = ValueNotifier(false);
    addTearDown(away.dispose);
    final session = await aCanvas(tester, away: away);
    final cursors = session.playheadCursors;
    away.value = true;
    await tester.pump();

    session.frameScrub.scrubFrameIndex(5);
    await theMoveLands(tester, session);
    await tester.pump(const Duration(milliseconds: 16));

    expect(session.currentFrameIndex, 5, reason: '⛔premise');
    expect(cursors.cutFrame.value, 5);
    expect(cursors.waitsForThePicture.value, isFalse);
    await drain(tester);
  });

  testWidgets('a canvas asked to draw again after it has painted has its '
      'frame on its way till it paints', (tester) async {
    final session = await aCanvas(tester);
    final screen = session.playheadCursors.canvas.screen!;
    expect(screen.isOnItsWay, isFalse, reason: '⛔premise');

    (screen as RenderObject).markNeedsPaint();
    expect(screen.isOnItsWay, isTrue);

    await tester.pump();
    expect(screen.isOnItsWay, isFalse);
    await drain(tester);
  });

  testWidgets('a frame that shows the picture up already is gone to with the '
      'GPU asked for nothing', (tester) async {
    final session = await aCanvas(tester);
    final cursors = session.playheadCursors;

    holdTheGpu();
    session.frameScrub.scrubFrameIndex(3);
    expect(session.currentFrameIndex, 3, reason: '⛔premise');
    await tester.pump(const Duration(milliseconds: 16));

    expect(cursors.cutFrame.value, 3);
    expect(cursors.waitsForThePicture.value, isFalse);
    letItGo();
    await drain(tester);
  });

  for (final scope in PlaybackScope.values) {
    testWidgets('🚨under a run of ${scope.name} it is drawn for the picture '
        'up at every frame of the app\'s', (tester) async {
      final session = await aCanvas(tester);
      final cursors = session.playheadCursors;
      final playback = session.playbackRig.playback;

      playback.play(scope: scope);
      final drawn = <int>{};
      var held = 0;

      /// The second drawing's picture is up just where the playhead is
      /// drawn on one of its frames.
      void together(String when) {
        final up = cursors.canvas.screen?.standUp as PlayheadStand?;
        expect(up, isNotNull, reason: '⛔premise: the run is on the canvas');
        expect(
          cursors.cutFrame.value >= 5,
          up!.cutFrame >= 5,
          reason: '$when: drawn on ${cursors.cutFrame.value}, the picture of '
              '${up.cutFrame} up',
        );
        drawn.add(cursors.cutFrame.value);
      }

      for (var frame = 0; frame < 90; frame += 1) {
        // The GPU's word of a frame comes after the frame that asked — two
        // after, every third.
        final late = frame % 3 == 0;
        holdTheGpu();
        await tester.pump(const Duration(milliseconds: 16));
        together('a frame made');
        if (late) {
          await tester.pump(const Duration(milliseconds: 16));
          together('the next made, the GPU at it still');
        }
        if (cursors.waitsForThePicture.value) {
          held += 1;
        }
        letItGo();
        await tester.idle();
        together('the GPU done');
      }
      expect(playback.isActive, isTrue, reason: '⛔premise: it still runs');
      expect(held, greaterThan(0), reason: '⛔premise: the GPU held it');
      expect(drawn.length, greaterThan(20), reason: 'it goes with the run');
      playback.stop();
      await drain(tester);
    });
  }
}
