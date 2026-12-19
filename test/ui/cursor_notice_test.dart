import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';

/// R26 #35/#13: the shared refusal channel — one controller, one overlay.
void main() {
  testWidgets('the overlay prints the live message and drops it when the '
      'notice expires', (tester) async {
    final controller = CursorNoticeController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CursorNoticeOverlay(
            controller: controller,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );

    expect(find.text('no frame here'), findsNothing);
    controller.show('no frame here', duration: const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('no frame here'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      find.text('no frame here'),
      findsNothing,
      reason: 'the notice is transient — no dismissal needed',
    );
  });

  // 🗣️a-stroke-on-a-frame-with-no-cel-vanishes-without-a-word-Q1 b (유저
  // 2026-12-18): 「펜 끝 위로」 — every pointer alike; below where there is
  // no room above.
  group('🚨the notice stands over the pointer, centred on it', () {
    Future<Rect> shownAt(
      WidgetTester tester,
      Offset pointer, {
      PointerDeviceKind kind = PointerDeviceKind.mouse,
    }) async {
      final controller = CursorNoticeController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CursorNoticeOverlay(
              controller: controller,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      final press = await tester.startGesture(pointer, kind: kind);
      controller.show('no frame here');
      await tester.pump();
      final rect = tester.getRect(
        find.byKey(const ValueKey<String>('cursor-notice-pill')),
      );
      await press.up();
      controller.clear();
      await tester.pump();
      return rect;
    }

    for (final kind in [
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.touch,
    ]) {
      testWidgets('of a ${kind.name}', (tester) async {
        const pointer = Offset(400, 300);
        final rect = await shownAt(tester, pointer, kind: kind);
        // ⛔Mutation: below-right as it was → the hand on the pen hides it.
        expect(rect.bottom, lessThanOrEqualTo(pointer.dy - 18));
        expect(rect.center.dx, moreOrLessEquals(pointer.dx, epsilon: 0.5));
      });
    }

    testWidgets('below it where there is no room above', (tester) async {
      const pointer = Offset(400, 12);
      final rect = await shownAt(tester, pointer);
      expect(rect.top, greaterThanOrEqualTo(pointer.dy + 18));
      expect(rect.center.dx, moreOrLessEquals(pointer.dx, epsilon: 0.5));
    });

    testWidgets('kept inside the sides by an edge', (tester) async {
      final rect = await shownAt(tester, const Offset(797, 300));
      final width = tester.view.physicalSize.width /
          tester.view.devicePixelRatio;
      expect(rect.right, lessThanOrEqualTo(width - 8));
      expect(rect.bottom, lessThanOrEqualTo(300 - 18));
    });
  });
}
