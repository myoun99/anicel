import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_frame_grid_settings.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/inbetween_mark.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart';
import 'package:anicel/src/ui/canvas/flip_hud_model.dart';
import 'package:anicel/src/ui/canvas/flip_hud_overlay.dart';
import 'package:anicel/src/models/app_input_settings.dart';

/// The flip HUD's state: ONE haptic rule, and a window that never owns
/// the cursor.
final _testOwner = Object();

void main() {
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  // A ► 2 empty, block '1' (3f), block '2' (2f), 3 empty, block '3' (1f),
  // 4 empty. B ► nothing at all: standing on it is standing on nothing.
  const rowA = FlipHudRow(
    name: 'A',
    kind: LayerKind.animation,
    runs: [
      FlipHudRun(startIndex: 2, length: 3, label: '1'),
      FlipHudRun(startIndex: 5, length: 2, label: '2'),
      FlipHudRun(startIndex: 10, length: 1, label: '3'),
    ],
  );
  const rowB = FlipHudRow(
    name: 'B',
    kind: LayerKind.animation,
    runs: <FlipHudRun>[],
  );

  group('the one haptic rule', () {
    late FlipHudController controller;
    late List<int> ticks;
    var frame = 0;
    var rowIndex = 0;
    FlipHudStack? inside;
    var clock = DateTime(2026);

    setUp(() {
      frame = 0;
      rowIndex = 0;
      inside = null;
      clock = DateTime(2026);
      ticks = <int>[];
      controller =
          FlipHudController(
            hapticTick: () => ticks.add(ticks.length),
            hapticsEnabled: () => true,
            clock: () => clock,
          )..bind(
            _testOwner,
            (_) => FlipHudSnapshot(
              rows: const [rowA, rowB],
              rowIndex: rowIndex,
              frameIndex: frame,
              frameCount: 15,
              inside: inside,
            ),
          );
    });

    tearDown(() => controller.dispose());

    /// Lands the cursor somewhere and lets the controller read it, a
    /// comfortable step past the coalesce window so these assertions are
    /// about the RULE rather than about the throttle.
    void land(int next, {int row = 0}) {
      frame = next;
      rowIndex = row;
      clock = clock.add(FlipHudController.hapticCoalesce * 2);
      controller.refresh();
    }

    test('a different drawing ticks; a hold inside one does not', () {
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );
      expect(ticks, isEmpty, reason: 'showing the window is not a step');

      land(2); // onto block '1'
      expect(ticks.length, 1);

      land(3); // its hold — same picture
      expect(ticks.length, 1);

      land(5); // onto block '2'
      expect(ticks.length, 2);
    });

    test('another layer of the cel ticks, and the finger that shows them '
        'does not (F-769)', () {
      const layers = [rowA, rowB];
      frame = 2;
      inside = (rows: layers, rowIndex: 0);
      controller.begin(
        axis: FlipHudAxis.row,
        anchor: Offset.zero,
        fine: false,
      );
      controller.refresh(fine: true);
      expect(ticks, isEmpty, reason: 'the window alone turned');
      expect(controller.fine, isTrue);

      inside = (rows: layers, rowIndex: 1);
      land(2);
      expect(ticks.length, 1);
      land(2); // at the cel's last: it goes no further
      expect(ticks.length, 1);
    });

    test('empty space is silent, in and out', () {
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );
      land(5); // block '2'
      expect(ticks.length, 1);

      land(7); // into the gap
      land(8); // still in it
      land(9);
      expect(ticks.length, 1, reason: 'nothing was drawn there');

      land(10); // out onto block '3'
      expect(ticks.length, 2);
    });

    test('a clamped end never ticks', () {
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );
      land(10);
      expect(ticks.length, 1);

      // The session refused to move — the same frame lands again.
      land(10);
      land(10);
      expect(ticks.length, 1);
    });

    test('a row with no cel under the cursor is silent', () {
      controller.begin(
        axis: FlipHudAxis.row,
        anchor: Offset.zero,
        fine: false,
      );
      land(2); // row A, block '1'
      expect(ticks.length, 1);

      land(2, row: 1); // row B holds nothing here
      expect(ticks.length, 1);

      land(2); // back onto A
      expect(ticks.length, 2);
    });

    test('the preference silences the motor without changing the rest', () {
      var quiet = false;
      final muted =
          FlipHudController(
            hapticTick: () => ticks.add(ticks.length),
            hapticsEnabled: () => !quiet,
          )..bind(
            _testOwner,
            (_) => FlipHudSnapshot(
              rows: const [rowA],
              rowIndex: 0,
              frameIndex: frame,
              frameCount: 15,
            ),
          );
      addTearDown(muted.dispose);
      muted.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );
      quiet = true;
      frame = 2;
      muted.refresh();
      expect(ticks, isEmpty);
      expect(muted.visible, isTrue, reason: 'the window still shows');
    });
  });

  group('a fast sweep', () {
    test('coalesces rather than queueing a backlog', () {
      var frame = 0;
      final ticks = <int>[];
      final controller =
          FlipHudController(
            hapticTick: () => ticks.add(ticks.length),
            hapticsEnabled: () => true,
            // A frozen clock IS the fast sweep: every crossing inside one
            // coalesce window.
            clock: () => DateTime(2026),
          )..bind(
            _testOwner,
            (_) => FlipHudSnapshot(
              rows: const [rowA],
              rowIndex: 0,
              frameIndex: frame,
              frameCount: 15,
            ),
          );
      addTearDown(controller.dispose);
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );

      // Three different blocks crossed inside one coalesce window.
      for (final next in [2, 5, 10]) {
        frame = next;
        controller.refresh();
      }

      expect(ticks.length, 1);
    });
  });

  group('the slide keeps up with the hand', () {
    test('a leg never outlasts the gap between the steps it joins', () {
      // An implicit animation restarts at full duration on every target
      // change, so a leg longer than the step interval never lands: the
      // strip trails the hand for as long as the sweep continues.
      expect(FlipHudMetrics.slideFor(null), FlipHudMetrics.slide);
      expect(
        FlipHudMetrics.slideFor(const Duration(milliseconds: 400)),
        FlipHudMetrics.slide,
        reason: 'a leisurely flip gets the full slide',
      );
      expect(
        FlipHudMetrics.slideFor(const Duration(milliseconds: 40)),
        const Duration(milliseconds: 40),
        reason: 'a brisk sweep gets a leg that lands in time',
      );
      expect(
        FlipHudMetrics.slideFor(const Duration(milliseconds: 8)),
        Duration.zero,
        reason: 'below a frame or two a tween is a cut anyway',
      );
    });

    test('the interval is measured landing to landing, not per notify', () {
      var frame = 0;
      var layer = 0;
      var clock = DateTime(2026);
      final controller =
          FlipHudController(
            hapticTick: () {},
            hapticsEnabled: () => false,
            clock: () => clock,
          )..bind(
            _testOwner,
            (_) => FlipHudSnapshot(
              rows: const [rowA],
              rowIndex: 0,
              frameIndex: frame,
              frameCount: 15,
              inside: (rows: const [rowA, rowB], rowIndex: layer),
            ),
          );
      addTearDown(controller.dispose);
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );
      expect(controller.lastStepInterval, isNull);

      clock = clock.add(const Duration(milliseconds: 30));
      frame = 2;
      controller.refresh();
      expect(
        controller.lastStepInterval,
        isNull,
        reason: 'the first landing has nothing to measure against',
      );

      clock = clock.add(const Duration(milliseconds: 30));
      frame = 5;
      controller.refresh();
      expect(controller.lastStepInterval, const Duration(milliseconds: 30));

      // A modifier change re-renders without moving the cursor; letting
      // that re-time the slide would size the next leg off a non-event.
      clock = clock.add(const Duration(milliseconds: 500));
      controller.refresh(fine: true);
      expect(controller.lastStepInterval, const Duration(milliseconds: 30));

      // Another layer of the cel is a landing as another frame is.
      layer = 1;
      controller.refresh();
      expect(controller.lastStepInterval, const Duration(milliseconds: 500));
    });
  });

  group('the window\'s lifetime', () {
    testWidgets('shows on the lock, holds after the lift, then lets go', (
      tester,
    ) async {
      final controller =
          FlipHudController(hapticTick: () {}, hapticsEnabled: () => true)
            ..bind(
            _testOwner,
              (_) => const FlipHudSnapshot(
                rows: [rowA],
                rowIndex: 0,
                frameIndex: 2,
                frameCount: 15,
              ),
            );
      addTearDown(controller.dispose);

      expect(controller.visible, isFalse);
      expect(controller.displayAxis, isNull);

      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: const Offset(120, 240),
        fine: false,
      );
      expect(controller.visible, isTrue);
      expect(controller.axis, FlipHudAxis.frame);

      controller.end();
      // The live axis is gone at once; the picture is not.
      expect(controller.axis, isNull);
      expect(controller.visible, isTrue);
      expect(controller.displayAxis, FlipHudAxis.frame);

      await tester.pump(FlipHudController.holdAfterRelease);
      expect(controller.visible, isFalse);
      expect(controller.displayAxis, FlipHudAxis.frame, reason: 'fading');

      await tester.pump(FlipHudController.fadeOut);
      expect(controller.displayAxis, isNull);
      expect(controller.anchor, isNull);
    });

    testWidgets('what lands after the lift is read while the window is held, '
        'and ticks by the one rule', (tester) async {
      var frame = 2;
      var ticks = 0;
      final controller =
          FlipHudController(
            hapticTick: () => ticks += 1,
            hapticsEnabled: () => true,
          )..bind(
            _testOwner,
            (_) => FlipHudSnapshot(
              rows: const [rowA],
              rowIndex: 0,
              frameIndex: frame,
              frameCount: 15,
            ),
          );
      addTearDown(controller.dispose);
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );
      controller.end();

      frame = 3; // the same block's hold
      controller.refresh();
      expect(controller.snapshot.frameIndex, 3);
      expect(controller.displayAxis, FlipHudAxis.frame);
      expect(ticks, 0, reason: 'the same picture');
      frame = 5; // onto block '2'
      controller.refresh();
      expect(controller.snapshot.frameIndex, 5);
      expect(ticks, 1);

      await tester.pump(FlipHudController.holdAfterRelease);
      expect(controller.visible, isFalse, reason: 'it goes as it went');
      frame = 10;
      controller.refresh();
      expect(controller.visible, isFalse, reason: 'and nothing calls it back');
      expect(ticks, 1);
      await tester.pump(FlipHudController.fadeOut);
      expect(controller.displayAxis, isNull);
    });

    testWidgets('a cut with nothing in it never shows the window', (
      tester,
    ) async {
      final controller = FlipHudController(
        hapticTick: () {},
        hapticsEnabled: () => true,
      )..bind(_testOwner, (_) => FlipHudSnapshot.empty);
      addTearDown(controller.dispose);

      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: Offset.zero,
        fine: false,
      );

      expect(controller.visible, isFalse);
      expect(controller.displayAxis, isNull);
    });
  });

  group('driven by a real flip gesture', () {
    /// The canvas gesture layer with the window over it. [xSheet] is the
    /// timeline turned to the sheet, which is what the shell tells the HUD
    /// (`syncFlipAxisWithTimeline`).
    Future<FlipHudController> pumpLayer(
      WidgetTester tester, {
      bool xSheet = false,
    }) async {
      AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
        touchDragOneFinger: CanvasTouchDragAction.flip,
      );
      final controller =
          FlipHudController(hapticTick: () {}, hapticsEnabled: () => false)
            ..framesRunVertically = xSheet
            ..bind(
            _testOwner,
              (_) => const FlipHudSnapshot(
                rows: [rowA, rowB],
                rowIndex: 0,
                frameIndex: 2,
                frameCount: 15,
              ),
            );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasViewportGestureLayer(
              viewport: CanvasViewport(),
              onViewportChanged: (_) {},
              onInvokeAction: (_) {},
              flipHud: controller,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const SizedBox.expand(),
                  FlipHudOverlay(controller: controller),
                ],
              ),
            ),
          ),
        ),
      );
      return controller;
    }

    testWidgets('the window appears on the AXIS LOCK, not on touchdown', (
      tester,
    ) async {
      final controller = await pumpLayer(tester);

      final finger = await tester.startGesture(
        const Offset(300, 400),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();
      expect(
        controller.visible,
        isFalse,
        reason: 'a tap or a plain pan must never flash it',
      );

      // ⚠️H30: the lock waits for the first flip STEP now, so a distance
      // literal here would silently stop reaching it. Expressed against
      // the constant so it cannot drift again.
      await finger.moveBy(const Offset(CanvasViewportGestureLayer.flipStepExtent + 12, 2));
      await tester.pump();
      expect(controller.visible, isTrue);
      expect(controller.axis, FlipHudAxis.frame);
      expect(find.byKey(const ValueKey<String>('flip-hud')), findsOneWidget);

      await finger.up();
      await tester.pump();
      expect(controller.axis, isNull);
      await tester.pump(FlipHudController.holdAfterRelease);
      await tester.pump(FlipHudController.fadeOut);
      expect(find.byKey(const ValueKey<String>('flip-hud')), findsNothing);
    });

    testWidgets('the cut emptying out mid-hold fades instead of throwing', (
      tester,
    ) async {
      var rows = const [rowA];
      final controller =
          FlipHudController(hapticTick: () {}, hapticsEnabled: () => false)
            ..bind(
            _testOwner,
              (_) => FlipHudSnapshot(
                rows: rows,
                rowIndex: 0,
                frameIndex: 2,
                frameCount: rows.isEmpty ? 0 : 15,
              ),
            );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FlipHudOverlay(controller: controller)),
        ),
      );

      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: const Offset(300, 400),
        fine: false,
      );
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('flip-hud')), findsOneWidget);

      // The cut closes under the window while it is still on screen.
      rows = const <FlipHudRow>[];
      controller.refresh();
      await tester.pump();

      expect(tester.takeException(), isNull);
      await tester.pump(FlipHudController.fadeOut);
      expect(tester.takeException(), isNull);

      controller.end();
      await tester.pump();
    });

    // 🗣️F-489 — the window's unnamed heads wear the mark picked in
    // Preferences, and a pick made while it shows reaches it there.
    testWidgets('the window draws the unnamed mark picked, and hears a pick',
        (tester) async {
      addTearDown(
        () => AppFrameGridSettings.settings.value =
            const AppFrameGridSettings(),
      );
      final controller =
          FlipHudController(hapticTick: () {}, hapticsEnabled: () => false)
            ..bind(
              _testOwner,
              (_) => const FlipHudSnapshot(
                rows: [rowA],
                rowIndex: 0,
                frameIndex: 2,
                frameCount: 15,
              ),
            );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FlipHudOverlay(controller: controller)),
        ),
      );
      controller.begin(
        axis: FlipHudAxis.frame,
        anchor: const Offset(300, 400),
        fine: false,
      );
      await tester.pump();
      FlipHudPainter painter() => tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('flip-hud')),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter! as FlipHudPainter;
      expect(painter().unnamedMark, InbetweenMark.two);

      AppFrameGridSettings.settings.value =
          const AppFrameGridSettings(unnamedMark: InbetweenMark.one);
      await tester.pump();
      expect(painter().unnamedMark, InbetweenMark.one);

      controller.end();
      await tester.pump(FlipHudController.holdAfterRelease);
      await tester.pump(FlipHudController.fadeOut);
    });

    testWidgets('a vertical lock shows the ROW axis', (tester) async {
      final controller = await pumpLayer(tester);

      final finger = await tester.startGesture(
        const Offset(300, 400),
        kind: PointerDeviceKind.touch,
      );
      await finger.moveBy(const Offset(2, -(CanvasViewportGestureLayer.flipStepExtent + 12)));
      await tester.pump();

      expect(controller.axis, FlipHudAxis.row);

      await finger.up();
      await tester.pump(FlipHudController.holdAfterRelease);
      await tester.pump(FlipHudController.fadeOut);
    });

    /// 🚨F-28 (유저 2026-09-17): 「플립ui도 x시트에 맞춰서 회전해서 미세조정은
    /// 알아서 맞추도록. x시트랑 동일하면됨」. On the sheet a DOWNWARD flip
    /// walks the frames (the axis half of F-28, already law) — and the
    /// window it shows stands up with the sheet: a column of frames running
    /// down, beside the hand; a sideways flip walks the columns and shows
    /// them side by side, above it. Read off the window itself, both
    /// drags, against the timeline's own for contrast.
    for (final xSheet in [false, true]) {
      for (final (drag, what) in [
        (
          const Offset(CanvasViewportGestureLayer.flipStepExtent + 12, 2),
          'sideways',
        ),
        (
          const Offset(2, CanvasViewportGestureLayer.flipStepExtent + 12),
          'downward',
        ),
      ]) {
        testWidgets('${xSheet ? 'x-sheet' : 'timeline'}: a $what flip shows '
            'the window the way its sheet runs', (tester) async {
          final controller = await pumpLayer(tester, xSheet: xSheet);
          const anchor = Offset(300, 400);
          final finger = await tester.startGesture(
            anchor,
            kind: PointerDeviceKind.touch,
          );
          await finger.moveBy(drag);
          await tester.pump();

          final sideways = what == 'sideways';
          final axis = controller.axis!;
          expect(
            axis,
            sideways != xSheet ? FlipHudAxis.frame : FlipHudAxis.row,
            reason: 'fixture: the axis half of F-28',
          );
          final window = tester.getRect(
            find.byKey(const ValueKey<String>('flip-hud')),
          );
          final painter = tester
              .widget<CustomPaint>(
                find.descendant(
                  of: find.byKey(const ValueKey<String>('flip-hud')),
                  matching: find.byType(CustomPaint),
                ),
              )
              .painter! as FlipHudPainter;
          expect(painter.standing, xSheet, reason: 'the sheet stands it up');
          // ⚠️The flag alone proves nothing: what stands is the PAINTING —
          // the layout turned a quarter, and its words set upright again.
          final paintBox = tester.renderObject(
            find.descendant(
              of: find.byKey(const ValueKey<String>('flip-hud')),
              matching: find.byType(CustomPaint),
            ),
          );
          expect(
            paintBox,
            xSheet
                ? (paints
                    ..rotate(angle: math.pi / 2)
                    ..rotate(angle: -math.pi / 2))
                : isNot(paints..rotate()),
          );
          expect(
            window.size,
            xSheet
                ? FlipHudMetrics.size.flipped
                : FlipHudMetrics.size,
            reason: 'the sheet\'s window is the timeline\'s turned a quarter',
          );
          final stood =
              window.topLeft + FlipHudMetrics.middleIn(standing: xSheet);
          expect(
            stood.dy + FlipHudMetrics.blockSlotWidth / 2,
            lessThan(anchor.dy),
            reason: 'where you stand is ABOVE a hand pushing sideways',
          );
          expect(
            (stood.dx - anchor.dx).abs(),
            greaterThan(FlipHudMetrics.blockSlotWidth),
            reason: 'and BESIDE one pushing up or down',
          );

          await finger.up();
          await tester.pump(FlipHudController.holdAfterRelease);
          await tester.pump(FlipHudController.fadeOut);
        });
      }
    }

    testWidgets('the +1 finger switches the window to frame columns', (
      tester,
    ) async {
      final controller = await pumpLayer(tester);

      final finger = await tester.startGesture(
        const Offset(300, 400),
        kind: PointerDeviceKind.touch,
      );
      // ⚠️H30: the lock waits for the first flip STEP now, so a distance
      // literal here would silently stop reaching it. Expressed against
      // the constant so it cannot drift again.
      await finger.moveBy(const Offset(CanvasViewportGestureLayer.flipStepExtent + 12, 2));
      await tester.pump();
      expect(controller.fine, isFalse);

      final modifier = await tester.startGesture(
        const Offset(500, 500),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();
      expect(controller.fine, isTrue);

      await modifier.up();
      await tester.pump();
      expect(controller.fine, isFalse);

      await finger.up();
      await tester.pump(FlipHudController.holdAfterRelease);
      await tester.pump(FlipHudController.fadeOut);
    });
  });
}
