import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_under_the_hand.dart';

import '../helpers/brush_canvas_fixture.dart';
import 'brush_canvas_test_helpers.dart';

/// 🗣️F-658-Q2 (유저 2026-12-08, 「Alt 는 손이 있는 곳의 것」): the held
/// eyedropper takes the tool where the hand is on a canvas
/// (`EditorKeyHolds`), and a canvas says so by its aim — the census every
/// tool cursor reads ([CanvasUnderTheHand]).
void main() {
  /// A canvas under a strip of 100 px the pointer can stand on instead,
  /// while [shown] says so.
  Widget aCanvas({bool shown = true}) {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    return MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const SizedBox(height: 100),
            Expanded(
              child: shown
                  ? BrushCanvasPanel(
                      coordinator: BrushCanvasFixture.createCoordinator(
                        frameKeys: frameKeys,
                      ),
                      availableFrameKeys: frameKeys,
                      cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                      brushToolState: ValueNotifier(BrushToolState.defaults),
                      openColourSampler: () => (_, _) => 0x336699,
                      onEyedropperPick: (_) {},
                    )
                  : const SizedBox.expand(),
            ),
          ],
        ),
      ),
    );
  }

  testWidgets('a mouse coming onto a canvas tells the app the hand is on '
      'one, and leaving it tells the app it is on none', (tester) async {
    await tester.pumpWidget(aCanvas());
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(CanvasUnderTheHand.live.value, isFalse, reason: '⛔premise');

    await mouse.moveTo(canvasGlobalOffset(tester, const Offset(40, 40)));
    await tester.pump();
    expect(CanvasUnderTheHand.live.value, isTrue);

    await mouse.moveTo(const Offset(10, 10));
    await tester.pump();
    expect(CanvasUnderTheHand.live.value, isFalse);
  });

  testWidgets('a canvas that goes away with the hand on it lets go of it', (
    tester,
  ) async {
    await tester.pumpWidget(aCanvas());
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: canvasGlobalOffset(tester, const Offset(40, 40)),
    );
    addTearDown(mouse.removePointer);
    await mouse.moveTo(canvasGlobalOffset(tester, const Offset(50, 50)));
    await tester.pump();
    expect(CanvasUnderTheHand.live.value, isTrue, reason: '⛔premise');

    await tester.pumpWidget(aCanvas(shown: false));
    await tester.pump();

    expect(CanvasUnderTheHand.live.value, isFalse);
  });
}
