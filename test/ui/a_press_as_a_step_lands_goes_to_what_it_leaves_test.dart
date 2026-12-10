import 'dart:async';
import 'dart:ui' as ui show PointerChange, PointerData, PointerDataPacket;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/wait_window.dart' show StepUnderWay;

import '../helpers/scaled_test_binding.dart';

/// 🗣️a-single-cel-confirm-still-waits-for-the-gpu-in-its-step-Q1 (유저
/// 2026-12-09: 「상자는 착지가 다 될 때까지 그대로, 그다음 한 번에 닫힘」 — what
/// comes in between finishes the step first, and is taken after it): a press
/// as a step on one block works out what it lands as takes the step where it
/// stands, and goes — with what came after it — to what the step leaves on
/// screen, once that is drawn. A press on the box's handle is the canvas's
/// once the box is gone.
///
/// Through the PRODUCTION packet door ([ScaledTestBinding]): where the
/// platform's events come in, ahead of every hit test.
void main() {
  final binding = ScaledTestBinding.ensureInitialized();
  late List<String> heard;
  late ValueNotifier<bool> landed;

  Future<void> pumpScreen(WidgetTester tester) async {
    heard = [];
    landed = ValueNotifier<bool>(false);
    addTearDown(landed.dispose);
    addTearDown(StepUnderWay.instance.settle);
    Widget hearing(String who) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => heard.add('$who down'),
      onPointerHover: (_) => heard.add('$who hover'),
      onPointerUp: (_) => heard.add('$who up'),
      child: const SizedBox.expand(),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<bool>(
          valueListenable: landed,
          builder: (_, landed, _) =>
              landed ? hearing('canvas') : hearing('box'),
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

  void send(
    WidgetTester tester,
    PointerDeviceKind kind,
    List<ui.PointerChange> changes,
  ) => binding.pumpPointerPacket(
    ui.PointerDataPacket(
      data: [
        for (final change in changes)
          ui.PointerData(
            viewId: tester.view.viewId,
            change: change,
            kind: kind,
            physicalX: 300,
            physicalY: 200,
          ),
      ],
    ),
  );

  testWidgets('with no step under way a press goes as it came', (
    tester,
  ) async {
    await pumpScreen(tester);
    send(tester, PointerDeviceKind.touch, [
      ui.PointerChange.down,
      ui.PointerChange.up,
    ]);
    expect(heard, ['box down', 'box up']);
  });

  testWidgets('a press as the step works takes it first, and goes once its '
      'frame is drawn, to what it left', (tester) async {
    await pumpScreen(tester);
    confirmed();

    send(tester, PointerDeviceKind.touch, [
      ui.PointerChange.down,
      ui.PointerChange.up,
    ]);
    expect(landed.value, isTrue, reason: 'the step taken at the press');
    expect(heard, isEmpty, reason: 'held till the frame that shows it');

    await tester.pump();
    expect(heard, ['canvas down', 'canvas up']);
    expect(StepUnderWay.instance.isUnderWay, isFalse);
  });

  testWidgets('a hover as the step works is no press: it goes as it came, '
      'and the step goes on', (tester) async {
    await pumpScreen(tester);
    confirmed();

    send(tester, PointerDeviceKind.mouse, [
      ui.PointerChange.add,
      ui.PointerChange.hover,
    ]);
    expect(heard, ['box hover']);
    expect(StepUnderWay.instance.isUnderWay, isTrue);
    send(tester, PointerDeviceKind.mouse, [ui.PointerChange.remove]);
  });
}
