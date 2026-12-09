import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/wait_window.dart' show StepUnderWay;
import 'package:anicel/src/ui/canvas/presses_wait_for_the_frame.dart';

/// 🗣️a-single-cel-confirm-still-waits-for-the-gpu-in-its-step-Q1 (유저
/// 2026-12-09: 「상자는 착지가 다 될 때까지 그대로, 그다음 한 번에 닫힘」 — what
/// comes in between finishes the step first and is taken after it): a press
/// on the canvas as a step on one cel works out its landing takes the step
/// where it stands, and goes — every point of it — to the canvas the step
/// leaves: a press on the box's handle is the canvas's once the box is gone.
void main() {
  late List<String> heard;
  late ValueNotifier<bool> landed;

  Future<void> pumpCanvas(WidgetTester tester) async {
    heard = [];
    landed = ValueNotifier<bool>(false);
    addTearDown(landed.dispose);
    addTearDown(StepUnderWay.instance.settle);
    Widget hearing(String who) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => heard.add('$who down'),
      onPointerUp: (_) => heard.add('$who up'),
      child: const SizedBox.expand(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PressesWaitForTheFrame(
          moves: null,
          child: ValueListenableBuilder<bool>(
            valueListenable: landed,
            builder: (_, landed, _) =>
                landed ? hearing('canvas') : hearing('box'),
          ),
        ),
      ),
    );
  }

  /// The box's landing under way, its work ahead never done of itself.
  void confirmed() => unawaited(
    StepUnderWay.instance.take(
      () => landed.value = true,
      (_) => Completer<void>().future,
    ),
  );

  testWidgets('with no step under way a press is the box\'s', (tester) async {
    await pumpCanvas(tester);
    await tester.tapAt(const Offset(400, 300));
    expect(heard, ['box down', 'box up']);
  });

  testWidgets('a press as the step works takes it first, and is the canvas\'s '
      'it leaves — read as the press comes, before any frame', (tester) async {
    await pumpCanvas(tester);
    confirmed();

    await tester.tapAt(const Offset(400, 300));
    expect(landed.value, isTrue, reason: 'the step taken at the press');
    expect(heard, isEmpty, reason: 'held till the frame that shows it');

    await tester.pump();
    expect(heard, ['canvas down', 'canvas up']);
    expect(StepUnderWay.instance.isUnderWay, isFalse);
  });

  testWidgets('a press still down as the canvas is drawn goes on there', (
    tester,
  ) async {
    await pumpCanvas(tester);
    confirmed();

    final pen = await tester.startGesture(const Offset(400, 300));
    await tester.pump();
    expect(heard, ['canvas down']);
    await pen.up();
    expect(heard, ['canvas down', 'canvas up']);
  });
}
