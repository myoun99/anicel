import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart';
import 'package:anicel/src/ui/canvas/flip_hud_model.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/shortcuts/touch_shortcuts.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-769 (유저 2027-01-01): 「손 하나 터치한채로 시간지나면 손 하나의
/// 동작으로 진입한다 이런거. 두손가락 닿은채든 뭐든? 규칙통일해서」 — fingers
/// that rest are decided, and one laid after is their modifier.
void main() {
  const rest = Duration(milliseconds: 400);
  final views = <CanvasViewport>[];
  final actions = <String>[];
  final sizes = <bool>[];
  final sizeEnds = <String>[];
  final shortcuts = <TouchGesture>[];
  late FlipHudController hud;
  late bool drawing;
  late bool locked;

  setUp(() {
    for (final heard in [views, actions, sizes, sizeEnds, shortcuts]) {
      heard.clear();
    }
    drawing = false;
    locked = false;
    hud = FlipHudController(hapticTick: () {}, hapticsEnabled: () => false)
      ..bind(
        'the test',
        (_) => const FlipHudSnapshot(
          rows: [
            FlipHudRow(name: 'A', kind: LayerKind.animation, runs: []),
          ],
          rowIndex: 0,
          frameIndex: 2,
          frameCount: 15,
        ),
      );
  });
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    CanvasTouchContacts.reset();
    hud.dispose();
  });

  void slots({
    CanvasTouchDragAction one = CanvasTouchDragAction.none,
    CanvasTouchDragAction two = CanvasTouchDragAction.none,
    CanvasTouchDragAction three = CanvasTouchDragAction.none,
    double decideAfter = 0.4,
  }) => AppInput.settings.value = AppInputSettings(
    touchDragOneFinger: one,
    touchDragTwoFingers: two,
    touchDragThreeFingers: three,
    fingersDecideAfter: decideAfter,
  );

  Future<void> pumpCanvas(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: TouchShortcutLayer(
        onGesture: shortcuts.add,
        child: CanvasViewportGestureLayer(
          viewport: CanvasViewport(),
          onViewportChanged: views.add,
          onInvokeAction: actions.add,
          onBrushSizeDragStart: () {},
          onBrushSizeDragUpdate: (_, {required snap}) => sizes.add(snap),
          onBrushSizeDragEnd: () => sizeEnds.add('end'),
          flipHud: hud,
          strokeActive: () => drawing,
          touchLocked: () => locked,
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );

  Future<List<TestGesture>> lay(
    WidgetTester tester,
    int fingers, {
    double y = 300,
  }) async => [
    for (var finger = 0; finger < fingers; finger += 1)
      await tester.startGesture(
        Offset(200.0 + finger * 80, y),
        kind: PointerDeviceKind.touch,
      ),
  ];

  /// All of [fingers] moved by [by], batch after batch.
  Future<void> drag(
    WidgetTester tester,
    List<TestGesture> fingers,
    Offset by, {
    int times = 1,
  }) async {
    for (var time = 0; time < times; time += 1) {
      for (final finger in fingers) {
        await finger.moveBy(by);
      }
      await tester.pump();
    }
  }

  Future<void> lift(WidgetTester tester, List<TestGesture> fingers) async {
    for (final finger in fingers) {
      await finger.up(timeStamp: const Duration(milliseconds: 600));
    }
    await tester.pump();
    await tester.pump(FlipHudController.holdAfterRelease);
    await tester.pump(FlipHudController.fadeOut);
  }

  bool nothing() =>
      views.isEmpty && actions.isEmpty && sizes.isEmpty && sizeEnds.isEmpty;

  for (final count in [1, 2, 3]) {
    for (final action in [
      CanvasTouchDragAction.flip,
      CanvasTouchDragAction.navigate,
      CanvasTouchDragAction.brushSize,
    ]) {
      void slot({double decideAfter = 0.4}) => slots(
        one: count == 1 ? action : CanvasTouchDragAction.none,
        two: count == 2 ? action : CanvasTouchDragAction.none,
        three: count == 3 ? action : CanvasTouchDragAction.none,
        decideAfter: decideAfter,
      );

      testWidgets('🎯$count resting for ${action.name}: one laid after is its '
          'modifier', (tester) async {
        slot();
        await pumpCanvas(tester);
        final fingers = await lay(tester, count);
        await tester.pump(rest);
        final after = await lay(tester, 1, y: 100);
        await drag(tester, fingers, const Offset(30, 30), times: 4);

        switch (action) {
          case CanvasTouchDragAction.flip:
            expect(actions.toSet(), {'frame-next'});
          case CanvasTouchDragAction.navigate:
            expect(views, isNotEmpty);
          case _:
            expect(sizes, isNotEmpty);
            expect(sizes, everyElement(isTrue), reason: 'snapped');
        }
        await lift(tester, [...after, ...fingers]);
      });

      testWidgets('$count resting for ${action.name} and lifted: nothing — '
          'nor by a tremor', (tester) async {
        slot();
        await pumpCanvas(tester);
        final fingers = await lay(tester, count);
        await tester.pump(rest);
        await drag(tester, fingers, const Offset(6, 6));
        await lift(tester, fingers);
        expect(nothing(), isTrue);
      });

      if (count < 3) {
        for (final (decideAfter, rests) in [
          (0.0, const Duration(seconds: 5)),
          (0.4, const Duration(milliseconds: 390)),
        ]) {
          testWidgets('$count for ${action.name}, '
              '${decideAfter == 0 ? 'the time off' : 'short of the time'}: '
              'one laid after joins them', (tester) async {
            slot(decideAfter: decideAfter);
            await pumpCanvas(tester);
            final fingers = await lay(tester, count);
            await tester.pump(rests);
            final after = await lay(tester, 1, y: 100);
            await drag(tester, fingers, const Offset(30, 30), times: 4);
            expect(nothing(), isTrue, reason: 'one more finger does nothing');
            await lift(tester, [...after, ...fingers]);
          });
        }
      }
    }
  }

  // 🗣️F-769 (유저 2027-01-01): 「한손가락 플립들어간상태로 추가핑거 얹으면
  // 1프레임 좌우이동이듯이 위아래도 추가로 이너레이어이동만 할수있게」.
  for (final (way, inner) in [
    (const Offset(0, 30), 'inner-layer-down'),
    (const Offset(0, -30), 'inner-layer-up'),
  ]) {
    testWidgets('🎯a flip with a finger more walks the layers inside the cel: '
        '$inner', (tester) async {
      slots(one: CanvasTouchDragAction.flip);
      await pumpCanvas(tester);
      final flip = await lay(tester, 1);
      await tester.pump(rest);
      final after = await lay(tester, 1, y: 100);
      await drag(tester, flip, way, times: 4);
      expect(actions, isNotEmpty);
      expect(actions.toSet(), {inner});
      await lift(tester, [...after, ...flip]);
    });
  }

  testWidgets('the rest is counted from the last finger laid', (tester) async {
    slots(three: CanvasTouchDragAction.brushSize);
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.flip,
      touchDragTwoFingers: CanvasTouchDragAction.navigate,
    );
    await pumpCanvas(tester);
    final fingers = <TestGesture>[];
    for (final y in [100.0, 200.0, 300.0]) {
      fingers.addAll(await lay(tester, 1, y: y));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await drag(tester, fingers, const Offset(0, -30), times: 2);
    expect(sizes, isNotEmpty);
    expect([...actions, ...views], isEmpty);
    await lift(tester, fingers);
  });

  for (final one in [CanvasTouchDragAction.draw, CanvasTouchDragAction.none]) {
    testWidgets('a finger of ${one.name} is never decided by its rest: the '
        'second still makes two', (tester) async {
      slots(one: one, two: CanvasTouchDragAction.navigate);
      await pumpCanvas(tester);
      final first = await lay(tester, 1);
      await tester.pump(const Duration(seconds: 2));
      final both = [...first, ...await lay(tester, 1, y: 100)];
      await drag(tester, both, const Offset(30, 0), times: 2);
      expect(views, isNotEmpty);
      await lift(tester, both);
    });
  }

  testWidgets('nor is one while another finger rests elsewhere in the app', (
    tester,
  ) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    for (final pointer in [91, 92]) {
      CanvasTouchContacts.noteAppWide(
        PointerDownEvent(pointer: pointer),
      );
    }
    final finger = await lay(tester, 1);
    await tester.pump(rest);
    expect(hud.visible, isFalse);
    CanvasTouchContacts.reset();
    await drag(tester, finger, const Offset(60, 0));
    expect(actions, isNotEmpty);
    await lift(tester, finger);
  });

  Future<TestGesture> penDown(WidgetTester tester) => tester.startGesture(
    const Offset(500, 100),
    kind: PointerDeviceKind.stylus,
  );

  // 관제 2027-01-01: 「펜이 닿는 순간 십자는 사라지고 그 묶음은 끝난다」 — the
  // palm of a hand that thinks with its pen in the air.
  testWidgets('🚨a palm that rested before the pen came: the pen\'s down ends '
      'what it was decided', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    final palm = await lay(tester, 1);
    await tester.pump(rest);
    expect(hud.visible, isTrue, reason: '⛔premise');

    final pen = await penDown(tester);
    expect(hud.visible, isFalse, reason: 'on the down itself');
    expect(hud.displayAxis, isNull, reason: 'and fades over no stroke');
    await pen.up();
    await tester.pump(rest);
    expect(hud.visible, isFalse);
    await drag(tester, palm, const Offset(60, 0));
    expect(actions, isEmpty);
    await lift(tester, palm);
  });

  testWidgets('a palm the pen came and went over before it had rested is '
      'decided nothing after', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    final palm = await lay(tester, 1);
    await tester.pump(const Duration(milliseconds: 200));
    await (await penDown(tester)).up();
    await tester.pump(rest);
    expect(hud.visible, isFalse);
    await lift(tester, palm);
  });

  testWidgets('a flip under way goes on past a pen\'s touch', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    final finger = await lay(tester, 1);
    await drag(tester, finger, const Offset(60, 0));
    expect(actions, hasLength(1), reason: '⛔premise');
    await (await penDown(tester)).up();
    await drag(tester, finger, const Offset(60, 0));
    expect(actions, hasLength(2));
    await lift(tester, finger);
  });

  for (final (palmFirst, how) in [(true, 'before'), (false, 'after')]) {
    testWidgets('a palm laid $how the pen\'s down is decided nothing by its '
        'rest', (tester) async {
      slots(one: CanvasTouchDragAction.flip);
      await pumpCanvas(tester);
      final palm = palmFirst ? await lay(tester, 1) : <TestGesture>[];
      final pen = await penDown(tester);
      if (!palmFirst) {
        palm.addAll(await lay(tester, 1));
      }
      await tester.pump(rest);
      expect(hud.visible, isFalse);
      await pen.up();
      await tester.pump(rest);
      expect(hud.visible, isFalse);
      await lift(tester, palm);
    });
  }

  testWidgets('nor is a finger beside a drag that has the glass', (
    tester,
  ) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    final finger = await lay(tester, 1);
    locked = true;
    await tester.pump(rest);
    expect(hud.visible, isFalse);
    await lift(tester, finger);
  });

  testWidgets('fingers the system takes back leave nothing on the glass', (
    tester,
  ) async {
    slots(
      one: CanvasTouchDragAction.flip,
      two: CanvasTouchDragAction.navigate,
    );
    await pumpCanvas(tester);
    for (final count in [1, 2]) {
      final fingers = await lay(tester, count);
      await tester.pump(rest);
      for (final finger in fingers) {
        await finger.cancel();
      }
      await tester.pump();
      expect(hud.displayAxis, isNull);
      expect(find.byType(Icon), findsNothing);
    }
    expect(nothing(), isTrue);
    expect(shortcuts, isEmpty);
  });

  // 🗣️F-769-Q2 a (유저 2027-01-01): 「세 가지 모두 추천대로 하자」.
  for (final (count, action, icon) in [
    (2, CanvasTouchDragAction.navigate, Icons.pinch_outlined),
    (3, CanvasTouchDragAction.brushSize, Icons.line_weight),
  ]) {
    testWidgets('$count decided for ${action.name} are told by its icon over '
        'the hand, until they move it', (tester) async {
      slots(
        two: CanvasTouchDragAction.navigate,
        three: CanvasTouchDragAction.brushSize,
      );
      await pumpCanvas(tester);
      final fingers = await lay(tester, count);
      await tester.pump(const Duration(milliseconds: 390));
      expect(find.byType(Icon), findsNothing);
      await tester.pump(const Duration(milliseconds: 10));
      expect(tester.getRect(find.byIcon(icon)).bottom, lessThan(300 - 40));
      expect(
        tester.getCenter(find.byIcon(icon)).dx,
        200 + (count - 1) * 40,
      );
      await drag(tester, fingers, const Offset(0, 30));
      expect(find.byType(Icon), findsNothing);
      await lift(tester, fingers);

      final again = await lay(tester, count);
      await tester.pump(rest);
      expect(find.byIcon(icon), findsOne);
      await lift(tester, again);
      expect(find.byType(Icon), findsNothing);
    });
  }

  testWidgets('the icon is over the finger that lies highest', (tester) async {
    slots(two: CanvasTouchDragAction.navigate);
    await pumpCanvas(tester);
    final fingers = [
      ...await lay(tester, 1, y: 400),
      ...await lay(tester, 1, y: 200),
    ];
    await tester.pump(rest);
    expect(
      tester.getRect(find.byIcon(Icons.pinch_outlined)).bottom,
      lessThan(200 - 40),
    );
    await lift(tester, fingers);
  });

  testWidgets('the icon stays inside a canvas the hand is at the top of', (
    tester,
  ) async {
    slots(two: CanvasTouchDragAction.navigate);
    await pumpCanvas(tester);
    final fingers = await lay(tester, 2, y: 20);
    await tester.pump(rest);
    expect(
      tester.getRect(find.byIcon(Icons.pinch_outlined)).top,
      greaterThan(0),
    );
    await lift(tester, fingers);
  });

  testWidgets('the view starts where the drag began, not where the modifier '
      'was laid', (tester) async {
    slots(one: CanvasTouchDragAction.navigate);
    await pumpCanvas(tester);
    final finger = await lay(tester, 1);
    await tester.pump(rest);
    final after = await lay(tester, 1, y: 100);
    await drag(tester, finger, const Offset(40, 0));
    await drag(tester, finger, const Offset(10, 0));
    expect(views.last.panX, closeTo(10, 1e-9));
    await lift(tester, [...after, ...finger]);
  });

  testWidgets('a rested finger is a press still, for what lies under it — '
      'until it goes past the slop', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    final finger = await tester.startGesture(
      const Offset(200, 300),
      pointer: 77,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(rest);
    expect(valueControlOwnsPointer(77), isFalse);
    await drag(tester, [finger], const Offset(20, 0));
    expect(valueControlOwnsPointer(77), isTrue);
    await lift(tester, [finger]);
  });

  // One finger may stand still through a whole pinch: lifted, it would press
  // what lies under it.
  testWidgets('🚨a finger that stood still is the gesture\'s from where the '
      'other began it', (tester) async {
    slots(two: CanvasTouchDragAction.navigate);
    await pumpCanvas(tester);
    final fingers = [
      for (final (pointer, x) in [(77, 200.0), (78, 400.0)])
        await tester.startGesture(
          Offset(x, 300),
          pointer: pointer,
          kind: PointerDeviceKind.touch,
        ),
    ];
    await tester.pump(rest);
    expect(valueControlOwnsPointer(78), isFalse, reason: 'a press still');
    await drag(tester, [fingers.first], const Offset(-30, 0), times: 2);
    expect(views, isNotEmpty, reason: '⛔premise');
    expect(valueControlOwnsPointer(78), isTrue);
    await lift(tester, fingers);
    expect(valueControlOwnsPointer(78), isFalse, reason: 'let go of');
  });

  testWidgets('🎯a flip shows its window as it is decided, either way, and '
      'turns to the way it goes without moving', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    final finger = await lay(tester, 1);
    await tester.pump(const Duration(milliseconds: 390));
    expect(hud.visible, isFalse);
    await tester.pump(const Duration(milliseconds: 10));
    expect(hud.visible, isTrue);
    expect(hud.axis, FlipHudAxis.either);
    expect(hud.fine, isFalse);
    final at = hud.anchor;

    final after = await lay(tester, 1, y: 100);
    expect(hud.fine, isTrue, reason: 'one frame a step, sideways');

    await drag(tester, finger, const Offset(30, 40));
    expect(hud.axis, FlipHudAxis.row);
    expect(actions, isEmpty, reason: '⛔premise: short of a step');
    expect(hud.fine, isTrue, reason: 'as it takes its way');

    await drag(tester, finger, const Offset(4, 60));
    expect(hud.axis, FlipHudAxis.row);
    expect(hud.fine, isTrue, reason: 'the layers inside the cel (F-769)');
    expect(hud.anchor, at);
    await lift(tester, [...after, ...finger]);
    expect(hud.axis, isNull);
  });

  testWidgets('a flip under way goes on its way past the time, and the next '
      'finger is a gesture of its own', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    for (var time = 0; time < 2; time += 1) {
      final finger = await lay(tester, 1);
      await drag(tester, finger, const Offset(60, 0));
      expect(hud.axis, FlipHudAxis.frame);
      await tester.pump(rest);
      expect(hud.axis, FlipHudAxis.frame);
      await lift(tester, finger);
      await tester.pump(rest);
      expect(hud.axis, isNull);
      expect(actions, ['drawing-next']);
      actions.clear();
    }
  });

  // The binding refuses a test that ends with a rest still counted.
  testWidgets('a canvas gone short of the time counts no rest', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    await lay(tester, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a finger lifted short of the time is decided nothing after '
      'it', (tester) async {
    slots(one: CanvasTouchDragAction.flip);
    await pumpCanvas(tester);
    await lift(tester, await lay(tester, 1));
    await tester.pump(rest);
    expect(hud.visible, isFalse);
    expect(CanvasTouchContacts.aGestureIsDecided, isFalse);
  });

  group('a shortcut counts no finger laid after the deciding', () {
    setUp(
      () => slots(
        one: CanvasTouchDragAction.flip,
        two: CanvasTouchDragAction.navigate,
      ),
    );

    for (final (base, after, heard) in [
      (1, 1, <TouchGesture>[]),
      (2, 0, [TouchGesture.twoFingerLongPress]),
      (2, 1, [TouchGesture.twoFingerLongPress]),
    ]) {
      testWidgets('$base resting and $after after', (tester) async {
        await pumpCanvas(tester);
        final fingers = await lay(tester, base);
        await tester.pump(rest);
        final late = await lay(tester, after, y: 100);
        await lift(tester, [...late, ...fingers]);
        expect(shortcuts, heard);

        // And the next is counted whole.
        shortcuts.clear();
        for (final finger in await lay(tester, 2)) {
          await finger.up();
        }
        await tester.pump();
        expect(shortcuts, [TouchGesture.twoFingerTap]);
      });
    }

    testWidgets('a canvas gone with its fingers down leaves the next counted', (
      tester,
    ) async {
      await pumpCanvas(tester);
      await lay(tester, 1);
      await tester.pump(rest);
      expect(CanvasTouchContacts.aGestureIsDecided, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(CanvasTouchContacts.aGestureIsDecided, isFalse);
    });
  });
}
