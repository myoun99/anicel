import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/test_window.dart';

/// Card the-flip-hud-shows-one-step-before (2027-01-02): a canvas goes to a
/// frame with its picture, so a step of a flip lands once that is made — and
/// the flip window stands where it landed, the fingers still down or lifted
/// since.
///
/// ↩️The window read the session as the step was asked, from when every
/// step landed as it was: at a frame whose picture was to be made, it
/// stood on the one before till the next step.
void main() {
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  /// The app on the first of four drawings, its picture there and the next
  /// ones' to be made.
  Future<(EditorSessionManager, FlipHudController)> standing(
    WidgetTester tester,
  ) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.flip,
    );
    openTestWindow(tester, const Size(1600, 900));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final page = tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));
    final session = page.session;
    for (final at in [0, 1, 2, 3]) {
      session.selectFrameIndex(at);
      await theMoveLands(tester, session);
      drawOnCurrentFrame(session);
      await tester.pumpAndSettle();
    }
    session.selectFrameIndex(0);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    expect(
      await settleAsync(
        tester,
        () => [0, 1, 2, 3].every((at) => pictureIsThere(session, at)),
      ),
      isTrue,
      reason: '⛔premise: the canvas stands with its picture',
    );
    final cut = session.requireActiveCut;
    final row = session.activeLayer!;
    for (final at in [1, 2, 3]) {
      inkCel(
        session,
        session.brushFrameKeyForCut(
          cut,
          row.id,
          PictureId.first(row.timeline[at]!.frameId!),
        ),
        canvasSize: cut.canvasSize,
        at: CanvasPoint(x: 40, y: 40),
        size: 6,
      );
    }
    expect(pictureIsThere(session, 0), isTrue, reason: '⛔premise');
    expect(pictureIsThere(session, 1), isFalse, reason: '⛔premise');
    return (session, page.flipHud!);
  }

  for (final lifted in [false, true]) {
    testWidgets('🎯the flip window stands on the frame its step lands on, the '
        'finger ${lifted ? 'lifted since' : 'down'}', (tester) async {
      final (session, hud) = await standing(tester);
      final finger = await tester.startGesture(
        visibleCanvasPoint(tester),
        kind: PointerDeviceKind.touch,
      );
      await finger.moveBy(
        const Offset(CanvasViewportGestureLayer.flipStepExtent + 12, 2),
      );
      expect(
        session.standsWithItsPicture.waitsFor.value,
        1,
        reason: '⛔premise: the step waits for its picture',
      );
      expect(hud.snapshot.frameIndex, 0, reason: 'nothing has landed');
      if (lifted) {
        await finger.up();
      }

      await theMoveLands(tester, session);

      expect(session.currentFrameIndex, 1, reason: '⛔premise: landed');
      expect(hud.visible, isTrue);
      expect(hud.snapshot.frameIndex, 1);
      if (!lifted) {
        await finger.up();
      }
      await tester.pump(FlipHudController.holdAfterRelease);
      expect(hud.visible, isFalse, reason: 'and it goes as it went');
      await tester.pumpAndSettle();
    });
  }
}
