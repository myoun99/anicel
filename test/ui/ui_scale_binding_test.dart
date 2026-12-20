import 'dart:developer' show Timeline;
import 'dart:io' show Directory, File;
import 'dart:ui' as ui show PointerChange, PointerData, PointerDataPacket;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/main.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/pointer_clock.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/effective_device_pixel_ratio.dart';
import 'package:anicel/src/ui/ui_scale.dart';

import '../helpers/chrome_drawn_at.dart';
import '../helpers/scaled_test_binding.dart';

void main() {
  final binding = ScaledTestBinding.ensureInitialized();

  setUp(() => drawChromeAt(1));
  tearDown(() => AppUiScale.stop.value = AppUiScale.defaultStop);

  testWidgets('the scale multiplies into the ROOT device matrix', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox.expand());
    final raw = tester.view.devicePixelRatio;
    double root() => binding.renderViews.single.configuration.devicePixelRatio;
    expect(root(), raw);

    drawChromeAt(1.25);
    await tester.pump();
    expect(root(), closeTo(raw * 1.25, 1e-9));

    drawChromeAt(0.75);
    await tester.pump();
    expect(root(), closeTo(raw * 0.75, 1e-9));
  });

  testWidgets('the root matrix is a PURE SCALE — no translation', (
    tester,
  ) async {
    // The invariant the whole quantization round rests on: the root child's
    // origin is exactly on the device grid, so any app-chosen integral
    // device offset keeps its descendants there. A UI scale must not put a
    // translation into that matrix.
    drawChromeAt(1.1);
    await tester.pumpWidget(const SizedBox.expand());
    final matrix = binding.renderViews.single.configuration.toMatrix();
    expect(matrix.getTranslation().x, 0);
    expect(matrix.getTranslation().y, 0);
    expect(matrix.getTranslation().z, 0);
    final raw = tester.view.devicePixelRatio;
    expect(matrix.entry(0, 0), closeTo(raw * 1.1, 1e-9));
    expect(matrix.entry(1, 1), closeTo(raw * 1.1, 1e-9));
  });

  testWidgets('scaling up SHRINKS the logical box the child is given', (
    tester,
  ) async {
    // 🚨The half that is easy to forget. Chrome that scales up without a
    // smaller logical box lays a window's worth of UI out past the edge of
    // the window, and nothing reports it — the overflow banner only fires
    // inside a flex.
    late Size given;
    Widget probe() => LayoutBuilder(
      builder: (context, constraints) {
        given = constraints.biggest;
        return const SizedBox.expand();
      },
    );
    await tester.pumpWidget(probe());
    final unscaled = given;

    drawChromeAt(1.25);
    await tester.pumpWidget(probe());
    expect(given.width, closeTo(unscaled.width / 1.25, 1e-9));
    expect(given.height, closeTo(unscaled.height / 1.25, 1e-9));

    drawChromeAt(0.9);
    await tester.pumpWidget(probe());
    expect(given.width, closeTo(unscaled.width / 0.9, 1e-9));
  });

  testWidgets('a scale change forces a frame on its own', (tester) async {
    // Nobody calls `setState` for the binding half: the notifier's listener
    // is the only path from "the user picked 125%" to a relaid-out window.
    late Size given;
    await tester.pumpWidget(
      LayoutBuilder(
        builder: (context, constraints) {
          given = constraints.biggest;
          return const SizedBox.expand();
        },
      ),
    );
    final unscaled = given;
    drawChromeAt(1.5);
    // ⛔No `pumpWidget` — the widget tree is untouched. Only the binding's
    // listener can produce a new layout here.
    await tester.pump();
    expect(given.width, closeTo(unscaled.width / 1.5, 1e-9));
  });

  group('the POINTER is converted with the effective ratio', () {
    // 🚨The half that is invisible to every ordinary widget test.
    // `WidgetTester.tap` hands `handlePointerEvent` an already-logical
    // position and never runs `PointerEventConverter`, so a tap test
    // passes at every scale whether or not the conversion is right. These
    // push a real `PointerDataPacket` with PHYSICAL coordinates, which is
    // the only path that exercises it.
    // ⚠️A press and its release, in one packet. A second `down` for a
    // pointer that never went up is dropped before it reaches the tree —
    // which is how the first draft of this file measured only its first
    // ladder stop and looked like a conversion bug at the second.
    Future<void> sendTap(WidgetTester tester, Offset physical) async {
      ui.PointerData at(ui.PointerChange change) => ui.PointerData(
        viewId: tester.view.viewId,
        change: change,
        kind: PointerDeviceKind.touch,
        physicalX: physical.dx,
        physicalY: physical.dy,
      );
      binding.pumpPointerPacket(
        ui.PointerDataPacket(
          data: <ui.PointerData>[
            at(ui.PointerChange.down),
            at(ui.PointerChange.up),
          ],
        ),
      );
      await tester.pump();
    }

    for (final stop in AppUiScale.ladder) {
      testWidgets(
        'a press lands where it was aimed at ${AppUiScale.label(stop)}',
        (tester) async {
          AppUiScale.stop.value = stop;
          Offset? pressedAt;
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Listener(
                // ⚠️`deferToChild` is the default and an empty `SizedBox` is
                // not hit-testable, so without this the press converts
                // correctly and then hits nothing.
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => pressedAt = event.position,
                child: const SizedBox.expand(),
              ),
            ),
          );

          final root = tester.view.devicePixelRatio * stop * 0.8;
          const physical = Offset(600, 400);
          await sendTap(tester, physical);

          expect(pressedAt, isNotNull);
          // The logical coordinate the tree is laid out in — physical over
          // the ratio the ROOT MATRIX uses, not over the raw one. Divide by
          // the raw ratio instead and this is off by exactly the scale.
          expect(pressedAt!.dx, closeTo(physical.dx / root, 1e-9));
          expect(pressedAt!.dy, closeTo(physical.dy / root, 1e-9));
        },
      );
    }

    testWidgets('a press reaches the button under those physical pixels', (
      tester,
    ) async {
      // The user-facing form of the same claim: the thing you can see at
      // those pixels is the thing that gets pressed.
      drawChromeAt(1.25);
      var pressed = false;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          // ⚠️CENTRED, and small. A target at the origin survives the bug:
          // a 25% error on a centre of (20,20) is 5px, still inside a 40px
          // box, so the pin would pass with the raw ratio. Out at the
          // middle of the tree the same 25% is hundreds of pixels.
          child: Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => pressed = true,
              child: const SizedBox(width: 24, height: 24),
            ),
          ),
        ),
      );

      final box = tester.renderObject<RenderBox>(find.byType(GestureDetector));
      final logicalCentre = box.localToGlobal(box.size.center(Offset.zero));
      final ratio = tester.view.devicePixelRatio * 1.25;
      await sendTap(tester, logicalCentre * ratio);

      expect(
        pressed,
        isTrue,
        reason:
            'the 40x40 box painted at those device pixels must be the '
            'one the press reaches — divide by the raw ratio instead and '
            'the press lands 25% away and misses',
      );
    });

    // 🔬The debug window's longest waits ([PointerClock.longestWaits]):
    // read here, where a packet comes in, before any of its handlers.
    testWidgets('a packet tells how long it waited since its first point '
        'was stamped, the window shut', (tester) async {
      FrameStats.forgetTheLongest();
      addTearDown(FrameStats.forgetTheLongest);
      await tester.pumpWidget(const SizedBox.expand());
      expect(
        MeasurementMode.debugWindow.value,
        isFalse,
        reason: '⛔premise: the window is shut',
      );
      final stamped = Duration(microseconds: Timeline.now - 52000);
      ui.PointerData at(ui.PointerChange change, Duration timeStamp) =>
          ui.PointerData(
            viewId: tester.view.viewId,
            timeStamp: timeStamp,
            change: change,
            kind: PointerDeviceKind.touch,
            physicalX: 600,
            physicalY: 400,
          );

      binding.pumpPointerPacket(
        ui.PointerDataPacket(
          data: <ui.PointerData>[
            at(ui.PointerChange.down, stamped),
            at(ui.PointerChange.up, stamped + const Duration(seconds: 1)),
          ],
        ),
      );
      await tester.pump();

      expect(
        PointerClock.longestWaits.all.single.micros,
        inInclusiveRange(52000, 552000),
        reason: 'from its first point, not its last',
      );
    });

    // 🔬The frame statistics' pointer line ([PointerClock]): timed here,
    // where a packet comes in, round all its points' handlers.
    testWidgets('a packet is timed while the frame statistics are up — its '
        'points counted, what its handlers kept this thread for in it — and '
        'not while they are off', (tester) async {
      PointerClock.forget();
      addTearDown(PointerClock.forget);
      addTearDown(MeasurementMode.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) {
              final since = Stopwatch()..start();
              while (since.elapsedMilliseconds < 30) {}
            },
            child: const SizedBox.expand(),
          ),
        ),
      );

      await sendTap(tester, const Offset(600, 400));
      expect(PointerClock.packetsCounted, 0, reason: 'the statistics are off');

      MeasurementMode.debugWindow.value = true;
      await sendTap(tester, const Offset(600, 400));

      expect(PointerClock.packetsCounted, 1);
      expect(PointerClock.pointsCounted, 2, reason: 'a press and its lift');
      expect(PointerClock.packetMicros.single, greaterThanOrEqualTo(30000));
      expect(PointerClock.microsCounted, PointerClock.packetMicros.single);
    });
  });

  testWidgets('🎯the app knows the ratio and the size it is drawn at, at '
      'whatever stop', (tester) async {
    // The widget half and the root, side by side in the REAL app: one of
    // them reading the stop where the other reads what is drawn would lay
    // every dialog, inset and grid snap out beside the pixels.
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(2880, 1800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const AnicelApp());
    for (final stop in [1.0, 0.7, 1.5]) {
      AppUiScale.stop.value = stop;
      await tester.pump();
      final root = binding.renderViews.single;
      final inside = tester.element(find.byType(EditorWorkspace));
      expect(
        EffectiveDevicePixelRatio.of(inside),
        root.configuration.devicePixelRatio,
        reason: 'at ${AppUiScale.label(stop)}',
      );
      final known = MediaQuery.sizeOf(inside);
      expect(known.width, closeTo(root.size.width, 1e-6));
      expect(known.height, closeTo(root.size.height, 1e-6));
    }
  });

  test('⛔nothing is drawn at the stop itself', () {
    // The lab mounts its own shell ([brush_lab_main.dart]), which no test
    // stands up.
    final shells = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          ...RegExp(
            r'uiScale: (AppUiScale\.[\w.]+)',
          ).allMatches(file.readAsStringSync()).map((m) => m.group(1)),
    ];
    expect(shells, hasLength(greaterThanOrEqualTo(3)));
    expect(shells.toSet(), {'AppUiScale.drawn'});
  });

  testWidgets('🎯100% draws what 80% did, and every stop its share of it '
      '(유저 2026-12-20)', (tester) async {
    await tester.pumpWidget(const SizedBox.expand());
    final raw = tester.view.devicePixelRatio;
    for (final stop in AppUiScale.ladder) {
      AppUiScale.stop.value = stop;
      await tester.pump();
      expect(
        binding.renderViews.single.configuration.devicePixelRatio,
        closeTo(raw * stop * 0.8, 1e-9),
        reason: 'stop ${AppUiScale.label(stop)}',
      );
    }
    AppUiScale.stop.value = AppUiScale.defaultStop;
    await tester.pump();
    expect(
      binding.renderViews.single.configuration.devicePixelRatio,
      raw * 0.8,
      reason: 'the very ratio 80% had: nothing lands a hair beside it',
    );
  });
}
