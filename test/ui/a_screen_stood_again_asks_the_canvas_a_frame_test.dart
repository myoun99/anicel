@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_refusals.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_colors_rederive.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../helpers/a_move_lands.dart';
import '../helpers/panel_finders.dart' show visibleCanvasPoint;

/// 🚨THE SCREEN STOOD AGAIN IS WHERE A CANVAS ENGINE THAT WENT WITH IT IS
/// HEARD: `main` has every render object painted again by that word
/// (`LostScreen.stoodAgain` → [rederiveEverything], pinned in
/// `the_screen_standing_again_paints_everything_again_test.dart`), and the
/// canvas's picture, painted again, asks its engine a frame — whatever of
/// it changed. A device that is gone refuses that frame, and the app opens
/// another engine by the refusal ([EngineRefusals]) — before the user
/// touches anything.
///
/// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-
/// driver-on-the-main-pc): 「고쳣으면 메시지안뜨고 알아서 재개하는
/// 방향성아닌가?」 — and their answer to that card's Q4, 「지금대로 — 다음
/// 조작이 듣고 그때 되살린다」: no heartbeat asks an engine at rest. A
/// reset takes the whole adapter, the canvas engine's device with the
/// screen's, so this repaint is what hears it for a canvas nobody touches.
///
/// ⚠️What the pin is for: a picture box that drew only for what changed
/// since its last frame would stand on a gone engine till the next
/// operation, every other test green — the test door ([GpuEngine
/// .debugLose]) takes the canvas engine's device alone, the screen says
/// nothing of standing again, and the loss waits there for a frame of
/// another picture (🔬검증/서피스 2026-12-01: 55 steps of a playhead
/// inside a hold heard nothing, the first step onto another picture did).
void main() {
  testWidgets('the whole app painted again, the canvas asks its engine a '
      'frame: a device gone under it is heard there, and at rest is '
      'not', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final area = tester.widget<EditorCanvasArea>(find.byType(EditorCanvasArea));
    final session = area.session;
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final at = visibleCanvasPoint(tester);
    final pen = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    await pen.moveTo(at + const Offset(24, 6));
    await tester.pump();
    await pen.up();
    await tester.pumpAndSettle();
    await theMoveLands(tester, session);

    /// Frames in real time: what the engine is asked ends in it.
    Future<void> frames(int count) async {
      for (var i = 0; i < count; i += 1) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump();
      }
    }

    var asked = 0;
    final reported = FlutterError.onError;
    final uncaught = PlatformDispatcher.instance.onError;
    FlutterError.onError = (_) {};
    PlatformDispatcher.instance.onError = (_, _) => true;
    EngineRefusals.debugForget();
    EngineRefusals.install(
      openAnother: () async {
        asked += 1;
        letTheGoneAppGpuEngineGo();
      },
    );
    try {
      // A device that stands refuses nothing, painted again or not.
      rederiveEverything();
      await frames(12);
      expect(asked, 0, reason: '⛔premise: the engine stands');

      appGpuEngine.debugLose();
      await frames(12);
      expect(
        asked,
        0,
        reason: '⛔premise: a canvas at rest asks its engine nothing, so '
            'hears nothing of a device gone under it',
      );

      rederiveEverything();
      await frames(12);
      expect(
        asked,
        1,
        reason: 'painted again, the canvas asked a frame of the gone '
            'device and the app opened another engine by its refusal',
      );
    } finally {
      FlutterError.onError = reported;
      PlatformDispatcher.instance.onError = uncaught;
      EngineRefusals.debugForget();
      // No test leaves the app on a device that is gone.
      letTheGoneAppGpuEngineGo();
    }
  });
}
