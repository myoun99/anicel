import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_preset_library.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart'
    show debugStrokeDabsLaid;

import '../../helpers/the_pens_trial_paper.dart';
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
  /// body shows, drawn on with [hand]'s tool.
  Future<void> pump(
    WidgetTester tester, {
    ValueNotifier<BrushToolState>? hand,
  }) async {
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                SizedBox.fromSize(size: room, child: trialPaper(hand: hand)),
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

  testWidgets('🎯a heavy press lays a wider line than a light one, and the '
      'curve changed is the next stroke\'s', (tester) async {
    await pump(tester);

    final light = widestOf(await strokeOnTheTrialPaper(tester, 0.25));
    final heavy = widestOf(await strokeOnTheTrialPaper(tester, 1));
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

    final bent = widestOf(await strokeOnTheTrialPaper(tester, 0.25));
    expect(bent, greaterThan(light * 2));
    // To the step a dab's size is kept at.
    expect(bent, closeTo(heavy * softer.evaluate(0.25), 0.25));
  });

  // 🗣️유저 2026-12-22: 「켜져있는 브러시 그대로 사용하면되고 그런거 싹 다」.
  testWidgets('🎯the brush in hand is the one that draws: its size and its '
      'colour, and a change of them is the next stroke\'s', (tester) async {
    final hand = ValueNotifier(
      handBeforeTheLibrary.copyWith(size: 30, color: 0xFF2040C0),
    );
    addTearDown(hand.dispose);
    await pump(tester, hand: hand);

    final first = await strokeOnTheTrialPaper(tester, 1);
    expect(widestOf(first), 30);
    expect({for (final dab in first) dab.color}, {0xFF2040C0});

    hand.value = hand.value.copyWith(size: 5, color: 0xFFC02040);
    await tester.pump();

    final next = await strokeOnTheTrialPaper(tester, 1, pointer: 8);
    expect(widestOf(next), 5);
    expect({for (final dab in next) dab.color}, {0xFFC02040});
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
      final laid = await strokeOnTheTrialPaper(
        tester,
        0.5,
        kind: kind,
        pointer: 20 + n,
      );
      expect(laid, isNotEmpty, reason: '$kind draws');
      expect(scroll.offset, 0, reason: '$kind');
    }

    for (final action in CanvasTouchDragAction.values) {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        touchDragOneFinger: action,
      );
      await tester.pump();
      await strokeOnTheTrialPaper(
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
      await strokeOnTheTrialPaper(tester, 0.5, kind: PointerDeviceKind.touch),
      isEmpty,
      reason: '⛔premise: the finger moves the view down the room',
    );

    final first = (await strokeOnTheTrialPaper(tester, 1, pointer: 8)).first;
    final ratio = tester.view.devicePixelRatio;
    expect(first.center.x, closeTo(150 * ratio, 0.5));
    expect(first.center.y, closeTo(40 * ratio, 0.5));
  });

  testWidgets('the UI size picked beside it: the paper is the room\'s again, '
      'what is drawn stands, and the brush is the hand\'s still', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await pump(tester);
    expect(widestOf(await strokeOnTheTrialPaper(tester, 1)), 8);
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
    expect(widestOf(await strokeOnTheTrialPaper(tester, 1, pointer: 8)), 8);
  });

  testWidgets('what is drawn goes with it: no project, no undo holds it, and '
      'the next one is blank', (tester) async {
    await pump(tester);
    await strokeOnTheTrialPaper(tester, 1);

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
