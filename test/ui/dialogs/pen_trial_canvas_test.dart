import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart'
    show debugStrokeDabsLaid;
import 'package:anicel/src/ui/dialogs/pen_trial_canvas.dart';

import '../../helpers/the_tree_goes_first.dart';

/// 🗣️유저 2026-12-20 (the-first-run-window-tries-the-pen): 「임시캔버스(창
/// 닫으면 저장안하고 사라짐. 진짜 테스트용 …) 둬서 필압같은거 제대로
/// 먹히고있나」 — the drawing canvas's own road over a cel nobody else has.
void main() {
  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });
  tearDown(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    debugStrokeDabsLaid = null;
  });

  const room = Size(300, 200);
  final scroll = ScrollController();

  /// The canvas in a window's scrolling body, with more under it than the
  /// body shows.
  Future<void> pump(WidgetTester tester) async {
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                SizedBox.fromSize(size: room, child: const PenTrialCanvas()),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  BrushCanvasPanel panel(WidgetTester tester) =>
      tester.widget(find.byType(BrushCanvasPanel));

  /// A stroke down the canvas pressed as hard as [pressure] says.
  Future<List<BrushDab>> stroke(
    WidgetTester tester,
    double pressure, {
    PointerDeviceKind kind = PointerDeviceKind.stylus,
    int pointer = 7,
  }) async {
    final laid = debugStrokeDabsLaid = <BrushDab>[];
    final from = tester.getTopLeft(find.byType(PenTrialCanvas));
    Offset at(double y) => from + Offset(150, y);
    final binding = tester.binding;
    binding.handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        kind: kind,
        position: at(40),
        pressure: pressure,
        pressureMin: 0,
        pressureMax: 1,
      ),
    );
    for (var y = 50.0; y <= 160; y += 10) {
      binding.handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          kind: kind,
          position: at(y),
          delta: const Offset(0, 10),
          pressure: pressure,
          pressureMin: 0,
          pressureMax: 1,
        ),
      );
      await tester.pump(const Duration(milliseconds: 8));
    }
    binding.handlePointerEvent(
      PointerUpEvent(pointer: pointer, kind: kind, position: at(160)),
    );
    await tester.pump();
    debugStrokeDabsLaid = null;
    return laid;
  }

  double widest(List<BrushDab> dabs) =>
      dabs.map((dab) => dab.size).reduce((a, b) => a > b ? a : b);

  testWidgets('🎯a heavy press lays a wider line than a light one, and the '
      'curve changed is the next stroke\'s', (tester) async {
    await pump(tester);

    final light = widest(await stroke(tester, 0.25));
    final heavy = widest(await stroke(tester, 1));
    expect(light, lessThan(heavy * 0.5));

    final softer = BrushPressureCurve(const [
      BrushCurvePoint(0.0, 0.0),
      BrushCurvePoint(0.2, 1.0),
      BrushCurvePoint(1.0, 1.0),
    ]);
    AppInput.settings.value = AppInput.settings.value.copyWith(
      pressureCurve: softer,
    );
    await tester.pump();

    final bent = widest(await stroke(tester, 0.25));
    expect(bent, greaterThan(light * 2));
    // To the step a dab's size is kept at.
    expect(bent, closeTo(heavy * softer.evaluate(0.25), 0.25));
  });

  testWidgets('it is white paper to its edges, with nothing over it', (
    tester,
  ) async {
    await pump(tester);

    final ratio = tester.view.devicePixelRatio;
    final paper = panel(tester).canvasSize;
    expect(paper.width, (room.width * ratio).round());
    expect(paper.height, (room.height * ratio).round());
    for (final key in [
      'canvas-view-pill',
      'canvas-panbar-vertical',
      'canvas-panbar-horizontal',
      'canvas-transport',
    ]) {
      expect(find.byKey(ValueKey<String>(key)), findsNothing, reason: key);
    }
  });

  testWidgets('⛔the window does not scroll under the hand that draws', (
    tester,
  ) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.draw,
    );
    await pump(tester);

    for (final (n, kind) in const [
      PointerDeviceKind.stylus,
      PointerDeviceKind.touch,
      PointerDeviceKind.mouse,
    ].indexed) {
      final laid = await stroke(tester, 0.5, kind: kind, pointer: 20 + n);
      expect(laid, isNotEmpty, reason: '$kind draws');
      expect(scroll.offset, 0, reason: '$kind');
    }

    for (final action in CanvasTouchDragAction.values) {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        touchDragOneFinger: action,
      );
      await tester.pump();
      await stroke(
        tester,
        0.5,
        kind: PointerDeviceKind.touch,
        pointer: 30 + action.index,
      );
      expect(scroll.offset, 0, reason: 'a finger set to $action');
    }
  });

  testWidgets('a finger set to move the view leaves no gap over the paper: '
      'nothing stands there to keep it out from under', (tester) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.navigate,
    );
    await pump(tester);
    expect(
      await stroke(tester, 0.5, kind: PointerDeviceKind.touch),
      isEmpty,
      reason: '⛔premise: the finger moves the view down the room',
    );

    final first = (await stroke(tester, 1, pointer: 8)).first;
    final ratio = tester.view.devicePixelRatio;
    expect(first.center.x, closeTo(150 * ratio, 0.5));
    expect(first.center.y, closeTo(40 * ratio, 0.5));
  });

  testWidgets('the UI size picked beside it: the paper is the room\'s again, '
      'what is drawn stands, and the brush is as wide as it was', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await pump(tester);
    expect(widest(await stroke(tester, 1)), 28);
    final coordinator = panel(tester).coordinator!;

    tester.view.devicePixelRatio = 1.25;
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(panel(tester).coordinator, same(coordinator));
    expect(panel(tester).canvasSize.width, 375);
    expect(panel(tester).canvasSize.height, 250);
    expect(
      coordinator.shownSurfaceOf(coordinator.activeFrameKey).tiles,
      isNotEmpty,
    );
    expect(widest(await stroke(tester, 1, pointer: 8)), 17.5);
  });

  testWidgets('what is drawn goes with it: no project, no undo holds it, and '
      'the next one is blank', (tester) async {
    await pump(tester);
    await stroke(tester, 1);

    final drawn = panel(tester);
    expect(drawn.historyManager, isNull);
    final cel = drawn.coordinator!.activeFrameKey;
    expect(drawn.coordinator!.shownSurfaceOf(cel).tiles, isNotEmpty);

    await tester.pumpWidget(const SizedBox());
    await pump(tester);

    final fresh = panel(tester).coordinator!;
    expect(fresh.shownSurfaceOf(fresh.activeFrameKey).tiles, isEmpty);
  });
}
