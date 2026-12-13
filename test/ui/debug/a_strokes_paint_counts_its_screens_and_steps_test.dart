import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/ui_work_clock.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show debugOpenEngineScreen;
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/a_shown_surface.dart';
import '../../helpers/panel_finders.dart' show visibleCanvasPoint;

/// 🔬A STROKE'S FRAMES COUNT WHAT THEY SPEND DRAWING THE CANVAS'S SCREEN
/// AND WRITING THE STROKE'S STEPS INTO ITS PICTURE ([UiWorkClock]) — what
/// the debug window says of the longest frame's paint (`UiFrameClock`,
/// card the-start-of-every-stroke-stalls-on-the-galaxy-tab: build 1109's
/// first stroke on a Galaxy Tab painted 47–52 ms, and no line said on
/// what). The screens' and the steps' are the canvas's own: a pen drawn
/// on it, its screens open on the app's engine.
void main() {
  setUpAll(openAppGpuEngine);
  final opener = debugOpenEngineScreen;
  setUp(
    () => debugOpenEngineScreen = (_, width, height) async =>
        ScreenTexture.debugOnSurface(shownSurfaceOf(width, height)),
  );
  tearDown(() => debugOpenEngineScreen = opener);

  testWidgets('a stroke drawn on the canvas spends some of its frames '
      'drawing screens, and some writing its steps', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1393, 870));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    // The canvas's screen opens on the engine, in real time.
    for (var wait = 0; wait < 3; wait += 1) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    final (screens, steps) = (
      UiWorkClock.spent(UiWork.screens),
      UiWorkClock.spent(UiWork.steps),
    );

    final pen = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump(const Duration(milliseconds: 8));
    for (var step = 0; step < 6; step += 1) {
      await pen.moveBy(const Offset(6, 2));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await pen.up();
    await tester.pumpAndSettle();

    final drawn = UiWorkClock.spent(UiWork.screens) - screens;
    final written = UiWorkClock.spent(UiWork.steps) - steps;
    expect(drawn, greaterThan(0), reason: 'the canvas drew its frames');
    expect(written, greaterThan(0), reason: 'its steps were written');
  });
}
