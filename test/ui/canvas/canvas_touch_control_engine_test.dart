import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/canvas/canvas_view_hold.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/models/app_input_settings.dart';

import '../../helpers/pinch_recognised_at.dart';

/// PEN-7b: the CONTROL-mode touch engine — finger-count slots, the
/// lock-then-modifier rule, snap constraints. Everything runs under the
/// control mode (the product default); the corpus baseline elsewhere is
/// untouched (this file opts in per test).
void main() {
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  Future<
    ({
      List<String> actions,
      List<CanvasViewport> viewports,
      List<(double, bool)> sizeDrags,
      List<String> sizeDragEnds,
    })
  >
  pumpEngine(
    WidgetTester tester, {
    CanvasViewport? viewport,
    CanvasTouchDragAction? oneFingerAction,
    bool Function()? strokeActive,
  }) async {
    // Opt INTO an engine-driven one-finger slot (the corpus baseline
    // pins draw = the engine stands down): keep any custom settings a
    // test already applied.
    if (AppInput.settings.value.touchDragOneFinger ==
        CanvasTouchDragAction.draw) {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        touchDragOneFinger: CanvasTouchDragAction.flip,
      );
    }
    final actions = <String>[];
    final viewports = <CanvasViewport>[];
    final sizeDrags = <(double, bool)>[];
    final sizeDragEnds = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CanvasViewportGestureLayer(
            viewport: viewport ?? CanvasViewport(),
            onViewportChanged: viewports.add,
            onInvokeAction: actions.add,
            onBrushSizeDragStart: () {},
            onBrushSizeDragUpdate: (delta, {required snap}) =>
                sizeDrags.add((delta, snap)),
            onBrushSizeDragEnd: () => sizeDragEnds.add('end'),
            oneFingerAction: oneFingerAction,
            strokeActive: strokeActive ?? () => false,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    return (
      actions: actions,
      viewports: viewports,
      sizeDrags: sizeDrags,
      sizeDragEnds: sizeDragEnds,
    );
  }

  // I-114 ④: a stroke under way holds the view — from the wheel (it did)
  // and from fingers. ↩️Every stroke let two fingers navigate, as a
  // finger's has to: they take that one back. A pen's goes on drawing, and
  // the view slid out from under it.
  group('a pen\'s stroke has the glass', () {
    var drawing = false;
    setUp(() => drawing = false);

    Future<TestGesture> finger(WidgetTester tester, Offset at) =>
        tester.startGesture(at, kind: PointerDeviceKind.touch);

    /// Two fingers laid, spread and lifted — a pinch; then one drawn along
    /// — a flip.
    Future<void> pinchThenFlip(WidgetTester tester) async {
      final left = await finger(tester, const Offset(300, 200));
      final right = await finger(tester, const Offset(360, 200));
      await left.moveBy(const Offset(-60, 0));
      await right.moveBy(const Offset(60, 0));
      await tester.pump();
      await left.moveBy(const Offset(-30, 0));
      await right.moveBy(const Offset(30, 0));
      await tester.pump();
      await left.up();
      await right.up();
      final one = await finger(tester, const Offset(200, 200));
      await one.moveBy(const Offset(60, 0));
      await one.moveBy(const Offset(60, 0));
      await tester.pump();
      await one.up();
      await tester.pump();
    }

    for (final hand in [PointerDeviceKind.stylus, PointerDeviceKind.mouse]) {
      testWidgets('fingers laid beside a ${hand.name}\'s move nothing, and '
          'once it has lifted they do', (tester) async {
        final probes = await pumpEngine(tester, strokeActive: () => drawing);
        final pen = await tester.startGesture(
          const Offset(100, 100),
          kind: hand,
        );
        drawing = true;
        await pinchThenFlip(tester);
        expect(probes.viewports, isEmpty);
        expect(probes.actions, isEmpty);

        await pen.up();
        drawing = false;
        await pinchThenFlip(tester);
        expect(probes.viewports, isNotEmpty);
        expect(probes.actions, isNotEmpty);
      });
    }

    testWidgets('a palm that lay there first moves nothing either — its '
        'gesture ends with the stroke\'s first step, and the next is a finger '
        'laid anew', (tester) async {
      final probes = await pumpEngine(tester, strokeActive: () => drawing);
      final palm = [
        await finger(tester, const Offset(400, 300)),
        await finger(tester, const Offset(460, 300)),
      ];
      final pen = await tester.startGesture(
        const Offset(100, 100),
        kind: PointerDeviceKind.stylus,
      );
      drawing = true;
      for (final finger in palm) {
        await finger.moveBy(const Offset(40, 20));
      }
      await tester.pump();
      await pen.up();
      drawing = false;
      for (final finger in palm) {
        await finger.moveBy(const Offset(40, 20));
      }
      await tester.pump();
      expect(probes.viewports, isEmpty);
      expect(probes.actions, isEmpty);
      for (final finger in palm) {
        await finger.up();
      }
      await pinchThenFlip(tester);
      expect(probes.viewports, isNotEmpty);
      expect(probes.actions, isNotEmpty);
    });

    testWidgets('a size drag under way as the stroke begins is ended, not '
        'left open', (tester) async {
      final probes = await pumpEngine(tester, strokeActive: () => drawing);
      final fingers = [
        for (final x in [200.0, 260.0, 320.0])
          await finger(tester, Offset(x, 300)),
      ];
      for (final finger in fingers) {
        await finger.moveBy(const Offset(0, -30));
      }
      await tester.pump();
      for (final finger in fingers) {
        await finger.moveBy(const Offset(0, -10));
      }
      await tester.pump();
      expect(probes.sizeDrags, isNotEmpty, reason: '⛔premise: it is sizing');
      final told = probes.sizeDrags.length;

      final pen = await tester.startGesture(
        const Offset(100, 100),
        kind: PointerDeviceKind.stylus,
      );
      drawing = true;
      for (final finger in fingers) {
        await finger.moveBy(const Offset(0, -10));
      }
      await tester.pump();
      expect(probes.sizeDrags, hasLength(told));
      expect(probes.sizeDragEnds, ['end']);
      await pen.up();
      for (final finger in fingers) {
        await finger.up();
      }
      await tester.pump();
      expect(probes.sizeDragEnds, ['end'], reason: 'once');
    });

    testWidgets('⛔a finger\'s own stroke does not: the second finger takes it '
        'back and navigates', (tester) async {
      final probes = await pumpEngine(tester, strokeActive: () => true);
      // The pen was here, and has gone.
      final pen = await tester.startGesture(
        const Offset(100, 100),
        kind: PointerDeviceKind.stylus,
      );
      await pen.up();
      await pinchThenFlip(tester);
      expect(probes.viewports, isNotEmpty);
    });
  });

  testWidgets('1-finger horizontal flip steps drawings; the late finger '
      'switches to ONE-FRAME steps (lock-then-modifier)', (tester) async {
    final probes = await pumpEngine(tester);

    final finger = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
    );
    // Cross the slop horizontally, then one full step right.
    await finger.moveBy(const Offset(30, 2));
    await finger.moveBy(const Offset(48, 0));
    await tester.pump();
    expect(probes.actions, contains('drawing-next'));

    // A LATE second finger = modifier, never a re-classification: the
    // gesture keeps flipping, but by single frames now.
    final modifier = await tester.startGesture(
      const Offset(400, 300),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    probes.actions.clear();
    await finger.moveBy(const Offset(96, 0));
    await tester.pump();
    expect(probes.actions, isNotEmpty);
    // 🗣️F-241 (유저 2026-09-29): the moves are meanings — the flip reads its
    // arrow the way a key is read (turned with the sheet) and fires the
    // one-frame move, as Shift+→ does. ↩️F-28 fired the Ctrl+arrow's
    // direction id and the shell turned it.
    expect(probes.actions.toSet(), {'frame-next'});

    await modifier.up();
    await finger.up();
    await tester.pump();
  });

  testWidgets('1-finger vertical flip walks layers through the arrow keys\' '
      'own ids', (tester) async {
    final probes = await pumpEngine(tester);

    final finger = await tester.startGesture(
      const Offset(200, 300),
      kind: PointerDeviceKind.touch,
    );
    await finger.moveBy(const Offset(2, -30));
    await finger.moveBy(const Offset(0, -48));
    await tester.pump();
    await finger.up();
    await tester.pump();

    expect(probes.actions, contains('layer-up'));
  });

  testWidgets('2-finger drag navigates (pan reaches the viewport); with '
      'rotation disabled the view never rotates', (tester) async {
    AppInput.settings.value = const AppInputSettings(
      navigationRotationEnabled: false,
    );
    final probes = await pumpEngine(tester);

    final first = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
    );
    final second = await tester.startGesture(
      const Offset(300, 200),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    // Move both fingers together (pan) with a strong relative twist.
    await first.moveBy(const Offset(40, 10));
    await second.moveBy(const Offset(40, 90));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pump();

    expect(probes.viewports, isNotEmpty);
    for (final viewport in probes.viewports) {
      expect(viewport.rotationDegrees, 0);
    }
  });

  testWidgets('3-finger vertical drag reports brush size; the late finger '
      'flags SNAP', (tester) async {
    final probes = await pumpEngine(tester);

    final fingers = [
      await tester.startGesture(
        const Offset(200, 300),
        kind: PointerDeviceKind.touch,
      ),
      await tester.startGesture(
        const Offset(260, 300),
        kind: PointerDeviceKind.touch,
      ),
      await tester.startGesture(
        const Offset(320, 300),
        kind: PointerDeviceKind.touch,
      ),
    ];
    await tester.pump();
    for (final finger in fingers) {
      await finger.moveBy(const Offset(0, -30));
    }
    await tester.pump();
    expect(probes.sizeDrags, isNotEmpty);
    expect(probes.sizeDrags.last.$2, isFalse);
    expect(probes.sizeDrags.last.$1, greaterThan(0), reason: 'up = bigger');

    final modifier = await tester.startGesture(
      const Offset(500, 400),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    for (final finger in fingers) {
      await finger.moveBy(const Offset(0, -10));
    }
    await tester.pump();
    expect(probes.sizeDrags.last.$2, isTrue, reason: 'modifier = snap');

    await modifier.up();
    for (final finger in fingers) {
      await finger.up();
    }
    await tester.pump();
  });

  testWidgets('a STAGGERED second finger still forms the two-finger '
      'gesture (PEN-8 #3), however far apart short of the fingers\' rest '
      '(F-769)', (tester) async {
    final probes = await pumpEngine(tester);

    final first = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
    );
    // The second finger lands WELL past any simultaneity window (the
    // tablet-reported miss: 살짝 어긋난 핀치가 안 먹히던 케이스).
    await tester.pump(const Duration(milliseconds: 390));
    final second = await tester.startGesture(
      const Offset(260, 200),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await first.moveBy(const Offset(-40, 0));
    await second.moveBy(const Offset(40, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pump();

    expect(probes.actions, isEmpty, reason: 'no one-finger flip fired');
    expect(probes.viewports, isNotEmpty, reason: 'the pinch navigated');
    expect(probes.viewports.last.zoom, greaterThan(1));
  });

  testWidgets('slots are ASSIGNABLE: 1-finger set to navigate pans the '
      'viewport instead of flipping', (tester) async {
    AppInput.settings.value = const AppInputSettings(
      touchDragOneFinger: CanvasTouchDragAction.navigate,
    );
    final probes = await pumpEngine(tester);

    final finger = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
    );
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(60, 0));
    await tester.pump();
    await finger.up();
    await tester.pump();

    expect(probes.actions, isEmpty, reason: 'no flip on a navigate slot');
    expect(probes.viewports, isNotEmpty, reason: 'one-finger pan');
  });

  testWidgets('🗣️I-15: while the 「이동」 key is held a PRIMARY mouse drag '
      'is the very pan a mapped wheel click starts — and never otherwise', (
    tester,
  ) async {
    addTearDown(() => CanvasViewHold.held.value = null);
    final probes = await pumpEngine(tester);

    // What one drag DID to the view — null when it did nothing. The layer
    // keeps its own live viewport, so each drag starts where the last one
    // left it.
    Future<Offset?> drag(int buttons) async {
      final reports = probes.viewports.length;
      final before = reports == 0 ? CanvasViewport() : probes.viewports.last;
      final mouse = await tester.startGesture(
        const Offset(200, 200),
        kind: PointerDeviceKind.mouse,
        buttons: buttons,
      );
      await mouse.moveBy(const Offset(30, 12));
      await tester.pump();
      await mouse.up();
      await tester.pump();
      if (probes.viewports.length == reports) {
        return null;
      }
      final after = probes.viewports.last;
      return Offset(after.panX - before.panX, after.panY - before.panY);
    }

    expect(await drag(kPrimaryButton), isNull, reason: 'the tool has it');
    AppInput.settings.value = AppInput.settings.value.copyWith(
      canvasWheelClick: const CanvasPointerMapping(
        action: CanvasPointerAction.none,
      ),
    );
    expect(
      await drag(kMiddleMouseButton),
      isNull,
      reason: 'mapped to 「없음」, the wheel pans nothing',
    );
    AppInput.settings.value = AppInput.settings.value.copyWith(
      canvasWheelClick: const CanvasPointerMapping(
        action: CanvasPointerAction.pan,
      ),
    );
    final wheel = await drag(kMiddleMouseButton);
    expect(wheel, isNotNull, reason: 'mapped to the pan, it pans');

    CanvasViewHold.held.value = ViewHold.pan;
    expect(await drag(kPrimaryButton), wheel, reason: 'the very same pan');
    expect(
      await drag(kSecondaryMouseButton),
      isNull,
      reason: 'the right button keeps its own mapping',
    );
  });

  testWidgets('🗣️I-14: a host that answers the one-finger slot ITSELF pans '
      'on one finger, whatever the user set — flip or draw', (tester) async {
    for (final slot in const [
      CanvasTouchDragAction.flip,
      CanvasTouchDragAction.draw,
    ]) {
      final probes = await pumpEngine(
        tester,
        oneFingerAction: CanvasTouchDragAction.navigate,
      );
      // AFTER the pump: the harness opts a draw slot back out.
      AppInput.settings.value = AppInput.settings.value.copyWith(
        touchDragOneFinger: slot,
      );
      final finger = await tester.startGesture(
        const Offset(200, 200),
        kind: PointerDeviceKind.touch,
      );
      await finger.moveBy(const Offset(30, 0));
      await finger.moveBy(const Offset(60, 0));
      await tester.pump();
      await finger.up();
      await tester.pump();

      expect(probes.actions, isEmpty, reason: 'no flip under $slot');
      expect(
        probes.viewports,
        isNotEmpty,
        reason: 'one finger pans under $slot',
      );
    }
  });

  test('🗣️I-14: and the tool door reads the SAME answer — a host that '
      'navigates one finger lends no finger to a tool', () {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.draw,
    );
    const navigate = CanvasTouchDragAction.navigate;
    expect(AppInput.toolAcceptsPointer(PointerDeviceKind.touch), isTrue);
    expect(
      AppInput.toolAcceptsPointer(PointerDeviceKind.touch, oneFinger: navigate),
      isFalse,
    );
    expect(
      AppInput.toolAcceptsPointer(PointerDeviceKind.stylus, oneFinger: navigate),
      isTrue,
      reason: 'a pen still drives the tool',
    );
  });

  testWidgets('a DRAW one-finger slot stands the engine down — no flip, '
      'no nav; two fingers landing together still navigate (PEN-12 #4)', (
    tester,
  ) async {
    final probes = await pumpEngine(tester);
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.draw,
    );

    // A long single-finger drag: the brush view's stroke — the engine
    // must emit NOTHING (no flip steps, no viewport changes).
    final finger = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
    );
    for (var step = 0; step < 5; step += 1) {
      await finger.moveBy(const Offset(40, 0));
      await tester.pump();
    }
    await finger.up();
    await tester.pump();
    expect(probes.actions, isEmpty, reason: 'the stroke owns the finger');
    expect(probes.viewports, isEmpty);

    // Two fingers landing together (pre-lock join): the two-finger slot
    // still navigates.
    final first = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
      pointer: 21,
    );
    final second = await tester.startGesture(
      const Offset(260, 200),
      kind: PointerDeviceKind.touch,
      pointer: 22,
    );
    await first.moveBy(const Offset(-40, 0));
    await second.moveBy(const Offset(40, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pump();
    expect(probes.viewports, isNotEmpty, reason: 'pinch still navigates');
  });

  testWidgets('PEN-14: the modifier landing mid-navigate keeps the zoom '
      'CONTINUOUS — never a snap back to the gesture-start scale', (
    tester,
  ) async {
    // The snap list is written in DISPLAY percent, and this fixture's 2× is
    // the 200% the list names only at an effective ratio of 1 — the
    // flutter_tester view reports 3.0. (Until the audit of 2026-09-15 the
    // constraint snapped the render zoom as if it were the percent, which is
    // why this fixture never had to say so.)
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    final probes = await pumpEngine(tester);

    // Two fingers pinch OUT to 2×. The harness never rebuilds the layer
    // with the emitted viewport (widget.viewport stays 1.0) — exactly
    // the mid-gesture staleness a real parent shows between frames.
    final (first, second) = await pinchRecognisedAt(
      tester,
      const Offset(200, 200),
      const Offset(300, 200),
      pointer: 31,
    );
    await first.moveBy(const Offset(-50, 0));
    await second.moveBy(const Offset(50, 0));
    await tester.pump();
    expect(probes.viewports.last.zoom, closeTo(2.0, 0.01));

    // The MODIFIER lands: constrain from HERE — the zoom must stay ~2×
    // (snapped within the percent list), not collapse to the stale
    // widget.viewport scale.
    final modifier = await tester.startGesture(
      const Offset(250, 300),
      kind: PointerDeviceKind.touch,
      pointer: 33,
    );
    await tester.pump();
    await second.moveBy(const Offset(2, 0));
    await tester.pump();
    expect(
      probes.viewports.last.zoom,
      closeTo(2.0, 0.01),
      reason: 'the constraint anchors at the LIVE zoom, not the stale prop',
    );

    await first.up();
    await second.up();
    await modifier.up();
    await tester.pump();
  });
}
