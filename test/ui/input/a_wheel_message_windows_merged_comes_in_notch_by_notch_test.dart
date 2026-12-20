import 'dart:ui' as ui
    show PointerChange, PointerData, PointerDataPacket, PointerSignalKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/input/merged_notches.dart';
import 'package:anicel/src/ui/ui_scale.dart';

import '../../helpers/chrome_drawn_at.dart';
import '../../helpers/scaled_test_binding.dart';

// Card a-zoom-step-is-lost-when-a-frame-outlasts-the-step (🤖AI 검증
// 2026-12-08 16:35): Windows adds a notch to the wheel message still queued
// on a busy thread, and the engine hands it on as one event — while every
// surface that counts notches counts events. A real packet, through the
// door every pointer comes in by ([MergedNotches]).
void main() {
  final binding = ScaledTestBinding.ensureInitialized();

  Future<List<PointerScrollEvent>> wheel(
    WidgetTester tester,
    double physicalDeltaY,
  ) async {
    final heard = <PointerScrollEvent>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: (event) => heard.add(event as PointerScrollEvent),
          child: const SizedBox.expand(),
        ),
      ),
    );
    binding.pumpPointerPacket(
      ui.PointerDataPacket(
        data: [
          ui.PointerData(
            viewId: tester.view.viewId,
            change: ui.PointerChange.hover,
            kind: PointerDeviceKind.mouse,
            signalKind: ui.PointerSignalKind.scroll,
            physicalX: 300,
            physicalY: 200,
            scrollDeltaY: physicalDeltaY,
          ),
        ],
      ),
    );
    await tester.pump();
    return heard;
  }

  setUp(() => drawChromeAt(1));
  tearDown(() {
    AppUiScale.stop.value = AppUiScale.defaultStop;
    MergedNotches.debugNotchDelta = null;
  });

  testWidgets('🚨on Windows, a message of two notches is two events of '
      'one notch each — and three, three', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    MergedNotches.debugNotchDelta = 100;
    try {
      final ratio = tester.view.devicePixelRatio;
      final two = await wheel(tester, -200);
      expect(two.map((event) => event.scrollDelta.dy), [
        -100 / ratio,
        -100 / ratio,
      ]);
      final three = await wheel(tester, 300);
      expect(three, hasLength(3));
      expect(three.first.scrollDelta.dy, 100 / ratio);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('on Windows, a notch and a wheel finer than a notch come in '
      'as they are', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    MergedNotches.debugNotchDelta = 100;
    try {
      final ratio = tester.view.devicePixelRatio;
      expect((await wheel(tester, 100)).map((e) => e.scrollDelta.dy), [
        100 / ratio,
      ]);
      expect((await wheel(tester, 250)).map((e) => e.scrollDelta.dy), [
        250 / ratio,
      ]);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('where no engine says a message\'s notches, a scroll is one '
      'event', (tester) async {
    expect(MergedNotches.windowsNotchDelta, isNull);
    expect(await wheel(tester, 200), hasLength(1));
  });

  test('a notch is the delta the engine hands on for it, cut as the engine '
      'cuts it', () {
    expect(MergedNotches.notchesIn(0, -200, perNotch: 100), 2);
    expect(MergedNotches.notchesIn(99, 0, perNotch: 33), 3);
    expect(MergedNotches.notchesIn(0, 50, perNotch: 100), 0);
    expect(MergedNotches.notchesIn(100, 100, perNotch: 100), 0);
  });
}
